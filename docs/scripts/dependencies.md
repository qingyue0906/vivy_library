# 依赖管理

## 声明依赖

在脚本包根目录放置 `requirements.txt`，每行一个 **PEP 508** 依赖声明：

```text
# 注释与空行会被忽略
requests>=2.31,<3
Pillow>=10
beautifulsoup4[html5lib]==4.12.3
tomli>=2.0; python_version < "3.11"
```

支持：

- 包名、extras、版本约束（`==`、`>=`、`<`、`~=`、`!=` 等）；
- 直接引用（`包名 @ https://...`）；
- 环境标记（`; python_version < ...`、`; sys_platform == "win32"` 等）；
- 行尾注释（空白后跟 `#`）。

## v1 不支持的内容

以下内容会在界面中标记为“不支持”或“无法解析”，导入和安装时**不会执行**：

- `-r other.txt`、`-c constraints.txt` 等包含/约束文件；
- `-e .` 等 editable 安装；
- `--index-url`、`--extra-index-url`、`--find-links`、`--trusted-host` 等 pip 选项；
- 本地路径 / wheel 文件路径（如 `./vendor/foo.whl`）。

这样设计是为了：

1. 保证逐项安装与状态检查可靠；
2. 防止 requirements 文件通过 pip 选项把依赖写到应用管理目录之外。

需要私有索引时，可以通过系统级 pip 配置（`%APPDATA%\pip\pip.ini`、`PIP_INDEX_URL` 环境变量等）设置，应用启动 pip 时会继承用户环境。注意依赖仍只安装到脚本专属目录，不会修改共享 Python。

## 安装位置与隔离

依赖不会安装到 Python 的全局 `site-packages`，而是：

```text
%APPDATA%\vivy_library\scripts\data\<scriptId>\deps\<abiTag>\
```

`<abiTag>` 来自当前 Python 的 `sys.implementation.cache_tag` 与 `sysconfig.get_platform()`，例如：

```text
cpython-313-win-amd64
cpython-312-win-amd64
```

原因：

- 不同脚本可以依赖同一个包的不同版本；
- 带 C 扩展的包（如 Pillow、numpy）按 Python 小版本 ABI 编译，切换 Python 3.12 → 3.13 后旧依赖不能复用；
- 切换 Python 后，管理页会按新的 ABI 重新检查依赖并显示缺失项；
- 更新脚本不会删除依赖目录；删除脚本时可选择是否连同 `scripts/data/<id>/` 一起清理。

## Python 运行时从哪来

1. **自动检测**：依次尝试 `py -3`、`python`。找不到时运行脚本会给出提示。
2. **便携 Python**：设置 → 脚本 → 下载 Python，从 python.org 官方目录选择 3.9+ 稳定版本，安装到：
   ```text
   %APPDATA%\vivy_library\scripts\python\<version>\
   ```
   应用先下载官方 embeddable zip，启用 `site`，再运行 PyPA 官方 `get-pip.py` 准备 pip。下载过程分阶段显示进度，可取消；失败会清理临时目录。
   **embeddable 包不包含 tkinter**。需要 tkinter 的脚本请使用自定义 Python。
3. **自定义 Python**：选择本机 `python.exe`。应用不会修改它；如果它没有 pip，依赖检查/安装不可用，但仍可运行不依赖第三方包的脚本。

最低支持 Python 3.9。

## 检查状态

检查逻辑由应用自带的探针脚本（`scripts/runtime/requirements_probe.py`）完成，不访问网络：

- 在当前解释器环境 + 该脚本的 ABI 依赖目录中查找已安装发行版；
- 同名包优先使用脚本依赖目录里的版本（bootstrap 把依赖目录放在 sys.path 前面）；
- 环境标记不成立 → `skipped`（不参与安装）；
- 已安装且满足版本约束 → `satisfied`；
- 未安装 → `missing`；
- 已安装但不满足约束 → `mismatch`；
- 非 PEP 508 行 → `unsupported` / `invalid`。

## 导入时与运行后安装

导入 zip/文件夹或更新脚本时会：

1. 解析根目录 `requirements.txt`；
2. 解析当前 Python 运行时；
3. 检查缺失项并弹出对话框：
   - **安装缺少的依赖**：确认导入后立即用 pip 安装缺少/版本不符的项；
   - **仅导入，不安装**：脚本照常导入，可稍后在管理页安装；
   - **取消**：放弃本次导入。
4. 如果当前 Python 不可用或没有 pip，仍可仅导入，界面会说明原因。

管理页的依赖面板：

- 显示当前 Python 版本、ABI 标记与 pip 可用性；
- 逐项显示状态（已满足 / 缺失 / 版本不符 / 当前环境不适用 / 不支持 / 无法解析）；
- 勾选一项或多项后点击“安装选中项（n）”；已满足项也可以勾选以重装/升级；
- 失败时保留并显示 pip 输出，修复后可重试；
- 切换 Python 或升级/重新安装脚本后重新检查。

安装命令等价于：

```text
<python> -m pip install --disable-pip-version-check --no-input --upgrade --target <depsDir> <选中的依赖声明...>
```

命令行不经过 shell，路径中含空格、中文也能处理。

## 脚本如何使用依赖

应用通过 bootstrap 把 `<depsDir>` 放到 `sys.path` 中，直接正常 `import` 即可，不需要手动修改 `sys.path`：

```python
import requests  # 来自 scripts/data/<id>/deps/<abiTag>/
import json, sys

ctx = json.load(sys.stdin)
...
```

本地调试时，可以手动安装依赖到临时目录后设置 `PYTHONPATH`，或直接用系统 Python 的 `pip install`。

## 常见问题

- **切换 Python 版本后依赖全变“缺失”**：这是正常行为，ABI 变了。安装缺失项即可，旧 ABI 的依赖会保留，切回去还能继续用。
- **pip 安装很慢或失败**：检查网络、代理与 pip 配置；失败输出会显示在依赖面板的日志里。
- **脚本 `import tkinter` 失败**：便携 Python 是 embeddable 包，不含 tkinter；请选择自定义安装的完整 Python。
- **更新脚本后依赖还在吗？** 在，依赖在 `scripts/data/<id>/deps/`，不在脚本文档目录里。更新后应用会按新 `requirements.txt` 重新检查。
- **可以删除某个脚本的旧依赖吗？** 删除脚本并勾选“同时删除该脚本的依赖和持久化数据”，或手动删除 `scripts/data/<id>/`（应用未运行时）。
