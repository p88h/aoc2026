## Day 3 visualisation: `nimble vis 3` (add `sample` for the example input)
##
## The forest at one pixel per cell, made for the Game Boy look (`look=modern`
## works too). Corner A walks the trees in reading order; the area where it
## looks for a partner B is hatched – part 1: the rest of its row, as far as
## there is room below; part 2: everything right of and below it that leaves
## room for C and D – and every square the solution's `squares` / `rotated`
## finds for A is drawn: the edge A→B, both sides turned 90°, then the closing
## edge. Squares fade after a moment: at one pixel per cell, all of them
## together would cover the whole map.

import vislib, day03

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.GameBoy)

const
  buildFrames = 20
  keepFrames = 24          # a finished square stays (dimmed) this long
  # Game Boy shades as look.fs grades them: ground → 0, hatch and dimmed
  # squares → 1, trees and squares being drawn → 2/3 (nearly the same green)
  ground = theme.bg
  hatch = rgb(0x34506a)
  dim = rgb(0x584a20)
  treeColor = rgb(0xa8f0a0)
  bright = rgb(0xffffe0)

type
  Found = object
    a, v: Pos              # corner A and the edge A→B
    at: int                # frame it was found
  State = ref object
    d: Data
    p1, p2, got1: int
    w, h: int
    trees: seq[Pos]
    isTree: Grid[bool]
    plot: PixelPlot
    dst: Rectangle
    found: seq[Found]
    st1: Stepper[tuple[row, col, side: int]]
    st2: Stepper[tuple[row, col, dx, dy: int]]
    pace: Pacer
    next, cur: int         # next corner A to visit, the one shown (-1 = none)
    pairCost: seq[int]     # pairs (A, B) the solution evaluates for A = trees[i]
    pairs: int             # evaluated so far
    done: bool
    tl: Timeline
    lastNote: int

func angle(v: Pos): float32 = arctan2(v.y.float32, v.x.float32)

func corners(f: Found): array[4, Pos] =
  ## A, B, then C and D: B and A moved along the edge turned 90° (clockwise on screen).
  let r = f.v.turnRight
  [f.a, f.a + f.v, f.a + f.v + r, f.a + r]

proc init*(v: Vis): State =
  let d = parse(v.input)
  result = State(d: d, p1: part1(d), p2: part2(d), cur: -1, lastNote: -100)
  let s = result
  s.trees = d.trees.mapIt((x: it[0], y: it[1]))
  for l in d.lines: s.w = max(s.w, l.len)
  s.h = d.lines.len
  s.isTree = newGrid[bool](s.w, s.h)
  for p in s.trees: s.isTree[p] = true
  s.plot = newPixelPlot(s.w, s.h, ground)
  # whole 6 px blocks per cell, on the Game Boy look's pixel grid
  let px = 6 * max(1, int(min(v.height * 0.84 / s.h.float32, v.width * 0.6 / s.w.float32)) div 6)
  let (gw, gh) = (s.w * px, s.h * px)
  s.dst = Rectangle(x: 96, y: float32(((v.height.int - gh) div 2) div 6 * 6), width: gw.float32, height: gh.float32)
  s.tl = initTimeline({"part 1": v.seconds(17), "part 2": v.seconds(28)})
  v.audio.chip = Chip.GameBoy
  v.audio.musicVolume = 0.4
  v.audio.music(
    "t72 @wave(tri) v8 o2 l1 a f > c < g",
    "t72 @wave(square) @duty(25) @delay(0.42, 0.35) v4 o4 l8 [e a > c < a] [f a > c < a] [e g > c < g] [d g b g]")

# ---- solving: corner A walks the trees, the solution's iterators supply its squares ----

proc pairCosts(s: State, part: int): seq[int] =
  ## How many partners B the solution's loops try for each corner A: part 1 –
  ## the trees further along A's row until the side no longer fits below
  ## (`squares` breaks there); part 2 – every later tree (`rotated` tests them all).
  result = newSeq[int](s.trees.len)
  for i, a in s.trees:
    if part == 2:
      result[i] = s.trees.high - i
    else:
      var j = i + 1
      while j < s.trees.len and s.trees[j].y == a.y and s.trees[j].x - a.x < s.h - a.y: inc j
      result[i] = j - i - 1

proc start(s: State, v: Vis, part: int) =
  s.found.setLen(0)
  (s.next, s.cur, s.done, s.pairs) = (0, -1, false, 0)
  s.pairCost = s.pairCosts(part)
  if part == 1: s.st1 = stepper(squares(s.d))
  else: s.st2 = stepper(rotated(s.d))
  # slow at first, one corner at a time; the top rows (most room below) hold most squares
  s.pace = forDuration(s.trees.len, v.seconds(if part == 1: 15 else: 26), easeInQuad)

proc add(s: State, v: Vis, a, edge: Pos, part: int) =
  s.found.add Found(a: a, v: edge, at: v.frame)
  if v.frame - s.lastNote >= 3:  # big squares low, steep ones high
    let note = if part == 1: mapNote(float(s.h - edge.x), 0, s.h.float, 2, MinorPentatonic, 57)
               else: mapNote(edge.angle, 0, PI / 2, 2, MinorPentatonic, 57)
    v.audio.pluck(note, vol = 0.2, pan = panX(s.dst.x + a.x.float32 / s.w.float32 * s.dst.width, v.width))
    s.lastNote = v.frame

