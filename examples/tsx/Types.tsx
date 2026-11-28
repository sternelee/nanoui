// Every element and every prop `nanoui.d.ts` declares, once. A test compiles
// this file: a prop the declarations promise and the compiler refuses fails
// here, and so does an element the compiler has and the declarations do not.
import { signal, View, Row, Column, Text, Button, Spacer, Divider, Badge, Progress, Kbd, Icon, TextField, Checkbox, Toggle, Slider, Segmented, Image, Svg, Select, RadioGroup, NumberInput, Avatar, AvatarGroup, Tabs, Pagination, Collapsible, Accordion, Dialog, Sheet, Menu, Popover, Toaster, Tooltip, Tree, TreeItem, Table, TableRow, TableCell, Command, Combobox, Carousel, Scroll, SafeArea, Toolbar, TitleBar, TextView, Link, HoverCard, OtpInput, AlertDialog, Calendar, DatePicker, TimeField, DataTable, ColorPicker, If, Each, List, Overlay, Plot, DiffView, Canvas, Rect, Line, Circle, Ring, SplitView, NavStack, DockArea } from "nanoui";

interface Task {
  id: number;
  title: string;
  done: boolean;
}

function App() {
  const text = signal("");
  const on = signal(true);
  const slide = signal(0.5);
  const amount = signal<f64>(5);
  const picked = signal(0);
  const selected = signal(0);
  const word = signal("a");
  const doc = signal("# Notes");
  const day = signal("2026-11-28");
  const at = signal("09:30");
  const tint = signal("#2563eb");
  const code = signal("");
  const query = signal("");
  const shut = signal(false);
  const tasks = signal<Task[]>([{ id: 1, title: "One", done: false }]);
  const names = signal<string[]>(["Ada", "Bob"]);

  return (
    <Column class="w-full h-full gap-2">
      <View class="p-2" onPress={() => text.set("pressed")}><Text size={14}>View</Text></View>
      <Row class="gap-2"><Spacer /><Divider /></Row>
      <Badge color="blue-600">Badge</Badge>
      <Progress value={0.4} status="success" height={8} width={120} />
      <Kbd>⌘K</Kbd>
      <Icon name="star" size={16} />
      <Button variant="primary" size={14} disabled={false} onPress={() => text.set("done")}>Button</Button>
      <TextField value={text()} placeholder="Type" suggestion="Ada" width={160} size={14} password={false} bare={false} mono={false} multiline={false} selectAllOnFocus={false} onChange={(v) => text.set(v)} onSubmit={() => text.set("sent")} />
      <Checkbox checked={on()} title="Check" onChange={(v) => on.set(v)}>Checkbox</Checkbox>
      <Toggle checked={on()}>Toggle</Toggle>
      <Slider value={slide()} min={0} max={1} width={160} label="Slide" onChange={(v) => slide.set(v)} />
      <Segmented value={picked()} options={["Day", "Week"]} onChange={(v) => text.set(v)} />
      <Segmented value={word()} options={["a", "b"]} />
      <Select value={word()} options={["a", "b"]} placeholder="Pick" width={140} disabled={false} onChange={(v) => word.set(v)} />
      <RadioGroup value={picked()} options={["x", "y"]} horizontal={true} disabled={false} onChange={(v) => text.set(v)} />
      <NumberInput value={amount()} min={0} max={10} step={1} decimals={0} width={90} onChange={(v) => amount.set(v)} />
      <Image src="./assets/nanoui.png" width={16} height={16} maxWidth={32} maxHeight={32} radius={4} opacity={1} scale={1} />
      <Svg src="./assets/mark.svg" size={16} width={16} height={16} color="gray-300" />
      <Avatar name="Ada" src="./assets/nanoui.png" size={24} ring="blue-600" />
      <AvatarGroup names={["Ada", "Bob"]} size={20} max={2} />
      <Tabs items={["All", "Open"]} value={picked()} variant="pill" size="sm" onChange={(v) => picked.set(v)} />
      <Pagination value={picked()} pages={3} onChange={(v) => picked.set(v)} />
      <Collapsible title="More" open={on()}><Text>Inside</Text></Collapsible>
      <Accordion title="More" index={0} value={picked()}><Text>Inside</Text></Accordion>
      <Dialog open={shut()} title="Dialog" description="Why" width={320} ok="Yes" cancel="No" okVariant="primary" overlayClosable={true} closeButton={true} onOk={() => shut.set(false)} onCancel={() => shut.set(false)} />
      <Sheet open={shut()} side="right" size={280} title="Sheet" />
      <AlertDialog open={shut()} title="Sure?" message="It is gone" ok="Yes" onOk={() => shut.set(false)} />
      <Overlay open={shut()} width={320} dismissable={true} />
      <Toaster corner="bottom-right" width={320} glass={true} />
      <Button onPress={() => toast("Saved", "All of it", "success")}>Toast</Button>
      <Tooltip text="Tip" placement="top" delay={0.2}><Button>Tip</Button></Tooltip>
      <Menu open={shut()} items={[{ label: "One", icon: "star", shortcut: "⌘O", danger: false, disabled: false }, { separator: true }]} placement="bottom-start" width={160} glass={false} onSelect={(index) => selected.set(index)}><Button>Menu</Button></Menu>
      <Popover open={shut()} content={<Text>Panel</Text>} placement="bottom" width={200} padding={8} gap={4} dismissable={true} glass={false}><Button>Popover</Button></Popover>
      <HoverCard content={<Text>Card</Text>} placement="top" width={180} delay={0.2}><Button>Card</Button></HoverCard>
      <Tree><TreeItem label="src" icon="star" selected={false} open={on()}><TreeItem label="main.zig" /></TreeItem></Tree>
      <Table><TableRow header={true}><TableCell width={80}>Name</TableCell></TableRow><TableRow><TableCell>One</TableCell></TableRow></Table>
      <Command items={["Open", "Save"]} value={query()} placeholder="Run" width={200} empty="Nothing" onSelect={(v) => query.set(v)} />
      <Combobox items={["Ada", "Bob"]} value={query()} placeholder="Find" width={200} empty="Nobody" onSelect={(v) => query.set(v)} />
      <Carousel value={picked()} count={3} loop={false} dots={true} arrows={true}><Text>Slide</Text></Carousel>
      <Scroll scrollbar="overlay" class="h-20" />
      <SafeArea />
      <Toolbar><Text>Tools</Text></Toolbar>
      <TitleBar title="Title"><Text>Right</Text></TitleBar>
      <SplitView width={120} breakpoint={400} min={80} max={300} height={80} draggable={true} content={<Text>Second</Text>}><Text>First</Text></SplitView>
      <NavStack title="Page" depth={1} height={80} onBack={() => picked.set(0)}><Text>Body</Text></NavStack>
      <DockArea panels={[{ title: "One" }]} height={80} content={(p) => <Text>Panel {p}</Text>} />
      <TextView text={doc()} />
      <Link onPress={() => text.set("link")}>A link</Link>
      <OtpInput value={code()} length={4} />
      <Calendar value={day()} />
      <DatePicker value={day()} placeholder="Due" width={140} />
      <TimeField value={at()} step={15} />
      <ColorPicker value={tint()} />
      <If when={on()}><Text>Yes</Text></If>
      <Each of={names()} as="name"><Text>a name</Text></Each>
      <List count={tasks().length} rowHeight={20} height={80} gap={2} overscan={2} row={(i) => <Text>row {i}</Text>} />
      <Plot values={[0.2, 0.7]} kind="bars" height={80} min={0} max={1} grid={4} labels={false} />
      <DiffView old={"a"} new={"b"} height={80} numbers={false} />
      <Canvas width={100} height={40}>
        <Rect x={2} y={2} width={10} height={10} radius={2} color="blue-600" />
        <Line from={[0, 0]} to={[10, 10]} width={2} color="gray-300" />
        <Circle x={20} y={20} radius={6} color="green-500" />
        <Ring x={40} y={20} radius={6} width={2} color="red-500" />
      </Canvas>
    </Column>
  );
}
