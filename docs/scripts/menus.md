# 菜单注册

脚本只有在 `script.json` 中声明后才会出现在对应菜单里。`schemaVersion: 2` 用 `actions[].menus` 声明（每个动作是独立菜单项，各有自己的标题/说明/图标）；`schemaVersion: 1` 旧脚本用顶层 `menus`，整份脚本视为一个 `id` 为 `default` 的动作。管理界面会只读显示每个动作注册到的位置。

## 注册位置

### 1. 右上角脚本按钮菜单：`toolbar`

```json
{ "location": "toolbar" }
```

- 不接收 `target`、`type`、`extensions`。
- 按钮位于窗口顶部工具栏（网格显示/筛选与设置之间），点击后展开与右键菜单同款的脚本菜单。
- 菜单里只显示已启用且动作注册了 `toolbar` 的菜单项，按当前语言解析出的菜单项标题排序。
- 触发时 `trigger.location = "toolbar"`、`trigger.action` 为动作 id，`target.kind = "none"`；脚本使用 `selection` 和 `library` 判断当前状态。
- 没有注册到这里的菜单项时，菜单会显示“暂无注册到这里的脚本”和“打开脚本设置”。
- 快照模式下按钮不可用（菜单提示不可运行）。

### 2. 网格右键菜单：`grid`

出现在卡片网格区域的右键菜单中，收在“脚本”二级菜单里。必须指定 `target`。

| target | 触发对象 | 额外过滤 |
| --- | --- | --- |
| `item` | 项目卡片（`LibraryItem`） | 可选 `type`，匹配项目合并继承后的 `info.type`（不区分大小写）；省略或 `"*"` 表示全部 |
| `dir` | 网格中的文件夹卡片（`CategoryNode`） | 不支持 `type` / `extensions` |
| `file` | 网格中的直属文件卡片（`DirectFile`） | 可选 `extensions`，匹配文件后缀（不区分大小写，可带或不带前导 `.`） |

示例：

```json
{ "location": "grid", "target": "item" }
{ "location": "grid", "target": "item", "type": "video" }
{ "location": "grid", "target": "item", "type": "comic" }
{ "location": "grid", "target": "dir" }
{ "location": "grid", "target": "file" }
{ "location": "grid", "target": "file", "extensions": ["mp4", "mkv"] }
```

### 3. 文件面板右键菜单：`filePanel`

出现在底部/右侧嵌入文件面板中，对选中的**文件**显示“脚本”二级菜单。

- `target` 只能是 `"file"`。
- 可选 `extensions` 过滤后缀；省略表示所有文件。
- 只有当前选中的全部条目都是文件时才显示脚本二级菜单；选中目录或文件/目录混合选择时不显示。
- 触发时 `trigger.location = "filePanel"`、`trigger.action` 为动作 id、`library.currentDir` 为文件面板当前目录。

```json
{ "location": "filePanel", "target": "file" }
{ "location": "filePanel", "target": "file", "extensions": ["zip"] }
```

## 多动作与位置级显示覆盖

一个脚本可以声明任意多个动作，每个动作的 `menus` 又可注册到任意多个位置：

```json
{
  "schemaVersion": 2,
  "id": "vivy.synclist",
  "version": "1.0.0",
  "name": { "zh-Hans": "同步列表", "en": "Sync List" },
  "entry": "main.py",
  "execution": { "mode": "silent" },
  "actions": [
    {
      "id": "manage",
      "label": { "zh-Hans": "同步列表管理", "en": "Manage Sync List" },
      "menus": [{ "location": "toolbar" }]
    },
    {
      "id": "add",
      "label": { "zh-Hans": "添加到同步列表", "en": "Add to Sync List" },
      "menus": [
        { "location": "grid", "target": "item" },
        { "location": "grid", "target": "dir" },
        { "location": "grid", "target": "file" },
        { "location": "filePanel", "target": "file" }
      ]
    }
  ]
}
```

每个 `menus[]` 注册项还支持可选的 `label`、`description`、`icon`，用于**只在这个位置**覆盖动作的标题/Tooltip/图标。同一动作注册在不同位置时可以显示不同文字；需要不同功能则拆成不同动作。

## 匹配规则

1. **启用状态**：只有启用的脚本参与匹配。管理页关闭开关后，所有菜单立即不再显示该脚本的任何动作。
2. **位置**：注册项的 `location` 必须与当前右键/按钮位置一致。
3. **目标类型**：选中目标必须与 `target` 相同。
4. **全部满足**：多选时，**每一个**选中目标都要通过过滤条件。例如只注册 `video` 的动作，同时选中 `video` 和 `comic` 时不会出现；文件动作只允许 `mp4`，选中 `mp4` 和 `txt` 时不会出现。未限定类型/后缀的注册项对多选始终匹配。
5. **动作粒度去重**：同一动作有多个注册项同时匹配当前菜单时，只显示一次（按声明顺序取第一个命中的注册项，包括其位置级显示覆盖）。同一脚本的不同动作是不同菜单项，各自显示，不做跨动作去重。
6. **空菜单隐藏**：网格/文件面板没有任何匹配菜单项时，不显示分隔线和“脚本”子菜单。
7. **排序**：按当前语言解析出的**菜单项标题**（含位置级覆盖）做不区分大小写的升序排序；同名时按脚本 `id`、再按动作 `id` 排序。
8. **快照模式**：网格和文件面板的右键操作本来就处于只读模式；不提供脚本运行。

## 常见问题

- **脚本在管理页能看到，但菜单里没有？** 检查 `menus`（或 `actions[].menus`）是否声明、脚本是否启用、`target` 是否匹配，以及 `type` / `extensions` 是否与选中项一致。
- **右键网格文件夹不显示脚本？** 需要 `target: "dir"` 的注册项，`item` 的注册项不会匹配文件夹。
- **文件面板右键没有脚本子菜单？** 确认选中的全是文件，并且动作注册了 `filePanel` + `target: "file"`（以及后缀过滤匹配）。
- **一个脚本为什么在菜单里出现多次？** 这是 `schemaVersion: 2` 的正常行为：每个动作各自是一个菜单项，文字取动作的 `label`（或位置级覆盖）。
- **脚本怎么知道点的是哪个动作？** 读取上下文里的 `trigger.action`（v1 旧脚本为 `"default"`），见 [runtime-protocol.md](runtime-protocol.md)。
- **修改 `script.json` 后怎么生效？** 重新导入同一 `id` 的脚本包即可更新；已启用脚本的菜单在更新后立即刷新。