proc advance(s: State, v: Vis, part: int) =
  for _ in 0 ..< s.pace.take(v.frame):
    if s.next >= s.trees.len: break
    let a = s.trees[s.next]
    s.cur = s.next
    s.pairs += s.pairCost[s.next]
    inc s.next
    if part == 1:
      while not s.st1.finished and (s.st1.peek.col, s.st1.peek.row) == a:
        let q = s.st1.take()[0]
        s.add(v, a, (q.side, 0), 1)
    else:
      while not s.st2.finished and (s.st2.peek.col, s.st2.peek.row) == a:
        let q = s.st2.take()[0]
        s.add(v, a, (q.dx, q.dy), 2)
  if s.next >= s.trees.len: s.cur = -1
  if not s.done and s.next >= s.trees.len and (s.found.len == 0 or v.frame - s.found[^1].at >= buildFrames):
    s.done = true
    if part == 1: s.got1 = s.found.len
    else: v.audio.stopMusic()
    v.audio.chord([57, 60, 64, 69], 0.9, 0.1)

# ---- drawing, one pixel per cell ----

proc line(s: State, a, b: Pos, c: Color, into: var Grid[Color]) =
  ## Bresenham from a to b.
  var (x, y) = (a.x, a.y)
  let (dx, dy) = (abs(b.x - a.x), -abs(b.y - a.y))
  let (sx, sy) = ((if a.x < b.x: 1 else: -1), (if a.y < b.y: 1 else: -1))
  var err = dx + dy
  while true:
    if x in 0 ..< s.w and y in 0 ..< s.h: into[x, y] = c
    if x == b.x and y == b.y: break
    let e2 = 2 * err
    if e2 >= dy: (err += dy; x += sx)
    if e2 <= dx: (err += dx; y += sy)

func partial(a, b: Pos, t: float32): Pos =
  (a.x + int(round(float32(b.x - a.x) * t)), a.y + int(round(float32(b.y - a.y) * t)))

proc build(s: State, f: Found, t: float32, c: Color, into: var Grid[Color]) =
  ## Construction 0..1: the edge A→B, both sides along the turned edge, then D–C from both ends.
  let k = f.corners
  let t1 = clamp01(t / 0.3)
  let t2 = clamp01((t - 0.3) / 0.45)
  let t3 = clamp01((t - 0.75) / 0.25)
  s.line(k[0], partial(k[0], k[1], t1), c, into)
  if t2 > 0:
    s.line(k[1], partial(k[1], k[2], t2), c, into)
    s.line(k[0], partial(k[0], k[3], t2), c, into)
  if t3 > 0:
    s.line(k[3], partial(k[3], k[2], t3 / 2), c, into)
    s.line(k[2], partial(k[2], k[3], t3 / 2), c, into)

proc lookArea(s: State, a: Pos, part: int, into: var Grid[bool]) =
  ## Where B can be for corner A with C and D still on the map: dx ≥ 1 within
  ## the width, dy ≤ a.x (D's column), dx + dy ≤ rows left (C's row). Part 1 only
  ## has dy = 0.
  let room = s.h - 1 - a.y
  for dy in 0 .. (if part == 1: 0 else: min(a.x, room)):
    for dx in 1 .. min(s.w - 1 - a.x, room - dy):
      into[a.x + dx, a.y + dy] = true

proc draw(s: State, v: Vis, part: int) =
  var look = newGrid[bool](s.w, s.h)
  if s.cur >= 0: s.lookArea(s.trees[s.cur], part, look)
  var lines = newGrid[Color](s.w, s.h, Blank)
  var first = s.found.len
  while first > 0 and v.frame - s.found[first - 1].at < buildFrames + keepFrames: dec first
  for f in s.found.toOpenArray(first, s.found.high):  # oldest first: newer squares end up on top
    let age = v.frame - f.at
    s.build(f, (age + 1) / buildFrames, if age < buildFrames: bright else: dim, lines)
  for y in 0 ..< s.h:
    for x in 0 ..< s.w:
      let c = lines[x, y]
      s.plot[x, y] =
        if c == bright: bright
        elif s.isTree[x, y]: treeColor
        elif c.a > 0: c
        elif look[x, y] and (x + y) mod 2 == 0: hatch
        else: ground
  if s.cur >= 0:
    let a = s.trees[s.cur]
    for d in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)]:
      let p = (a.x + d[0], a.y + d[1])
      if p[0] in 0 ..< s.w and p[1] in 0 ..< s.h: s.plot[p[0], p[1]] = bright
  s.plot.draw(s.dst)

proc step*(s: State, v: Vis): bool =
  let (scene, f, _) = s.tl.at(v.frame)
  let part = scene + 1
  if f == 0: s.start(v, part)
  s.advance(v, part)
  s.draw(v, part)
  v.hud(TopRight, 360):
    h.title = "Day 3 · part " & $part
    h.stat("corner A", $max(s.cur + 1, s.next) & "/" & $s.trees.len)
    h.stat("pairs", s.pairs)
    h.stat("squares", s.found.len)
    if s.got1 > 0: h.check("part 1", s.got1, s.p1)
    if part == 2 and s.done: h.check("part 2", s.found.len, s.p2)
  s.tl.done(v.frame)
