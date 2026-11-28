// nanoui's TSX, as the compiler reads it.
//
// A view is compiled ahead of time: these are not runtime components, and
// nothing here is imported by the app at run time. The declarations exist so
// an editor knows an element's name and its props, and says when one is
// misspelled before `nui-tsx` does.
//
// `examples/tsx/Types.tsx` uses every element and every prop below, and a
// test compiles it: a prop added here and not accepted there fails.

/** What a `signal` holds: read it by calling it, write it with `set`. */
export interface Signal<T> {
  (): T;
  set(value: T): void;
  update(f: (value: T) => T): void;
}

/** A field of the app's state, made once where it is declared. */
export declare function signal<T>(initial: T): Signal<T>;

export type Children =
  | string
  | number
  | boolean
  | null
  | undefined
  | JSX.Element
  | Children[];

export type Placement =
  | "top"
  | "bottom"
  | "left"
  | "right"
  | "top-start"
  | "top-end"
  | "bottom-start"
  | "bottom-end";

/** Every box takes a class, and a press. */
export interface Box {
  class?: string;
  className?: string;
  key?: string | number;
  onPress?: () => void;
  children?: Children;
}

// ---- the box and the words ------------------------------------------------

export declare function View(props: Box): JSX.Element;
export declare function Row(props: Box): JSX.Element;
export declare function Column(props: Box): JSX.Element;
/** What a box's text inherits from the box it is written in. */
export interface TextProps extends Box {
  /** Drawn at this size, in points, whatever the class says. */
  size?: number;
}
export declare function Text(props: TextProps): JSX.Element;
export declare function Spacer(props: Box): JSX.Element;
export declare function Divider(props: Box): JSX.Element;
export declare function Badge(props: Box & { color?: string }): JSX.Element;
export declare function Kbd(props: Box): JSX.Element;
export declare function Icon(props: Box & { name: string; size?: number }): JSX.Element;

export interface ButtonProps extends Box {
  variant?: "primary" | "secondary" | "ghost" | "danger" | "success" | "warning";
  size?: number;
  disabled?: boolean;
}
export declare function Button(props: ButtonProps): JSX.Element;

// ---- forms ---------------------------------------------------------------

export interface TextFieldProps extends Box {
  /** The buffer it edits: `value={draft()}` where `draft` is a `string` signal. */
  value: string;
  placeholder?: string;
  suggestion?: string;
  width?: number;
  size?: number;
  password?: boolean;
  bare?: boolean;
  mono?: boolean;
  multiline?: boolean;
  selectAllOnFocus?: boolean;
  onChange?: (value: string) => void;
  /** The return key, when the field has the focus. */
  onSubmit?: () => void;
}
export declare function TextField(props: TextFieldProps): JSX.Element;

export interface CheckProps extends Box {
  checked: boolean;
  title?: string;
  onChange?: (checked: boolean) => void;
}
export declare function Checkbox(props: CheckProps): JSX.Element;
export declare function Toggle(props: CheckProps): JSX.Element;

export interface SliderProps extends Box {
  /** The signal it writes: a `signal(0.0)`. */
  value: number;
  min?: number;
  max?: number;
  width?: number;
  label?: string;
  onChange?: (value: number) => void;
}
export declare function Slider(props: SliderProps): JSX.Element;

export interface SegmentedProps extends Box {
  /** The choice's place in `options`, or the option itself when the signal holds a string. */
  value: number | string;
  options: string[];
  onChange?: (value: string) => void;
}
export declare function Segmented(props: SegmentedProps): JSX.Element;

export interface SelectProps extends Box {
  value: string | number;
  options: string[];
  placeholder?: string;
  width?: number;
  disabled?: boolean;
  onChange?: (value: string) => void;
}
export declare function Select(props: SelectProps): JSX.Element;

export interface RadioGroupProps extends Box {
  value: string | number;
  options: string[];
  horizontal?: boolean;
  disabled?: boolean;
  onChange?: (value: string) => void;
}
export declare function RadioGroup(props: RadioGroupProps): JSX.Element;

export interface NumberInputProps extends Box {
  /** A `signal<f64>`: the widget adds and subtracts in it. */
  value: number;
  min?: number;
  max?: number;
  step?: number;
  decimals?: number;
  width?: number;
  onChange?: (value: number) => void;
}
export declare function NumberInput(props: NumberInputProps): JSX.Element;

// ---- pictures ------------------------------------------------------------

export interface ImageProps extends Box {
  /** A file, embedded at build time: `src="./logo.png"`. */
  src: string;
  width?: number;
  height?: number;
  maxWidth?: number;
  maxHeight?: number;
  radius?: number;
  opacity?: number;
  scale?: number;
}
export declare function Image(props: ImageProps): JSX.Element;

