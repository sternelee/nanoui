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
| Progress | `Progress` | `kit.progress`：status、height、无值时 indeterminate |
| Input | `TextField` | 含 multiline |
| Collapsible / Accordion | `Collapsible` / `Accordion` | `kit.collapsible` / `kit.accordion`：`open` 指针 + children |
| Dialog / Sheet | `Dialog` / `Sheet` | `kit.dialog` / `kit.sheet`：`onOk`/`onCancel` 拿到 Result |
| Toast | `Toaster` + `toast(…)` | `kit.toast.Toaster` 住在 `State` 里，只在用到的文件生成 |
| Tooltip / Menu / Popover | `Tooltip` / `Menu` / `Popover` | 包装式触发器：包住的那一个元素就是锚点 |
| Tree | `Tree` / `TreeItem` | 递归 + 每节点自己的 `open`（`c.state`） |
| Table | `Table` / `TableRow` / `TableCell` | nanoui 无表格控件：布局 + 表格角色 |
| Command | `Command` | 搜索框 + 过滤列表，回调给原始索引 |
| Combobox | `Combobox` | `kit.picker`：过滤 + 高亮 + 方向键 + 回车 |
| Carousel | `Carousel` | 箭头 + 点 + 循环；幻灯片内容由 app 按信号画 |
| Scroll / Safe area | `Scroll` / `SafeArea` | `scrollY()` / `safeArea()` |
| Toolbar / TitleBar | `Toolbar` / `TitleBar` | 布局 + 角色；标题栏避让 78pt |
| TextView | `TextView` | `ui.markdown.view` |
| Link | `Link` | 下划线 + accent；`href` 拒绝（框架不能打开 URL）|
| HoverCard | `HoverCard` | 悬停延迟开浮层（JSX content）|
| OtpInput | `OtpInput` | 一格一个字；输入需信号是 buffer |
| AlertDialog | `AlertDialog` | `kit.dialog` 单按钮 |
| Calendar / DatePicker / TimeField | `Calendar` / `DatePicker` / `TimeField` | `"YYYY-MM-DD"` / `"HH:MM"` 字符串；日历网格布局待修 |
| DataTable | `DataTable` | 列名即记录字段，编译期校验 |
| ColorPicker | `ColorPicker` | 主题色 + 调色板，值为 `"#rrggbb"` |
| If / Each | `If` / `Each` | 条件与循环的语法糖（已有 `&&` / `.map`）|
| List（虚拟列表） | `List` | `ui.list` 游标；`row={(i) => …}` 每行一个元素 |
| Scrollbar | `Scroll scrollbar="overlay"` | nanoui 里是滚动盒的样式，不是独立元素 |
| Overlay | `Overlay` | 窗口级浮层：压暗 + 居中面板 + Esc/点外部关闭 |
| Plot | `Plot` | 新写的 `kit.plot`：网格 + line/area/bars/dot，canvas 绘制 |
| DiffView | `DiffView` | 新写的 `kit.diff`：行级 LCS，统一视图（split 未做）|
| Canvas | `Canvas` + `Rect`/`Line`/`Circle`/`Ring` | 声明式的「场景」，不是绘制回调 |
| SplitView | `SplitView` | 新写的 `kit.split`：断点 + 可拖拽分隔条 |
| NavStack | `NavStack` | 新写的 `kit.nav_stack`：标题 + 返回 + 推入动画（边缘返回手势未做）|
| Dock | `DockArea` | 新写的 `kit.dock_area` 包 `ui.dock_view`：标签 + 拖拽/分割引擎 |

## 接下来：kit 已就绪

| nsh | 映射 | 缺口 |
|---|---|---|

## 能拼，但需要新机制

| nsh | 障碍 |
|---|---|
| DataTable 排序 / 列宽拖动 | 现在的 `DataTable` 只有列与行，没有排序与拖动 |
| 虚拟列表 Combobox | `kit.picker` 的虚拟化还没接（现在是整列画出） |
| OtpInput | 多格焦点管理 |

## 暂不实现：框架层缺口

| nsh | 原因 |
|---|---|
| Resizable / SplitView / Dock | `src/ui/dock.zig` 存在，但绑定是窗口级 |
| Editor / RichEditor / Terminal / EmojiPicker | 各自是一个子系统 |
| Video / WebView / Shader | 平台级，不是组件 |
| NavStack | 导航是 App/Window 层，不在视图树里 |
| TitleBar / Toolbar / Safe area / Keyboard | 窗口与系统层 |
