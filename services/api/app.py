import hmac
import json
import os
from functools import lru_cache
from pathlib import Path
from typing import Annotated

import httpx
from fastapi import Depends, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field
from sqlalchemy.exc import SQLAlchemyError

from vibrograph.models import (
    CatalogEntry,
    CatalogIndex,
    Diagram,
    DraftSummary,
    Part,
    PublishedDiagram,
)
from vibrograph.repository import CatalogLimitError, Repository
from vibrograph.segmentation import read_image, review, suggest

VERSION_FILE = Path(__file__).resolve().parents[2] / "version.json"
API_VERSION = Path(__file__).with_name("VERSION").read_text().strip()
if VERSION_FILE.exists():
    master_version = json.loads(VERSION_FILE.read_text())["version"]
    if API_VERSION != master_version:
        raise RuntimeError("API version differs from version.json")
    API_VERSION = master_version
app = FastAPI(
    title="VibroGraph Catalogue API",
    version=API_VERSION,
    description="Published tactile diagram catalogue and authenticated annotation authoring API.",
    openapi_tags=[
        {
            "name": "System",
            "description": "Service health and deployed software version.",
        },
        {
            "name": "Catalogue",
            "description": "Public catalogue and immutable packages for students.",
        },
        {
            "name": "Authoring",
            "description": "Authenticated draft management, AI assistance and expert-reviewed publishing.",
        },
    ],
)
bearer = HTTPBearer(auto_error=False)
app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        origin.strip()
        for origin in os.getenv(
            "ADMIN_ORIGINS", "http://localhost:5173,http://127.0.0.1:5173"
        ).split(",")
        if origin.strip()
    ],
    allow_methods=["GET", "POST", "PUT"],
    allow_headers=["Authorization", "Content-Type"],
)


@lru_cache
def repository():
    return Repository()


def authorize(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
):
    token = os.getenv("ADMIN_TOKEN")
    if not token:
        raise HTTPException(503, "Admin authentication is not configured")
    if credentials is None or not hmac.compare_digest(
        credentials.credentials.encode(), token.encode()
    ):
        raise HTTPException(401, "Invalid admin token")


def validate_image(diagram):
    try:
        image = read_image(diagram.image)
        if (
            abs((image.width / image.height) / (diagram.width / diagram.height) - 1)
            > 0.02
        ):
            raise ValueError("Image and mask aspect ratios do not match")
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc


class HealthResponse(BaseModel):
    status: str
    version: str
    catalog_schema: int
    commit: str | None = None


@app.get(
    "/health",
    tags=["System"],
    response_model=HealthResponse,
    response_model_exclude_none=True,
)
def health(response: Response):
    """Report the deployed master version and the independent catalogue schema version."""
    response.headers["Cache-Control"] = "no-store"
    return {
        "status": "ok",
        "version": API_VERSION,
        "catalog_schema": 1,
        "commit": os.getenv("RENDER_GIT_COMMIT"),
    }


@app.get(
    "/ready",
    tags=["System"],
    response_model=HealthResponse,
    response_model_exclude_none=True,
    responses={503: {"description": "Catalogue database unavailable"}},
)
def readiness(response: Response):
    """Verify the catalogue database and report the deployed version and Git commit."""
    try:
        repository().check_connection()
    except (SQLAlchemyError, RuntimeError):
        raise HTTPException(503, "Catalogue database unavailable") from None
    return health(response)


@app.get("/diagrams/catalog.json", tags=["Catalogue"], response_model=CatalogIndex)
def index():
    """Download the full list of published diagram metadata."""
    return repository().index()


@app.get(
    "/diagrams/{filename}",
    tags=["Catalogue"],
    response_model=PublishedDiagram,
    responses={404: {"description": "Diagram unavailable"}},
)
def package(filename: str):
    """Fetch an immutable diagram with its original image, raster selections and spoken descriptions."""
    document = repository().package(filename)
    if document is None:
        raise HTTPException(404, "Diagram unavailable")
    return Response(
        document,
        media_type="application/json",
        headers={"Cache-Control": "public, max-age=31536000, immutable"},
    )


