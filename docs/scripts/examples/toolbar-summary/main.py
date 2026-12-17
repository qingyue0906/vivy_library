"""示例：工具栏脚本。读取当前资源库与选择快照，不修改任何文件。"""
import json
import sys

ctx = json.load(sys.stdin)
lang = ctx["language"]

texts = {
    "zh-Hans": {
        "title": "当前状态",
        "library": "资源库目录",
        "current": "当前目录",
        "grid": "网格选中",
        "panel": "文件面板选中",
        "none": "（未选择）",
    },
    "zh-Hant": {
        "title": "目前狀態",
        "library": "資源庫目錄",
        "current": "目前目錄",
        "grid": "網格選取",
        "panel": "檔案面板選取",
        "none": "（未選擇）",
    },
    "en": {
        "title": "Current State",
        "library": "Library root",
        "current": "Current folder",
        "grid": "Grid selection",
        "panel": "File panel selection",
        "none": "(none)",
    },
    "ja": {
        "title": "現在の状態",
        "library": "ライブラリのルート",
        "current": "現在のフォルダー",
        "grid": "グリッドの選択",
        "panel": "ファイルパネルの選択",
        "none": "（選択なし）",
    },
}
t = texts.get(lang, texts["en"])

lib = ctx["library"]
grid = ctx["selection"]["grid"]
panel = ctx["selection"]["filePanel"]

grid_count = len(grid["items"]) + len(grid["folders"]) + len(grid["files"])
panel_entries = [e["name"] for e in panel["entries"]]
panel_text = ", ".join(panel_entries) if panel_entries else t["none"]

print(t["title"])
print(f"{t['library']}: {lib['root'] or t['none']}")
print(f"{t['current']}: {lib['currentDir'] or t['none']}")
print(f"{t['grid']}: {grid_count}")
print(f"{t['panel']}: {panel_text}")
