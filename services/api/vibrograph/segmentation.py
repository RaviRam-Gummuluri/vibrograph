import base64
import binascii
import io
import json
import os

import httpx
from PIL import Image, ImageDraw

from .models import Diagram, Part


def read_image(data):
    prefix, encoded = data.split(",", 1)
    if prefix not in ("data:image/jpeg;base64", "data:image/png;base64"):
        raise ValueError("Only PNG and JPEG images are supported")
    try:
        image = Image.open(io.BytesIO(base64.b64decode(encoded, validate=True)))
        if image.format != ("PNG" if prefix == "data:image/png;base64" else "JPEG"):
            raise ValueError("Image format does not match its data URL")
        if image.width > 1536 or image.height > 1536:
            raise ValueError("Image exceeds 1536 pixels")
        image.load()
    except (OSError, binascii.Error, Image.DecompressionBombError) as exc:
        raise ValueError("Invalid image") from exc
    return image


def encode_runs(mask):
    runs = []
    start = None
    for index, value in enumerate(mask.convert("L").tobytes()):
        if value and start is None:
            start = index
        elif not value and start is not None:
            runs.extend((start, index - start))
            start = None
    if start is not None:
        runs.extend((start, mask.width * mask.height - start))
    return runs


def rasterize_polygon(points, width, height):
    if len(points) < 3 or any(
        len(p) != 2
        or any(not isinstance(v, (int, float)) or not 0 <= v <= 1000 for v in p)
        for p in points
    ):
        raise ValueError("Invalid model contour")
    mask = Image.new("1", (width, height))
    ImageDraw.Draw(mask).polygon(
        [
            (round(x * (width - 1) / 1000), round(y * (height - 1) / 1000))
            for x, y in points
        ],
        fill=1,
    )
    return encode_runs(mask)


def _generate(prompt, images, schema):
    key = os.getenv("GEMINI_API_KEY")
    if not key:
        raise RuntimeError("Configure GEMINI_API_KEY for AI suggestions")
    model = os.getenv("GEMINI_MODEL", "gemini-3.8-flash")
    parts = [{"text": prompt}]
    for image_data in images:
        mime, encoded = image_data.split(",", 1)
        parts.append(
            {"inline_data": {"mime_type": mime[5:].split(";")[0], "data": encoded}}
        )
    payload = {
        "contents": [{"parts": parts}],
        "generationConfig": {
            "responseMimeType": "application/json",
            "responseJsonSchema": schema,
        },
    }
    response = httpx.post(
        f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
        headers={"x-goog-api-key": key},
        json=payload,
        timeout=90,
    )
    response.raise_for_status()
    text = "".join(
        part.get("text", "")
        for part in response.json()["candidates"][0]["content"]["parts"]
        if not part.get("thought")
    )
    return json.loads(text)


def suggest(image_data, width, height):
    image = read_image(image_data)
    if abs((image.width / image.height) / (width / height) - 1) > 0.02:
        raise ValueError("Image and mask aspect ratios do not match")
    schema = {
        "type": "object",
        "properties": {
            "parts": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "label": {"type": "string"},
                        "description": {"type": "string"},
                        "mask": {
                            "type": "array",
                            "items": {"type": "array", "items": {"type": "number"}},
                        },
                    },
                    "required": ["label", "description", "mask"],
                },
            }
        },
        "required": ["parts"],
    }
    prompt = "Examine the original educational diagram including its labels. Identify each meaningful anatomical or scientific part. Trace its visible outline with dense [x,y] vertices normalized to 0-1000, respecting curved boundaries. Exclude label text, arrows and background. Supply an accurate short label and student-friendly description. Do not guess hidden parts. Return at most 50 parts."
    results = []
    for part in _generate(prompt, [image_data], schema)["parts"][:99]:
        selection = rasterize_polygon(part["mask"], width, height)
        if selection:
            results.append(
                Part(
                    label=part["label"],
                    description=part["description"],
                    selection=selection,
                )
            )
    return results


def render_review_overlay(diagram: Diagram):
    """Render the exact raster selections for a second vision-model check."""
    image = (
        read_image(diagram.image)
        .convert("RGB")
        .resize((diagram.width, diagram.height), Image.Resampling.LANCZOS)
    )
    colors = [
        "#16a085",
        "#e56867",
        "#437ce0",
        "#b47bd7",
        "#e5a43b",
        "#2ca2bd",
        "#ca648e",
        "#7da64d",
    ]
    draw = ImageDraw.Draw(image)
    for index, part in enumerate(diagram.parts):
        if not part.selection:
            continue
        pixels = bytearray(diagram.width * diagram.height)
        for start, length in zip(part.selection[::2], part.selection[1::2]):
            pixels[start : start + length] = bytes([105]) * length
        mask = Image.frombytes("L", image.size, bytes(pixels))
        image.paste(colors[index % len(colors)], (0, 0, *image.size), mask)
        longest = max(
            zip(part.selection[::2], part.selection[1::2]), key=lambda run: run[1]
        )
        pixel = longest[0] + longest[1] // 2
        x, y = pixel % diagram.width, pixel // diagram.width
        draw.rectangle((x, y, x + 20, y + 15), fill="white", outline="black")
        draw.text((x + 2, y + 1), str(index + 1), fill="black")
    output = io.BytesIO()
    image.save(output, format="PNG")
    return "data:image/png;base64," + base64.b64encode(output.getvalue()).decode()


def review(diagram: Diagram):
    schema = {
        "type": "object",
        "properties": {"findings": {"type": "array", "items": {"type": "string"}}},
        "required": ["findings"],
    }
    labels = [
        {"number": i + 1, "label": p.label, "description": p.description}
        for i, p in enumerate(diagram.parts)
    ]
    prompt = (
        "Compare the first original educational image with the second image containing numbered raster masks. "
        "Check each numbered mask against the actual visible boundaries and label. Flag spillover, missing parts, "
        "incorrect labels or descriptions. Return concise actionable findings. Return an empty list if no problems are visible. "
        "Regions: " + json.dumps(labels)
    )
    findings = _generate(
        prompt, [diagram.image, render_review_overlay(diagram)], schema
    )["findings"]
    if not isinstance(findings, list) or not all(
        isinstance(item, str) for item in findings
    ):
        raise ValueError("Invalid review result")
    return findings[:50]
