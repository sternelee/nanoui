import { Row, Column, Text, Button, Spacer, Badge, Image, Avatar, AvatarGroup, Tooltip } from "nanoui";

// The board's parts, in a file of their own: a component declared here is
// compiled to a unit this screen calls, and the types it names come with it.

// A union is one of a fixed set of values: a Zig enum.
export type Filter = "all" | "open" | "done";
export type Priority = "low" | "normal" | "high";

export interface Task {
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
export function Toolbar({ title, left, onClear }: { title: string; left: number; onClear: () => void }) {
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
export function TaskRow({ task, onToggle, onRemove, onSelect }: { task: Task; onToggle: () => void; onRemove: () => void; onSelect: (t: Task) => void }) {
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

export function TaskList({ shown, onToggle, onRemove, onSelect }: { shown: Task[]; onToggle: (t: Task) => void; onRemove: (t: Task) => void; onSelect: (t: Task) => void }) {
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
