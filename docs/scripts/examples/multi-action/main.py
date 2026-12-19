"""Multi-action example: dispatch on context trigger.action.

The same entry script handles every action declared in script.json:
- "summary" (toolbar): show library root, language and current selection counts.
- "count" (toolbar): print how many targets are selected.
- "tag" (grid item/dir + file panel): list selected targets with params["prefix"].
"""

import json
import sys


def main():
    ctx = json.load(sys.stdin)
    trigger = ctx.get("trigger") or {}
    action = trigger.get("action", "default")
    target = ctx.get("target") or {}
    paths = target.get("paths") or []

    if action == "summary":
        library = ctx.get("library") or {}
        grid = (ctx.get("selection") or {}).get("grid") or {}
        print(f"action: {action} ({trigger.get('location')})")
        print(f"library: {library.get('root', '')}")
        print(f"language: {ctx.get('language', '')}")
        print(
            "selected grid: "
            f"{len(grid.get('items') or [])} items, "
            f"{len(grid.get('folders') or [])} folders, "
            f"{len(grid.get('files') or [])} files"
        )
        return 0

    if action == "count":
        print(f"selected targets: {len(paths)}")
        return 0

    if action == "tag":
        prefix = (ctx.get("params") or {}).get("prefix", "")
        for path in paths:
            print(f"{prefix}{path}")
        return 0

    print(f"unknown action: {action}", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
