# tsx

`nui-tsx` compiles a screen written in TSX to Zig before the app builds.
No JavaScript runs in the app: the output is an ordinary nanoui view, a
function of its state, drawn natively on every platform nanoui targets.

```sh
zig build tsx                 # examples/tsx/App.tsx → examples/tsx/generated.zig (then zig fmt)
zig build run-tsx             # the example's window
zig build test-tsx            # the compiler's tests, and its output against handwritten Zig
zig-out/bin/nui-tsx App.tsx src/generated.zig
```

Where the work stands, and what is next: [TODO.md](TODO.md).

`examples/tsx/generated.zig` is checked in. A test fails when it no longer
matches what `App.tsx` compiles to (`examples/tsx/tests.zig`), so a change to
the TSX without `zig build tsx` is caught, as is a change to the compiler.

`examples/tsx/nanoui.d.ts` is what an editor reads: every element with its
props, and the `signal` it binds to. It is written by hand, and kept honest
both ways — `examples/tsx/Types.tsx` uses every element and every prop the
file declares, and a test compiles it (so a prop promised there and refused
here fails), while another test names any element the compiler has and the
file does not. Two things TypeScript cannot know are noted there: `Each`'s
`as` binds a name the compiler resolves, and the arrays a picker takes
(`options`, `items`, `names`, `values`, `panels`) are written where they are,
not read from a signal.

    tsc -p examples/tsx --noEmit

`examples/tsx/tsconfig.json` is that: `jsx: preserve`, and `nanoui` mapped to
the declarations. A part file exports what a screen imports — the compiler
reads `export` and skips it, so both take the same file.

Three more screens exist for what those tests cannot say: with the compiler's
own tests asserting the text it writes, a box in the wrong place stays green.
`Smoke.tsx`, `SmokeMore.tsx` and `SmokeDraw.tsx` put every element once on a
screen, and `examples/tsx/tests_smoke.zig` renders each, which catches a
widget that does not draw at all and a box left open. It is worth adding an
element to one of them along with its tests — the two bugs it found first
(`freeStr` called on a `*const []const u8`, and a `<Segmented>` on a number
signal writing the option instead of its place) had passed 178 of them.

## Why ahead of time

nsh and nsgo run TSX in a JavaScript engine inside the app, because their
views are the platform's own controls, which a reconciler keeps in step.
nanoui's native UI is immediate mode — a function of the state, run on every
event (`src/ui/context.zig`) — so the element tree maps straight onto
`Context.open`/`leaf` calls. There is nothing to reconcile, nothing to keep
in sync, no engine, no GC, and an idle app still uses no CPU.

## What a file holds

```tsx
import { signal, View, Row, Column, Text, Button, Spacer, Badge } from "nanoui";

interface Task {
  id: number;
  title: string;
  done: boolean;
}

function Toolbar() {
  return (
    <Row class="w-full items-center gap-2 px-4 py-3 bg-white border border-gray-200">
      <Text class="text-lg font-semibold">Tasks</Text>
      <Spacer />
      <Badge color="blue-600">{tasks().filter((t) => !t.done).length} left</Badge>
    </Row>
  );
}

function App() {
  const tasks = signal<Task[]>([]);
  const next_id = signal(1);
  return (
    <Column class="w-full h-full items-stretch gap-3 p-4 bg-gray-50">
      <Toolbar />
      {tasks().length === 0
        ? <Text class="text-sm text-gray-500">No tasks yet</Text>
        : <Column class="w-full gap-2">
            {tasks().map((t) => (
              <Row key={t.id} class="w-full items-center gap-3 px-3 py-2 bg-white rounded-lg">
                <Text class="text-sm text-gray-900">{t.title}</Text>
                <Button variant="ghost" onPress={() => tasks.update((list) => list.filter((x) => x.id !== t.id))}>Remove</Button>
              </Row>
            ))}
          </Column>}
      <Button variant="primary" onPress={() => {
        tasks.set([...tasks(), { id: next_id(), title: `Task ${next_id()}`, done: false }]);
        next_id.update((n) => n + 1);
      }}>Add</Button>
    </Column>
  );
}
```

