"""Synchronize component manifests with the repository's master version."""

import argparse
import json
import re
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION_PATTERN = re.compile(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)")


@dataclass(frozen=True)
class Version:
    version: str
    android_build: int

    def __post_init__(self):
        if not VERSION_PATTERN.fullmatch(self.version):
            raise ValueError(f"Invalid semantic version: {self.version}")
        if type(self.android_build) is not int or self.android_build < 1:
            raise ValueError("Android build must be a positive integer")

    @property
    def tag(self):
        return f"v{self.version}"

    @property
    def flutter(self):
        return f"{self.version}+{self.android_build}"

    def next(self, part):
        parts = list(map(int, self.version.split(".")))
        index = ("major", "minor", "patch").index(part)
        parts[index] += 1
        parts[index + 1 :] = [0] * (2 - index)
        return Version(".".join(map(str, parts)), self.android_build + 1)


def read_version(root=ROOT):
    data = json.loads((root / "version.json").read_text(encoding="utf-8"))
    return Version(data["version"], data["androidBuild"])


def expected_manifests(root, version):
    pubspec = root / "apps/mobile/pubspec.yaml"
    source = pubspec.read_text(encoding="utf-8")
    updated, count = re.subn(
        r"(?m)^version: .+$", f"version: {version.flutter}", source
    )
    if count != 1:
        raise ValueError("Expected one version field in Flutter pubspec.yaml")
    yield pubspec, updated

    for filename in ("package.json", "package-lock.json"):
        path = root / "apps/admin" / filename
        document = json.loads(path.read_text(encoding="utf-8"))
        document["version"] = version.version
        if filename == "package-lock.json":
            document["packages"][""]["version"] = version.version
        yield path, json.dumps(document, indent=2, ensure_ascii=False) + "\n"

    yield root / "services/api/VERSION", version.version + "\n"


def sync(root=ROOT, version=None):
    version = version or read_version(root)
    manifests = list(expected_manifests(root, version))
    for path, value in manifests:
        if not path.exists() or path.read_text(encoding="utf-8") != value:
            path.write_text(value, encoding="utf-8")
    return version


def check(root=ROOT):
    version = read_version(root)
    for path, expected in expected_manifests(root, version):
        if not path.exists() or path.read_text(encoding="utf-8") != expected:
            raise ValueError(
                f"{path.relative_to(root)} differs from version.json; run python scripts/version.py sync"
            )
    return version


def bump(part, root=ROOT):
    current = check(root)
    version = current.next(part)
    # Validate all mirrors before applying any writes.
    list(expected_manifests(root, version))
    (root / "version.json").write_text(
        json.dumps(
            {"version": version.version, "androidBuild": version.android_build},
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    return sync(root, version)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check")
    commands.add_parser("sync")
    show = commands.add_parser("show")
    show.add_argument(
        "--format", choices=("version", "flutter", "tag"), default="version"
    )
    for command in ("bump", "next"):
        item = commands.add_parser(command)
        item.add_argument("part", choices=("major", "minor", "patch"))
    verify = commands.add_parser("assert-tag")
    verify.add_argument("tag")
    args = parser.parse_args()
    if args.command == "sync":
        version = sync()
    elif args.command == "bump":
        version = bump(args.part)
    elif args.command == "next":
        version = check().next(args.part)
    else:
        version = check()
    if args.command == "assert-tag" and args.tag != version.tag:
        raise SystemExit(f"Tag {args.tag} does not match root version {version.tag}")
    output = getattr(
        args, "format", "flutter" if args.command in ("bump", "next") else "version"
    )
    print(getattr(version, output))


if __name__ == "__main__":
    main()
