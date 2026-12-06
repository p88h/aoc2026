## Day 6 visualisation: `nimble vis 6` (add `sample` for the example input)
##
## The wiring starts as a hairball: every light at a random spot, every wire
## drawn; lights 1, 2, 3 (red, green, blue) and the arrows 1→2, 1→3 are marked
## throughout, and the "orientation pattern" panel compares those arrows with
## what the rules want. The four lights with only two wires are the corners
## (yellow). The walk along the border from one corner to the next becomes row
## 0, then the BFS pulls each further row into place under its parent – the
## grid untangles (replayed row by row from the solution's `layout`). The middle
## light is part 1. Then the grid turns left three times, flips, and turns left
## three more times, until the arrows match (checked by the solution's `fits`);
## light 2026's coordinates in that frame are part 2.

import std/math, vislib, day06

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.EGA)

const
  borderFrames = 5              # per light of the border walk
  rowFrames = 15                # per BFS row
  flight = 45                   # frames a light takes to land
  turnFrames = 70               # one rotation or flip
  holdFrames = 55               # looking at an orientation
  ruleColors = [rgb(0xff5555), rgb(0x55ff55), rgb(0x5555ff)]
  # the rows (EGA colours): blue to cyan to green to yellow to orange, nine steps
  ramp = [0x5500ff, 0x0055ff, 0x00aaff, 0x00ffff, 0x00ffaa, 0x00ff00, 0xaaff00, 0xffff00, 0xffaa00]
  # this day's 16 of the EGA's 64: black, grey, white, R/G/B for lights 1-3,
  # yellow for the corners and the nine for the rows
  egaDay = [0x000000, 0x555555, 0xffffff, 0xff5555, 0x55ff55, 0x5555ff, 0xffff55,
            0x5500ff, 0x0055ff, 0x00aaff, 0x00ffff, 0x00ffaa, 0x00ff00, 0xaaff00, 0xffff00, 0xffaa00]

type
  Orientation = tuple[k: int, mirror: bool]   ## quarter turns (clockwise), after an optional mirror

  State = ref object
    d: Data
    l: Layout
    side, mid: int
    corners: seq[int]
    c0, first: int
    order: seq[int]             # lights by grid position, row by row
    start: seq[int]             # frame each light starts flying, by light ID
    tangled: seq[Vector2]       # where it starts, by light ID
    pos: seq[Vector2]           # where it is this frame, by light ID
    area: Rectangle             # the square the grid lives in
    pitch: float32              # grid spacing, a whole number of look pixels
    gc: Vector2                 # grid centre, so that cells sit on look pixel centres
    px: float32                 # the look's pixel size (1 when not pixelated)
    rowCols: seq[Color]         # colour of each row, snapped to the look's palette if it has one
    rc: array[3, Color]         # colours of lights 1, 2, 3, likewise
    center: int                 # the middle light, as the replay found it (-1: not yet)
    centerAt: int
    # scenes
    tCorners, tBorder, tRows, tRules, tTurn, tEnd: int
    tours: seq[Orientation]     # orientations visited: 3 left turns, a flip, 3 more left turns
    tees: seq[int]              # the solution's transform index for each
    turns: seq[float32]         # quarter turns (clockwise) at each stop, unwrapped
    haveRules: bool             # lights 1, 2, 3 exist
    fitted: int                 # index into tours of the first fit (-1: none)
    answers: (int, string)
    visP2: string
    fx: Effects
    lastLanded: int

const tour: array[8, (int, bool)] =   ## (clockwise quarter turns, mirrored) at each stop
  [(0, false), (-1, false), (-2, false), (-3, false), (-3, true), (-4, true), (-5, true), (-6, true)]

func oriented(o: Orientation, side, x, y: int): (int, int) =
  ## Grid coordinates after mirroring x (if `o.mirror`) and `o.k` clockwise
  ## quarter turns (screen y points down).
  var (x, y) = (x, y)
  if o.mirror: x = side - 1 - x
  for _ in 0 ..< o.k: (x, y) = (side - 1 - y, x)
  (x, y)