export interface SvgProps extends Box {
  src: string;
  size?: number;
  width?: number;
  height?: number;
  color?: string;
}
export declare function Svg(props: SvgProps): JSX.Element;

export interface AvatarProps extends Box {
  name: string;
  src?: string;
  size?: number;
  ring?: string;
}
export declare function Avatar(props: AvatarProps): JSX.Element;

export interface AvatarGroupProps extends Box {
  names: string[];
  size?: number;
  max?: number;
}
export declare function AvatarGroup(props: AvatarGroupProps): JSX.Element;

// ---- pages and choices ---------------------------------------------------

export interface TabsProps extends Box {
  /** Written where it is: `items={["All", "Open"]}`, not a signal's list. */
  items: string[];
  value: number;
  variant?: "underline" | "pill";
  size?: "xs" | "sm" | "md" | "lg";
  onChange?: (value: number) => void;
}
export declare function Tabs(props: TabsProps): JSX.Element;

export interface PaginationProps extends Box {
  value: number;
  pages: number;
  onChange?: (value: number) => void;
}
export declare function Pagination(props: PaginationProps): JSX.Element;

export interface CollapsibleProps extends Box {
  title: string;
  open: boolean;
}
export declare function Collapsible(props: CollapsibleProps): JSX.Element;

export interface AccordionProps extends Box {
  title: string;
  index: number;
  /** The one that is open; every other one is shut. */
  value: number;
}
export declare function Accordion(props: AccordionProps): JSX.Element;

export interface ProgressProps extends Box {
  value?: number;
  status?: "success" | "warning" | "danger";
  height?: number;
  width?: number;
}
export declare function Progress(props: ProgressProps): JSX.Element;

// ---- overlays ------------------------------------------------------------

export interface DialogProps extends Box {
  open: boolean;
  title: string;
  description?: string;
  width?: number;
  ok?: string;
  cancel?: string;
  okVariant?: string;
  overlayClosable?: boolean;
  closeButton?: boolean;
  onOk?: () => void;
  onCancel?: () => void;
}
export declare function Dialog(props: DialogProps): JSX.Element;

export interface SheetProps extends Box {
  open: boolean;
  side?: "left" | "right" | "top" | "bottom";
  size?: number;
  title?: string;
}
export declare function Sheet(props: SheetProps): JSX.Element;

export interface AlertDialogProps extends Box {
  open: boolean;
  title: string;
  message: string;
  ok?: string;
  onOk?: () => void;
}
export declare function AlertDialog(props: AlertDialogProps): JSX.Element;

export interface OverlayProps extends Box {
  open: boolean;
  width?: number;
  dismissable?: boolean;
}
export declare function Overlay(props: OverlayProps): JSX.Element;

export interface ToasterProps extends Box {
  corner?: "top-left" | "top-right" | "bottom-left" | "bottom-right";
  width?: number;
  glass?: boolean;
}
export declare function Toaster(props: ToasterProps): JSX.Element;

export interface MenuItem {
  /** Left out on a separator: a line between two groups of items. */
  label?: string;
  icon?: string;
  shortcut?: string;
  danger?: boolean;
  disabled?: boolean;
  /** A line between two groups of items. */
  separator?: boolean;
}

/** What opens what: the children are the trigger, and the element wraps it. */
export declare function Tooltip(props: Box & { text: string; placement?: Placement; delay?: number }): JSX.Element;
export declare function Menu(props: Box & { open: boolean; items: MenuItem[]; placement?: Placement; width?: number; glass?: boolean; /** The place of the item that was chosen in `items`. */
  onSelect?: (index: number) => void }): JSX.Element;
export declare function Popover(props: Box & { open: boolean; content: Children; placement?: Placement; width?: number; padding?: number; gap?: number; dismissable?: boolean; glass?: boolean }): JSX.Element;
export declare function HoverCard(props: Box & { content: Children; placement?: Placement; width?: number; delay?: number }): JSX.Element;

// ---- trees, tables, searches ---------------------------------------------

export declare function Tree(props: Box): JSX.Element;
export interface TreeItemProps extends Box {
  label: string;
  icon?: string;
  selected?: boolean;
  open?: boolean;
}
export declare function TreeItem(props: TreeItemProps): JSX.Element;

export declare function Table(props: Box): JSX.Element;
export declare function TableRow(props: Box & { header?: boolean }): JSX.Element;
export declare function TableCell(props: Box & { width?: number }): JSX.Element;

