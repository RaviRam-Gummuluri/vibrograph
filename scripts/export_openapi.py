"""Export a tagged FastAPI schema and build a static versioned documentation index."""

import argparse
import html
import json
import re
import sys
from pathlib import Path

TAG_PATTERN = re.compile(r"v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)")


def export_schema(source, output, tag):
    if not TAG_PATTERN.fullmatch(tag):
        raise ValueError(f"Invalid tag: {tag}")
    master = json.loads((source / "version.json").read_text(encoding="utf-8"))
    if tag != "v" + master["version"]:
        raise ValueError("API documentation tag differs from the master version")

    sys.path.insert(0, str(source / "services/api"))
    from fastapi.openapi.docs import get_redoc_html

    from app import app

    schema = app.openapi()
    if schema["info"]["version"] != master["version"]:
        raise ValueError("OpenAPI version differs from the master version")

    output.mkdir(parents=True, exist_ok=True)
    (output / "openapi.json").write_text(
        json.dumps(schema, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    page = get_redoc_html(
        openapi_url="./openapi.json",
        title=f"VibroGraph API {tag}",
        with_google_fonts=False,
    )
    (output / "index.html").write_bytes(page.body)


def build_index(output, selected):
    versions = sorted(
        (
            folder.name
            for folder in output.iterdir()
            if TAG_PATTERN.fullmatch(folder.name)
            and (folder / "openapi.json").is_file()
            and (folder / "index.html").is_file()
        ),
        key=lambda tag: tuple(map(int, tag[1:].split("."))),
        reverse=True,
    )
    if selected not in versions:
        raise ValueError(
            f"Selected version {selected} is missing from the documentation"
        )
    rows = "\n".join(
        f'<li><a href="./{html.escape(tag)}/">{html.escape(tag)}</a>'
        f'<a class="json" href="./{html.escape(tag)}/openapi.json">OpenAPI JSON</a></li>'
        for tag in versions
    )
    page = f"""<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>VibroGraph API reference</title>
<style>
:root {{color-scheme:light;font:16px system-ui,sans-serif;color:#193c30;background:#f3f6f1}}
main {{max-width:780px;margin:6vh auto;padding:24px}} h1 {{font-size:2.4rem;letter-spacing:-.045em}}
p {{color:#53695b;line-height:1.6}} a {{color:#216b55;text-underline-offset:4px}}
.primary {{display:inline-block;background:#216b55;color:white;padding:12px 18px;border-radius:8px;font-weight:650}}
ul {{padding:0;list-style:none;margin-top:24px}} li {{display:flex;justify-content:space-between;gap:12px;
background:white;border:1px solid #dce6db;padding:16px;margin:8px 0;border-radius:8px}}
.json {{font-size:.9rem}} h2 {{margin-top:36px}}
</style></head>
<body><main><h1>VibroGraph API reference</h1>
<p>Generated from the FastAPI schema at each tagged source version. Select a version to inspect the catalogue and authoring endpoints.</p>
<a class="primary" href="./{html.escape(selected)}/">Selected release {html.escape(selected)}</a>
<h2>Tagged versions</h2><ul>{rows}</ul></main></body></html>"""
    (output / "index.html").write_text(page, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    export = commands.add_parser("export")
    export.add_argument("--source", type=Path, required=True)
    export.add_argument("--output", type=Path, required=True)
    export.add_argument("--tag", required=True)
    index = commands.add_parser("index")
    index.add_argument("--output", type=Path, required=True)
    index.add_argument("--tag", required=True)
    args = parser.parse_args()
    if args.command == "export":
        export_schema(args.source.resolve(), args.output, args.tag)
    else:
        build_index(args.output, args.tag)