proc solutionT(side: int, o: Orientation): int =
  ## The solution's transform index doing the same as `o`, found with its own
  ## `fits`: three probe lights at (0,0), (1,0), (0,1) and "rules" putting them
  ## where `o` does – the two differences pin the symmetry down.
  let probe = Layout(side: side, x: @[0, 1, 0], y: @[0, 0, 1])
  var want: seq[Rule]
  for id in 0 .. 2:
    let (x, y) = oriented(o, side, probe.x[id], probe.y[id])
    want.add (id, x, y)
  for t in 0 ..< 8:
    if probe.fits(t, want): return t
  -1

func nearest(c: Color, pal: openArray[Color]): Color =
  ## The palette colour closest to `c` (plain RGB distance).
  var best = high(int)
  for p in pal:
    let d = (int(c.r) - int(p.r)) ^ 2 + (int(c.g) - int(p.g)) ^ 2 + (int(c.b) - int(p.b)) ^ 2
    if d < best: (best, result) = (d, p)

proc align(s: State, v: Vis) =
  ## Grid spacing and centre for the current look: a pixel look (EGA's blocks
  ## are 3 px) gets a pitch of whole blocks and cells on block centres, so the
  ## wires don't beat against the blocks (moiré).
  s.px = max(1'f32, pixelOf(v.look))
  s.pitch = floor(s.area.width / float32(s.side + 1) / s.px) * s.px
  let c = float32(s.side - 1) / 2
  let x0 = s.area.x + s.area.width / 2 - c * s.pitch    # the first cell, snapped
  let y0 = s.area.y + s.area.height / 2 - c * s.pitch
  s.gc = Vector2(x: floor(x0 / s.px) * s.px + s.px / 2 + c * s.pitch,
                 y: floor(y0 / s.px) * s.px + s.px / 2 + c * s.pitch)
  # rows in solid palette colours: dithered dots this small just fall apart
  let pal = looks[v.look].palette
  s.rowCols.setLen(s.side)
  for y in 0 ..< s.side:
    let t = float32(y) / float32(max(1, s.side - 1))
    s.rowCols[y] =
      if pal.len > 0: rgb(uint32(ramp[y * ramp.len div s.side])).nearest(pal)
      else: viridis(0.15 + 0.8 * t)
  for k in 0 .. 2:
    s.rc[k] = if pal.len > 0: ruleColors[k].nearest(pal) else: ruleColors[k]

proc init*(v: Vis): State =
  let d = parse(v.input)
  for c in egaDay: doAssert rgb(uint32(c)) in ega64Palette
  looks[Look.EGA].palette = @egaDay.mapIt(rgb(uint32(it)))
  result = State(d: d, side: d.side, center: -1, fitted: -1, lastLanded: -1)
  let s = result
  s.mid = s.side div 2
  s.corners = d.corners
  s.c0 = s.corners[0]
  s.first = int(d.adj[s.c0][0])
  s.l = d.layout(s.c0, s.first)
  # reverse index: the light at each grid position, row by row – row 0 in the
  # order the border walk found it, then each BFS row
  var grid = newSeqWith(s.side, newSeq[int](s.side))
  for u in 0 ..< d.deg.len:
    if s.l.y[u] >= 0: grid[s.l.y[u]][s.l.x[u]] = u
  for row in grid: s.order.add row
  # the stage: a square on the left, the panels on the right
  let sz = v.height - 60
  s.area = Rectangle(x: 40, y: 30, width: sz, height: sz)
  s.align(v)
  # timing
  s.tCorners = v.seconds(1.5)
  s.tBorder = s.tCorners + v.seconds(2)
  s.tRows = s.tBorder + s.side * borderFrames + 20
  s.tRules = s.tRows + (s.side - 1) * rowFrames + flight + 40
  s.tTurn = s.tRules + v.seconds(1)
  s.start = newSeqWith(d.deg.len, high(int))
  for u in s.order:
    let (x, y) = (s.l.x[u], s.l.y[u])
    s.start[u] =
      if y == 0: s.tBorder + x * borderFrames
      else: s.tRows + (y - 1) * rowFrames + x * rowFrames div s.side
  # tangled: uniformly scattered over the square
  s.tangled = newSeq[Vector2](d.deg.len)
  s.pos = newSeq[Vector2](d.deg.len)
  for u in 0 ..< d.deg.len:
    if d.deg[u] > 0:
      s.tangled[u] = Vector2(x: s.area.x + v.rng.rand(1.0).float32 * sz,
                             y: s.area.y + v.rng.rand(1.0).float32 * sz)
  # the orientation search: each stop checked with the solution's `fits`
  s.haveRules = rules.allIt(it.id < d.deg.len and d.deg[it.id] > 0)
  for (turns, mirror) in tour:
    let o: Orientation = (floorMod(turns, 4), mirror)
    s.tours.add o
    s.tees.add solutionT(s.side, o)
    s.turns.add float32(turns)
    if s.haveRules and s.l.fits(s.tees[^1], rules):
      s.fitted = s.tours.high
      break
  s.tEnd = s.tTurn + s.tours.len * (turnFrames + holdFrames) - turnFrames + v.seconds(3)
  # answers, from the solution
  s.answers[0] = part1(d)
  if s.fitted >= 0 and d.deg.len > 2026 and d.deg[2026] > 0:
    s.answers[1] = part2(d)
    var o = s.l
    let ori = s.tours[s.fitted]
    for u in 0 ..< o.x.len:
      if o.x[u] >= 0: (o.x[u], o.y[u]) = oriented(ori, s.side, o.x[u], o.y[u])
    let (r, c) = d.place(o, rules, 2026)
    s.visP2 = $r & "," & $c
  s.fx = initEffects()
  v.audio.chip = Chip.SID
  v.audio.musicVolume = 0.35
  v.audio.music(
    "t96 @wave(tri) v9 o2 l4 [d d a a b- b- f f g g d d a a a a]",
    "t96 @wave(sine) @delay(0.47, 0.4) v4 o5 l8 [d f a f d f a f < b- > d f d c e g e]2")

# ---- geometry ----

proc gridCenter(s: State): Vector2 = s.gc

proc turn(s: State, f: int): tuple[angle, mx: float32, i: int, t: float32, holding: bool] =
  ## The grid's rotation (radians) and x scale (-1 = mirrored) at frame `f`,
  ## which tour stop it is at or heading to, and the progress of the move.
  if f < s.tTurn: return (0'f32, 1'f32, 0, 0'f32, false)
  let step = turnFrames + holdFrames
  let j = (f - s.tTurn + turnFrames) div step    # first stop needs no move
  let local = (f - s.tTurn + turnFrames) mod step
  let i = min(j, s.tours.high)
  let o = s.tours[i]
  let prev = s.tours[max(i - 1, 0)]
  let t = if j > s.tours.high or i == 0: 1'f32 else: window(local, 0, turnFrames, easeInOutCubic)
  let k = lerp(s.turns[max(i - 1, 0)], s.turns[i], t)
  let m0 = if prev.mirror: -1'f32 else: 1'f32
  let m1 = if o.mirror: -1'f32 else: 1'f32
  (k * PI / 2, lerp(m0, m1, t), i, t, t >= 1)

proc onGrid(s: State, x, y: int, angle, mx: float32): Vector2 =
  ## Screen position of grid cell (x, y) under the current turn. Shrinks while
  ## turned off-axis so the square stays inside its area.
  let c = float32(s.side - 1) / 2
  let u = (float32(x) - c) * mx
  let w = float32(y) - c
  let shrink = 1 / (abs(cos(angle)) + abs(sin(angle)))
  let sc = s.pitch * shrink
  s.gridCenter + Vector2(x: (u * cos(angle) - w * sin(angle)) * sc,
                         y: (u * sin(angle) + w * cos(angle)) * sc)

# ---- drawing ----

proc arrow(a, b: Vector2, color: Color, thick = 3'f32, head = 16'f32) =
  let d = b - a
  let len = sqrt(d.x * d.x + d.y * d.y)
  if len < 1: return
  let dir = d / len
  let n = Vector2(x: -dir.y, y: dir.x)
  let tip = b - dir * 8
  let back = tip - dir * head
  drawLine(a, back, thick, color)
  drawTriangle(tip, back - n * (head * 0.45), back + n * (head * 0.45), color)
  drawTriangle(tip, back + n * (head * 0.45), back - n * (head * 0.45), color)

proc tag(s: string, pos: Vector2, size: int32, color: Color, anchor = TopLeft) =
  ## Text on a dark backdrop, readable over the grid.
  let sz = measure(s, size)
  let tl = anchored(pos, sz, anchor)
  drawRectangle(Rectangle(x: tl.x - 4, y: tl.y - 2, width: sz.x + 8, height: sz.y + 4), theme.bg.withAlpha(0.85))
  text(s, tl, size, color)

func rowColor(s: State, y: int): Color = s.rowCols[y]

proc drawLights(s: State, v: Vis, angle, mx: float32) =
  let f = v.frame
  var landed = 0
  for u in 0 ..< s.d.deg.len:
    if s.d.deg[u] == 0: continue
    let t = if f < s.start[u]: 0'f32 else: window(f, s.start[u], flight, easeInOutCubic)
    if t >= 1: inc landed
    s.pos[u] = lerp(s.tangled[u], s.onGrid(s.l.x[u], s.l.y[u], angle, mx), t)
  # wires: faint while tangled, solid once both ends have landed
  let tangledWire = gray(0.55, 0.10)
  let pixelated = s.px > 1
  let gridWire = if pixelated: rgb(0x555555) else: gray(0.42)   # an EGA/CGA grey: no dithering
  let wire = if pixelated: s.px else: 2'f32
  for u in 0 ..< s.d.deg.len:
    for w in s.d.neighbors(u):
      if w > u:
        let done = f >= s.start[u] + flight and f >= s.start[w] + flight
        drawLine(s.pos[u], s.pos[w], if done: wire else: 1'f32, if done: gridWire else: tangledWire)
  let r = max(clamp(s.pitch * 0.17, 2.5, 14), 2 * s.px)
  for u in 0 ..< s.d.deg.len:
    if s.d.deg[u] == 0: continue
    let c = if f < s.start[u]: gray(0.75, 0.8)
            else: lerp(White, s.rowColor(s.l.y[u]), window(f, s.start[u], flight))
    drawCircle(s.pos[u], r, c)
  # a landing tick now and then
  if landed > s.lastLanded and s.lastLanded >= 0 and f >= s.tRows:
    let y = (f - s.tRows) div rowFrames + 1
    if (f - s.tRows) mod rowFrames == 0 and y < s.side:
      v.audio.pluck(mapNote(float(y), 0, float(s.side), 2, MinorPentatonic, 50), vol = 0.12)
  s.lastLanded = landed

proc marker(p: Vector2, color: Color, size = 1'f32) =
  ## A marked light: big dot with a dark ring (control lights, corners).
  drawCircle(p, 12 * size, color)
  drawCircleLines(p, 12 * size + 3, theme.bg)

proc drawCorners(s: State, v: Vis) =
  let f = v.frame
  if f < s.tCorners: return
  for i, c in s.corners:
    let at = s.tCorners + i * 20
    if f == at:
      s.fx.pulse(s.pos[c], 60, 40, theme.gold)
      v.audio.note(76 + 3 * i, 0.15, 0.12, Triangle, pan = panX(s.pos[c].x, v.width))
    if f >= at: marker(s.pos[c], theme.gold, window(f, at, 25, easeOutBack))

proc drawWalk(s: State, v: Vis) =
  ## Sound for the border walk, and the walked path while it's being laid.
  let f = v.frame
  if f >= s.tBorder and f < s.tRows and (f - s.tBorder) mod borderFrames == 0:
    let i = (f - s.tBorder) div borderFrames
    if i < s.side:
      v.audio.pluck(scaleNote(i mod 15, Pentatonic, 60), vol = 0.12, pan = float32(i) / float32(s.side) - 0.5)

proc drawCenter(s: State, v: Vis) =
  let f = v.frame
  if s.center < 0:
    for u in s.order:
      if s.l.y[u] == s.mid and s.l.x[u] == s.mid and f >= s.start[u] + flight:
        s.center = u
        s.centerAt = f
        s.fx.pulse(s.pos[u], 80, 50, theme.gold)
        v.audio.chord([62, 69, 74, 78], 0.8, 0.1)
  if s.center >= 0 and f < s.tRules + v.seconds(1):
    let p = s.pos[s.center]
    drawCircleLines(p, 14 + 3 * pulse(f, 30), theme.gold)
    tag("middle: " & $s.center, p + Vector2(x: 20, y: -30), 24, theme.gold)

proc rulePoint(s: State, id: int): Vector2 = s.pos[id]

proc drawRules(s: State, v: Vis) =
  let f = v.frame
  if not s.haveRules: return
  let p1 = s.rulePoint(rules[0].id)
  let alpha = 0.9 - 0.6 * window(f, s.tEnd - v.seconds(3), 30)
  for k in 1 .. 2:
    arrow(p1, s.rulePoint(rules[k].id), s.rc[k].withAlpha(alpha), max(4, 2 * s.px), max(16, 6 * s.px))
  for k, r in rules:
    let p = s.rulePoint(r.id)
    marker(p, s.rc[k])
    tag($r.id, p + Vector2(x: 14, y: -26), 26, s.rc[k])

proc pattern(s: State, rect: Rectangle, title: string, d12, d13: Vector2, color: Color, scale: float32) =
  ## Lights 1, 2, 3 at the given offsets from light 1, centred in `rect`.
  panel(rect, title, color, 22)
  let lo = Vector2(x: min(0, min(d12.x, d13.x)), y: min(0, min(d12.y, d13.y)))
  let hi = Vector2(x: max(0, max(d12.x, d13.x)), y: max(0, max(d12.y, d13.y)))
  let c = Vector2(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2 + 10)
  let p1 = c - (lo + hi) / 2 * scale
  let pts = [p1, p1 + d12 * scale, p1 + d13 * scale]
  for k in 1 .. 2: arrow(pts[0], pts[k], s.rc[k], 3, 14)
  for k in 0 .. 2:
    drawCircle(pts[k], 9, s.rc[k])
    text($rules[k].id, pts[k] + Vector2(x: 12, y: -24), 22, s.rc[k])

func fmtDelta(dx, dy: int): string =
  proc sgn(a: int): string = (if a > 0: "+" else: "") & $a
  "(" & sgn(dx) & ", " & sgn(dy) & ")"

proc drawPanels(s: State, v: Vis, tr: tuple[angle, mx: float32, i: int, t: float32, holding: bool]) =
  let f = v.frame
  if not s.haveRules: return
  let x0 = s.area.x + s.area.width + 60
  let w = v.width - x0 - 40
  let y0 = 330'f32
  let half = (w - 30) / 2
  let r0 = rules[0]
  let want12 = Vector2(x: float32(rules[1].x - r0.x), y: float32(rules[1].y - r0.y))
  let want13 = Vector2(x: float32(rules[2].x - r0.x), y: float32(rules[2].y - r0.y))
  let span = max([abs(want12.x), abs(want12.y), abs(want13.x), abs(want13.y), 1])
  let scale = (half - 90) / span
  text("orientation pattern", Vector2(x: x0, y: y0 - 50), 30, theme.gold)
  let boxA = Rectangle(x: x0, y: y0, width: half, height: half + 30)
  let boxB = Rectangle(x: x0 + half + 30, y: y0, width: half, height: half + 30)
  s.pattern(boxA, "wanted", want12, want13, theme.dim, scale)
  # now: the live arrows of the grid, in grid units
  let sc = s.pitch / (abs(cos(tr.angle)) + abs(sin(tr.angle)))
  let p1 = s.pos[r0.id]
  let now12 = (s.pos[rules[1].id] - p1) / sc
  let now13 = (s.pos[rules[2].id] - p1) / sc
  let nowSpan = max([abs(now12.x), abs(now12.y), abs(now13.x), abs(now13.y), 1])
  let atStop = f >= s.tTurn and tr.holding
  let ok = atStop and tr.i == s.fitted
  s.pattern(boxB, "now", now12, now13, if not atStop: theme.dim elif ok: theme.ok else: theme.bad,
            min(scale, (half - 90) / nowSpan))
  # deltas as text
  var y = y0 + half + 50
  let o = s.tours[tr.i]
  for k in 1 .. 2:
    let wx = rules[k].x - r0.x
    let wy = rules[k].y - r0.y
    let lbl = "1→" & $rules[k].id
    text(lbl, Vector2(x: x0, y: y), 24, s.rc[k])
    text(fmtDelta(wx, wy), Vector2(x: x0 + measure(lbl, 24).x + 18, y: y), 24, theme.text)
    if f >= s.tTurn:
      if atStop:
        let (ax, ay) = oriented(o, s.side, s.l.x[r0.id], s.l.y[r0.id])
        let (bx, by) = oriented(o, s.side, s.l.x[rules[k].id], s.l.y[rules[k].id])
        let good = bx - ax == wx and by - ay == wy
        text(fmtDelta(bx - ax, by - ay) & (if good: "  ✓" else: "  ✗"), Vector2(x: boxB.x, y: y), 24,
             if good: theme.ok else: theme.bad)
      else:
        text("…", Vector2(x: boxB.x, y: y), 24, theme.dim)
    y += 34
  if f >= s.tTurn:
    let left = floorMod(-int(s.turns[tr.i]), 4)
    let name = (if o.mirror: "flipped, " else: "") & (if left == 0: "not turned" else: "left " & $(90 * left) & "°")
    text("try " & $(tr.i + 1) & ":  t = " & $s.tees[tr.i] & "  ·  " & name,
         Vector2(x: x0, y: y + 10), 22, if ok: theme.ok else: theme.dim)

proc soundTurns(s: State, v: Vis, tr: tuple[angle, mx: float32, i: int, t: float32, holding: bool]) =
  let f = v.frame
  if f < s.tTurn: return
  let step = turnFrames + holdFrames
  let local = (f - s.tTurn + turnFrames) mod step
  let j = (f - s.tTurn + turnFrames) div step
  if j > s.tours.high: return
  if local == 0 and j > 0:
    if s.tours[j].mirror != s.tours[j - 1].mirror: v.audio.sweep(300, 900, 0.5, 0.12)
    else: v.audio.sweep(220, 330, 0.4, 0.1)
  if local == turnFrames:
    if j == s.fitted:
      v.audio.chord([62, 66, 69, 74, 78], 1.2, 0.14)
      s.fx.pulse(s.gridCenter, s.area.width * 0.6, 60, theme.ok, Box, 4)
    else:
      v.audio.note(43, 0.2, 0.2, Square)

proc drawFinale(s: State, v: Vis, tr: tuple[angle, mx: float32, i: int, t: float32, holding: bool]) =
  let f = v.frame
  if s.visP2.len == 0: return
  let tEnd = s.tTurn + s.tours.len * (turnFrames + holdFrames) - turnFrames
  if f < tEnd: return
  if f == tEnd:
    s.fx.pulse(s.pos[2026], 90, 60, White)
    v.audio.stopMusic()
    v.audio.chord([50, 62, 69, 74, 78, 81], 2.0, 0.14)
  let p = s.pos[2026]
  let a = window(f, tEnd, 40, easeOutBack)
  drawCircle(p, 4 + 9 * a, White)
  drawCircleLines(p, 16 + 3 * pulse(f, 40), White)
  let r0 = rules[0]
  tag("2026 → " & s.visP2, p + Vector2(x: 22, y: 6), max(8, int32(26 * a)), White)
  for k, r in rules:
    tag($r.x & "," & $r.y, s.pos[r.id] + Vector2(x: -14, y: 14), 22, s.rc[k], TopRight)

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  s.align(v)
  let tr = s.turn(f)
  s.drawLights(v, tr.angle, tr.mx)
  s.drawCorners(v)
  s.drawWalk(v)
  s.drawCenter(v)
  s.drawRules(v)
  s.soundTurns(v, tr)
  s.drawFinale(v, tr)
  s.fx.update()
  s.fx.draw()
  s.drawPanels(v, tr)
  let stage =
    if f < s.tCorners: "tangled"
    elif f < s.tBorder: "corners: 2 wires"
    elif f < s.tRows: "border walk"
    elif f < s.tRules: "BFS, row by row"
    elif f < s.tTurn: "untangled"
    elif f < s.tEnd - v.seconds(3): "orientation search"
    else: "done"
  let x0 = s.area.x + s.area.width + 60
  v.hud(TopRight, v.width - x0 - 40):
    h.title = "Day 6: Obscured Airfield"
    h.stat("stage", stage)
    h.stat("lights", $s.d.n & "  (" & $s.side & "×" & $s.side & ")")
    var placed = 0
    for u in s.order:
      if f >= s.start[u]: inc placed
    h.stat("placed", $placed & " / " & $s.d.n)
    if s.center >= 0: h.check("part 1", s.center, s.answers[0])
    if s.visP2.len > 0 and f >= s.tEnd - v.seconds(3): h.check("part 2", s.visP2, s.answers[1])
  f >= s.tEnd
