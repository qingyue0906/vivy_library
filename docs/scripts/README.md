# Vivy Library 脚本文档

本目录面向脚本开发者，说明 0.1.4 起的脚本包格式、运行协议、菜单注册、依赖管理和完整示例。

| 文档 | 内容 |
| --- | --- |
| [package-format.md](package-format.md) | 脚本文件夹结构、`script.json` 全部字段、图标、参数表单和校验规则 |
| [runtime-protocol.md](runtime-protocol.md) | stdin 上下文 JSON、语言、目标与选择快照、三种运行方式、输出和退出码 |
| [menus.md](menus.md) | 右上角/网格/文件面板注册、目标类型、多选过滤与去重规则 |
| [dependencies.md](dependencies.md) | `requirements.txt` 支持范围、ABI 隔离、pip 安装位置与常见问题 |
| [examples/](examples/) | 三个可直接导入的完整脚本包 |

破坏性变更见 [`../breaking-changes/0.1.4.md`](../breaking-changes/0.1.4.md)。

## 30 秒快速开始

新建一个文件夹，例如 `com.example.hello/`：

```text
com.example.hello/
    script.json
    main.py
```

`script.json`：

```json
{
  "schemaVersion": 1,
  "id": "com.example.hello",
  "version": "1.0.0",
  "name": {
    "zh-Hans": "打个招呼",
    "en": "Say Hello"
  },
  "description": {
    "zh-Hans": "在结果窗口显示当前资源库和语言",
    "en": "Show the current library and language in a result dialog"
  },
  "entry": "main.py",
  "icon": { "type": "builtin", "name": "auto_awesome" },
  "execution": { "mode": "result" },
  "menus": [
    { "location": "toolbar" }
  ]
}
```

`main.py`：

```python
import json
import sys

ctx = json.load(sys.stdin)
lang = ctx["language"]
if lang == "zh-Hans":
    print(f"你好！当前资源库：{ctx['library']['root']}")
else:
    print(f"Hello! Current library: {ctx['library']['root']}")
```

把整个文件夹导入 **设置 → 脚本 → 管理脚本 → 导入文件夹**，右上角脚本按钮菜单中就会出现“打个招呼”。

## 核心概念

- **一个脚本 = 一个文件夹**，文件夹名必须等于 `script.json` 的 `id`。
- 应用每次触发只启动脚本 **一次**，所有目标都在 stdin JSON 中传入。不要再假设应用会对每个路径启动一次进程。
- `schemaVersion: 2` 的脚本用 `actions` 声明任意多个动作：每个动作有独立标题/图标/说明/参数表单/运行方式，可注册到任意多个位置，同一动作在不同位置还能用注册项的 `label` 覆盖文字。触发时脚本从 `ctx["trigger"]["action"]` 得知点了哪个动作。`schemaVersion: 1` 的顶层 `menus` 旧写法继续兼容（隐式动作 `default`）。详见 [package-format.md](package-format.md) 与 [menus.md](menus.md)。
- 运行方式由 `script.json` 的 `execution.mode` 决定，管理界面不能修改（`schemaVersion: 2` 的动作可用自己的 `execution` 覆盖）：
  - `result`：结果窗口实时显示 stdout/stderr、退出码和耗时，可取消；
  - `terminal`：打开独立控制台窗口；
  - `silent`：成功不打扰，失败弹出提示并可查看详情。
- 脚本包目录在工作目录，也在 `sys.path` 最前面；应用安装的依赖目录紧随其后，可以直接 `import`。
- 持久化数据请写入 `context["script"]["dataDir"]`，不要写进脚本安装目录；更新脚本会替换安装目录，且导出时会排除常见生成物。
- 所有输出按 UTF-8 处理。`PYTHONUTF8=1`、`PYTHONIOENCODING=utf-8`、`PYTHONUNBUFFERED=1`、`PYTHONDONTWRITEBYTECODE=1` 已由应用设置。

## 脚本生命周期

1. 导入：验证 `script.json`、入口、图标、zip 路径安全。
2. 检测依赖：读取根目录 `requirements.txt`，在当前 Python + 该脚本的依赖目录中检查缺失项，询问是否安装。
3. 安装到 `scripts/installed/<id>/`，默认启用。
4. 运行：解析菜单注册 → 收集上下文 → 如有 `inputs` 弹出表单 → 通过 bootstrap 启动 Python。
5. 更新：相同 `id` 导入视为更新，保留启用状态、脚本数据与依赖目录，并重新提示缺失依赖。
6. 删除：删除脚本文档目录；可选同时清理 `scripts/data/<id>/`。

## 调试建议

应用会把 `assets/scripts/bootstrap.py` 复制到 `%APPDATA%\vivy_library\scripts\runtime\bootstrap.py`。你可以在本地直接模拟应用调用：

```powershell
# 准备 context.json 后
python bootstrap.py --entry main.py --package . --deps .deps-test --context-file context.json
```

或者在脚本里写日志到 `context["script"]["dataDir"]`，再从“管理脚本”打开脚本文件夹查看。终端模式适合调试输出；结果窗口适合观察流式输出与取消。
