## Day 9 visualisation: `nimble vis 9` (add `sample` for the example input)
##
## The mainboard as a PCB: obstructions as black component bodies, the wires
## coloured piece by piece (repairs paler), damaged tiles bare except for what
## is known about them – certain connections as stubs, possible ones faint.
## When a repair joins two pieces, the smaller one takes on the colour of the
## bigger, so the colours show the fixes adding up to fewer, longer wires.
##
## Part 1 replays `stabilize`: the padding rows between four strips, the four
## threads side by side (lockstep is how they really went: no strip reads what
## another one writes), then the padding again, settling everything. On the
## right, a window per lane follows every Nth of its repairs up close.
## Part 2 replays `solveByAreas`: each area part 1 left open is searched on its
## own (trial tiles white, rings where it had to guess, cooling with age); with
## a single solution it's fixed for good and its pieces join, with more than
## one it waits (amber) for the next pass. A large window follows the search.
## Finally the power: current runs once around the single closed loop.

import std/[math, bitops], vislib, day09

const window* = WindowCfg(fps: 60, fontSize: 16, hold: 3)

const
  Mask = rgb(0x0c4a2b)          # solder mask
  MaskEdge = rgb(0x083820)
  Body = rgb(0x15181b)
  Tin = rgb(0xd5dae0)
  Silk = rgb(0xece9dc)
  Trial = rgb(0xffffff)
  Power = rgb(0xffd257)
  Pad = rgb(0xffe066)           # the padding rows
  Waiting = rgb(0xffa733)       # an area with a choice
  Heat = [White, rgb(0xffe066), rgb(0xff9a1f), rgb(0xe8341c), rgb(0xb04ad6), rgb(0x5a8cff)]
  Dir: array[4, Vector2] = [Vector2(x: 0, y: -1), Vector2(x: 1, y: 0), Vector2(x: 0, y: 1), Vector2(x: -1, y: 0)]
  FadeFrames = 30               # a joined piece taking on its new colour
  Panel = Rectangle(x: 1150, y: 214, width: 750, height: 812)   # the zoom windows
  FeatureFrames = 40            # part 1: frames between the repairs a window shows

type
  Flash = tuple[p: Pos, at, frames: int, color: Color]
  Status = enum Untried, Tried, Active, Choice, Fixed
  Attempt = object
    area: int                   # -1: the global search at the end
    pass: int
    events: seq[SearchEvent]
    start, frames: float32      # when it plays
    lane: int                   # pass 1 plays in four lanes, as if in parallel
    played: int                 # events played so far
    trial: seq[Pos]             # tiles it changed for now
  Zoom = object
    rect: Rectangle             # on screen
    cam: Vector2                # the tile coordinates at its centre
    px: float32                 # its pitch
    color: Color
  State = ref object
    d: Data
    cur: Grid[uint8]            # the board as shown
    lit: Grid[bool]             # powered (finale)
    view: GridView
    pcb: Canvas                 # the tiles, each redrawn when it changes
    dirty: seq[Pos]
    frame: int
    # pieces of wire: union-find over tiles, a colour per piece
    parent: seq[int32]
    members: seq[seq[int32]]
    hue: seq[Color]
    hasWire: seq[bool]          # per piece: whether any of its tiles shows wire
    pieces: int                 # pieces with wire
    fadeAt: Grid[int32]         # when a tile started taking on its piece's colour (-1: it has it)
    fadeFrom: Grid[Color]
    fading: seq[Pos]
    # part 1
    phases: seq[Lanes]          # `stabilize`'s log
    names: seq[string]
    strips, bands: seq[Slice[int]]
    applied: int                # changes applied per lane in the current phase
    heads: seq[Pos]             # each lane's latest change
    every: seq[int]             # per lane: a window shows every Nth repair
    featured: seq[(Pos, int)]   # per lane: the repair shown up close, and when it landed
    zooms: seq[Zoom]
    # part 2
    areas: seq[seq[Pos]]
    edges: seq[seq[(Vector2, Vector2)]]   # each area's outline, in tile coordinates
    status: seq[Status]
    attempts: seq[Attempt]
    next: int                   # the first attempt not started yet
    active: seq[int]            # attempts running
    waited: seq[bool]           # per area: had a choice in an earlier pass
    lanes: int                  # lanes of pass 1
    isTrial: Grid[bool]
    rings: seq[(Pos, int)]      # where a guess was made, and when (the latest)
    ringAt: Grid[int32]         # index into `rings`, -1: none
    fixedAreas, pass: int
    lastZap: int
    flashes: seq[Flash]
    loop: seq[Pos]              # the finished loop, in order
    powered: int
    tl: Timeline
    guesses, conflicts: int
    expected1, expected2, got1, got2: int

func laneColor(s: State, phase, lane: int): Color =
  if s.phases.len == 3 and phase == 1: idColor(lane, 0.55, 1.0) else: Pad