export interface CommandProps extends Box {
  items: string[];
  value: string;
  placeholder?: string;
  width?: number;
  empty?: string;
  onSelect?: (item: string) => void;
}
export declare function Command(props: CommandProps): JSX.Element;
export declare function Combobox(props: CommandProps): JSX.Element;

export interface CarouselProps extends Box {
  value: number;
  count: number;
  loop?: boolean;
  dots?: boolean;
  arrows?: boolean;
}
export declare function Carousel(props: CarouselProps): JSX.Element;

export interface DataTableProps extends Box {
  rows: unknown[];
  columns: { key: string; label: string }[];
  onRow?: (index: number) => void;
}
export declare function DataTable(props: DataTableProps): JSX.Element;

// ---- a screen's frame ----------------------------------------------------

export interface ScrollProps extends Box {
  scrollbar?: "always" | "overlay";
}
export declare function Scroll(props: ScrollProps): JSX.Element;
export declare function SafeArea(props: Box): JSX.Element;
export declare function Toolbar(props: Box): JSX.Element;
export declare function TitleBar(props: Box & { title: string }): JSX.Element;

export interface SplitViewProps extends Box {
  /** The first child's width, which the divider changes. */
  width: number;
  breakpoint?: number;
  min?: number;
  max?: number;
  height?: number;
  draggable?: boolean;
  /** The second pane. */
  content: Children;
}
export declare function SplitView(props: SplitViewProps): JSX.Element;

export interface NavStackProps extends Box {
  title: string;
  /** How deep the stack is: a page pushed at 2 slides in over the one at 1. */
  depth: number;
  height?: number;
  onBack?: () => void;
}
export declare function NavStack(props: NavStackProps): JSX.Element;

export interface DockAreaProps extends Box {
  panels: { title: string }[];
  height?: number;
  /** What a panel holds, by its place in `panels`. Written once for the file. */
  content: (panel: number) => Children;
}
export declare function DockArea(props: DockAreaProps): JSX.Element;

// ---- a document and a link -----------------------------------------------

export declare function TextView(props: Box & { text: string }): JSX.Element;
export declare function Link(props: Box): JSX.Element;

export interface OtpInputProps extends Box {
  value: string;
  length?: number;
}
export declare function OtpInput(props: OtpInputProps): JSX.Element;

// ---- days, times, colours ------------------------------------------------

export declare function Calendar(props: Box & { value: string }): JSX.Element;
export declare function DatePicker(props: Box & { value: string; placeholder?: string; width?: number }): JSX.Element;
export declare function TimeField(props: Box & { value: string; step?: number }): JSX.Element;
export declare function ColorPicker(props: Box & { value: string }): JSX.Element;

// ---- choice and loop, named ----------------------------------------------

export declare function If(props: Box & { when: boolean }): JSX.Element;
export declare function Each(props: Box & { of: unknown[]; as: string }): JSX.Element;

export interface ListProps extends Box {
  count: number;
  rowHeight?: number;
  height?: number;
  gap?: number;
  overscan?: number;
  row: (index: number) => Children;
}
export declare function List(props: ListProps): JSX.Element;

// ---- a picture, drawn ----------------------------------------------------

export interface CanvasProps extends Box {
  width: number;
  height: number;
}
export declare function Canvas(props: CanvasProps): JSX.Element;
export declare function Rect(props: { x: number; y: number; width: number; height: number; radius?: number; color?: string }): JSX.Element;
export declare function Line(props: { from: [number, number]; to: [number, number]; width?: number; color?: string }): JSX.Element;
export declare function Circle(props: { x: number; y: number; radius: number; color?: string }): JSX.Element;
export declare function Ring(props: { x: number; y: number; radius: number; width?: number; color?: string }): JSX.Element;

// ---- data and text, compared ---------------------------------------------

export interface PlotProps extends Box {
  values: number[];
  kind?: "line" | "area" | "bars" | "dot";
  height?: number;
  min?: number;
  max?: number;
  grid?: number;
  labels?: boolean;
}
export declare function Plot(props: PlotProps): JSX.Element;

export interface DiffViewProps extends Box {
  old: string;
  new: string;
  height?: number;
  numbers?: boolean;
}
export declare function DiffView(props: DiffViewProps): JSX.Element;

declare global {
  /** `<Toaster />` draws what this pushes: a title, a message, a status. */
  function toast(title: string, message?: string, status?: "success" | "warning" | "danger"): void;

  /** The compiler's 64-bit float: what `signal<f64>(0)` and a `<NumberInput>` edit. */
  type f64 = number;

  namespace JSX {
    interface Element {}
    interface ElementChildrenAttribute {
      children: {};
    }
    interface IntrinsicAttributes {
      key?: string | number;
    }
  }
}
