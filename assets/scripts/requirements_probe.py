#!/usr/bin/env python3
"""检查 requirements.txt（PEP 508）在“当前解释器 + 脚本依赖目录”中的满足情况。

输出一行 JSON。只读取依赖，不访问网络、不执行 pip。
"""
import argparse
import importlib.metadata as md
import json
import os
import re
import sys

MARKER = "VIVY_REQ_PROBE:"


def _packaging():
    try:
        from packaging.requirements import InvalidRequirement, Requirement
        from packaging.utils import canonicalize_name
        return Requirement, InvalidRequirement, canonicalize_name
    except Exception:
        from pip._vendor.packaging.requirements import InvalidRequirement, Requirement
        from pip._vendor.packaging.utils import canonicalize_name
        return Requirement, InvalidRequirement, canonicalize_name


def _strip_comment(line):
    # 仅把“空白 + #”视为注释起点，避免破坏 URL 中的 #egg= 等片段。
    return re.sub(r"\s+#.*$", "", line).strip()


def _normalize_name(name):
    return re.sub(r"[-_.]+", "-", name).lower()


def _installed_versions(overlay):
    versions = {}
    # 基础环境先收集，overlay 覆盖同名包（overlay 在 sys.path 更靠前）。
    try:
        for dist in md.distributions():
            name = dist.metadata.get("Name")
            if not name:
                continue
            versions[_normalize_name(name)] = dist.version
    except Exception:
        pass
    if overlay and os.path.isdir(overlay):
        try:
            for dist in md.distributions(path=[overlay]):
                name = dist.metadata.get("Name")
                if not name:
                    continue
                versions[_normalize_name(name)] = dist.version
        except Exception:
            pass
    return versions


def _read_entries(req_path, overlay, Requirement, InvalidRequirement, canonicalize_name):
    entries = []
    if not req_path or not os.path.isfile(req_path):
        return entries
    with open(req_path, "r", encoding="utf-8-sig") as f:
        lines = f.read().splitlines()
    installed = _installed_versions(overlay)
    for number, raw_line in enumerate(lines, start=1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        entry = {"line": number, "raw": stripped, "status": "invalid"}
        if stripped.startswith("-"):
            entry["status"] = "unsupported"
            entry["reason"] = "不支持 pip 选项或包含文件（仅支持 PEP 508 依赖声明）"
            entries.append(entry)
            continue
        spec_text = _strip_comment(stripped)
        try:
            req = Requirement(spec_text)
        except InvalidRequirement as e:
            # 允许常见但非 PEP 508 的写法（如本地路径 / wheel 文件）被明确拒绝。
            entry["reason"] = "无法解析为 PEP 508 依赖：%s" % e
            entries.append(entry)
            continue
        except Exception as e:
            entry["reason"] = "解析失败：%s" % e
            entries.append(entry)
            continue
        name = canonicalize_name(req.name)
        entry["name"] = req.name
        entry["spec"] = str(req)
        entry["specifier"] = str(req.specifier)
        try:
            applicable = req.marker is None or req.marker.evaluate()
        except Exception as e:
            entry["status"] = "invalid"
            entry["reason"] = "环境标记求值失败：%s" % e
            entries.append(entry)
            continue
        if not applicable:
            entry["status"] = "skipped"
            entries.append(entry)
            continue
        found = installed.get(name)
        if found is None:
            entry["status"] = "missing"
        else:
            entry["installedVersion"] = found
            try:
                ok = req.specifier.contains(found, prereleases=True)
            except Exception:
                ok = False
            entry["status"] = "satisfied" if ok else "mismatch"
        entries.append(entry)
    return entries


def main():
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--requirements", required=True)
    parser.add_argument("--overlay", default="")
    args = parser.parse_args()
    try:
        Requirement, InvalidRequirement, canonicalize_name = _packaging()
        entries = _read_entries(
            args.requirements, args.overlay, Requirement, InvalidRequirement, canonicalize_name
        )
        print(MARKER + json.dumps({"entries": entries}))
    except Exception as e:
        print(MARKER + json.dumps({"error": "%s: %s" % (type(e).__name__, e), "entries": []}))
        sys.exit(0)


if __name__ == "__main__":
    main()
