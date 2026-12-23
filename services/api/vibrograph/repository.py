import json
import os
from hashlib import sha256

from sqlalchemy import (
    Column,
    MetaData,
    String,
    Table,
    Text,
    create_engine,
    select,
    text,
)
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert

metadata = MetaData()
drafts = Table(
    "drafts",
    metadata,
    Column("id", String(64), primary_key=True),
    Column("document", Text, nullable=False),
    Column("summary", Text, nullable=False),
)
packages = Table(
    "packages",
    metadata,
    Column("filename", String(110), primary_key=True),
    Column("document", Text, nullable=False),
)
catalog = Table(
    "catalog",
    metadata,
    Column("id", String(64), primary_key=True),
    Column("entry", Text, nullable=False),
)


class CatalogLimitError(ValueError):
    pass


class Repository:
    def __init__(self, url=None):
        url = url or os.getenv("DATABASE_URL")
        hosted = os.getenv("RENDER") == "true"
        if hosted and (
            not url
            or not url.startswith(
                ("postgres://", "postgresql://", "postgresql+psycopg://")
            )
        ):
            raise RuntimeError("Hosted services require a PostgreSQL DATABASE_URL")
        url = url or "sqlite:///vibrograph.db"
        if url.startswith(("postgres://", "postgresql://")):
            url = "postgresql+psycopg://" + url.split("://", 1)[1]
        options = (
            {"pool_size": 2, "max_overflow": 1} if url.startswith("postgresql") else {}
        )
        self.engine = create_engine(url, pool_pre_ping=True, **options)
        try:
            with self.engine.begin() as conn:
                if conn.dialect.name == "postgresql":
                    conn.execute(text("SELECT pg_advisory_xact_lock(820194317)"))
                metadata.create_all(conn)
        except Exception:
            self.engine.dispose()
            raise

    def check_connection(self):
        with self.engine.connect() as conn:
            conn.execute(select(1))

    def list_drafts(self):
        with self.engine.connect() as conn:
            return [
                json.loads(row[0])
                for row in conn.execute(select(drafts.c.summary).order_by(drafts.c.id))
            ]

    def draft(self, diagram_id):
        with self.engine.connect() as conn:
            document = conn.execute(
                select(drafts.c.document).where(drafts.c.id == diagram_id)
            ).scalar_one_or_none()
            return json.loads(document) if document else None

    @staticmethod
    def _save_draft(conn, diagram):
        summary = {
            **diagram.model_dump(
                include={"id", "title", "subject", "chapter", "grades", "aliases"}
            ),
            "regionCount": len(diagram.parts),
        }
        Repository._replace(
            conn,
            drafts,
            "id",
            diagram.id,
            document=diagram.model_dump_json(),
            summary=json.dumps(summary),
        )

    def save(self, diagram):
        with self.engine.begin() as conn:
            self._save_draft(conn, diagram)

    def publish(self, diagram):
        document = json.dumps(
            diagram.package(), separators=(",", ":"), ensure_ascii=False
        )
        digest = sha256(document.encode()).hexdigest()[:24]
        filename = f"{diagram.id}.{digest}.json"
        entry = diagram.entry(filename)
        with self.engine.begin() as conn:
            if conn.dialect.name == "postgresql":
                conn.execute(text("SELECT pg_advisory_xact_lock(820194317)"))
            statement = self._insert(conn, packages).values(
                filename=filename, document=document
            )
            conn.execute(
                statement.on_conflict_do_nothing(index_elements=[packages.c.filename])
            )
            self._replace(conn, catalog, "id", diagram.id, entry=json.dumps(entry))
            index = self._index(conn)
            if (
                len(
                    json.dumps(
                        index, ensure_ascii=False, separators=(",", ":")
                    ).encode()
                )
                > 512 * 1024
            ):
                raise CatalogLimitError(
                    "Catalogue exceeds the Android index download limit"
                )
            self._save_draft(conn, diagram)
        return entry

    @staticmethod
    def _insert(conn, table):
        return (pg_insert if conn.dialect.name == "postgresql" else sqlite_insert)(
            table
        )

    @staticmethod
    def _replace(conn, table, key, value, **fields):
        statement = Repository._insert(conn, table).values(**{key: value}, **fields)
        conn.execute(
            statement.on_conflict_do_update(index_elements=[table.c[key]], set_=fields)
        )

    def index(self):
        with self.engine.connect() as conn:
            return self._index(conn)

    @staticmethod
    def _index(conn):
        return {
            "version": 1,
            "diagrams": [
                json.loads(row[0])
                for row in conn.execute(select(catalog.c.entry).order_by(catalog.c.id))
            ],
        }

    def package(self, filename):
        with self.engine.connect() as conn:
            return conn.execute(
                select(packages.c.document).where(packages.c.filename == filename)
            ).scalar_one_or_none()
