"""示例：文件面板脚本。读取选中的全部文件及其所在面板目录。"""
import json
import sys

ctx = json.load(sys.stdin)
lang = ctx["language"]
files = ctx["target"]["files"]

if lang == "zh-Hans":
    print(f"文件面板当前目录：{ctx['library']['currentDir']}")
    print(f"选中 {len(files)} 个文件：")
elif lang == "zh-Hant":
    print(f"檔案面板目前目錄：{ctx['library']['currentDir']}")
    print(f"選取 {len(files)} 個檔案：")
elif lang == "ja":
    print(f"ファイルパネルの現在のフォルダー：{ctx['library']['currentDir']}")
    print(f"{len(files)} 個のファイルを選択：")
else:
    print(f"File panel folder: {ctx['library']['currentDir']}")
    print(f"{len(files)} selected file(s):")

for f in files:
    size = f.get("size")
    size_text = f"{size} bytes" if size is not None else "?"
    ext = f["extension"] or "-"
    print(f"- {f['name']}  ({ext}, {size_text})")
    print(f"  {f['path']}")
