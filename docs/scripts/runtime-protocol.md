# 运行协议

本页说明应用如何启动脚本、通过 stdin 传入什么，以及脚本应如何输出。

## 启动方式

应用调用 Python 时使用应用自己的引导脚本（`%APPDATA%\vivy_library\scripts\runtime\bootstrap.py`）：

```text
<python> [...prefixArgs] bootstrap.py --entry <entry> --package <scriptDir> --deps <depsDir> [--context-file <file>]
```

引导脚本负责：

1. 读取 stdin（或终端模式的临时上下文文件）里的 UTF-8 JSON；
2. 把同一份文本重新挂到 `sys.stdin`，所以脚本执行 `json.load(sys.stdin)` 得到的是上下文 JSON，读取后即 EOF；
3. 设置工作目录为脚本包目录；
4. 让 `sys.path` 顺序为：脚本包目录 → 依赖目录 → 解释器标准库/site-packages；
5. 设置 `sys.argv = [入口脚本绝对路径]`，以 `__main__` 执行入口文件；
6. 保留退出码与异常堆栈。

环境变量（所有模式一致）：

| 变量 | 值 |
| --- | --- |
| `PYTHONUTF8` | `1` |
| `PYTHONIOENCODING` | `utf-8` |
| `PYTHONUNBUFFERED` | `1` |
| `PYTHONDONTWRITEBYTECODE` | `1` |

因此：

