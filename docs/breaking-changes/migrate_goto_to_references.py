#!/usr/bin/env python3
"""Convert legacy info.json/tree.json `goto` fields to UUID `references`.

Usage:
    python tools/migrate_goto_to_references.py <path> [<path> ...] [options]

The script scans every `info.json` and `tree.json` under each path, converts
legacy `goto` entries to `references`, and removes the `goto` key. UUID entries
are kept; name-only and path entries are reported (or handled with
`--path-mode`).

Examples:
    # Convert one library and keep .goto-bak backups.
    python tools/migrate_goto_to_references.py "D:\\MyLibrary" --backup

    # Convert all historical snapshots.
    python tools/migrate_goto_to_references.py "%APPDATA%\\vivy_library\\snapshot" --backup

    # Also create minimal info.json for old relative-path targets.
    python tools/migrate_goto_to_references.py "D:\\MyLibrary" --path-mode create-info

Options:
    --backup                 Write <file>.goto-bak before changing a file.
    --dry-run                Report only, do not modify files.
    --path-mode MODE         report (default), create-info, or fail.
                             report: drop path/name entries and report them.
                             create-info: create minimal info.json for path dirs.
                             fail: leave files containing path/name entries unchanged.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import uuid
from pathlib import Path
from typing import Any


class Stats:
    def __init__(self) -> None:
        self.files = 0
        self.changed_files = 0
        self.references = 0
        self.path_entries = 0
        self.name_entries = 0
        self.invalid_entries = 0
        self.created_info = 0
        self.skipped_files = 0


def valid_uuid(value: str) -> bool:
    try:
        uuid.UUID(value)
        return True
    except (ValueError, AttributeError):
        return False


def dedup(values: list[str]) -> list[str]:
    result: list[str] = []
    seen: set[str] = set()
    for raw in values:
        value = str(raw).strip()
        if not value or value in seen:
            continue
        seen.add(value)
        result.append(value)
    return result


def minimal_info(title: str) -> dict[str, Any]:
    return {
        "uuid": str(uuid.uuid4()),
        "define": "item",
        "title": title,
        "description": "",
        "creator": None,
        "type": "",
        "contentrating": "",
        "rating": 0,
        "class": [],
        "tags": [],
        "preview": None,
        "references": [],
        "star": False,
    }


def convert_goto_object(
    obj: dict[str, Any],
    *,
    source: Path,
    stats: Stats,
    path_mode: str,
    dry_run: bool,
) -> bool:
    """Convert one object's goto key in place. Returns True if changed."""
    if "goto" not in obj:
        return False

    existing = obj.get("references")
    refs: list[str] = []
    if isinstance(existing, list):
        refs.extend(str(v) for v in existing if isinstance(v, str))

    changed = True
    for entry in obj.get("goto") or []:
        if isinstance(entry, str):
            value = entry.strip()
            if valid_uuid(value):
                refs.append(value)
                stats.references += 1
            else:
                stats.invalid_entries += 1
            continue
        if not isinstance(entry, dict):
            stats.invalid_entries += 1
            continue

        raw_uuid = str(entry.get("uuid") or "").strip()
        raw_path = str(entry.get("path") or "").strip()
        raw_name = str(entry.get("name") or "").strip()

        if raw_uuid:
            if valid_uuid(raw_uuid):
                refs.append(raw_uuid)
                stats.references += 1
            else:
                stats.invalid_entries += 1
                print(f"  invalid uuid: {raw_uuid} ({source})")
            continue

        if raw_path:
            stats.path_entries += 1
            if path_mode == "fail":
                print(f"  path entry would be dropped: {raw_path} ({source})")
                return False
            if path_mode == "create-info" and source.name != "tree.json" and not dry_run:
                target = (source.parent / raw_path).resolve()
                try:
                    target.relative_to(source.parent.resolve())
                except ValueError:
                    print(f"  path escapes item folder: {raw_path} ({source})")
                    stats.invalid_entries += 1
                    continue
                if target.is_dir() and not (target / "info.json").exists():
                    title = raw_name or target.name
                    (target / "info.json").write_text(
                        json.dumps(minimal_info(title), ensure_ascii=False, indent=2) + "\n",
                        encoding="utf-8",
                    )
                    stats.created_info += 1
            elif path_mode == "report" or source.name == "tree.json":
                print(f"  dropped path entry: {raw_path} ({source})")
            continue

        if raw_name:
            stats.name_entries += 1
            print(f"  dropped name-only entry: {raw_name} ({source})")
        else:
            stats.invalid_entries += 1
            print(f"  dropped empty entry ({source})")

    obj.pop("goto", None)
    obj["references"] = dedup(refs)
    return changed


