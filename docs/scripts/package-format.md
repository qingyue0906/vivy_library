# 脚本包格式

## 目录结构

```text
scripts/installed/
    com.example.cover-fixer/
        script.json          # 必需：脚本配置
        main.py              # 必需：入口由 entry 指定，文件名不强制叫 main.py
        requirements.txt     # 可选：依赖声明，固定放在包根目录
        icon.png             # 可选：自定义图标，由 icon.path 引用
        lib/                 # 可选：自己的模块/资源，任意组织
```

导入时允许“包内容直接在根目录”，也允许外层再套一层文件夹（文件夹导入和 zip 导入都一样）。zip 中空的顶层目录或 `__MACOSX` 会被忽略。

安装后目录为 `%APPDATA%\vivy_library\scripts\installed\<id>\`。**目录名必须与 `id` 一致**。`scripts/` 下其他固定目录（`data`、`python`、`cache`、`runtime`、`backup`）由应用管理，不参与脚本扫描。

## `script.json` 示例

```json
{
  "schemaVersion": 1,
  "id": "com.example.cover-fixer",
  "version": "1.2.0",
  "name": {
    "zh-Hans": "封面修复",
    "zh-Hant": "封面修復",
    "en": "Cover Fixer",
    "ja": "カバー修復"
  },
  "description": {
    "zh-Hans": "为选中的项目补齐缺失封面",
    "en": "Fill in missing covers for selected items"
  },
  "entry": "main.py",
  "icon": { "type": "file", "path": "icon.png" },
  "execution": { "mode": "result" },
  "menus": [
    { "location": "toolbar" },
    { "location": "grid", "target": "item", "type": "video" },
    { "location": "grid", "target": "dir" },
    { "location": "grid", "target": "file", "extensions": [".mp4", ".mkv"] },
    { "location": "filePanel", "target": "file", "extensions": ["mp4"] }
  ],
  "inputs": [
    {
      "key": "overwrite",
      "type": "boolean",
      "label": { "zh-Hans": "覆盖已有文件", "en": "Overwrite existing files" },
      "default": false
    },
    {
      "key": "quality",
      "type": "number",
      "label": "Quality",
      "description": "JPEG quality (1-100)",
      "default": 90,
      "min": 1,
      "max": 100
    },
    {
      "key": "mode",
      "type": "select",
      "label": { "en": "Mode", "zh-Hans": "模式" },
      "required": true,
      "options": [
        { "value": "fill", "label": { "en": "Fill missing", "zh-Hans": "仅补缺" } },
        { "value": "all", "label": { "en": "Regenerate all", "zh-Hans": "全部重生成" } }
      ],
      "default": "fill"
    },
    {
      "key": "note",
      "type": "textarea",
      "label": { "en": "Note", "zh-Hans": "备注" },
      "maxLength": 500
    }
  ]
}
```

## 顶层字段

| 字段 | 必需 | 说明 |
| --- | --- | --- |
| `schemaVersion` | 是 | 目前只能是整数 `1`。其他值导入时直接拒绝。 |
| `id` | 是 | 3–64 位小写字母、数字、`.`、`_`、`-`，以字母或数字开头。推荐反向域名。作为目录名与更新标识，不能使用 Windows 保留名（如 `con`、`null`、`com1`）。 |
| `version` | 是 | 非空字符串，建议 SemVer。用于展示与导出文件名；更新判断只看 `id`。 |
| `name` | 是 | 本地化字符串。显示在菜单和管理列表。 |
| `description` | 否 | 本地化字符串。显示在管理列表与菜单 Tooltip。 |
| `entry` | 是 | 包内相对路径，指向入口 `.py`，不能越出包目录。 |
| `icon` | 否 | 图标对象，省略时使用内置 `extension`。 |
| `execution` | 是 | 运行方式，见下文。界面只读展示，不能修改。 |
| `menus` | 否 | 菜单注册数组，见 [menus.md](menus.md)。省略表示只能从管理界面看到，不能从任何菜单运行。 |
| `inputs` | 否 | 运行前参数表单，见下文。 |

### 本地化字符串

支持两种写法：

```json
"name": { "zh-Hans": "示例", "en": "Demo" }
```

或者单语言简写：

```json
"label": "Quality"
```

简写等同于以英文作为默认值。解析顺序：

1. 当前应用语言精确匹配（`zh-Hans`、`zh-Hant`、`en`、`ja`）；
2. 同基础语言（例如 `zh-Hant` 找不到时匹配任意 `zh-*`）；
3. `en` 或任意 `en-*`；
4. 对象中的第一个值。

所有语言字段都必须是非空字符串。请使用上述规范标签书写键名。

### 图标

```json
"icon": { "type": "builtin", "name": "image" }
```

```json
"icon": { "type": "file", "path": "assets/icon.png" }
```

- 文件图标支持：`.png`、`.jpg`、`.jpeg`、`.webp`、`.gif`、`.svg`、`.ico`。
- 路径必须是包内相对路径，图标文件必须存在；ICO 会取第一帧。
- 自定义图标会显示在菜单和“管理脚本”列表中；请使用正方形图片，建议 64×64 或 128×128。

内置图标名称（`type: "builtin"` 的 `name`）：

```text
auto_awesome  book          brush         build          cleaning_services
code          collections   content_cut   delete         description
download      edit          extension     file_copy      filter_alt
folder        folder_open   image         info           label
language      list          movie         music_note     play_arrow
refresh       rename_box    save          search         settings
sort          star          sync          terminal       translate
upload        visibility    work          zip
```

### 执行方式 `execution`

```json
"execution": { "mode": "result" }
```

| mode | 行为 |
| --- | --- |
| `result` | 打开结果窗口，实时显示 stdout/stderr、退出码、耗时；运行中可取消（结束整个进程树）。 |
| `terminal` | 在独立控制台窗口运行，保持 UTF-8 环境并停留在窗口内方便查看。 |
| `silent` | 成功不显示任何窗口；失败（启动失败或非零退出码）弹出 SnackBar，可点“查看详情”。 |

**运行方式只由配置决定**，设置页不提供切换。修改运行方式需要编辑 `script.json` 后重新导入（相同 `id` 会更新并保留状态）。

### 参数表单 `inputs`

用户在点击菜单项后、运行前填写。值以正确的 JSON 类型放进上下文 `params`。

每个条目的字段：

| 字段 | 说明 |
| --- | --- |
| `key` | 必需。字母或下划线开头，仅字母/数字/下划线；同一脚本内唯一。 |
| `type` | 必需。`text`、`textarea`、`number`、`boolean`、`select`。 |
| `label` | 必需。本地化字符串。 |
| `description` | 可选。本地化字符串，显示在字段下方。 |
| `placeholder` | 可选。`text`/`textarea`/`number` 的占位提示，本地化字符串。 |
| `required` | 可选，默认 `false`。 |
| `default` | 可选，类型必须匹配。`number` 必须落在 `min`/`max` 内；`select` 必须是某个选项值。 |
| `min` / `max` | 仅 `number`。数字范围。 |
| `maxLength` | 仅 `text` / `textarea`。非负整数。 |
| `options` | 仅 `select` 必填。非空数组，每项 `{ "value": "字符串", "label": 本地化字符串 }`，`value` 唯一。 |

行为说明：

- 没有 `default` 的 `select` 初始为空，必填时用户必须选择。
- `number` 非必填且留空时，`params[key]` 为 `null`；填写后为 JSON 数字。
- `boolean` 的 `required: true` 表示必须勾选。
- `text` / `textarea` 不自动 trim，交给你保持原始输入。
- `inputs` 为空或省略时点击脚本直接运行。

## 校验失败示例

- 缺少 `script.json`、JSON 语法错误、`schemaVersion != 1`；
- `id` 格式错误、使用 Windows 保留名、目录名与 `id` 不一致；
- `entry` 或图标文件不存在、路径越界；
- 菜单 `location`/`target` 组合非法，或在不支持的目标上使用 `type`/`extensions`；
- `inputs` 的 key 重复、`select` 无选项、默认值不合法。

导入失败会显示错误原因，不会留下半安装状态；暂存目录会被清理。
