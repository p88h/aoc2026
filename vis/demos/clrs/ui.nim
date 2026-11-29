## Shared pieces of the "Introduction to Algorithms" demo: the chapter type,
## a bar view that replays sorting traces, tree layouts and node drawing.

import std/[tables, math]
import vislib, traces

type
  Chapter* = object
    clrs*: string            ## "Chapter 24"
    title*, note*: string
    seconds*: float
    draw*: proc(v: Vis, f: int)   ## f: frame within the chapter

  SortView* = object
    ## Bars replaying a trace: values, the next op, what each bar last saw.
    vals*: seq[int]
    maxV*: int
    ops*: seq[Op]
    pos*: int
    ticks*: int                        ## steps applied so far
    touched: seq[(int, OpKind, int)]   # (frame, kind, lane) per bar
    lo*, hi*, pivot*: int              # current mark (range, pivot value)
    lanes*: bool

proc initSortView*(vals: seq[int], ops: seq[Op], lanes = false): SortView =
  result = SortView(vals: vals, ops: ops, lo: 0, hi: -1, pivot: -1, lanes: lanes)
  for x in vals: result.maxV = max(result.maxV, x)
  result.touched = newSeq[(int, OpKind, int)](vals.len)
  for t in result.touched.mitems: t = (-1000, opCompare, 0)

func done*(s: SortView): bool = s.pos >= s.ops.len

func progress*(s: SortView): float32 = (if s.ops.len == 0: 1'f32 else: s.pos / s.ops.len)

proc advance*(s: var SortView, ticks: int, frame: int): seq[Op] =
  ## Applies `ticks` steps (all ops sharing a tick count as one step).
  var left = ticks
  while left > 0 and s.pos < s.ops.len:
    let t = s.ops[s.pos].tick
    while s.pos < s.ops.len and s.ops[s.pos].tick == t:
      let o = s.ops[s.pos]
      case o.kind
      of opCompare:
        s.touched[o.i] = (frame, opCompare, o.lane)
        s.touched[o.j] = (frame, opCompare, o.lane)
      of opSwap:
        swap(s.vals[o.i], s.vals[o.j])
        s.touched[o.i] = (frame, opSwap, o.lane)
        s.touched[o.j] = (frame, opSwap, o.lane)
      of opWrite:
        s.vals[o.i] = o.v
        s.touched[o.i] = (frame, opWrite, o.lane)
      of opMark:
        (s.lo, s.hi, s.pivot) = (o.i, o.j, o.v)
      result.add o
      inc s.pos
    inc s.ticks
    dec left

proc colorAt*(s: SortView, i, frame: int, shade = true): Color =
  ## Bar i's colour: by value, flashing after a touch, dimmed outside the mark.
  let x = s.vals[i]
  result = viridis(x.float32 / s.maxV.float32)
  if shade and s.hi >= s.lo and (i < s.lo or i > s.hi): result = darken(result, 0.55)
  let (at, kind, lane) = s.touched[i]
  let age = (frame - at).float32 / 12
  if age < 1:
    let flash = if kind == opCompare: theme.gold elif s.lanes: idColor(lane) else: White
    result = lerpColor(flash, result, age)
  if s.pivot >= 0 and x == s.pivot and s.hi >= s.lo and i in s.lo .. s.hi: result = theme.bad

proc draw*(s: SortView, r: Rectangle, frame: int, shade = true) =
  ## Bars coloured by value; fresh writes/swaps flash white (or their lane's
  ## colour), compares gold; the marked range is lit, the rest dimmed.
  let n = s.vals.len
  let w = r.width / n.float32
  if s.hi >= s.lo:
    drawRectangle(Rectangle(x: r.x + s.lo.float32 * w, y: r.y, width: (s.hi - s.lo + 1).float32 * w, height: r.height),
                  withAlpha(theme.accent, 0.12))
  for i, x in s.vals:
    let h = r.height * x.float32 / s.maxV.float32
    let c = s.colorAt(i, frame, shade)
    drawRectangle(Rectangle(x: r.x + i.float32 * w + 1, y: r.y + r.height - h, width: max(1, w - 2), height: h), c)

proc toneOf*(v, maxV: int): float32 = 180 * pow(2, 2.5 * v.float32 / maxV.float32)
  ## "Sound of sorting": value → pitch over 2.5 octaves.

# ---------------------------------------------------------------------------
# Trees

proc layoutBinary*(root: int, left, right: proc(x: int): int, area: Rectangle): Table[int, Vector2] =
  ## In-order position across, depth down (empty children are < 0).
  var order: seq[(int, int)]  # (node, depth)
  proc walk(x, d: int) =
    if x < 0: return
    walk(left(x), d + 1)
    order.add (x, d)
    walk(right(x), d + 1)
  walk(root, 0)
  var depth = 0
  for (_, d) in order: depth = max(depth, d)
  for i, (x, d) in order:
    result[x] = Vector2(x: area.x + (i.float32 + 0.5) / order.len.float32 * area.width,
                        y: area.y + (if depth == 0: 0'f32 else: d.float32 / depth.float32 * area.height))

proc layoutTree*(root: int, kids: proc(x: int): seq[int], area: Rectangle,
                 width: proc(x: int): float32 = nil, levelGap = 0'f32): Table[int, Vector2] =
  ## General trees: leaves side by side in order (as wide as `width` says, 1
  ## by default), parents centred over their children; levels `levelGap`
  ## apart (or spread over the area).
  var leaves: seq[(int, float32)]
  var depthOf: Table[int, int]
  var maxDepth = 0
  proc collect(x, d: int) =
    depthOf[x] = d
    maxDepth = max(maxDepth, d)
    let ks = kids(x)
    if ks.len == 0: leaves.add (x, (if width == nil: 1'f32 else: width(x)))
    for k in ks: collect(k, d + 1)
  collect(root, 0)
  var total = 0'f32
  for (_, w) in leaves: total += w
  var xs: Table[int, float32]
  var acc = 0'f32
  for (x, w) in leaves:
    xs[x] = area.x + (acc + w / 2) / total * area.width
    acc += w
  proc place(x: int): float32 =
    let ks = kids(x)
    if ks.len > 0:
      var lo, hi = 0'f32
      for i, k in ks:
        let px = place(k)
        if i == 0: lo = px
        hi = px
      xs[x] = (lo + hi) / 2
    xs[x]
  discard place(root)
  let gap = if levelGap > 0: levelGap elif maxDepth == 0: 0'f32 else: area.height / maxDepth.float32
  for x, px in xs: result[x] = Vector2(x: px, y: area.y + depthOf[x].float32 * gap)

proc node*(p: Vector2, r: float32, fill: Color, label: string, size = 18'i32, textColor = theme.bg,
           outline = Blank) =
  drawCircle(p, r, fill)
  if outline.a > 0: drawRing(p, r - 2, r, 0, 360, 24, outline)
  if label.len > 0: text(label, p, size, textColor, Center)

proc edge*(a, b: Vector2, color = withAlpha(theme.dim, 0.8), thick = 2'f32) = drawLine(a, b, thick, color)

func v2*(x, y: SomeNumber): Vector2 = Vector2(x: x.float32, y: y.float32)
