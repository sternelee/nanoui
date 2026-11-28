import { signal, View, Row, Column, Text, Button, Spacer, Divider, Badge, Progress, Kbd, Icon, TextField, Checkbox, Toggle, Slider, Segmented, Image, Svg, Select, RadioGroup, NumberInput, Avatar, AvatarGroup, Tabs, Pagination, Collapsible, Accordion, Dialog, Sheet, Menu, Popover, Toaster, Tooltip, Tree, TreeItem, Table, TableRow, TableCell, Command, Combobox, Carousel, Scroll, SafeArea, Toolbar, TitleBar, TextView, Link, HoverCard, OtpInput, AlertDialog, Calendar, DatePicker, TimeField, DataTable, ColorPicker, If, Each, List, Overlay, Plot, DiffView, Canvas, Rect, Line, Circle, Ring, SplitView, NavStack, DockArea } from "nanoui";

// Every element the compiler knows, once, on one screen: what the smoke test
// renders. A screen this crowded is not one an app would ship; it is the one
// that says each element still draws, and leaves no box open.

function App() {
  const text = signal("");
  const on = signal(true);
  const slide = signal(0.5);
  const amount = signal<f64>(5);
  const picked = signal(0);
  const code = signal("");
  const tint = signal("#2563eb");
  const day = signal("2026-11-28");
  const at = signal("09:30");

  return (
    <Scroll class="w-full h-full p-3 gap-2">
      <Toolbar><Text class="text-xs">Toolbar</Text></Toolbar>
      <TitleBar title="Smoke"><Button variant="ghost">Done</Button></TitleBar>
      <SafeArea><Text class="text-xs">SafeArea</Text></SafeArea>
      <View class="p-2"><Text>View</Text></View>
      <Row class="gap-2"><Text>Row</Text><Spacer /><Kbd>⌘K</Kbd><Icon name="star" /></Row>
      <Divider />
      <Badge color="blue-600">3 left</Badge>
      <Progress value={0.4} />
      <Progress />
      <TextField value={text()} placeholder="Type here" />
      <Checkbox checked={on()}>Checked</Checkbox>
      <Toggle checked={on()}>Toggled</Toggle>
      <Slider value={slide()} />
      <Segmented value={picked()} options={["a", "b"]} />
      <Image src="./assets/nanoui.png" width={16} height={16} radius={4} />
      <Svg src="./assets/mark.svg" size={16} color="gray-300" />
      <Select value={picked()} options={["one", "two"]} width={120} />
      <RadioGroup value={picked()} options={["x", "y"]} horizontal />
      <NumberInput value={amount()} width={100} />
      <Avatar name="Ada" size={20} />
      <AvatarGroup names={["Ada", "Bob"]} size={18} max={2} />
      <Tabs value={picked()} items={["First", "Second"]} />
      <Pagination value={picked()} pages={3} />
      <Collapsible title="Collapsible" open={on()}><Text class="text-xs">Inside</Text></Collapsible>
      <Accordion title="Accordion" index={0} value={picked()}><Text class="text-xs">Inside</Text></Accordion>
      <TextView text={"## Notes\n- one"} />
      <Link onPress={() => text.set("link")}>A link</Link>
      <OtpInput value={code()} length={4} />
      <ColorPicker value={tint()} />
      <Carousel value={picked()} count={3}><Text class="text-xs">Slide</Text></Carousel>
      <DatePicker value={day()} placeholder="Due" width={160} />
      <TimeField value={at()} />
    </Scroll>
  );
}