- **Components** take props through a destructured, typed parameter, and
  `App` is the root (it takes none). Each becomes a Zig function taking
  `*State`, `*ui.Context` and a `<Name>_Props` struct, built at every call
  site as the caller sees the values now — which is what a prop is in
  immediate mode: a value of this frame, not a reference to keep.

  ```tsx
  function TaskRow({ task, onToggle }: { task: Task; onToggle: () => void }) {
    return <Button onPress={onToggle}>{task.done ? "Undo" : "Done"}</Button>;
  }
  // <TaskRow task={t} onToggle={() => tasks.update((l) => l.filter((x) => x.id !== t.id))} />
  ```

  A callback prop (`() => void`) is a `Callback { ctx, f }`; one with a value
  (`(task: Task) => void`) is a `CallbackTask`, and the component calls it
  with that value: `onPick(task)` becomes `p.onPick.call(s, c, p.task)`. The
  arrow takes the value as its one parameter: `onPick={(chosen) =>
  selected.set(chosen.title)}`. A component hands a callback it was given
  straight on — `<Row onPick={onPick} />` passes the same `Callback`, with
  its context — and an arrow may call it, or read the component's other
  props: those are copied into the callback's context like a local of the
  call site (`cap.f1`). An arrow that
  reads locals of its call site (`t`, in the list's `map`) captures them:
  the call site builds a small context struct in the frame's memory and the
  function reads it as `cap.f0`. Captures are values (numbers, strings,
  records, lists), copied as the frame sees them. A prop's type must match
  the value's: `<Row task="x" />` is refused by name. A `function add() {…}`
  declared in a component is a handler its buttons share: `onPress={add}`.
- **Signals** are the app's state, fields of `State`, visible to every
  component. A scalar's type comes from its first value: `signal(0)` is an
  `i32`, `signal(1.5)` an `f32`, `signal("")` a string, `signal(false)` a
  boolean. Name a wider or precise type when you need it:
  `signal<i64>(0)`, `signal<f64>(1.5)`; an interface's field may be `i8` …
  `i64`, `u8` … `u64`, `f32` or `f64` the same way. A list or a record
  names its type: `signal<Task[]>([])`,
  `signal<Task>({ id: 1, title: "x", done: false })`. Read `count()`, write
  `count.set(x)` or `count.update((n) => n + 1)`; a list's `update` takes the
  list, `list.map(…)` and `list.filter(…)` build the new one.
- **Unions** are `type Status = "open" | "done"`: a fixed set of values, a
  Zig enum. A signal holds one (`signal<Status>("open")`), a field takes one,
  and a string is that value where the union is expected (`t.status = "done"`
  is `.done`); outside its set it is refused by name. A union reads its value
  as text (`{t.status}`), compares against one (`t.status === "done"` is
  `== .done`), switches on one (`case "open":` is `.open`), and binds to a
  `<Segmented>`.
- **Records** are `interface Name { field: type; … }` (or `type Name = { … }`),
  compiled to `pub const Name = struct { … }`. Field types are `number`
  (`i32`), `string`, `boolean`, another interface, or `T[]`. A field may be
  optional (`id?: number`): its type is `?number`, a record literal may
  omit it, and `x ?? y` reads it as `x orelse y`. Every non-optional field
  has a value: a record literal gives each one, and `{ ...t, done: true }`
  copies `t` and sets the fields after it.
- **Elements**: `View`, `Row`, `Column` (a `ui.div` chain), `Text`, `Button`,
  `Spacer`, `Divider`, `Badge`, `Progress`, `Kbd`, `Icon`, `Image`, `Svg`,
  `TextField`, `Checkbox`, `Toggle`, `Slider`, `Segmented`, `Select`,
  `RadioGroup`, `NumberInput`, `Avatar`, `AvatarGroup`, `Tabs`,
  `Pagination`, `Collapsible`, `Accordion`, `Dialog`, `Sheet`, `Toaster`,
  `Tooltip`, `Menu`, `Popover`, `Tree`, `TreeItem`, `Table`, `TableRow`,
  `TableCell`, `Command`, `Combobox`, `Carousel`, `Scroll`, `SafeArea`,
  `Toolbar`, `TitleBar`, `TextView`, `Link`, `HoverCard`, `OtpInput` and
  `AlertDialog`, `Calendar`, `DatePicker`, `TimeField`, `DataTable` and
  `ColorPicker`, `If`, `Each`, `List`, `Overlay`, `Plot`, `DiffView`, `Canvas`, `Rect`, `Line`, `Circle`,
  `Ring`, `SplitView`, `NavStack` and `DockArea`. A
  capitalised name that is not one of these is a
  component. `key={t.id}` names an element in a list (`ui.keyInt` for a number,
  `ui.key` for a string).
- **Pictures** name a file, not a URL: `<Image src="./logo.png" />` and
  `<Svg src="./mark.svg" />` are read relative to the .tsx that writes them,
  and their bytes are put in the binary when the app is built (`@embedFile`).
  One const per distinct src is written once, after the imports:
  `const tsx_asset_0 = @embedFile("./logo.png");`. Nothing opens a file at run
  time, and the path is written from the output file's directory, so
  `nui-tsx src/App.tsx build/gen.zig` still points at `src/`. An `Image` takes
  `width` and `height` together — a `.box` of exactly that size, where it
  otherwise keeps its own size and proportions — and `maxWidth`, `maxHeight`
  (the most room it takes), `radius`, `opacity` and
  `scale` (pixels a point it was made at). An `Svg` takes `size` (a square box)
  or `width` and `height`, and `color`, a name from the same table a
  `<Badge color="blue-600">` takes: the document's shape is drawn in it, so a
  mark follows the theme. A picture is not a box: `class` on an `<Image>` is
  an error saying so, and so is a src that is missing, not a string literal,
  absolute, or not in the tree.
- **Controls** edit the signal they are bound to, as nanoui's widgets take
  the state's own pointer: `value={name()}` on a `TextField`, `checked={on()}`
  on a `Checkbox` or `Toggle`, `value={volume()}` on a `Slider`. The binding is
  always a signal read (`<TextField value={name()} />`), and the signal must
  hold what the widget edits: a string, a boolean, a float (`signal(0.0)`;
  a literal with a decimal point is an `f32`). A string bound to a `TextField`
  is the field's own `ui.TextBuffer`: `name()` reads its text, `name.set(x)`
  replaces it, and the field keeps the caret and selection across frames.
  Props: `TextField` takes `placeholder`, `width`, `size`, `password`, `bare`,
  `mono`, `multiline`, `selectAllOnFocus`, `suggestion`; `Checkbox`/`Toggle`
  take their title as text or `title="…"`, with `onChange={(on) => …}`;
  `Slider` takes `min`, `max`, `width`, `label`, `onChange={(v) => …}`.
  `TextField` also takes `onChange={(text) => …}` and `onSubmit={() => …}`
  (Return). `Segmented` is one choice out of a list, bound to the signal
  that holds it, a string or a number: `<Segmented value={tab()}
  options={["Day", "Week"]} />`; a string signal is matched against the
  options, and a number's is the index.
- **Pickers** are `Select`, a list that opens under its button, `RadioGroup`,
  one option of a few on a row, and `NumberInput`, a number with − and +. Each
  is bound the same way — `value={filter()}` is the signal it shows and writes
  back — and each takes `onChange={(v) => …}`, which runs after the signal
  holds its new value, and `key`.

  ```tsx
  <Select value={filter()} options={["all", "open", "done"]} placeholder="Any" width={130} disabled />
  <RadioGroup value={priority()} options={["low", "normal", "high"]} horizontal disabled />
  <NumberInput value={estimate()} min={5} max={120} step={5} decimals={0} width={110} />
  ```

  `options` is an array literal of strings. A `Select`'s or a `RadioGroup`'s
  signal holds a string, a union or a number. A string or a union is matched
  against the options (`@tagName` for a union, `tsxTag` back into it), and one
  no option holds is the first option. A number is the option's index: a
  `RadioGroup` clamps a value below zero to the first option, and a `Select`
  reads it as nothing chosen, so its placeholder shows — and a choice is only
  written back when there is one. A `Select` takes `placeholder`, `width` and
  `disabled`; a `RadioGroup` takes `horizontal` and `disabled`; each `Select`
  is given an id of the compiler's own (`tsx_select_0`, …), because the open
  list is state of the context, keyed per parent. A `NumberInput` edits an
  `f64` and nothing else: `signal<f64>(15)`, or it is refused by name. It
  takes `min`, `max`, `step`, `decimals` and `width`, and the widget writes
  through the signal's own pointer, so the signal already holds the new value
  when `onChange` runs.
  A picker is not a box and draws its own content: `class` on one is refused
  (a `Select` or a `NumberInput` says `width={140}`, a `RadioGroup` says
  `horizontal`, since its rows are their own width), so are children, an
  unknown prop, and an `options` that is missing, not an array literal,
  empty, a spread, or not strings. The
  widgets are `kit`'s, so a file with a picker names it in the preamble —
  `const kit = nanoui.kit;` — and a file without one is unchanged.
- **People and pages**: `<Avatar name="Ada" />` shows a person's initials, or
  their picture when `src` names one (embedded like any other), with `size`
  and a `ring` colour; `<AvatarGroup names={["Ada", "Bob"]} size={24} max={3} />`
  a row of them that shows the first few. `<Tabs items={["All", "Open"]}
  value={filter()} variant="pill" size="sm" />` binds like a picker — a
  number signal is the index, a string or a union is matched against `items`
  and written back — and takes `variant` (underline, pill, segmented, outline
  or glass) and `size`. `<Pagination value={page()} pages={8} />` holds a
  page counted from zero in a number signal and casts `pages` in. All four
  cost one `kit` call, draw themselves (so `class` and children are refused,
  naming the prop to say instead), and take `onChange` where they change
  something. `Tabs` and `Pagination` need a place where a screen genuinely
  has tabs or pages; a `Select` is the better control for a filter.
- **Disclosure and overlays**: `<Collapsible title="Summary" open={show()}>…</Collapsible>`
  opens to its children while the signal holds true, and `<Accordion>`
  is one section of such a set: `value` is a number signal whose negative
  value means every section is shut, and `index` is this section's place.
  `<Dialog open={confirm()} title="Clear all?" ok="Clear" okVariant="danger"
  onOk={…} onCancel={…}>…</Dialog>` presents its children over the page:
  `title`, `description`, `width`, `ok`, `cancel`, `okVariant` (primary,
  secondary, ghost or danger), `overlayClosable` and `closeButton`, and
  `<Sheet open={panel()} side="right" size={280} title="Task">…</Sheet>`
  slides a panel in from an edge. `open` names the signal the widget
  edits — a `State` field or a `useState` — and the compiler passes its
  pointer, so closing the dialog writes the signal the app reads.
- **Toasts**: `<Toaster corner="bottom-right" width={340} glass />` draws the
  app's stack of them, once, last in the view; `corner` is `top-right`,
  `bottom-right`, `bottom-left` or `top-left`. A toast is pushed from any
  handler or helper — `toast("Added")`, `toast("Cleared", "All gone.")` or
  `toast("Saved", "Three tasks", "success")`, the status one of `neutral`,
  `info`, `success`, `warning`, `danger`. The stack lives in `State` as a
  `kit.toast.Toaster`, added only to a file that uses one, and freed by
  `deinit`; one pushed in a file with no `<Toaster>` still compiles, and is
  simply never drawn.
- **Things anchored to what opens them**: `Tooltip`, `Menu` and `Popover`
  wrap their trigger — the one element they hold — in a box of their own,
  take that box's `Interaction`, and place themselves against it. A click
  still reaches the child: the framework's hot node is the innermost one.

  ```tsx
  <Tooltip text="Remove every task" placement="bottom" delay={0.35}>
    <Button variant="ghost" onPress={onClear}>Clear all</Button>
  </Tooltip>

  <Menu open={tools()} placement="bottom-end" width={190}
        items={[{ label: "Mark all done" }, { separator: true }, { label: "Clear all", danger: true }]}
        onSelect={(i) => …}>
    <Button variant="ghost">More</Button>
  </Menu>

  <Popover open={about()} placement="bottom-end" width={240}
           content={<Column class="gap-1"><Text class="text-sm">Tasks</Text></Column>}>
    <Button variant="ghost">About</Button>
  </Popover>
  ```

  `Tooltip` takes `text`, `placement` and `delay` (seconds, a decimal) and
  waits for the pointer to rest. `Menu` and `Popover` take `open`, and a
  click on the trigger flips the signal themselves; `Menu` also takes
  `items` — an array of `{ label, icon, shortcut, danger, disabled,
  separator }` object literals, written out — and `onSelect`, given the index
  chosen. `Popover` takes `content`, which is the one place an element is
  written as a value, and is drawn inside the panel. `placement` is one of
  `top`, `bottom`, `left`, `right` and their `-start`/`-end` forms. All three
  refuse `class`, an unknown prop, and anything but one element to wrap.
- **A component in another file**: `import { Task, TaskRow } from "./board"`
  names a `board.tsx` beside the view. Its components are compiled into a
  unit of their own, `board.zig`, written beside the generated file, and
  called through it: `board.TaskRow(State, s, c, .{ … })`. The names that are
  not components — the file's types — are aliased (`const Task = board.Task;`),
  so a record built here is the same type it is there.

  The part's components are generic over the state's type
  (`pub fn TaskRow(comptime S: type, s: *S, c: *ui.Context, p: TaskRow_Props(S))`),
  so the view hands over its own `State` and the callbacks the part is given
  call back into it; the part has no state of its own. A `signal` in a part
  is refused by name — a signal is the view's, passed down as a prop like any
  other value. A component belongs to one file: declaring a name here and
  importing it too is refused.

  ```
  nui-tsx examples/tsx/App.tsx examples/tsx/generated.zig
  # writes generated.zig and board.zig, and every other `./x` it imports
  ```

  `examples/tsx` is split that way: `App.tsx` holds the screen's signals and
  handlers, `Board.tsx` the toolbar, a row and the list, and both are checked
  in beside each other.
- **A tree, a table and a search**: `<Tree>` is a column of `<TreeItem>`
  rows — a press opens one to its children, indented, and an item without an
  `open` prop keeps its own flag in the context, keyed by the node, so a
  nested tree needs no state of its own. `<Table>` / `<TableRow>` /
  `<TableCell>` are layout with a table's roles: nanoui has no table widget,
  so a cell takes the free width or the `width` it is given, and a `header`
  row dims. `<Command items={[…]} value={q()} onSelect={(i) => …} />` is a
  search box over a list: it edits `q` (a string signal, made its buffer the
  way a `TextField`'s is), shows the items that contain what it holds, and
  hands `onSelect` the index **in the original list** — or `empty` when
  nothing matches.
- **A field over a list**: `<Combobox items={["Ada", "Bob"]} value={q()}
  onSelect={(i) => …} />` narrows its items as it is typed into (case
  insensitively), moves a highlight with the arrow keys, and takes the one it
  is on with Return — `kit.picker`'s behaviour, drawn here. The highlight and
  whether the list shows are the context's, keyed by the node, so a screen of
  them keeps one set each. The ids are the items' places in the whole list,
  so a highlight follows its item as the list narrows, and `onSelect` is given
  that place; [`empty`] is the words shown when nothing matches.
- **Progress and slides**: `<Progress value={0.4} status="success" height={8}
  width={240} />` is how far along `kit` draws it, and `<Progress />` with no
  value is the bar for a task under way, sweeping until it is given one. A
  value that is an `i32` is turned into the `f32` the widget takes; one that
  is already a float is passed as it is. `<Carousel value={slide()} count={3}
  loop>…</Carousel>` draws the chrome of a set — a previous and a next
  button, and a dot for each — under whatever the view drew for the slide its
  signal holds, and writes that signal itself, wrapping at the ends when it
  loops and stopping there when it does not. `dots={false}` and
  `arrows={false}` take either part away; the slide stays the app's:
  `{slide() === 0 && <Text>One</Text>}`.
- **A screen's frame**: `<Scroll class="gap-2 p-4">…</Scroll>` is a column
  that scrolls, `<SafeArea>` padded clear of the system's insets, `<Toolbar>`
  a row of controls read as one group, and `<TitleBar title="Tasks">…</TitleBar>`
  a window's own title row: the title, then the app's trailing controls, kept
  clear of the window's buttons by 78 points.
- **A document, a link, a card, a code, and a question**: `<TextView text={doc()} />`
  draws Markdown (headings, lists, emphasis) through `ui.markdown`;
  `<Link onPress={…}>Open the docs</Link>` is an underlined accent-coloured
  press target — `href` is refused, the framework cannot open one;
  `<HoverCard content={<Column>…</Column>}>…trigger…</HoverCard>` opens a
  panel once the pointer rests on its one child; `<OtpInput value={code()}
  length={6} />` draws a cell a character; and `<AlertDialog open={sure()}
  title="Delete?" message="…" ok="Delete" onOk={…} />` is `kit`'s dialog
  with one button — its words are props, not children.
- **Days, times, rows and colours**: the framework has no date or colour
  type, so a day is a `"YYYY-MM-DD"` string signal, a time `"HH:MM"`, and a
  colour `"#rrggbb"`. `<Calendar value={day()} />` draws a month of cells and
  writes the day pressed, paging its month in the context rather than writing
  the value; `<DatePicker>` is a field that opens it; `<TimeField>` steps the
  minutes of the day it holds by `step` (default 15), wrapping at midnight.
  `<DataTable rows={tasks()} columns={[{ key: "title", label: "Task", width:
  2 }]} onRow={(i) => …} />` draws a heading and a row per item — `key` is a
  field of the row's record, checked at compile time — and `<ColorPicker
  value={tint()} />` is the theme's colours and a palette, the one the value
  holds ringed.

  card rather than inside it (`TODO.md` names it); its cells, the day it
  writes and the month it pages are right, the layout is not.
- **Choice and loop, named**: `<If when={busy()}>…</If>` draws its children
  while the condition holds — a `cond` that is not a bool is refused by name.
  `<Each of={tasks()} as="t">…</Each>` draws them once per item, the item
  bound to the name given (or `item`), which is what a `.map` does with less
  punctuation. Both are sugar; neither is a box, so `class` on one says so.
- **A long list**: `<List count={tasks().length} rowHeight={24} height={160}
  row={(i) => <Row>…</Row>} />` is `ui.list`'s cursor — a column that builds
  only the rows the view holds, so a hundred thousand of them cost what a
  screenful does. The arrow's parameter is the row's index, a number; the
  body is one element. `rowHeight` (28), `gap` (0) and `overscan` (4) are the
  cursor's, and `height` is the room it scrolls in when its parent does not
  give it one.
- **Over everything**: `<Overlay open={x()} width={360}>…</Overlay>` holds
  what it draws over the whole window, dimmed behind, on the popover's layer:
  Escape or a press on the dimming shuts it (unless `dismissable={false}`),
  and the panel blocks a press of its own. It writes the signal it is bound
  to, so the app reads the same one. nsh's `<Scrollbar>` has no element of its
  own here — it is the scroll box's bar: `<Scroll scrollbar="overlay">` is
  macOS's, which shows while it scrolls and fades after, `"always"` the plain
  one.
- **A chart**: `<Plot values={[0.2, 0.7, 0.4]} height={90} />` draws `kit`'s
  plot — a grid, the series as a line (`kind="line"`), a filled band
  (`"area"`), a bar per value (`"bars"`, measured from zero) or a dot
  (`"dot"`), and the range's two ends as numbers unless `labels={false}`.
  `min`, `max` and `grid` fix the range and how many lines cross it. The
  values are written out where they are: a signal holding a list of numbers
  is not a type the compiler has yet.
- **Two texts, line by line**: `<DiffView old={before()} new={after()}
  height={160} />` draws `kit`'s diff — the context in place, a removed line
  tinted red, an added one green, each with the number it has on either side.
  It is a longest-common-subsequence over lines, computed for the frame; past
  two thousand lines either way it stops comparing and shows the two texts as
  one block each. One column: `split` is refused.
- **A picture, drawn**: a painter is a closure and a TSX view cannot hold
  one, so a picture here is a *scene*: `<Canvas width={220} height={120}>…</Canvas>`
  is one `ui.canvas` leaf, and each child draws into it in the order written —
  `<Rect x y width height radius color />`, `<Line from={[x, y]} to={[x, y]}
  width color />`, `<Circle x y radius color />`, `<Ring x y radius width
  color />`. A `color` is a name from the same table `<Svg>` reads; a shape
  without one draws in the theme's foreground, and a shape outside a
  `<Canvas>` is refused by name.
- **Two columns while there is room**: `<SplitView width={200} breakpoint={600}
  content={<Column>…</Column>}>…sidebar…</SplitView>` draws the sidebar (its
  children) beside the content (the `content` prop) while the window is at
  least `breakpoint` wide, and the content alone when it is not — no state of
  the app's is involved. The band between them is dragged to size the
  sidebar, within `min` and `max`, and what it is dragged to is what it
  keeps; `draggable={false}` fixes it at `width`. `height` is the room the two
  columns get.
- **A page in a stack**: `<NavStack title={page()} depth={depth()} height={320}
  onBack={() => pop()}>…page…</NavStack>` draws a header — the way back and
  the page's title — and the page under it, sliding in when a deeper one is
  pushed. The stack is the app's: `depth` is how many pages deep this one is,
  and at 1 there is nothing to go back to, so no chevron is drawn. The edge
  swipe a phone has is not in it yet.
- **A dock**: `<DockArea panels={[{ title: "Editor" }, { title: "Outline" }]}
  height={220} content={(p) => <Column>…</Column>} />` is `kit`'s dock: the
  panels as tabs of a group, the one chosen drawn under its tab strip, with
  the engine under `ui.dock_view` doing the layout, the dividers and the
  drags. `content` is a function of the panel's place in `panels`, written
  once as a file-scope `DockApp`; the tab's label is the panel's `title`,
  which the kit draws. One `<DockArea>` to a file — the state holds one.
- **Children**: elements, text, `{expr}`, `{cond ? <A/> : <B/>}`,
  `{cond && <A/>}`, and `{list.map((x, i) => <Row key={x.id}>…</Row>)}`.
  Text parts and expressions in one `Text` are formatted into one string.
- **Statements** in a component or a handler: `const`/`let` (with an optional
  type: `const t: Task = { … }`), `if`/`else`, `for (const x of list)` or
  `for (const x, i of list)`, `while (cond) { … }`,
  `switch (x) { case …: …; default: … }`, signal writes, `x = …` on a
  local, and `return` of an element. A local that is written takes its type
  from its first value (`let i = 0` is an `i32`); a length is a `number` too
  (`tasks().length` is an `i32`), and a list is read with `tasks()[i]`.
- **Handlers**: `onPress={() => …}` or `={() => { … }}`. `onPress` on a box
  gives `if (d.clicked())`, on a `Button` `if (it.clicked)`.
- **Expressions**: literals, signals, locals, members (`t.title`,
  `list.length`), indexing (`list[i]`), comparisons, arithmetic, `!`,
  ternaries, template literals. `===`/`!==` on strings compare with
  `std.mem.eql`; `&&`/`||` are Zig's `and`/`or` for booleans, and `??` is `or`.
  A string's methods are `trim`, `trimStart`, `trimEnd`, `toUpperCase`,
  `toLowerCase`, `startsWith`, `endsWith`, `includes`, `indexOf`, `slice` and
  `concat`, and its `length`; the case changes and `concat` build their result
  in the frame's memory. `motion`, `ui` and `std` are in scope as they are
  (`motion.fadeIn(c)`, `std.mem.eql(…)`).

### Local state

`useState(false)` (or `useState<i64>(0)`) keeps a value in the view's
context, keyed by the component and its place in the tree, instead of in
`State`: read it with `open()`, write with `open.set(x)` or
`open.update((v) => …)`.

### Motion

`motion` is available in every view (`motion.fadeIn(c)`, `motion.hoverT(c, …)`),
and a box takes it as a prop: `<View motion={motion.fadeIn(c)}>…</View>`.

### Native code

`import { greet } from "./greet.zig"` or `import * as g from "./greet.zig"`
brings Zig functions into the view; calls compile to ordinary Zig calls
(`greet("hi")`, `g.greet("hi")`). `import { x } from "nanoui"` reads the
framework's exports.

### Memory

Zig has no garbage collector, so the state owns what it holds. `State` is
made with `State.init(gpa)` and freed with `deinit()`. (A `TextField`'s buffer
is the exception: `ui.TextBuffer` allocates for itself, and `deinit` frees
it.) A signal that holds a string, a list or a record with such a field gets
a setter (`s.setTasks(v)`)
that copies the new value into the state's allocator (deeply: a list of
records copies each record's strings) and retires the value it replaced.
Retired values are freed at the start of the next frame (`State.sweep`, which
`view` calls), because the frame that set them still reads the old list: a
row's Remove button sets the list while the `for` over it runs. Values built
for a frame (`[...tasks(), item]`, `list.filter(…)`, formatted strings) live
in the frame's memory (`c.alloc()`), which nanoui frees after the frame.

### Classes

A small, documented subset of Tailwind, mapping to `Div` methods and
`TextStyle` fields: direction (`row`, `col`), alignment (`items-*`,
`justify-*`, `center`), spacing (`gap-*`, `p*`), size (`w-*`, `h-*`,
`w-full`, `h-full`, `grow`, `min-w-*`, `max-w-*`, `max-h-*`), `rounded*`,
`border*` (all sides — nanoui has no per-side borders), `bg-<colour>`,
`shadow*`, `opacity-*`, `absolute`, `hover:bg-<colour>`, and text
(`text-<size|colour>`, `font-<weight|mono>`, `mono`, `wrap`, `truncate`,
`tabular`). `class` is a string literal.

A class outside the subset is an error naming it; so is `mt-4` (nanoui has no
margins) and `bg-white` on a `Text` (a text has no box). Tailwind's spacing
scale is kept: `gap-2` is 8 points.

Unlike CSS, a column does not stretch its children: say `items-stretch`.

Theme colours (`bg-surface`, `text-foreground`, `text-muted-foreground`,
`border-border`, `bg-primary`, …) read `c.theme`, so they follow light/dark.

Scrolling: `overflow-hidden` clips a box, and `overflow-y-auto`,
`overflow-y-scroll`, `overflow-auto`, `overflow-scroll` or `scroll` make
it scroll vertically (nanoui scrolls in one direction). A
root that fills the window says `w-full h-full`.

## What is not in it yet

- **The rest of the forms**: a field with a label over it and a hint or an
  error under it (`kit.field` is the widget), a text area beyond `multiline`,
  and a combo box that searches its options (`kit.picker`). A picker binds to a
  signal, not to a record's field: a row's status is set with
  `{ ...t, status: "done" }`.
- **Beyond lists of records**: lists of lists (`Task[][]`) and a union of
  other types than strings.
- **Tailwind beyond the table**, and dynamic classes (`class={cond ? "a" : "b"}`).

## Files

| File | What it does |
|---|---|
| `token.zig` | the lexer, including JSX's text mode |
| `ast.zig` | the tree, and the types a view names |
| `parse.zig` | interfaces, components and statements |
| `parse_expr.zig` | expressions, by precedence climbing |
| `parse_jsx.zig` | elements, props and children |
| `types.zig` | TS types as Zig writes them, and which own memory |
| `style.zig` | classes to `Div` calls and `TextStyle` |
| `emit.zig` | the file, components and the helpers they share |
| `emit_stmt.zig` | statements, a signal written, a local in `useState` |
| `emit_expr.zig` | a value as Zig writes it, its type, and string methods |
| `emit_controls.zig` | the widgets that edit a signal: field, check, slider, segmented |
| `emit_signals.zig` | which `const`s are signals, what each holds, which a `TextField` edits |
| `emit_props.zig` | components' `Props` structs, their calls, and what a callback captures |
| `emit_state.zig` | `State`: its fields, `init`, `deinit`, `sweep` and setters |
| `emit_mem.zig` | a copy and a free per type a signal holds |
| `emit_list.zig` | list and record literals, `.map` and `.filter` |
| `emit_jsx.zig` | elements as widgets |
| `emit_image.zig` | pictures: an `@embedFile` per src, `ui.image` and `ui.svg` |
| `emit_pickers.zig` | the pickers: `Select`, `RadioGroup` and `NumberInput`, and the options they share |
| `emit_display.zig` | `Avatar` and `AvatarGroup` |
| `emit_nav.zig` | `Tabs`, `Pagination`, `Collapsible` and `Accordion` |
| `emit_overlay.zig` | `Dialog`, `Sheet`, and the three that wrap their trigger: `Tooltip`, `Menu`, `Popover` |
| `emit_toast.zig` | `<Toaster>` and `toast(…)`, and the `State` field they need |
| `emit_components.zig` | `Tree`/`TreeItem`, `Table`/`TableRow`/`TableCell`, `Command`, `Combobox` and `Carousel` |
| `emit_layout.zig` | `Scroll`, `SafeArea`, `Toolbar` and `TitleBar` |
| `emit_media.zig` | `TextView`, `Link`, `HoverCard`, `OtpInput` and `AlertDialog` |
| `emit_date.zig` | `Calendar`, `DatePicker` and `TimeField`, and the date maths a grid needs |
| `emit_data.zig` | `DataTable` (columns checked against the row's record) and `ColorPicker` |
| `emit_flow.zig` | `If` and `Each` |
| `emit_rows.zig` | `List`, a virtualised column whose row is an arrow |
| `emit_canvas.zig` | `Canvas` and the shapes drawn into it |
| `emit_layout.zig` … `splitView`, `navStack`, `dockArea` | `SplitView` over `kit.split`, `NavStack` over `kit.nav_stack`, `DockArea` over `kit.dock_area` |
| `emit_data.zig` … `plot`, `diffView` | `Plot` over `kit.plot`, and `DiffView` over `kit.diff` |
| `emit_text.zig` | a widget's text, template literals |
| `main.zig` | the command; `compile` is the whole compiler |
| `nanoui.d.ts` | the app's editor types; `Types.tsx` exercises every prop of them |
| `tests_smoke.zig` | every element once per screen: `Smoke.tsx`, `SmokeMore.tsx`, `SmokeDraw.tsx` |
| `tests.zig` | the compiler's own tests; `tests_lang.zig`, `tests_pickers.zig`, `tests_kit.zig`, `tests_toast.zig` and `tests_overlay.zig` hold later features |
| `ELEMENTS.md` | nsh's element set mapped to what nanoui has, and what each gap needs |
| `TODO.md` | what is done, what is next, and what a change must leave behind |
| `harness.zig` | what those tests share: an arena, its context, a substring check |
