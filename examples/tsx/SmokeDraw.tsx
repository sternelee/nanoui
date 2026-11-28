import { signal, View, Row, Column, Text, Button, Spacer, Divider, Badge, Progress, Kbd, Icon, TextField, Checkbox, Toggle, Slider, Segmented, Image, Svg, Select, RadioGroup, NumberInput, Avatar, AvatarGroup, Tabs, Pagination, Collapsible, Accordion, Dialog, Sheet, Menu, Popover, Toaster, Tooltip, Tree, TreeItem, Table, TableRow, TableCell, Command, Combobox, Carousel, Scroll, SafeArea, Toolbar, TitleBar, TextView, Link, HoverCard, OtpInput, AlertDialog, Calendar, DatePicker, TimeField, DataTable, ColorPicker, If, Each, List, Overlay, Plot, DiffView, Canvas, Rect, Line, Circle, Ring, SplitView, NavStack, DockArea } from "nanoui";

// The last of the smoke screens: the words, the dates, the drawing and the
// layouts. `Smoke.tsx` draws the primitives and the controls, `SmokeMore.tsx`
// the overlays and the data.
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
      <Calendar value={day()} />
      <If when={on()}><Text class="text-xs">If</Text></If>
      <Each of={names()} as="name"><Text class="text-xs">a name</Text></Each>
      <List count={50} rowHeight={16} height={48} row={(i) => <Text class="text-xs">row {i}</Text>} />
      <Plot values={[0.2, 0.7, 0.4]} height={60} />
      <DiffView old={"a\nb"} new={"a\nc"} height={60} />
      <Canvas width={120} height={40}>
        <Rect x={4} y={4} width={20} height={20} color="blue-600" />
        <Line from={[30, 4]} to={[110, 30]} color="gray-300" />
        <Circle x={60} y={20} radius={8} color="green-500" />
        <Ring x={90} y={20} radius={8} width={2} color="red-500" />
      </Canvas>
      <SplitView width={80} breakpoint={200} height={60} content={<Column><Text class="text-xs">Content</Text></Column>}>
        <Text class="text-xs">Side</Text>
      </SplitView>
      <NavStack title="Page" depth={1} height={80}><Text class="text-xs">Page body</Text></NavStack>
      <DockArea panels={[{ title: "One" }]} height={80} content={(p) => <Column><Text class="text-xs">Panel {p}</Text></Column>} />
    </Scroll>
  );
}
