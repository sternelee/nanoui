# nsh → nanoui 元素映射

来源：[nsh.dev/elements](https://nsh.dev/elements) 的完整清单（v0.7.2），
对照 `src/ui` + `src/kit` 的实际能力。这张表是组件对齐工作的进度板：
哪些已经有了、哪些 kit 已经能承载、哪些要等框架。

## 已实现

| nsh | nanoui tsx | 备注 |
|---|---|---|
| View / Text / Image | `View` / `Text` / `Image` | Image 走 `@embedFile` |
| Scroll | `class="overflow-y-auto"` | `.scrollY()` |
| Button | `Button` | `ui.button` / `kit.button` |
| Checkbox / Switch / Toggle | `Checkbox` / `Toggle` | nsh Switch ≙ nanoui Toggle |
| Slider | `Slider` | 单值；nsh 支持双值 range |
| Select | `Select` | `kit.select` |
| RadioGroup | `RadioGroup` | `kit.radioGroup` |
| NumberInput | `NumberInput` | `f64` |
| Avatar / AvatarGroup | `Avatar` / `AvatarGroup` | `kit.avatar` / `kit.avatarGroup` |
| Tabs | `Tabs` | `kit.tabs`：underline/pill/segmented/outline/glass |
| Pagination | `Pagination` | `kit.pagination` |
| Progress | `Progress` | 缺 status / indeterminate |
| Input | `TextField` | 含 multiline |
| Collapsible / Accordion | `Collapsible` / `Accordion` | `kit.collapsible` / `kit.accordion`：`open` 指针 + children |
| Dialog / Sheet | `Dialog` / `Sheet` | `kit.dialog` / `kit.sheet`：`onOk`/`onCancel` 拿到 Result |
| Toast | `Toaster` + `toast(…)` | `kit.toast.Toaster` 住在 `State` 里，只在用到的文件生成 |
| Tooltip / Menu / Popover | `Tooltip` / `Menu` / `Popover` | 包装式触发器：包住的那一个元素就是锚点 |
| Tree | `Tree` / `TreeItem` | 递归 + 每节点自己的 `open`（`c.state`） |
| Table | `Table` / `TableRow` / `TableCell` | nanoui 无表格控件：布局 + 表格角色 |
| Command | `Command` | 搜索框 + 过滤列表，回调给原始索引 |
| Combobox | `Combobox` | `kit.picker`：过滤 + 高亮 + 方向键 + 回车 |

## 接下来：kit 已就绪

| nsh | 映射 | 缺口 |
|---|---|---|
| Link | `ui.button` ghost | 打开 URL 的框架入口（框架里还没有） |

## 能拼，但需要新机制

| nsh | 障碍 |
|---|---|
| DataTable（可排序/可调整列） | `Table` 只有布局与角色，没有数据模型 |
| 虚拟列表 Combobox | `kit.picker` 的虚拟化还没接（现在是整列画出） |
| OtpInput | 多格焦点管理 |
| Carousel | 偏移 + 手势 |
| List（虚拟列表） | `ui.list` 已有，编译器的 `.map` 还没有长列表优化（TODO #4） |
| Progress indeterminate | `kit.progress(value: ?f32)` 已有，tsx 允许省略 `value` 即可 |

## 暂不实现：框架层缺口

| nsh | 原因 |
|---|---|
| Calendar / DatePicker / TimeField | nanoui 无任何日期类型 |
| ColorPicker | 无颜色选择控件 |
| Resizable / SplitView / Dock | `src/ui/dock.zig` 存在，但绑定是窗口级 |
| Editor / RichEditor / Terminal / Plot / DiffView / EmojiPicker | 各自是一个子系统 |
| Video / WebView / Shader / Canvas | 平台级，不是组件 |
| NavStack | 导航是 App/Window 层，不在视图树里 |
| TitleBar / Toolbar / Safe area / Keyboard | 窗口与系统层 |
