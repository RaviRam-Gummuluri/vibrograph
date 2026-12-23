import base64
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import create_engine
from sqlalchemy.engine import make_url
from sqlalchemy.schema import CreateSchema, DropSchema

from app import app, repository
from vibrograph.models import Diagram
from vibrograph.repository import Repository
from vibrograph.segmentation import rasterize_polygon, render_review_overlay, suggest


class PublicationTest(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.old_env = dict(os.environ)
        os.environ["DATABASE_URL"] = self._test_database_url()
        os.environ["ADMIN_TOKEN"] = "test-token"
        repository.cache_clear()
        self.client = TestClient(app)
        self.headers = {"Authorization": "Bearer test-token"}
        image = io.BytesIO()
        Image.new("RGB", (4, 4), "white").save(image, format="PNG")
        self.diagram = {
            "id": "heart",
            "title": "Heart",
            "subject": "Biology",
            "grades": ["8"],
            "width": 4,
            "height": 4,
            "image": "data:image/png;base64,"
            + base64.b64encode(image.getvalue()).decode(),
            "parts": [
                {
                    "label": "Atrium",
                    "description": "Receives blood",
                    "selection": [0, 4, 8, 2],
                }
            ],
        }

    def _test_database_url(self):
        """Use an isolated PostgreSQL schema when CI supplies a test database."""
        postgres = os.getenv("VIBROGRAPH_TEST_POSTGRES_URL")
        if not postgres:
            return "sqlite:///" + self.folder.name.replace("\\", "/") + "/test.db"
        url = make_url(postgres)
        if url.get_backend_name() != "postgresql":
            raise ValueError("Expected a PostgreSQL test database URL")
        url = url.set(drivername="postgresql+psycopg")
        engine = create_engine(url, pool_pre_ping=True)
        self.addCleanup(engine.dispose)
        schema = "vibrograph_test_" + uuid4().hex
        with engine.begin() as conn:
            conn.execute(CreateSchema(schema))

        def drop_test_schema():
            with engine.begin() as conn:
                conn.execute(DropSchema(schema, cascade=True))

        self.addCleanup(drop_test_schema)
        return url.update_query_dict(
            {"options": f"-csearch_path={schema}"}
        ).render_as_string(hide_password=False)

    def tearDown(self):
        repository().engine.dispose()
        repository.cache_clear()
        os.environ.clear()
        os.environ.update(self.old_env)
        self.folder.cleanup()

    def test_openapi_uses_master_version_and_documents_authentication(self):
        master = json.loads(
            (Path(__file__).resolve().parents[3] / "version.json").read_text()
        )
        spec = self.client.get("/openapi.json").json()
        self.assertEqual(spec["info"]["version"], master["version"])
        self.assertEqual(
            self.client.get("/health").json()["version"], master["version"]
        )
        self.assertEqual(
            spec["components"]["securitySchemes"]["HTTPBearer"]["scheme"], "bearer"
        )
        self.assertIn("security", spec["paths"]["/admin/publish"]["post"])
        self.assertNotIn("security", spec["paths"]["/diagrams/catalog.json"]["get"])
        response_schema = spec["paths"]["/diagrams/catalog.json"]["get"]["responses"][
            "200"
        ]["content"]["application/json"]["schema"]
        self.assertEqual(response_schema["$ref"], "#/components/schemas/CatalogIndex")

    def test_readiness_checks_database_and_reports_render_commit(self):
        commit = "a" * 40
        with patch.dict(os.environ, {"RENDER_GIT_COMMIT": commit}):
            ready = self.client.get("/ready")
            self.assertEqual(ready.status_code, 200)
            self.assertEqual(ready.json()["commit"], commit)
            self.assertEqual(ready.headers["cache-control"], "no-store")
        with patch(
            "app.repository", side_effect=RuntimeError("database not available")
        ):
            self.assertEqual(self.client.get("/ready").status_code, 503)
            self.assertEqual(self.client.get("/health").status_code, 200)

    def test_hosted_service_rejects_ephemeral_database(self):
        with patch.dict(os.environ, {"RENDER": "true", "DATABASE_URL": ""}):
            with self.assertRaisesRegex(RuntimeError, "PostgreSQL"):
                Repository()
            with self.assertRaisesRegex(RuntimeError, "PostgreSQL"):
                Repository("sqlite:///ephemeral.db")

    def test_review_and_immutable_publication(self):
        self.assertEqual(
            self.client.put("/admin/drafts", json=self.diagram).status_code, 401
        )
        self.assertEqual(
            self.client.put(
                "/admin/drafts", json=self.diagram, headers=self.headers
            ).status_code,
            200,
        )
        summaries = self.client.get("/admin/drafts", headers=self.headers).json()
        self.assertEqual(summaries[0]["regionCount"], 1)
        self.assertNotIn("image", summaries[0])
        self.assertEqual(
            self.client.get("/admin/drafts/heart", headers=self.headers).json()[
                "parts"
            ],
            self.diagram["parts"],
        )
        self.assertEqual(
            self.client.get("/diagrams/catalog.json").json()["diagrams"], []
        )
        self.assertEqual(
            self.client.post(
                "/admin/publish",
                json={"diagram": self.diagram, "reviewed": False},
                headers=self.headers,
            ).status_code,
            422,
        )
        response = self.client.post(
            "/admin/publish",
            json={"diagram": self.diagram, "reviewed": True},
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 200, response.text)
        first = response.json()["file"]
        repeated = self.client.post(
            "/admin/publish",
            json={"diagram": self.diagram, "reviewed": True},
            headers=self.headers,
        )
        self.assertEqual(repeated.json()["file"], first)
        self.diagram["parts"][0]["description"] = "Updated description"
        second = self.client.post(
            "/admin/publish",
            json={"diagram": self.diagram, "reviewed": True},
            headers=self.headers,
        ).json()["file"]
        self.assertNotEqual(first, second)
        self.assertEqual(
            self.client.get("/diagrams/catalog.json").json()["diagrams"][0]["file"],
            second,
        )
        self.assertEqual(
            self.client.get("/diagrams/" + first).json()["parts"][0]["description"],
            "Receives blood",
        )
        self.assertEqual(
            self.client.get("/diagrams/" + second).json()["parts"][0]["description"],
            "Updated description",
        )

    def test_invalid_runs(self):
        self.diagram["parts"][0]["selection"] = [15, 2]
        self.assertEqual(
            self.client.put(
                "/admin/drafts", json=self.diagram, headers=self.headers
            ).status_code,
            422,
        )

    def test_fully_hidden_region_cannot_publish(self):
        self.diagram["parts"].append(
            {
                "label": "Duplicate",
                "description": "Same mask",
                "selection": [0, 4, 8, 2],
            }
        )
        response = self.client.post(
            "/admin/publish",
            json={"diagram": self.diagram, "reviewed": True},
            headers=self.headers,
        )
        self.assertEqual(response.status_code, 422)
        self.assertIn("covered", response.json()["detail"])

    def test_polygon_rasterization(self):
        runs = rasterize_polygon([[0, 0], [1000, 0], [1000, 1000], [0, 1000]], 4, 4)
        self.assertEqual(runs, [0, 16])

    def test_review_overlay_dimensions(self):
        overlay = render_review_overlay(Diagram.model_validate(self.diagram))
        image = Image.open(io.BytesIO(base64.b64decode(overlay.split(",", 1)[1])))
        self.assertEqual(image.size, (4, 4))

    def test_bundled_sample_uses_its_mask_grid(self):
        sample = (
            Path(__file__).resolve().parents[3]
            / "apps/mobile/assets/student/heart.v1.json"
        )
        sample_diagram = json.loads(sample.read_text())
        sample_diagram.update(
            id="heart", title="Human heart", subject="Biology", grades=["8"]
        )
        response = self.client.put(
            "/admin/drafts", json=sample_diagram, headers=self.headers
        )
        self.assertEqual(response.status_code, 200, response.text)
        diagram = Diagram.model_validate(sample_diagram)
        with patch(
            "vibrograph.segmentation._generate",
            return_value={
                "parts": [
                    {
                        "label": "Test",
                        "description": "Example",
                        "mask": [[0, 0], [1000, 0], [1000, 1000], [0, 1000]],
                    }
                ]
            },
        ):
            parts = suggest(diagram.image, diagram.width, diagram.height)
        self.assertEqual(parts[0].selection, [0, diagram.width * diagram.height])


if __name__ == "__main__":
    unittest.main()
