import { signal, View, Row, Column, Text, Button, Spacer, Divider, Badge, TextField, Checkbox, Select, RadioGroup, NumberInput, Image, Svg, Avatar, AvatarGroup, Collapsible, Dialog, Sheet, Toaster, Tooltip } from "nanoui";

// A screen in TSX, compiled to Zig ahead of time: no JavaScript runs in the app.
// A record is an interface; a signal that holds a list owns its memory; a
// TextField edits the string signal it is bound to; a component takes props.

// A union is one of a fixed set of values: a Zig enum.
type Filter = "all" | "open" | "done";
type Priority = "low" | "normal" | "high";

interface Task {
  id: number;
  title: string;
  done: boolean;
  priority: Priority;
  estimate: f64;
  owner: string;
}

// The toolbar says who is on the board: their initials, overlapping, and
// "+1" for the one past `max`. Its Clear all is the app's: the toolbar is
// given the function, and calls it when the button is pressed.
function Toolbar({ title, left, onClear }: { title: string; left: number; onClear: () => void }) {
  return (
    <Row class="w-full items-center gap-2 px-4 py-3 bg-white border border-gray-200">
      <Image src="./assets/nanoui.png" width={20} height={20} radius={6} />
      <Text class="text-lg font-semibold text-gray-900">{title}</Text>
      <Spacer />
      <AvatarGroup names={["Ada", "Bob", "Cy", "Dee"]} size={22} max={3} />
      <Tooltip text="Remove every task" placement="bottom" delay={0.35}>
        <Button variant="ghost" onPress={onClear}>Clear all</Button>
      </Tooltip>
      <Badge color="blue-600">{left} left</Badge>
    </Row>
  );
}

// A row's avatar is its owner's initials, in a circle their name's colour
// picks.
function TaskRow({ task, onToggle, onRemove, onSelect }: { task: Task; onToggle: () => void; onRemove: () => void; onSelect: (t: Task) => void }) {
  return (
    <Row class="w-full items-center gap-3 px-3 py-2 bg-white rounded-lg">
      <Button variant="ghost" onPress={onToggle}>{task.done ? "Undo" : "Done"}</Button>
      <Button variant="ghost" onPress={() => onSelect(task)}>{task.title}</Button>
      <Avatar name={task.owner} size={20} />
      <Spacer />
      <Text class="text-xs text-gray-400">{task.priority}</Text>
      <Text class="text-xs text-gray-400">{task.estimate} min</Text>
      <Text class="text-xs text-gray-400">{task.done ? "done" : "open"}</Text>
      <Button variant="ghost" onPress={onRemove}>Remove</Button>
    </Row>
  );
}

function TaskList({ shown, onToggle, onRemove, onSelect }: { shown: Task[]; onToggle: (t: Task) => void; onRemove: (t: Task) => void; onSelect: (t: Task) => void }) {
  return (
    <Column class="w-full gap-2">
      {shown.map((t) => (
        <TaskRow
          key={t.id}
          task={t}
          onToggle={() => onToggle(t)}
          onRemove={() => onRemove(t)}
          onSelect={onSelect}
        />
      ))}
    </Column>
  );
}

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
