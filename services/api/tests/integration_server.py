"""Isolated FastAPI server for browser integration tests.

The real authoring API, rasterization, catalogue and database are exercised.
Only the external AI provider is replaced with deterministic fixture responses.
"""

import os
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

import uvicorn

API_ROOT = Path(__file__).resolve().parents[1]


def fixture_inference(prompt, images, schema):
    if len(images) == 2:
        return {"findings": ["Verify both shapes are labelled correctly."]}
    return {
        "parts": [
            {
                "label": "Left rectangle",
                "description": "A rectangle on the left.",
                "mask": [[83, 125], [416, 125], [416, 875], [83, 875]],
            },
            {
                "label": "Right triangle",
                "description": "A triangle on the right.",
                "mask": [[583, 875], [750, 125], [916, 875]],
            },
        ]
    }


if __name__ == "__main__":
    sys.path.insert(0, str(API_ROOT))
    if not os.getenv("ADMIN_TOKEN"):
        raise RuntimeError("Integration server requires an isolated test token")
    with (
        tempfile.TemporaryDirectory(prefix="vibrograph-integration-") as folder,
        patch("vibrograph.segmentation._generate", side_effect=fixture_inference),
    ):
        os.environ["DATABASE_URL"] = (
            "sqlite:///" + (Path(folder) / "catalog.db").as_posix()
        )
        os.environ.pop("GEMINI_API_KEY", None)
        uvicorn.run("app:app", host="127.0.0.1", port=18200, log_level="warning")
