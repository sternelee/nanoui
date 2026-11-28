# tsx — where it stands, and what is next

The compiler's own reference is [README.md](README.md): what a TSX file may
say, and what it becomes in Zig. This file is the work list: what is done,
what is not, and what the next change should be.

## Done

The compiler runs ahead of time: `nui-tsx` writes Zig, `zig build tsx`
regenerates `examples/tsx/generated.zig` from `examples/tsx/App.tsx`, and an
idle app runs no JavaScript, no engine and no GC.

- [x] **The compiler itself** — lexer, tree, parser, diagnostics with lines,
      `zig build tsx` and `zig build test-tsx` in the root build.
- [x] **Elements** — `View`, `Row`, `Column`, `Text`, `Button`, `Spacer`,
      `Divider`, `Badge`, `Progress`, `Kbd`, `Icon`, `Image`, `Svg`; a call on
      its own too.
- [x] **Pictures** — `<Image src="./logo.png" />` and `<Svg src="./mark.svg" />`:
      a file beside the .tsx, embedded when the app is built (`@embedFile`,
      one const per distinct src, written after the imports) and named
      relative to the output file's directory, so nothing is opened at run
      time. `width` and `height` together are a box of that size, and
      `maxWidth`, `maxHeight`, `radius`, `opacity` and `scale` are the rest;
      an `Svg` takes `size` and a theme colour.
- [x] **Classes** — the documented Tailwind subset as `Div` calls and
      `TextStyle`, with a class outside it refused by name.
- [x] **State** — `signal(…)` as `State` fields; strings, lists and records
      owned by the state, with setters, `retire`/`sweep` and `deinit`.
- [x] **Records** — `interface` as a struct, record literals, `{ ...t, done }`.
- [x] **Lists** — `signal<Task[]>([])`, `[{ … }]`, `[...xs, x]`,
      `.map`, `.filter` (chained), `key={t.id}`.
- [x] **Components** — props as a `<Name>_Props` struct, built per frame.
- [x] **Controls** — `TextField` (a `ui.TextBuffer`), `Checkbox`, `Toggle`,
      `Slider`, `Segmented`.
- [x] **Pickers** — `Select`, `RadioGroup` and `NumberInput` (`kit.select`,
      `kit.radioGroup`, `kit.numberInput`): one choice out of a list, bound to
      a string, a union or a number signal, and a number with − and +, bound
      to an `f64`. A `Select` shows its placeholder when nothing is chosen, a
      `RadioGroup` writes back the index, and every picker's `onChange` is
      given the signal's new value. A file with one names `kit` in its
      preamble; a file without one is unchanged.
- [x] **People and pages** — `Avatar` (`kit.avatar`: initials, or a picture
      embedded like any other, with `size` and a `ring` colour),
      `AvatarGroup` (`kit.avatarGroup`), `Tabs` (`kit.tabs`: underline, pill,
      segmented, outline or glass) and `Pagination` (`kit.pagination`). Each
      is one `kit` call, draws itself, refuses `class` and children by name,
      and a `Tabs` binds the way a picker binds: a number signal is the
      index, a string or a union is matched against its items.
- [x] **Disclosure and overlays** — `Collapsible` and `Accordion`
      (`kit.collapsible`/`kit.accordion`: a section that opens to its
      children while its signal holds true), `Dialog` (`kit.dialog`: title,
      description, ok/cancel, the variant each, `onOk`/`onCancel` given the
      result) and `Sheet` (`kit.sheet`: a panel from an edge). These are the
      first elements that take a state pointer *and* children: `open` names
      the signal, and a `State` field and a `useState` local are both passed
      as the pointer the widget edits. Bindings are `e.tempName`d, so an
      `Accordion` dropped beside an app's own `var i` builds.
- [x] **Toasts** — `<Toaster corner="bottom-right" glass />` draws the stack
      once, last; `toast("Added")`, `toast("Cleared", "All gone.")` and
      `toast("Saved", "Three tasks", "success")` push one from any handler or
      helper. The `kit.toast.Toaster` they need is a field of `State` only in
      a file that uses one, created with `init`'s allocator and freed by
      `deinit`; `scan` walks the tree first, so `State` knows before it is
      written. A file without toasts generates the same Zig it did before.
