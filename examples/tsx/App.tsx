import { signal, Row, Column, Text, Button, Spacer, Divider, TextField, Checkbox, Select, RadioGroup, NumberInput, Svg, Collapsible, Dialog, Sheet, Toaster, Popover, Menu } from "nanoui";
import { Task, Priority, Filter, Toolbar, TaskList } from "./Board";

// A screen in TSX, compiled to Zig ahead of time: no JavaScript runs in the app.
// A record is an interface; a signal that holds a list owns its memory; a
// TextField edits the string signal it is bound to; a component takes props.

function App() {
  const tasks = signal<Task[]>([]);
  const next_id = signal(1);
  const draft = signal("");
  const show_done = signal(true);
  const filter = signal<Filter>("all");
  const selected = signal("");
  // What the next task is: a radio group for its priority, a number for the
  // minutes it is expected to take, and a dropdown for who owns it.
  const priority = signal<Priority>("normal");
  const estimate = signal<f64>(15);
  const owner = signal("Ada");
  // What a press opens: the dialog that clears the board, the summary
  // under it, and the sheet a task's detail shows in.
  const confirm = signal(false);
  const summary = signal(true);
  const detail = signal(false);
  // What the second row's two overlays hold: the panel that says what this
  // screen is, and the menu of things to do with every task.
  const about = signal(false);
  const tools = signal(false);

  // A count by hand: a while loop over the list.
  let open_count = 0;
  let i = 0;
  while (i < tasks().length) {
    if (!tasks()[i].done) open_count = open_count + 1;
    i = i + 1;
  }

  // Adding a task says so in a toast, in the corner the app draws its stack.
  function add() {
    if (draft().length === 0) return;
    tasks.set([...tasks(), { id: next_id(), title: draft(), done: false, priority: priority(), estimate: estimate(), owner: owner() }]);
    next_id.update((n) => n + 1);
    toast("Added", "The task is on the board.", "success");
    draft.set("");
  }

  // The dialog's OK: every task goes, and its own list is freed by `set`.
  function clear() {
    tasks.set([]);
    selected.set("");
    detail.set(false);
    toast("Cleared", "Every task is gone.", "warning");
  }

  return (
    <Column class="w-full h-full items-stretch gap-2 p-4 bg-gray-50">
      <Toolbar title="Tasks" left={open_count} onClear={() => confirm.set(true)} />
      <Row class="items-center gap-2">
        <TextField value={draft()} placeholder="New task" width={150} onSubmit={add} />
        <Button variant="primary" onPress={add}>Add</Button>
        <Spacer />
        <RadioGroup value={priority()} options={["low", "normal", "high"]} horizontal />
        <NumberInput value={estimate()} min={5} max={120} step={5} width={90} />
      </Row>
      <Row class="items-center gap-2">
        <Select value={filter()} options={["all", "open", "done"]} width={130} />
        <Select value={owner()} options={["Ada", "Bob", "Cy"]} width={90} />
        <Checkbox checked={show_done()}>Show done</Checkbox>
        <Spacer />
        <Popover open={about()} placement="bottom-end" width={240}
                 content={<Column class="gap-1 p-1">
                            <Text class="text-sm text-gray-900">Tasks</Text>
                            <Text class="text-xs text-gray-500">A screen compiled from TSX to Zig.</Text>
                            <Text class="text-xs text-gray-500">No JavaScript runs in the app.</Text>
                          </Column>}>
          <Button variant="ghost" onPress={() => about.set(!about())}>About</Button>
        </Popover>
        <Menu open={tools()} placement="bottom-end" width={190}
              items={[{ label: "Mark all done" }, { label: "Undo all" }, { separator: true }, { label: "Clear all", danger: true }]}
              onSelect={(i) => {
                if (i === 0) tasks.update((list) => list.map((x) => ({ ...x, done: true })));
                if (i === 1) tasks.update((list) => list.map((x) => ({ ...x, done: false })));
                if (i === 3) confirm.set(true);
              }}>
          <Button variant="ghost" onPress={() => tools.set(!tools())}>More</Button>
        </Menu>
      </Row>
      {tasks().length === 0
        ? <Column class="w-full items-center gap-2 py-6">
            <Svg src="./assets/mark.svg" size={32} color="gray-300" />
            <Text class="text-sm text-gray-500">No tasks yet</Text>
          </Column>
        : <TaskList
            shown={tasks().filter((t) => filter() === "all" || (filter() === "done" ? t.done : !t.done)).filter((t) => show_done() || !t.done)}
            onToggle={(t) => tasks.update((list) => list.map((x) => x.id === t.id ? { ...x, done: !x.done } : x))}
            onRemove={(t) => tasks.update((list) => list.filter((x) => x.id !== t.id))}
            onSelect={(chosen) => {
              selected.set(chosen.title);
              detail.set(true);
            }}
          />}
      <Divider />
      <Collapsible title="Summary" open={summary()}>
        <Text class="font-mono text-xs text-gray-400">{tasks().length} tasks</Text>
        <Text class="text-xs text-gray-500">{selected() === "" ? "none selected" : selected()}</Text>
      </Collapsible>
      <Dialog open={confirm()} title="Clear all tasks?" description="This cannot be undone."
              ok="Clear" cancel="Keep" okVariant="danger" overlayClosable closeButton
              onOk={clear} onCancel={() => confirm.set(false)}>
        <Text class="text-sm text-gray-500">{tasks().length} tasks will be removed.</Text>
      </Dialog>
      <Sheet open={detail()} side="right" size={280} title="Task">
        <Text class="text-base font-semibold text-gray-900">{selected()}</Text>
        <Text class="text-xs text-gray-500">Opened from its row: the same title, in the panel.</Text>
        <Button variant="ghost" onPress={() => detail.set(false)}>Close</Button>
      </Sheet>
      <Toaster corner="bottom-right" />
    </Column>
  );
}