func glow(s: State): float32 = min(s.view.pitch, 12'f32)
  ## the scale of highlights: the tile pitch, but no bigger than on a large board

proc printTime(s: State): int = Data(board: s.cur, given: s.d.given).printTime

func pieceHue(i: int): Color =
  ## Golden-ratio hues for the pieces, skipping the solder mask's greens.
  var h = (i.float32 * 0.6180339887) mod 1.0
  h = h * 0.78
  if h > 0.2: h += 0.22
  hsv(h * 360, 0.62, 0.98)

proc traceLoop(b: Grid[uint8]): seq[Pos] =
  ## The tiles of the (single, closed) loop in order.
  var start: Pos = (-1, -1)
  for p, m in b:
    if m != Wall: (start = p; break)
  if start.x < 0: return
  var p = start
  var k = countTrailingZeroBits(ends(b[p].single))
  while true:
    result.add p
    p = p + Dirs4[k]
    if p == start or p notin b or b[p].single < 0: break
    k = countTrailingZeroBits(ends(b[p].single) and not (1 shl ((k + 2) mod 4)))

func middle(p: Pos): Vector2 = Vector2(x: p.x.float32 + 0.5, y: p.y.float32 + 0.5)

# ---------------------------------------------------------------------------
# Sound

proc zap(v: Vis, f0: float32, vol = 0.1, pan = 0.0, down = true, dur = 0.07) =
  ## A laser: a short square-wave slide.
  v.audio.tone(f0, dur, vol, Waveform.Square, pan, envBlip, glideTo = if down: f0 * 0.3 else: f0 * 2.5)

# ---------------------------------------------------------------------------
# Pieces of wire

proc index(s: State, p: Pos): int = p.y * s.d.board.w + p.x

proc find(s: State, i: int): int =
  result = i
  while s.parent[result] != result: result = s.parent[result]
  var j = i
  while s.parent[j] != result: (let up = s.parent[j].int; s.parent[j] = result.int32; j = up)

proc wired(s: State, p: Pos): bool =
  ## Whether the tile shows any wire in its piece's colour.
  let m = s.cur[p]
  m != Wall and (m.single >= 0 or m.allEnds != 0)

proc wireColor(s: State, p: Pos): Color =
  let target = s.hue[s.find(s.index(p))]
  let at = s.fadeAt[p]
  if at < 0: target else: lerp(s.fadeFrom[p], target, clamp01((s.frame - at) / FadeFrames))

proc union(s: State, p, q: Pos) =
  ## Joins the pieces of `p` and `q`: the smaller one fades to the bigger one's colour.
  var (a, b) = (s.find(s.index(p)), s.find(s.index(q)))
  if a == b: return
  if s.members[a].len < s.members[b].len: swap(a, b)
  for i in s.members[b]:
    let t: Pos = (i.int mod s.d.board.w, i.int div s.d.board.w)
    if s.wired(t):
      s.fadeFrom[t] = s.wireColor(t)
      if s.fadeAt[t] < 0: s.fading.add t
      s.fadeAt[t] = s.frame.int32
  s.parent[b] = a.int32
  s.members[a].add s.members[b]
  s.members[b] = @[]
  if s.hasWire[a] and s.hasWire[b]: dec s.pieces
  s.hasWire[a] = s.hasWire[a] or s.hasWire[b]

proc connect(s: State, p: Pos, was, now: uint8) =
  ## The tile's new certain connections join pieces.
  let fresh = now.allEnds and not (if was == Wall: 0 else: was.allEnds)
  if now == Wall: return
  let r = s.find(s.index(p))
  if s.wired(p) and not s.hasWire[r]: (s.hasWire[r] = true; inc s.pieces)
  for k in 0 ..< 4:
    if (fresh and (1 shl k)) != 0 and p + Dirs4[k] in s.cur: s.union(p, p + Dirs4[k])

proc set(s: State, p: Pos, m: uint8) =
  s.cur[p] = m
  s.dirty.add p

# ---------------------------------------------------------------------------
# Setup

proc init*(v: Vis): State =
  let d = parse(v.input)
  var e = d
  let p1 = e.part1              # chained, as the runner does
  let p2 = e.part2
  let w = d.board.w
  let n = w * d.board.h
  result = State(d: d, cur: d.board, lit: newGrid[bool](w, d.board.h), isTrial: newGrid[bool](w, d.board.h),
                 expected1: p1, expected2: p2, got1: -1, got2: -1, lastZap: -100,
                 fadeAt: newGrid[int32](w, d.board.h, -1), fadeFrom: newGrid[Color](w, d.board.h),
                 ringAt: newGrid[int32](w, d.board.h, -1))
  let s = result
  s.parent = toSeq(0'i32 ..< n.int32)
  s.members = newSeq[seq[int32]](n)
  s.hasWire = newSeq[bool](n)
  for i in 0 ..< n:
    s.members[i] = @[i.int32]
    s.hue.add pieceHue(i)
  for p, m in d.board:
    if m != Wall: s.connect(p, Wall, m)
  var dd = d
  dd.stabilize(s.phases.addr)
  dd.deduced = true
  (s.strips, s.bands) = split(d.board.h)
  s.names = if s.phases.len == 3: @["padding", "4 threads", "settle"] else: @["deduce"]
  var solver = initSolver(dd)
  s.areas = solver.areas
  s.status = newSeq[Status](s.areas.len)
  s.waited = newSeq[bool](s.areas.len)
  var log: seq[SearchEvent]
  solver.log = log.addr
  doAssert solver.solveByAreas()
  for ev in log:
    case ev.kind
    of Area: s.attempts.add Attempt(area: ev.depth, pass: ev.was.int)
    of Global: s.attempts.add Attempt(area: -1, pass: ev.was.int + 1)
    else: s.attempts[^1].events.add ev
  s.loop = traceLoop(solver.d.board)
  s.view = fitGrid(d.board.w, d.board.h, Rectangle(x: 30, y: 22, width: 1100, height: 1036), gap = 0, margin = 18)
  # the areas' outlines: tile edges with a tile of another area (or none) on the other side
  var areaOf = newGrid[int32](w, d.board.h, -1)
  for a, area in s.areas:
    for p in area: areaOf[p] = a.int32
  for a, area in s.areas:
    var segs: seq[(Vector2, Vector2)]
    for p in area:
      let (x, y) = (p.x.float32, p.y.float32)
      let corners = [Vector2(x: x, y: y), Vector2(x: x + 1, y: y), Vector2(x: x + 1, y: y + 1), Vector2(x: x, y: y + 1)]
      for k in 0 ..< 4:
        if areaOf.get(p + Dirs4[k], -1) != a: segs.add (corners[k], corners[(k + 1) mod 4])
    s.edges.add segs
  # pacing of part 2: pass 1 in four lanes, each area 8× slower than it would be alone (at least 32
  # frames), speeding up over the pass; later passes one at a time, slowly. An attempt touching a tile
  # that a running one touches waits for it.
  var k1 = 0
  for att in s.attempts:
    if att.pass == 1 and att.area >= 0: inc k1
  s.lanes = if k1 >= 8: 4 else: 1
  var free = newSeq[float32](s.lanes)
  var owner = newGrid[int32](w, d.board.h, -1)
  var at, prevStart, passEnd = 0'f32
  var first = 0
  var lastPass = 1
  for k, att in s.attempts.mpairs:
    if att.pass != lastPass:
      at = passEnd + v.seconds(1).float32
      for x in free.mitems: x = at
      lastPass = att.pass
    let alone = max(2'f32, 36 / (1 + first.float32 / 12.5))
    if att.pass == 1 and s.lanes > 1:
      att.lane = 0
      for j in 1 ..< s.lanes:
        if free[j] < free[att.lane]: att.lane = j
      att.frames = max(32'f32, 8 * alone)
    else:
      att.lane = 0
      att.frames = (if att.area < 0: v.seconds(6).float32
                    elif att.pass > 2: v.seconds(2.5).float32
                    elif att.pass > 1: v.seconds(1.4).float32
                    else: alone)
    if att.pass == 1: inc first
    var touched: seq[Pos]
    if att.area >= 0: touched = s.areas[att.area]
    for ev in att.events: touched.add ev.p
    var start = max(free[att.lane], prevStart)
    for p in touched:
      let o = owner[p]
      if o >= 0: start = max(start, s.attempts[o].start + s.attempts[o].frames)
    att.start = start
    for p in touched: owner[p] = k.int32
    prevStart = start
    free[att.lane] = start + att.frames
    passEnd = max(passEnd, free[att.lane])
  at = passEnd
  let px = s.view.pitch
  s.pcb = newCanvas(int(px * d.board.w.float32), int(px * d.board.h.float32), Mask)
  for p, _ in d.board: s.dirty.add p
  for i, phase in s.phases:
    var n = 0
    for lane in phase: n = max(n, lane.len)
    let secs = if s.phases.len == 1: 6.0 elif i == 1: 16.0 else: 4.0
    s.tl.scene(s.names[i], v.seconds(min(secs, 1.5 + n / 10)))
  s.tl.scene("areas", int(at) + v.seconds(1.5))
  s.tl.scene("power", v.seconds(12))
  # circuitry music in D minor: filtered saw bass, a square arpeggio with echo, light drums
  v.audio.musicVolume = 0.4
  v.audio.music(
    "t112 @wave(saw) @lpf(220, 900, 3) v8 o2 l8 [d d > d < d d d > d < d  b- b- > b- < b- b- b- > b- < b-" &
      "  f f > f < f f f > f < f  c c > c < c c c > c < c]",
    "t112 @wave(square) @duty(25) @delay(0.268, 0.35) v3 o4 l16 [[d f a > d < a f d f]2  [< b- > d f b- f d < b- > d]2" &
      "  [f a > c f c < a f a]2  [c e g > c < g e c e]2]",
    "t112 @vol(0.55) l8 [k h h h s h h h k h k h s h h x]2")

# ---------------------------------------------------------------------------
# The board

proc wire(c: Vector2, e: int, half, thick: float32, color: Color) =
  ## Traces from the centre `c` to the edges in directions `e`; a corner gets
  ## the 45° chamfer of a real PCB trace.
  var ks: seq[int]
  for k in 0 ..< 4:
    if (e and (1 shl k)) != 0: ks.add k
  if ks.len == 2 and e != 0b0101 and e != 0b1010:
    let r = half * 0.42
    let (a, b) = (Dir[ks[0]], Dir[ks[1]])
    let (a1, b1) = (c + a * r, c + b * r)
    drawLine(c + a * half, a1, thick, color)
    drawLine(a1, b1, thick, color)
    drawLine(b1, c + b * half, thick, color)
    if thick >= 3:
      drawCircle(a1, thick / 2, color)
      drawCircle(b1, thick / 2, color)
  elif ks.len == 2:
    drawLine(c + Dir[ks[0]] * half, c + Dir[ks[1]] * half, thick, color)
  else:
    for k in ks: drawLine(c, c + Dir[k] * half, thick, color)

proc tile(s: State, p: Pos, r: Rectangle) =
  ## One tile, background included, into `r`.
  let px = r.width
  let c = Vector2(x: r.x + px / 2, y: r.y + px / 2)
  let half = px / 2
  let thick = clamp(px * 0.3, 1.6'f32, 4 + px * 0.12)
  drawRectangle(r, Mask)
  let m = s.cur[p]
  if m == Wall:
    if s.d.given[p]:
      drawRectangle(r, Body)
      if px >= 12: drawRectangleLines(Rectangle(x: r.x + 2, y: r.y + 2, width: px - 4, height: px - 4), 1, rgb(0x2a2f34))
    else:                       # emptied: a contradiction, about to be taken back
      drawLine(c - Vector2(x: half, y: half) * 0.7, c + Vector2(x: half, y: half) * 0.7, thick, theme.bad)
      drawLine(c - Vector2(x: half, y: -half) * 0.7, c + Vector2(x: half, y: -half) * 0.7, thick, theme.bad)
    return
  let trial = s.isTrial[p]
  var col = if s.lit[p]: Power elif trial: Trial else: s.wireColor(p)
  if not s.lit[p] and not trial and not s.d.given[p]: col = lerp(col, White, 0.35)   # a repair
  let sh = m.single
  if sh >= 0:
    wire(c, ends(sh), half, thick, col)
    return
  var maybe = 0
  for k in 0 ..< 6:
    if (m and (1'u8 shl k)) != 0: maybe = maybe or ends(k)
  let sure = m.allEnds
  wire(c, maybe and not sure, half, max(1'f32, px * 0.12), withAlpha(Tin, if px > 16: 0.1 else: 0.16))
  wire(c, sure, half, thick * 0.8, withAlpha(col, 0.8))
  drawCircle(c, max(0.8'f32, px * 0.1), withAlpha(Tin, 0.4))

proc drawBoard(s: State, v: Vis) =
  s.frame = v.frame
  var keep = 0
  for p in s.fading:
    s.dirty.add p
    if s.frame - s.fadeAt[p] >= FadeFrames: s.fadeAt[p] = -1
    elif s.fadeAt[p] >= 0: (s.fading[keep] = p; inc keep)
  s.fading.setLen keep
  if s.dirty.len > 0:
    let px = s.view.pitch
    s.pcb.draw:
      for p in s.dirty:
        s.tile(p, Rectangle(x: p.x.float32 * px, y: p.y.float32 * px, width: px, height: px))
    s.dirty.setLen 0
  let b = s.view.bounds
  let edge = Rectangle(x: b.x - 18, y: b.y - 18, width: b.width + 36, height: b.height + 36)
  drawRectangleRounded(edge, 0.025, 8, MaskEdge)
  drawRectangleRoundedLines(edge, 0.025, 8, 2, rgb(0x1d6b43))
  for (x, y) in [(edge.x + 9, edge.y + 9), (edge.x + edge.width - 9, edge.y + 9),
                 (edge.x + 9, edge.y + edge.height - 9), (edge.x + edge.width - 9, edge.y + edge.height - 9)]:
    drawCircle(Vector2(x: x, y: y), 5, rgb(0xb8bcc2))
    drawCircle(Vector2(x: x, y: y), 2.5, theme.bg)
  s.pcb.blit(s.view.origin)
  text("AOC 2026 · DAY 09 · PEACEFUL PARLOR · REV 9", Vector2(x: edge.x + 24, y: edge.y + edge.height - 2),
       13, withAlpha(Silk, 0.8), BottomLeft)

# ---------------------------------------------------------------------------
# Views: the board on the left, zoom windows on the right

type Lens = object
  ## Tile coordinates to the screen: the board, or a zoom window.
  origin: Vector2               # where tile coordinate (0, 0) is
  px: float32

func lens(s: State): Lens = Lens(origin: s.view.origin, px: s.view.pitch)
func lens(z: Zoom): Lens =
  Lens(origin: Vector2(x: z.rect.x + z.rect.width / 2 - z.cam.x * z.px, y: z.rect.y + z.rect.height / 2 - z.cam.y * z.px),
       px: z.px)
func at(l: Lens, t: Vector2): Vector2 = l.origin + t * l.px
func cell(l: Lens, p: Pos): Rectangle =
  Rectangle(x: l.origin.x + p.x.float32 * l.px, y: l.origin.y + p.y.float32 * l.px, width: l.px, height: l.px)

proc place(s: State, z: var Zoom, target: Vector2, px: float32, k = 1'f32) =
  ## Moves the window towards `target` (by `k` of the way), keeping it on the board.
  z.px += (px - z.px) * k
  let half = Vector2(x: z.rect.width / z.px / 2, y: z.rect.height / z.px / 2)
  var t = target
  let (w, h) = (s.d.board.w.float32, s.d.board.h.float32)
  t.x = if 2 * half.x >= w: w / 2 else: clamp(t.x, half.x, w - half.x)
  t.y = if 2 * half.y >= h: h / 2 else: clamp(t.y, half.y, h - half.y)
  z.cam = z.cam + (t - z.cam) * k

proc drawFlashes(s: State, v: Vis, l: Lens, grow: float32) =
  for f in s.flashes:
    let a = 1 - (v.frame - f.at) / f.frames
    if a <= 0: continue
    let r = l.cell(f.p)
    drawRectangle(Rectangle(x: r.x - grow, y: r.y - grow, width: r.width + 2 * grow, height: r.height + 2 * grow),
                  withAlpha(f.color, 0.55 * a * a))

proc drawRings(s: State, v: Vis, l: Lens, fade = 1'f32) =
  let big = l.px >= 14
  for (p, at) in s.rings:
    let age = clamp01((v.frame - at) / v.seconds(5))
    let r = (if big: l.px * 0.42 else: max(4'f32, l.px * 0.8)) * (1 + (if big: 0.25 else: 1.4) * (1 - age) ^ 4)
    let w = if big: max(2'f32, l.px * 0.07) else: max(1.3'f32, s.glow * 0.22)
    let c = l.at(middle(p))
    drawRing(c, r - w - 1, r + 1, 0, 360, 24, withAlpha(Body, 0.6 * fade))
    drawRing(c, r - w, r, 0, 360, 24, withAlpha(gradient(age, Heat), (0.95 - 0.2 * age) * fade))

proc drawAreas(s: State, l: Lens) =
  ## Areas still open: untried faint, waiting amber, the ones being searched in gold.
  for a, area in s.areas:
    let fill = case s.status[a]
      of Untried: withAlpha(Tin, 0.07)
      of Choice: withAlpha(Waiting, 0.22)
      else: Blank
    if fill.a == 0: continue
    for p in area: drawRectangle(l.cell(p), fill)
  let w = if l.px >= 14: 3'f32 else: 1'f32
  for a, segs in s.edges:
    let c = case s.status[a]
      of Untried: withAlpha(Tin, 0.45)
      of Choice: Waiting
      of Tried: withAlpha(Tin, 0.5)
      of Fixed, Active: Blank
    if c.a == 0: continue
    for (p, q) in segs: drawLine(l.at(p), l.at(q), if s.status[a] == Choice: w * 2.5 else: w, c)
  for a, segs in s.edges:
    if s.status[a] == Active:
      for (p, q) in segs: drawLine(l.at(p), l.at(q), w * 1.6, theme.gold)

proc drawZoom(s: State, v: Vis, z: Zoom, overlay: proc(l: Lens)) =
  ## The tiles under the window, drawn at its pitch, then `overlay`.
  drawRectangle(Rectangle(x: z.rect.x - 4, y: z.rect.y - 4, width: z.rect.width + 8, height: z.rect.height + 8),
                withAlpha(z.color, 0.25))
  drawRectangle(z.rect, MaskEdge)
  let l = z.lens
  beginScissorMode(z.rect.x.int32, z.rect.y.int32, z.rect.width.int32, z.rect.height.int32)
  let x0 = max(0, int(floor(z.cam.x - z.rect.width / z.px / 2)))
  let x1 = min(s.d.board.w - 1, int(ceil(z.cam.x + z.rect.width / z.px / 2)))
  let y0 = max(0, int(floor(z.cam.y - z.rect.height / z.px / 2)))
  let y1 = min(s.d.board.h - 1, int(ceil(z.cam.y + z.rect.height / z.px / 2)))
  for y in y0 .. y1:
    for x in x0 .. x1: s.tile((x, y), l.cell((x, y)))
  s.drawFlashes(v, l, z.px * 0.15)
  overlay(l)
  endScissorMode()
  drawRectangleLines(z.rect, 2, z.color)
  # where it is on the board
  let m = s.lens
  let a = m.at(z.cam - Vector2(x: z.rect.width / z.px / 2, y: z.rect.height / z.px / 2))
  let b = m.at(z.cam + Vector2(x: z.rect.width / z.px / 2, y: z.rect.height / z.px / 2))
  drawRectangleLines(Rectangle(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), 2, z.color)

proc flash(s: State, p: Pos, v: Vis, frames: int, color: Color) = s.flashes.add (p, v.frame, frames, color)

proc dropFlashes(s: State, v: Vis) =
  var keep = 0
  for f in s.flashes:
    if v.frame - f.at < f.frames: (s.flashes[keep] = f; inc keep)
  s.flashes.setLen keep

proc doing(s: State, v: Vis): string =
  ## What's happening now, in one line.
  let (scene, _, _) = s.tl.at(v.frame)
  if scene < s.phases.len:
    if s.phases.len == 1: return "Part 1 · deduce what the neighbours allow"
    return ["Part 1 · deduce the padding rows first", "Part 1 · deduce four strips in parallel",
            "Part 1 · settle the padding rows"][scene]
  if scene > s.phases.len: return "Power on · current around the one loop"
  let global = s.active.anyIt(s.attempts[it].area < 0)
  if global: "Part 2 · search what's left, all together"
  elif s.pass <= 1: "Part 2 · fix the areas with a single solution"
  else: "Part 2 · retry the areas that had a choice"

proc stats(s: State, v: Vis) =
  var known = 0
  for p, m in s.cur:
    if not s.d.given[p] and m.single >= 0: inc known
  var waiting = 0
  for a, st in s.status:
    if st == Choice or st == Active and s.waited[a]: inc waiting
  v.hud(TopRight, 750):
    h.title = s.doing(v)
    h.stat("repaired", $known & " / " & $s.d.given.data.countIt(not it))
    h.stat("pieces of wire", s.pieces)
    h.stat("areas fixed", $s.fixedAreas & " / " & $s.areas.len &
           (if waiting > 0: "  (" & $waiting & " waiting)" else: ""))
    h.stat("guesses", s.guesses)
    h.stat("print cost", s.printTime, theme.gold)

# ---------------------------------------------------------------------------
# Part 1

func slots(n: int): seq[Rectangle] =
  ## The zoom windows for `n` lanes: one large, or a 2 × 2 grid.
  if n <= 1: return @[Panel]
  let w = (Panel.width - 14) / 2
  let h = (Panel.height - 14) / 2
  for i in 0 ..< 4:
    result.add Rectangle(x: Panel.x + (i mod 2).float32 * (w + 14), y: Panel.y + (i div 2).float32 * (h + 14),
                         width: w, height: h)

proc deduce(s: State, v: Vis, i, f: int, t: float32) =
  let lanes = s.phases[i]
  let frames = s.tl.scenes[i].frames
  var n = 0
  for lane in lanes: n = max(n, lane.len)
  let rate = n.float32 / (0.9 * frames.float32)        # changes per frame, per lane
  if f == 0:
    s.applied = 0
    s.heads = newSeq[Pos](lanes.len)
    for h in s.heads.mitems: h = (-1, -1)
    s.every = newSeq[int](lanes.len)
    s.featured = newSeq[(Pos, int)](lanes.len)
    s.zooms = @[]
    let rects = slots(lanes.len)
    for j, lane in lanes:
      s.every[j] = max(1, int(rate * FeatureFrames))
      s.featured[j] = ((-1, -1), -1000)
      var z = Zoom(rect: rects[min(j, rects.high)], px: (if lanes.len <= 1: 44 else: 30), color: s.laneColor(i, j))
      if lane.len > 0: s.place(z, middle(lane[min(lane.high, s.every[j] - 1)].p), z.px)
      s.zooms.add z
  s.frame = v.frame
  let tf = n.float32 * clamp01(t / 0.9)
  let target = int(ceil(tf))
  for j, lane in lanes:
    for k in s.applied ..< min(target, lane.len):
      let c = lane[k]
      s.set(c.p, c.now)
      s.connect(c.p, c.was, c.now)
      s.flash(c.p, v, 22, s.laneColor(i, j))
      s.heads[j] = c.p
      if (k + 1) mod s.every[j] == 0:
        s.featured[j] = (c.p, v.frame)
        v.zap(midiFreq(mapNote(c.p.x.float, 0, s.d.board.w.float, 2, MinorPentatonic, 74 + 3 * j).float), 0.07,
              pan = panX(s.view.center(c.p).x, v.width))
    # the window glides from the last repair it showed to the next one, and waits there
    if lane.len > 0:
      let e = s.every[j]
      let prev = (min(int(tf), lane.len) div e) * e - 1
      let next = min(lane.high, prev + e)
      let u = easeInOutSine(clamp01(((tf - prev.float32 - 1) / e.float32 - 0.35) / 0.5))
      let a = if prev >= 0: middle(lane[prev].p) else: middle(lane[next].p)
      s.place(s.zooms[j], a + (middle(lane[next].p) - a) * u, s.zooms[j].px)
  s.applied = max(s.applied, target)
  if i == s.phases.high and s.applied >= n and s.got1 < 0:
    s.got1 = s.printTime
    v.audio.chord([62, 65, 69], 0.6, 0.12)
  s.drawBoard(v)
  # the split: strips tinted in their thread's colour, padding in yellow
  let b = s.view.bounds
  let px = s.view.pitch
  if s.phases.len == 3:
    for j, rows in s.strips:
      let r = Rectangle(x: b.x, y: b.y + rows.a.float32 * px, width: b.width, height: rows.len.float32 * px)
      let c = idColor(j, 0.55, 1.0)
      if i == 1: drawRectangle(r, withAlpha(c, 0.07))
      text("T" & $(j + 1), Vector2(x: b.x + b.width + 26, y: r.y + r.height / 2), 18,
           withAlpha(c, if i == 1: 1.0 else: 0.4), Left)
    for rows in s.bands:
      let r = Rectangle(x: b.x, y: b.y + rows.a.float32 * px, width: b.width, height: rows.len.float32 * px)
      drawRectangle(r, withAlpha(Pad, if i == 1: 0.06 else: 0.16))
      drawRectangleLines(r, 1, withAlpha(Pad, if i == 1: 0.3 else: 0.7))
  s.drawFlashes(v, s.lens, max(2'f32, s.glow * 0.35))
  for j, h in s.heads:
    if h.x < 0: continue
    let c = s.view.center(h)
    drawCircle(c, max(7'f32, s.glow * 2.2), withAlpha(s.laneColor(i, j), 0.3))
    drawCircle(c, max(4'f32, s.glow * 1.1), withAlpha(s.laneColor(i, j), 0.8))
    drawCircle(c, max(2'f32, s.glow * 0.5), White)
  for j, z in s.zooms:
    let (fp, fat) = s.featured[j]
    let col = z.color
    s.drawZoom(v, z, proc(l: Lens) =
      let age = (v.frame - fat) / 48
      if fp.x >= 0 and age < 1:
        let c = l.at(middle(fp))
        let a = 1 - age
        drawCircle(c, l.px * 1.1, withAlpha(col, 0.22 * a))
        let r = l.px * (0.6 + 1.1 * easeOutCubic(age))
        let w = max(3'f32, l.px * 0.14)
        drawRing(c, r - w - 1.5, r + 1.5, 0, 360, 40, withAlpha(Body, 0.5 * a))
        drawRing(c, r - w, r, 0, 360, 40, withAlpha(lerp(White, col, age), a))
        drawRectangleLines(l.cell(fp), 2.5, withAlpha(White, a)))
  s.dropFlashes(v)

# ---------------------------------------------------------------------------
# Part 2

proc trial(s: State, k: int, p: Pos) =
  if not s.isTrial[p]: (s.isTrial[p] = true; s.attempts[k].trial.add p)

proc play(s: State, v: Vis, k: int, ev: SearchEvent) =
  let pan = panX(s.view.center(ev.p).x, v.width)
  case ev.kind
  of Guess:
    inc s.guesses
    if s.ringAt[ev.p] >= 0: s.rings[s.ringAt[ev.p]] = (ev.p, v.frame)
    else: (s.ringAt[ev.p] = s.rings.len.int32; s.rings.add (ev.p, v.frame))
    s.set(ev.p, ev.now)
    s.trial(k, ev.p)
    if v.frame - s.lastZap >= 4:
      v.zap(midiFreq(mapNote(ev.p.y.float, 0, s.d.board.h.float, 2, MinorPentatonic, 74).float), 0.06, pan)
      s.lastZap = v.frame
  of Narrow, Restore:
    s.set(ev.p, ev.now)
    s.trial(k, ev.p)
  of Conflict:
    inc s.conflicts
    s.flash(ev.p, v, 45, theme.bad)
    v.audio.tone(200, 0.06, 0.08, Waveform.Noise, pan, envBlip)
  of Fixed:
    s.set(ev.p, ev.now)
    s.connect(ev.p, ev.was, ev.now)
    s.flash(ev.p, v, 24, White)
  of Choice, Area, Global: discard

proc finish(s: State, v: Vis, k: int) =
  ## The attempt is over: its trial tiles are back to normal, its area fixed or waiting.
  for p in s.attempts[k].trial:
    s.isTrial[p] = false
    s.dirty.add p
  s.attempts[k].trial.setLen 0
  let att = s.attempts[k]
  if att.area < 0:                # the global search: what's on the board now is the solution
    for p, m in s.cur:
      if m != Wall: s.connect(p, Wall, m)
    return
  let p = s.areas[att.area][0]
  if att.events.anyIt(it.kind == Fixed):
    s.status[att.area] = Fixed
    inc s.fixedAreas
    if v.frame - s.lastZap >= 4:
      v.zap(midiFreq(mapNote(p.y.float, 0, s.d.board.h.float, 2, MinorPentatonic, 50).float), 0.09,
            panX(s.view.center(p).x, v.width), down = false, dur = 0.1)
      s.lastZap = v.frame
  else:
    s.status[att.area] = Choice
    s.waited[att.area] = true
    v.zap(110, 0.1, panX(s.view.center(p).x, v.width), dur = 0.2)

proc frameArea(s: State, att: Attempt, win: Rectangle): (Vector2, float32) =
  ## Where a window looks for an attempt, and at what pitch.
  let span = min(win.width, win.height)
  if att.area < 0:
    let (w, h) = (s.d.board.w.float32, s.d.board.h.float32)
    return (Vector2(x: w / 2, y: h / 2), clamp(span / max(w, h), 4, 60))
  var lo = Vector2(x: 1e9, y: 1e9)
  var hi = Vector2(x: -1e9, y: -1e9)
  for p in s.areas[att.area]:
    lo = Vector2(x: min(lo.x, p.x.float32), y: min(lo.y, p.y.float32))
    hi = Vector2(x: max(hi.x, p.x.float32 + 1), y: max(hi.y, p.y.float32 + 1))
  let size = max(hi.x - lo.x, hi.y - lo.y) + 6
  ((lo + hi) * 0.5, clamp(span / size, 20, 56))

proc target(s: State, lane: int, f: int): int =
  ## The attempt a lane's window should look at: the first on that lane still
  ## running a few frames from now (it trails a little behind its target).
  result = -1
  for k in s.active:
    let a = s.attempts[k]
    if a.lane == lane and a.start + a.frames > f.float32 + 8: return k
  for k in s.next .. s.attempts.high:
    if s.attempts[k].lane == lane: return k

proc areas(s: State, v: Vis, f: int) =
  s.frame = v.frame
  while s.next < s.attempts.len and s.attempts[s.next].start <= f.float32:
    let k = s.next
    inc s.next
    s.active.add k
    s.pass = s.attempts[k].pass
    if s.attempts[k].area >= 0: s.status[s.attempts[k].area] = Active
  var keep: seq[int]
  for k in s.active:
    let att = s.attempts[k]
    # events spread over the first three quarters of its time
    let due = if att.events.len == 0: 0 else: int(ceil(att.events.len.float32 *
                clamp01((f.float32 - att.start) / max(1'f32, 0.75 * att.frames))))
    while s.attempts[k].played < min(due, att.events.len):
      s.play(v, k, att.events[s.attempts[k].played])
      inc s.attempts[k].played
    if f.float32 >= att.start + att.frames * 0.8 and s.attempts[k].played == att.events.len: s.finish(v, k)
    else: keep.add k
  s.active = keep
  if s.next == s.attempts.len and s.active.len == 0 and s.got2 < 0:
    s.got2 = s.printTime
    v.audio.chord([62, 69, 74, 77], 0.7, 0.12)
  # the windows: one per lane while pass 1 runs in lanes, then one large one
  let upcoming = if s.active.len > 0: s.attempts[s.active[0]] elif s.next < s.attempts.len: s.attempts[s.next]
                 else: s.attempts[^1]
  let lanes = if upcoming.pass == 1: s.lanes else: 1
  if s.zooms.len != lanes or f == 0:
    let rects = slots(lanes)
    s.zooms = @[]
    for j in 0 ..< lanes:
      s.zooms.add Zoom(rect: rects[j], px: 30, color: if lanes > 1: idColor(j, 0.55, 1.0) else: Tin)
    for j in 0 ..< lanes:
      let k = s.target(j, f)
      if k >= 0:
        let (c, px) = s.frameArea(s.attempts[k], s.zooms[j].rect)
        s.place(s.zooms[j], c, px)
  for j in 0 ..< lanes:
    let k = s.target(j, f)
    if k >= 0:
      let (c, px) = s.frameArea(s.attempts[k], s.zooms[j].rect)
      s.place(s.zooms[j], c, px, 0.12)
  if lanes == 1: s.zooms[0].color = if s.pass > 1: Waiting else: Tin
  s.drawBoard(v)
  s.drawAreas(s.lens)
  s.drawFlashes(v, s.lens, max(2'f32, s.glow * 0.35))
  s.drawRings(v, s.lens)
  for z in s.zooms:
    s.drawZoom(v, z, proc(l: Lens) =
      s.drawAreas(l)
      s.drawRings(v, l))
  s.dropFlashes(v)

proc power(s: State, v: Vis, f: int, t: float32) =
  s.frame = v.frame
  if f == 0:
    v.audio.sweep(110, 660, 8, 0.1)
    s.zooms = @[Zoom(rect: Panel, px: 26, color: Power)]
    if s.loop.len > 0: s.place(s.zooms[0], middle(s.loop[0]), 26)
  let target = int(s.loop.len.float32 * easeInOutSine(clamp01(t / 0.85)))
  while s.powered < target:
    let p = s.loop[s.powered]
    s.lit[p] = true
    s.dirty.add p
    inc s.powered
  if s.powered == s.loop.len and f == int(0.85 * s.tl.scenes[^1].frames.float32) + 1:
    v.audio.chord([62, 69, 74, 77], 1.6, 0.14)
  if s.powered > 0: s.place(s.zooms[0], middle(s.loop[s.powered - 1]), 26, 0.12)
  s.drawBoard(v)
  s.drawRings(v, s.lens, 1 - clamp01(t * 3))
  let trail = proc(l: Lens) =
    if s.powered in 1 ..< s.loop.len:
      for k in max(0, s.powered - 40) ..< s.powered:
        let a = (k - s.powered + 40) / 40
        drawCircle(l.at(middle(s.loop[k])), max(2'f32, min(l.px, 30) * 0.3) * a, withAlpha(White, 0.5 * a))
      drawCircle(l.at(middle(s.loop[s.powered - 1])), max(5'f32, min(l.px, 30) * 0.6), withAlpha(Power, 0.6))
  trail(s.lens)
  s.drawZoom(v, s.zooms[0], trail)

proc step*(s: State, v: Vis): bool =
  let (scene, f, t) = s.tl.at(v.frame)
  if scene < s.phases.len: s.deduce(v, scene, f, t)
  elif scene == s.phases.len: s.areas(v, f)
  else: s.power(v, f, t)
  s.stats(v)
  s.tl.done(v.frame)
