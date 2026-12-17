"""示例：网格项目脚本。演示类型过滤、inputs 参数与批量目标。"""
import json
import sys

ctx = json.load(sys.stdin)
lang = ctx["language"]
prefix = ctx["params"].get("prefix") or "-"
include_description = ctx["params"].get("include_description", True)

items = ctx["target"]["items"]
if lang == "zh-Hans":
    header = f"选中 {len(items)} 个 video 项目："
elif lang == "zh-Hant":
    header = f"選取 {len(items)} 個 video 項目："
elif lang == "ja":
    header = f"{len(items)} 件の video アイテム："
else:
    header = f"{len(items)} selected video item(s):"

print(header)
for item in items:
    info = item["info"]
    print(f"{prefix} {item['title'] or item['name']} [{item['type']}] uuid={item['uuid']}")
    if include_description and info.get("description"):
        print(f"  {info['description']}")
    print(f"  {item['path']}")