@app.get(
    "/admin/drafts",
    dependencies=[Depends(authorize)],
    tags=["Authoring"],
    response_model=list[DraftSummary],
)
def drafts():
    """List draft metadata without downloading images or masks."""
    return repository().list_drafts()


@app.get(
    "/admin/drafts/{diagram_id}",
    dependencies=[Depends(authorize)],
    tags=["Authoring"],
    response_model=Diagram,
)
def get_draft(diagram_id: str):
    """Retrieve a complete editable diagram."""
    diagram = repository().draft(diagram_id)
    if diagram is None:
        raise HTTPException(404, "Draft unavailable")
    return diagram


class SavedResponse(BaseModel):
    saved: bool


@app.put(
    "/admin/drafts",
    dependencies=[Depends(authorize)],
    tags=["Authoring"],
    response_model=SavedResponse,
)
def save(diagram: Diagram):
    """Create or update a draft without publishing it."""
    validate_image(diagram)
    repository().save(diagram)
    return {"saved": True}


class Publication(BaseModel):
    diagram: Diagram
    reviewed: bool


@app.post(
    "/admin/publish",
    dependencies=[Depends(authorize)],
    tags=["Authoring"],
    response_model=CatalogEntry,
)
def publish(request: Publication):
    """Publish a human-reviewed raster diagram and atomically update its catalogue entry."""
    diagram = request.diagram
    validate_image(diagram)
    if (
        not request.reviewed
        or not diagram.parts
        or any(
            not p.selection or not p.label.strip() or not p.description.strip()
            for p in diagram.parts
        )
    ):
        raise HTTPException(422, "Confirm review and complete every region")
    hidden = diagram.hidden_regions()
    if hidden:
        raise HTTPException(
            422, "Regions completely covered by other masks: " + ", ".join(hidden)
        )
    if len(json.dumps(diagram.package()).encode()) > 4_000_000:
        raise HTTPException(413, "Package exceeds hosting limit")
    try:
        return repository().publish(diagram)
    except CatalogLimitError as exc:
        raise HTTPException(413, str(exc)) from exc


class Suggestion(BaseModel):
    image: str = Field(max_length=3_000_000)
    width: int = Field(ge=1, le=1536)
    height: int = Field(ge=1, le=1536)


class SuggestionResponse(BaseModel):
    parts: list[Part]


@app.post(
    "/admin/suggest",
    dependencies=[Depends(authorize)],
    tags=["Authoring"],
    response_model=SuggestionResponse,
)
def suggestions(request: Suggestion):
    """Generate proposed raster masks, labels and descriptions from the original image."""
    try:
        return {"parts": suggest(request.image, request.width, request.height)}
    except RuntimeError as exc:
        raise HTTPException(503, str(exc)) from exc
    except (ValueError, KeyError, IndexError, httpx.HTTPError):
        raise HTTPException(
            502, "AI could not generate valid regions. Try again or annotate manually."
        )


class ReviewResponse(BaseModel):
    findings: list[str]


@app.post(
    "/admin/review",
    dependencies=[Depends(authorize)],
    tags=["Authoring"],
    response_model=ReviewResponse,
)
def review_diagram(diagram: Diagram):
    """Compare the original image with the rendered masks and suggest review corrections."""
    validate_image(diagram)
    if not diagram.parts:
        raise HTTPException(422, "Add regions before requesting a review")
    try:
        return {"findings": review(diagram)}
    except RuntimeError as exc:
        raise HTTPException(503, str(exc)) from exc
    except (ValueError, KeyError, IndexError, httpx.HTTPError):
        raise HTTPException(
            502, "AI could not review the regions. Try again or review manually."
        )
