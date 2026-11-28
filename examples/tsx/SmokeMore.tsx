import { signal, View, Row, Column, Text, Button, Spacer, Divider, Badge, Progress, Kbd, Icon, TextField, Checkbox, Toggle, Slider, Segmented, Image, Svg, Select, RadioGroup, NumberInput, Avatar, AvatarGroup, Tabs, Pagination, Collapsible, Accordion, Dialog, Sheet, Menu, Popover, Toaster, Tooltip, Tree, TreeItem, Table, TableRow, TableCell, Command, Combobox, Carousel, Scroll, SafeArea, Toolbar, TitleBar, TextView, Link, HoverCard, OtpInput, AlertDialog, Calendar, DatePicker, TimeField, DataTable, ColorPicker, If, Each, List, Overlay, Plot, DiffView, Canvas, Rect, Line, Circle, Ring, SplitView, NavStack, DockArea } from "nanoui";

// The other half of the smoke screen: the overlays, the data, the drawings
// and the layouts. `Smoke.tsx` draws the primitives and the controls.
interface Task {
  id: number;
  title: string;
  done: boolean;
}

function App() {
  const text = signal("");
  const on = signal(true);
  const picked = signal(0);
  const day = signal("2026-11-28");
  const at = signal("09:30");
  const tint = signal("#2563eb");
  const code = signal("");
  const query = signal("");
  const shut = signal(false);
  const tasks = signal<Task[]>([{ id: 1, title: "One", done: false }]);
  const names = signal<string[]>(["Ada", "Bob"]);

  return (
    <Scroll class="w-full h-full p-3 gap-2">
      <Dialog open={shut()} title="Dialog"><Text class="text-xs">Body</Text></Dialog>
      <Sheet open={shut()} title="Sheet"><Text class="text-xs">Body</Text></Sheet>
      <AlertDialog open={shut()} title="Alert" message="Body" />
      <Overlay open={shut()}><Text class="text-xs">Overlay</Text></Overlay>
      <Toaster />
      <Tooltip text="A tooltip"><Button variant="ghost">Hover</Button></Tooltip>
      <HoverCard content={<Column><Text class="text-xs">Card</Text></Column>}><Button variant="ghost">Hover card</Button></HoverCard>
      <Menu open={shut()} items={[{ label: "One" }, { label: "Two" }]}><Button variant="ghost">Menu</Button></Menu>
      <Popover open={shut()} content={<Column><Text class="text-xs">Panel</Text></Column>}><Button variant="ghost">Popover</Button></Popover>
      <Tree>
        <TreeItem label="src"><TreeItem label="main.zig" /></TreeItem>
      </Tree>
      <Table>
        <TableRow header><TableCell>Name</TableCell></TableRow>
        <TableRow><TableCell>One</TableCell></TableRow>
      </Table>
      <DataTable rows={tasks()} columns={[{ key: "title", label: "Task" }]} />
      <Command items={["Open", "Save"]} value={query()} width={160} />
      <Combobox items={["Ada", "Bob"]} value={query()} width={160} />
    </Scroll>
  );
}