- [x] **Anchored to their trigger** — `Tooltip`, `Menu` and `Popover` wrap the
      one element they hold in a box, take that box's `Interaction`, and place
      themselves against it, so no `ref` is needed and a click still reaches
      the child. `Menu`'s `items` are object literals of `kit.MenuItem`,
      written out (an array of structs has no `ast.Type`, so they have an
      emitter of their own), and `Popover`'s `content` is the one place an
      element is written as a value — handled at that prop, not in
      `emit_expr`, which still refuses it everywhere else.
- [x] **A component in another file** — `import { X } from "./board"` compiles
      `board.tsx` into a unit of its own beside the output, and calls its
      components through it. The part is generic over the state's type
      (`comptime S: type`), so the view passes its own `State`, and its
      types are aliased (`const Task = board.Task;`). A part declares no
      signal: that is the view's, handed down as a prop.
- [x] **A tree, a table and a search** — `Tree`/`TreeItem` (a row that opens
      to its children, its own flag in `c.state`, so nesting needs no state),
      `Table`/`TableRow`/`TableCell` (layout with a table's roles) and
      `Command` (a search box over a list, reporting the index in the
      original list). `c.state` could not hold a `bool` or a number before:
      `{}` has no value for them, and it now starts from `std.mem.zeroes`.
- [x] **A field over a list** — `Combobox`, the first element built on
      `kit.picker`: narrowing, a highlight that follows its item as the list
      narrows, the arrow keys and Return, and the chosen place in the whole
      list. The highlight and the open flag live in `c.state`, keyed by the
      node.
- [x] **Progress and slides** — `Progress` moves to `kit.progress`, so it has
      a `status`, a `height`, and the indeterminate bar for a task under way
      (no `value` at all); an `i32` value is turned into the `f32` the widget
      takes. `Carousel` draws a previous/next button and a dot per slide
      under whatever the view drew, writes the number signal itself, and
      wraps at the ends with `loop` (or stops without it).
- [x] **A screen's frame, and what is not a widget** — `Scroll`, `SafeArea`,
      `Toolbar` and `TitleBar`; `TextView` (Markdown through `ui.markdown`),
      `Link` (underlined press target; `href` refused, the framework cannot
      open one), `HoverCard` (a panel once the pointer rests), `OtpInput`
      (a cell a character) and `AlertDialog` (the kit's dialog, one button).
- [x] **Days, times, rows and colours** — `Calendar`, `DatePicker` and
      `TimeField` over `"YYYY-MM-DD"` / `"HH:MM"` strings (the maths — days in
      a month, the first weekday, adding days — is written into the preamble
      only when one is used), `DataTable` (columns naming fields of the row's
      record, checked at compile time), and `ColorPicker` (a `"#rrggbb"`
      string).
- [x] **The calendar's grid** — fixed: a `defer box.end()` runs at the end of
      its *block*, so the weekday row and the grid were nested inside the
      title row (and the day cells inside the weekday row). Each box is closed
      where its content ends, and the panel with the last week.
- [x] **Choice and loop, named** — `If` (`when`, a bool) and `Each` (`of`, a
      list, and `as`, the item's name). Sugar over `&&` and `.map`, and the
      last two of nsh's elements that the compiler could already have said.
- [x] **A long list** — `List` on `ui.list`'s cursor: only the rows the view
      holds are built, and the row is written as an arrow whose parameter is
      the index (`row={(i) => <Row>…</Row>}`) — the first element to take a
      body per item rather than children or a callback prop.
- [x] **Over everything** — `Overlay`: what it holds, centred over a dimmed
      window on the popover layer, shut by Escape or a press on the dimming,
      writing the signal it is bound to. And the scroll bar nsh calls
      `<Scrollbar>` is `scrollbar="overlay"` (or `"always"`) on `Scroll`.
- [x] **A chart** — `kit.plot` in the framework (a grid and a line, area,
      bars or dots through `ui.canvas`, the range's ends as numbers), and
      `Plot` in TSX over it. The first nsh element that needed a widget
      written before it could be bound.
- [x] **Two texts, line by line** — `kit.diff` (an LCS over lines, a unified
      view) and `DiffView` over it. A split view is refused by name, and a
      text past two thousand lines is shown as one block each way rather than
      compared.
- [x] **A picture, drawn** — `Canvas` over `ui.canvas`, with `Rect`, `Line`,
      `Circle` and `Ring` as its children. A painter is a closure the view
      cannot hold, so the picture is a scene of shapes drawn in order.
- [x] **Two columns while there is room** — `kit.split` (a sidebar beside the
      content above a breakpoint, one column below it, a band between them
      that is dragged to size it) and `SplitView` over it.
- [x] **A page in a stack** — `kit.nav_stack` (a header with the way back and
      the page's title, the page under it sliding in when a deeper one is
      pushed) and `NavStack` over it. The edge swipe is not in it yet.
- [x] **A dock** — `kit.dock_area` over `ui.dock_view` (the state and the
      panel catalog kept for the app) and `DockArea` over it: panels as tabs,
      their content a function of the panel, the tab's label the panel's
      title. One dock to a file.
- [x] **Callbacks** — a `Callback` per component, captures as a context
      struct in the frame's memory, `useState` for a component's own state.
- [x] **Callbacks with a value** — `(t: Task) => void` as a `CallbackTask`,
      called by the component, taken as the arrow's parameter.
- [x] **Callbacks across components** — handed straight on
      (`<Row onPick={onPick} />`), called inside an arrow, and a component's
      props read from a callback's body by value.
- [x] **Children** — `children: ReactNode` renders the call site's children.
- [x] **Statements** — `const`/`let` with a type, assignment on a local,
      `if`/`else`, `for (const x[, i] of list)`, `while`, `switch`,
      `function add() { … }` as a shared handler, `return`.
- [x] **Expressions** — members, index, comparisons, arithmetic, ternaries,
      template literals, `??` as `orelse`, `===` on strings as `std.mem.eql`.
- [x] **String methods** — `trim`, `trimStart`, `trimEnd`, `toUpperCase`,
      `toLowerCase`, `startsWith`, `endsWith`, `includes`, `indexOf`,
      `slice`, `concat`, `length`.
- [x] **Optional fields** — `id?: number` as `?number`, omitted in a literal,
      read with `??`.
- [x] **Unions** — `type Status = "open" | "done"` as an enum: literals,
      comparisons, `switch` cases, `@tagName` in text, `Segmented` binding.
- [x] **Wider numbers** — `i64`, `f64` and the rest by name, in a signal or
      a field.
- [x] **Theme colours** — `bg-surface`, `text-muted-foreground`,
      `border-border` read `c.theme`, so they follow light and dark.
- [x] **Scrolling** — `overflow-hidden` as `.clip()`, `overflow-y-auto` and
      friends as `.scrollY()`.
- [x] **Motion** — `motion` in scope, and `<View motion={motion.fadeIn(c)}>`.
- [x] **Native code** — `import { greet } from "./greet.zig"` and
      `import * as g from "…"` call Zig functions from the view.
- [x] **Tests** — the compiler's own (`tools/tsx/tests.zig`,
      `tests_lang.zig`, `tests_pickers.zig`), and the example's: generated Zig against the same
      screen written by hand, in a `Tester`, with presses and typing, and
      the allocator reporting a leak.

## Next

In the order that keeps the biggest screens unblocked.

The example is two files — `App.tsx` (the screen: signals, handlers, the
overlays) and `Board.tsx` (the toolbar, a row, the list) — and
`generated.zig` is 515 of the 600 the line check allows. The elements it
shows are the ones a screen this size can hold; the rest are covered by their
tests and by the smoke screen below.

The element set follows [nsh.dev/elements](https://nsh.dev/elements), and
**[ELEMENTS.md](ELEMENTS.md)** maps each of its elements to what nanoui has
and what the ones it does not have would need. What is left of it is not
binding work: `Editor`, `RichEditor`, `Terminal`, `EmojiPicker`, `Shader`,
`WebView` and `Video` each need a widget written in the framework first.

### 1. The rest of the pictures

`Image` and `Svg` are in; what `ui.image` can also do is not. `ui.texture`
has no element, so a video frame or a surface the app already holds cannot be
shown (a `src` is a file embedded at build time, and a frame is not a
file). `part` — a picture that covers its box and is cut to fit — and a
per-picture `tint`, a monochrome mark in one colour, are props of
`ImageOptions` with no TSX spelling yet.

### 2. The rest of the forms

`kit.field` — a label over a control with a hint or an error under it — has
no element. A picker binds to a signal of the app, not to a record's field, so
a row's status is still set with `{ ...t, status: "done" }`: `value={t.status}`
would need the editing record in the state. A text area is `multiline` only.

### 3. Lists of lists, and a union of other types

`Task[][]` is refused by name ("nest it in an interface instead"), and a
union is strings only. Both are holes in the type system rather than in the
rendering; `types.zig` and `emit_mem.zig` are where they land. A list of
numbers is the same hole, and it is what keeps `<Plot values={…}>` and
`<DataTable columns={…}>` on literals.

- [x] **A screen that shows every element once** — three of them, since sixty
      elements is more than the line check allows in a file: `Smoke.tsx`,
      `SmokeMore.tsx`, `SmokeDraw.tsx`, rendered by `tests_smoke.zig`. It
      found two bugs the 178 text assertions had passed (`freeStr` called on a
      `*const []const u8`, and a `<Segmented>` on a number signal writing the
      option instead of its place), both now tested directly.

### 5. The declarations an editor reads

- [x] **`nanoui.d.ts`** — every element and prop, checked both ways by
      `tests_types.zig`: `Types.tsx` compiles, and every name the compiler
      knows is declared. What is left is what TypeScript cannot express —
      `Each`'s `as` binding a name, and an array prop that must be a literal.

### 6. Smaller things

- `class={cond ? "a" : "b"}`: a class is a string literal today.
- A prop with a default value (`function Row({ dense = false })`).
- `useState` holds 48 bytes and a plain type: a record in `useState` needs a
  bigger slot or a different home.
- `split`, `replace` and `padStart` on strings.
- An error's line for a name the emitter synthesises is 0: `newExpr` writes
  no line, and a message from there says "line 0".
- The array-of-literals parsers are four copies (pickers, data, layout,
  canvas); one with a wording each would delete about eighty lines.
- `Emit` carries thirty-six fields, a third of them flags an element family
  set; an element context would hold them in one place.

## What a change must leave behind

`AGENTS.md` is the rule here, and these are the ones this compiler trips:

- **600 lines per file**, every file, checked by `zig build lines`. `emit.zig`
  has been split as it grew (`emit_expr.zig` for values and their types,
  `emit_stmt.zig` for statements, `emit_controls.zig` for the widgets that
  edit a signal, `emit_pickers.zig` for the pickers, `emit_props.zig` for
  components and callbacks, `emit_image.zig`
  for pictures); a change that pushes a file over splits it by
  responsibility instead of growing it.
- **`zig fmt`**, and the generated file must be fmt-clean: the generator's
  own output is inspected by `zig build tsx`'s last step.
- **The generated file is checked in**, and a test fails when it no longer
  matches `App.tsx`.
- **Every platform still builds**: Linux
  (`-Dtarget=aarch64-linux-gnu`), Windows
  (`-Dtarget=x86_64-windows-gnu`), iOS
  (`$(sh tools/ios/zig-lib.sh) -Dtarget=aarch64-ios-simulator`) and Android
  (`-Dtarget=aarch64-linux-android`).
- **A widget's behaviour is tested**, and a new class, type or statement gets
  a test in `tools/tsx/tests.zig` or `tests_lang.zig` naming what it writes.
- **The example keeps working headlessly**: `zig-out/bin/tsx
  --nanoui-snapshot=… --nanoui-script="click:…;type:…"`, never a window on
  the developer's screen.

## The commands

```sh
zig build tsx        # App.tsx → generated.zig, then zig fmt
zig build test-tsx   # the compiler, and its output against handwritten Zig
zig build lines      # the 600-line rule
zig build            # every example, including zig-out/bin/tsx
```

## Known, and not ours

`zig build test` fails one test on this machine:
`ui.shaper.test.a run with a non-ASCII character is shaped by CoreText, not
the fast path` (`src/ui/shaper.zig:231`, 6 runs against 16 glyphs). It
fails on a clean tree too, with this work stashed — a difference between
the system's CoreText and what the test expects, not the TSX compiler.

Docker is not running here, so the Linux container's tests
(`zig build test-bin -Dtarget=aarch64-linux-gnu`) have not been run for this
work; CI's Linux job covers it.