- 不要把目标路径写在命令行参数里——它们不在 `sys.argv` 中；
- 不要在脚本里用 `input()` 向用户提问，stdin 已被上下文 JSON 占用；需要交互输入请使用 [`inputs` 表单](package-format.md#参数表单-inputs)；
- stdout/stderr 请输出人类可读文本，不要依赖 ANSI 颜色；应用按 UTF-8 解码，非法字节用替换字符处理；
- 非零退出码视为失败。

## 上下文 JSON

以下是一个网格右键“项目”脚本触发的完整示例（实际为单行 JSON，无注释）：

```json
{
  "protocolVersion": 1,
  "invocationId": "5f0c8a70-5d7e-4d1e-9e3a-2f9e6a1b2c3d",
  "language": "zh-Hans",
  "app": {
    "name": "Vivy Library",
    "version": "0.1.4"
  },
  "script": {
    "id": "com.example.demo",
    "version": "1.0.0",
    "dir": "C:\\Users\\me\\AppData\\Roaming\\vivy_library\\scripts\\com.example.demo",
    "dataDir": "C:\\Users\\me\\AppData\\Roaming\\vivy_library\\scripts\\data\\com.example.demo\\data"
  },
  "trigger": { "location": "grid", "action": "default" },
  "library": {
    "root": "D:\\Library",
    "currentDir": "D:\\Library\\Anime",
    "isSnapshot": false
  },
  "target": {
    "kind": "item",
    "paths": ["D:\\Library\\Anime\\某项目"],
    "items": [
      {
        "uuid": "0b0e...",
        "path": "D:\\Library\\Anime\\某项目",
        "name": "某项目",
        "title": "项目标题",
        "type": "video",
        "relativePath": "Anime/某项目",
        "category": "Anime",
        "categoryPath": "D:\\Library\\Anime",
        "info": {
          "uuid": "0b0e...",
          "define": "item",
          "title": "项目标题",
          "description": "...",
          "creator": "...",
          "type": "video",
          "contentrating": "",
          "rating": 5,
          "class": [],
          "tags": [],
          "preview": "Preview.jpg",
          "references": [],
          "star": false
        }
      }
    ],
    "folders": [],
    "files": []
  },
  "selection": {
    "grid": {
      "items": [],
      "folders": [],
      "files": []
    },
    "filePanel": {
      "currentDir": "",
      "entries": []
    }
  },
  "params": {
    "overwrite": false
  }
}
```

> 上面为了说明省略了 `selection.grid.items` 的重复内容；实际通过网格/文件面板菜单触发时，`selection.grid` 与本次 `target` 一致（文件面板触发时网格部分为空）。

### 顶层字段

| 字段 | 说明 |
| --- | --- |
| `protocolVersion` | 当前为 `1`。未来不兼容变更会递增。 |
| `invocationId` | 每次触发的随机 UUID，用于日志关联。 |
| `language` | 当前应用语言的 BCP-47 标签：`zh-Hans`、`zh-Hant`、`en`、`ja`。系统语言在应用内解析为 `zh-Hans`。脚本自己的提示文本应按此值本地化。 |
| `app` | `name`、`version`。 |
| `script` | `id`、`version`、`dir`（脚本包目录，只读视角）、`dataDir`（可写持久化目录，已在启动前创建）。 |
| `trigger.location` | `toolbar`、`grid` 或 `filePanel`。 |
| `trigger.action` | 本次触发的动作 id（`script.json` 的 `actions[].id`）。`schemaVersion: 1` 的旧脚本没有动作声明，固定为 `"default"`。 |
| `library` | `root`（当前资源库根目录，未打开资源库时可为空字符串）、`currentDir`（见下）、`isSnapshot`。 |
| `target` | 本次调用的操作目标，见下。 |
| `selection` | 调用时界面选择快照：`grid` 包含项目/目录/直属文件；`filePanel` 包含当前目录和选中条目。 |
| `params` | 用户填写的表单值；没有 `inputs` 时为空对象 `{}`。 |

`library.currentDir` 的含义：

- 网格、工具栏触发：当前左侧选中的分类目录；在“全部”视图下等于资源库根目录；没有资源库时为空字符串。
- 文件面板触发：文件面板当前正在浏览的目录（`target.panelDir` 同值）。

### `target`

```json
{
  "kind": "none | item | dir | file",
  "paths": ["..."],
  "items": [],
  "folders": [],
  "files": []
}
```

- `toolbar` 触发：`kind` 为 `none`，三个数组为空，`paths` 为空。工具栏脚本应使用 `selection` 与 `library` 判断当前状态。
- `grid` 右键触发：
  - 项目：`kind = "item"`，`items` 为所有选中的项目；
  - 文件夹：`kind = "dir"`，`folders` 为所有选中的网格文件夹；
  - 直属文件：`kind = "file"`，`files` 为选中的文件（当前网格直属文件为单选）。
- `filePanel` 右键触发（仅当选中项全部是文件时显示脚本菜单）：`kind = "file"`，`files` 为所有选中的文件。
- `paths` 汇总本次 `items` / `folders` / `files` 里的所有 `path`（去重、保序）。

#### 项目对象 `items[]`

| 字段 | 说明 |
| --- | --- |
| `uuid` | 项目 UUID。 |
| `path` | 项目文件夹绝对路径。 |
| `name` | 项目文件夹名。 |
| `title` | 合并继承后的标题。 |
| `type` | 合并继承后的项目类型（小写）。 |
| `relativePath` | 相对资源库根目录的路径，使用 `/`。 |
| `category` / `categoryPath` | 父分类名 / 绝对路径。 |
| `info` | 合并继承后的完整 `ItemInfo` 字段：`uuid`、`define`、`title`、`description`、`creator`、`type`、`contentrating`、`rating`、`class`、`tags`、`preview`、`references`、`star`。 |

#### 文件夹对象 `folders[]`

```json
{ "path": "D:\\Library\\Anime", "name": "Anime", "relativePath": "Anime" }
```

#### 文件对象 `files[]` / 文件面板条目

```json
{
  "path": "D:\\Library\\Anime\\某项目\\video.mp4",
  "name": "video.mp4",
  "dir": "D:\\Library\\Anime\\某项目",
  "relativePath": "Anime/某项目/video.mp4",
  "extension": "mp4",
  "isDir": false,
  "size": 12345678
}
```

`size` 为字节数；目录或读取失败时为 `null`，`extension` 为空字符串。文件面板条目可能包含 `isDir: true`（例如 `selection.filePanel.entries` 中其他选中项），但 `target.kind == "file"` 时 `target.files` 均为文件。

### `selection`

- `selection.grid.items` / `folders` / `files`：网格选择快照。通过网格/文件面板菜单触发时与 `target` 对应（文件面板触发时网格部分为空）；工具栏触发时是当前网格里选中的项目/目录/直属文件。
- `selection.filePanel.currentDir` / `entries`：底部或右侧嵌入文件面板的当前目录与选中条目。文件面板触发时 `entries` 就是本次选中的条目。工具栏触发时如果无法得知面板目录，`currentDir` 可能为空字符串，但 `entries` 仍包含文件面板选中的路径。

## 常见读取方式

```python
import json
import os
import sys

ctx = json.load(sys.stdin)

lang = ctx["language"]
root = ctx["library"]["root"]
data_dir = ctx["script"]["dataDir"]
params = ctx["params"]

trigger = ctx["trigger"] if isinstance(ctx.get("trigger"), dict) else {}
location = trigger.get("location", "")
action = trigger.get("action", "default")
kind = ctx["target"]["kind"]
if location == "toolbar":
    # 右上角按钮触发：目标为空，用 selection 判断用户当前选中了什么
    files = [e["path"] for e in ctx["selection"]["filePanel"]["entries"] if not e["isDir"]]
else:
    # 菜单触发：一次拿到全部选中目标
    paths = ctx["target"]["paths"]
```

### 多动作脚本的分派

`schemaVersion: 2` 的脚本通常按 `trigger.action` 分派功能；同一个脚本的每个动作可能有不同的表单、运行方式和菜单文字，但应用只启动一次进程、只传入一份上下文：

```python
trigger = ctx["trigger"]
action = trigger.get("action", "default")
if trigger["location"] == "toolbar" and action == "manage":
    open_manager_gui()
elif action == "add":
    add_to_list(ctx["target"])
elif action == "remove":
    remove_from_list(ctx["target"])
else:
    # 兼容旧菜单或未知动作
    sys.exit(2)
```

- 动作的 `label`（或位置级覆盖标题）会作为参数表单标题、结果窗口标题展示；脚本名仍显示在管理页与导出文件名。
- 参数表单值与运行方式来自触发的动作（动作未写时继承脚本级 `inputs` / `execution`）。

## 输出、退出码与取消

- 退出码 `0` 且未取消 = 成功；其他退出码 = 失败（包括未捕获异常，Python 默认退出码为 1）。
- `result` 模式：stdout 和 stderr 分别在结果窗口展示；每个流最多保留 512 KiB，超出部分标记“已截断”，但进程不会因此阻塞，管道仍会被读空。
- `silent` 模式：正常结束不显示窗口；失败时显示 SnackBar，可打开结果窗口查看输出。
- `terminal` 模式：打开新的 `cmd` 窗口，设置 `chcp 65001`，窗口不会在脚本结束后自动关闭。终端模式没有应用内的取消按钮与结果窗口。
- 取消 `result` 任务时，Windows 使用 `taskkill /PID <pid> /T /F` 结束整个进程树，状态显示“已取消”。
- 同一脚本同时只允许一个运行实例；重复触发会提示“脚本正在运行”。脚本运行期间不能更新/删除该脚本、修改它的依赖或删除正在使用的便携 Python。

## 超时与并发

应用不设置默认运行超时；脚本应自行处理长任务并提供清晰的日志。需要后台长时间运行的脚本建议使用 `terminal` 模式或自行设计快速启动/状态文件。`result` 模式的弹窗是模态的，运行中可取消。

## 版本兼容

`protocolVersion`、`script.json` 的 `schemaVersion`、参数表单类型、菜单注册规则属于公开契约。新增可选字段不会破坏旧脚本；不兼容变化会提升版本号并记录在 `docs/breaking-changes/`。