def has_path_or_name_entries(value: Any) -> bool:
    if isinstance(value, dict):
        if "goto" in value:
            for entry in value.get("goto") or []:
                if not isinstance(entry, dict):
                    continue
                uuid_value = str(entry.get("uuid") or "").strip()
                path_value = str(entry.get("path") or "").strip()
                name_value = str(entry.get("name") or "").strip()
                if not uuid_value and (path_value or name_value):
                    return True
        return any(has_path_or_name_entries(v) for v in value.values())
    if isinstance(value, list):
        return any(has_path_or_name_entries(v) for v in value)
    return False


def walk_json(
    value: Any,
    *,
    source: Path,
    stats: Stats,
    path_mode: str,
    dry_run: bool,
) -> bool:
    """Recursively convert every goto key in a JSON value."""
    changed = False
    if isinstance(value, dict):
        if convert_goto_object(
            value,
            source=source,
            stats=stats,
            path_mode=path_mode,
            dry_run=dry_run,
        ):
            changed = True
        for child in list(value.values()):
            if isinstance(child, (dict, list)):
                if walk_json(
                    child,
                    source=source,
                    stats=stats,
                    path_mode=path_mode,
                    dry_run=dry_run,
                ):
                    changed = True
    elif isinstance(value, list):
        for child in value:
            if isinstance(child, (dict, list)):
                if walk_json(
                    child,
                    source=source,
                    stats=stats,
                    path_mode=path_mode,
                    dry_run=dry_run,
                ):
                    changed = True
    return changed


def process_file(
    path: Path,
    *,
    stats: Stats,
    path_mode: str,
    dry_run: bool,
    backup: bool,
) -> None:
    try:
        text = path.read_text(encoding="utf-8-sig")
        data = json.loads(text)
    except Exception as exc:  # noqa: BLE001
        print(f"skip unreadable JSON: {path}: {exc}", file=sys.stderr)
        return

    stats.files += 1
    if path_mode == "fail" and has_path_or_name_entries(data):
        print(f"skip file with path/name entries: {path}")
        stats.skipped_files += 1
        return

    changed = walk_json(
        data,
        source=path,
        stats=stats,
        path_mode=path_mode,
        dry_run=dry_run,
    )
    if not changed:
        return

    # Detect whether any goto existed before walking (walk removes them).
    # A file is only changed when walk_json reported a conversion, which is
    # exactly when a goto object was found.
    stats.changed_files += 1
    if dry_run:
        print(f"would update: {path}")
        return

    if backup:
        bak = path.with_name(path.name + ".goto-bak")
        if not bak.exists():
            bak.write_bytes(path.read_bytes())

    path.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"updated: {path}")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Convert legacy goto fields to references in info.json/tree.json",
    )
    parser.add_argument("paths", nargs="+", help="Library or snapshot directories")
    parser.add_argument("--backup", action="store_true", help="Write .goto-bak backups")
    parser.add_argument("--dry-run", action="store_true", help="Report only")
    parser.add_argument(
        "--path-mode",
        choices=("report", "create-info", "fail"),
        default="report",
        help="How to handle old relative-path goto entries",
    )
    args = parser.parse_args()

    stats = Stats()
    for raw_root in args.paths:
        root = Path(raw_root).expanduser()
        if not root.exists():
            print(f"missing path: {root}", file=sys.stderr)
            continue
        if root.is_file():
            candidates = [root]
        else:
            candidates = sorted(
                p
                for p in root.rglob("*")
                if p.is_file() and p.name in ("info.json", "tree.json")
            )
        for path in candidates:
            process_file(
                path,
                stats=stats,
                path_mode=args.path_mode,
                dry_run=args.dry_run,
                backup=args.backup,
            )

    print()
    print("summary:")
    print(f"  files scanned:      {stats.files}")
    print(f"  files changed:      {stats.changed_files}")
    print(f"  uuid references:    {stats.references}")
    print(f"  path entries:       {stats.path_entries}")
    print(f"  name-only entries:  {stats.name_entries}")
    print(f"  invalid entries:    {stats.invalid_entries}")
    print(f"  created info.json:  {stats.created_info}")
    print(f"  skipped files:      {stats.skipped_files}")
    if args.dry_run:
        print("  (dry run: no files written)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
