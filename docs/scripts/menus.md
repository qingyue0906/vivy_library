# 菜单注册

脚本只有在 `script.json` 的 `menus` 数组中声明后才会出现在对应菜单里。管理界面会只读显示每个脚本注册到的位置。

## 注册位置

### 1. 右上角脚本按钮菜单：`toolbar`

```json
{ "location": "toolbar" }
```

- 不接收 `target`、`type`、`extensions`。
- 按钮位于窗口顶部工具栏（网格显示/筛选与设置之间），点击后展开与右键菜单同款的脚本菜单。
- 菜单里只显示已启用且注册了 `toolbar` 的脚本，按当前语言显示名称排序。
- 触发时 `trigger.location = "toolbar"`、`target.kind = "none"`；脚本使用 `selection` 和 `library` 判断当前状态。
- 没有注册脚本时按钮仍存在，菜单会显示“暂无注册到这里的脚本”和“打开脚本设置”。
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
- 触发时 `trigger.location = "filePanel"`、`library.currentDir` 为文件面板当前目录。

```json
{ "location": "filePanel", "target": "file" }
{ "location": "filePanel", "target": "file", "extensions": ["zip"] }
```

组合示例：

```json
"menus": [
  { "location": "toolbar" },
  { "location": "grid", "target": "item", "type": "video" },
  { "location": "grid", "target": "file", "extensions": ["mp4"] },
  { "location": "filePanel", "target": "file" }
]
```

## 匹配规则

1. **启用状态**：只有启用的脚本参与匹配。管理页关闭开关后，所有菜单立即不再显示该脚本。
2. **位置**：注册项的 `location` 必须与当前右键/按钮位置一致。
3. **目标类型**：选中目标必须与 `target` 相同。
4. **全部满足**：多选时，**每一个**选中目标都要通过过滤条件。例如脚本只注册 `video`，同时选中 `video` 和 `comic` 时不会出现；文件脚本只允许 `mp4`，选中 `mp4` 和 `txt` 时不会出现。未限定类型/后缀的注册项对多选始终匹配。
5. **去重**：同一脚本有多个注册项同时匹配当前菜单时，只显示一次。例如同时注册了“所有项目”和“video 项目”，在选中 `video` 项目时仍然只出现一项。
6. **空菜单隐藏**：网格/文件面板没有匹配脚本时，不显示分隔线和“脚本”子菜单。
7. **排序**：按当前应用语言解析出的脚本显示名称做不区分大小写的升序排序；同名时按 `id` 排序。
8. **快照模式**：网格和文件面板的右键操作本来就处于只读模式；不提供脚本运行。

## 常见问题

- **脚本在管理页能看到，但菜单里没有？** 检查 `menus` 是否声明、脚本是否启用、`target` 是否匹配，以及 `type` / `extensions` 是否与选中项一致。
- **右键网格文件夹不显示脚本？** 需要 `target: "dir"` 的注册项，`item` 的注册项不会匹配文件夹。
- **文件面板右键没有脚本子菜单？** 确认选中的全是文件，并且脚本注册了 `filePanel` + `target: "file"`（以及后缀过滤匹配）。
- **修改 `script.json` 后怎么生效？** 重新导入同一 `id` 的脚本包即可更新；已启用脚本的菜单在更新后立即刷新。
