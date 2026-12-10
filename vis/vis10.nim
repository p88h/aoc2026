## Day 10 visualisation: `nimble vis 10` (add `sample` for the example input)
##
## Broadcast mode, one region after another, on an Atari ST. The solution's A*
## (`search`) runs over whole-group states; its horizon – the states found but
## not expanded yet – is a superposition of where the robots might be. Each
## robot's cloud shades a tile by the share of horizon states that put the
## robot there (brightest: the likeliest tile); the white dots are the state
## being expanded. Once the goal is settled the cloud collapses onto the path
## found, and the robots play it back, every instruction broadcast to all.
##
## Everything is laid out on the ST's 5 px pixels: tiles an odd number of them
## wide, so that paths through tile centres are whole pixels too.

import std/[strutils, math, algorithm, sequtils, tables, sets], vislib, day10

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.AtariST)

const
  Instr = "URDL"                       # Dirs4 order, as `move` takes them
  px = 5'f32                           # an Atari ST pixel
  gridArea = Rectangle(x: 20, y: 85, width: 1880, height: 740)
  tapeY = 900'f32
  tapeW = 40'f32                       # a glyph wide
  tapePitch = 45'f32

type
  Phase = enum Search, Collapse, Play, Done
  Event = tuple[s: State, d: int, parent: State]
  Region = object
    g: Grid[char]
    f: Fleet
    events: seq[Event]                 # the solution's search, in the order it settled states
    path: seq[State]                   # the instructions' states, start .. goal
    moves: string                      # the broadcast instructions
    view: GridView
    line: float32                      # path width: an odd number of pixels, about a third of a tile
    shelters: seq[Pos]
    h0: int                            # the heuristic at the start
  Show = ref object
    d: Data
    regions: seq[Region]
    tl: Timeline
    cur: int                           # region whose search is being replayed
    taken: int                         # its events replayed so far
    pace: Pacer
    settled, horizon: HashSet[int]     # packed states
    counts: seq[seq[int]]              # robot -> cell -> horizon states with the robot there
    last: State                        # the state expanded last
    bound: int                         # the highest f expanded so far
    played: int                        # instructions played back
    steps: seq[int]                    # per region, once found
    expected: int

func snap(x: float32): float32 = round(x / px) * px

func robotColor(r: int): Color = idColor(r + 3, 0.7, 1)

proc pixelGrid(cols, rows: int, area: Rectangle): GridView =
  ## Biggest tiles of an odd number of pixels that fit `area`, centred on the pixel grid.
  var n = int(min(area.width / cols.float32, area.height / rows.float32) / px)
  if n mod 2 == 0: dec(n)
  let pitch = n.float32 * px
  gridView(cols, rows, pitch, 0, Vector2(x: snap(area.x + (area.width - cols.float32 * pitch) / 2),
                                         y: snap(area.y + (area.height - rows.float32 * pitch) / 2)))

proc durations(r: Region, v: Vis): array[Phase, int] =
  [v.seconds(min(9.0, 2.2 + r.events.len.float / 250)),
   v.seconds(0.8),
   v.seconds(clamp(r.moves.len.float * 0.08, 2.0, 5.0)),
   v.seconds(1.2)]

proc initRegion(g: Grid[char]): Region =
  let (f, start) = initFleet(g)
  result = Region(g: g, f: f, h0: f.remaining(start))
  var parent = initTable[int, State]()
  for e in f.search(start):
    result.events.add(e)
    parent[e.s.k] = e.parent
  var s = result.events[^1].s
  result.path = @[s]
  while s != start:
    s = parent[s.k]
    result.path.add(s)
  result.path.reverse()
  for i in 1 ..< result.path.len:
    for k in 0 ..< 4:
      if f.move(result.path[i - 1], k) == result.path[i]: (result.moves.add(Instr[k]); break)
  result.view = pixelGrid(g.w, g.h, gridArea)
  let n = result.view.pitch / px
  result.line = (2 * floor((n / 3 - 1) / 2 + 0.5) + 1) * px
  for p, c in g:
    if c == 'S': result.shelters.add(p)

proc init*(v: Vis): Show =
  let d = parse(v.input)
  result = Show(d: d, cur: -1, expected: part2(d))
  for g in d.mazes: result.regions.add(initRegion(g))
  for r in result.regions:
    let t = r.durations(v)
    for p in Phase: result.tl.scene($p, t[p])
  looks[Look.AtariST].dither = 0      # flat colours: the 512 of the ST are plenty here
  v.audio.chip = Chip.YM2149
  v.audio.musicVolume = 0.4
  v.audio.music(
    "t66 @wave(square) v6 o2 l1 [a f c g]",
    "t66 @wave(square) v3 o5 l8 [e a b >c< b a e r c f a >c< a f c r c e g >c< g e c r d g b >d< b g d r]")

func pos(r: Region, s: State, robot: int): Pos = r.f.cells[robot][r.f.cell(s, robot)]

proc resetSearch(s: Show, ri: int, frames: int) =
  let r = s.regions[ri]
  s.cur = ri
  s.taken = 0
  s.pace = forDuration(r.events.len, frames)
  s.settled.clear()
  s.horizon.clear()
  s.counts = r.f.moves.mapIt(newSeq[int](it.len))
  s.last = r.events[0].s
  s.bound = r.h0
  s.played = 0

proc count(s: Show, r: Region, st: State, delta: int) =
  for robot in 0 ..< r.f.cells.len: s.counts[robot][r.f.cell(st, robot)] += delta

proc replay(s: Show, v: Vis, r: Region) =
  ## The next events of the search: each expanded state leaves the horizon, its
  ## unseen neighbours join it – the open set of the solution's A*, exactly.
  let n = s.pace.take(v.frame)
  for _ in 0 ..< n:
    if s.taken >= r.events.len: break
    let e = r.events[s.taken]
    inc(s.taken)
    if e.s.k in s.horizon:
      s.horizon.excl(e.s.k)
      s.count(r, e.s, -1)
    s.settled.incl(e.s.k)
    for t in r.f.adj(e.s):
      if t.k notin s.settled and t.k notin s.horizon:
        s.horizon.incl(t.k)
        s.count(r, t, 1)
    s.last = e.s
    let f = e.d + r.f.remaining(e.s)
    if f > s.bound:                    # the search moved out: a note rising towards the answer
      s.bound = f
      v.audio.pluck(mapNote(f.float, r.h0.float, max(r.h0 + 1, r.moves.len).float, 2, Pentatonic, 57), 0.12)
  if n > 0 and v.frame mod 4 == 0:
    v.audio.click(2400 + 30 * float32(min(n, 40)), 0.03 + 0.002 * float32(min(n, 40)))
  if s.taken == r.events.len and n > 0:
    v.audio.sweep(330, 880, 0.5, 0.18)

proc drawMaze(r: Region) =
  r.view.drawGrid(r.g, proc(c: char): Color = (if c == '#': theme.wall else: theme.floor))

proc drawShelters(r: Region) =
  for p in r.shelters: r.view.outlineCell(p, theme.goal, px)

proc drawCloud(s: Show, r: Region, alpha: float32) =
  for robot, cs in s.counts:
    var top = 0
    for c in cs: top = max(top, c)
    if top == 0: continue
    let col = robotColor(robot)
    for cell, c in cs:
      if c > 0:
        let p = sqrt(c / top)
        r.view.fillCell(r.f.cells[robot][cell],
                        withAlpha(lerpColor(darken(col, 0.7), col, p), alpha * (0.3 + 0.7 * p)))

proc square(at: Vector2, side: float32, color: Color) =
  ## Centred on `at`, its corner on the pixel grid (tile centres are mid-pixel).
  drawRectangle(Rectangle(x: snap(at.x - side / 2), y: snap(at.y - side / 2), width: side, height: side), color)

proc drawTrack(r: Region, pts: seq[Pos], color: Color) =
  ## A path through tile centres, `line` wide, square joints.
  for i, p in pts:
    let a = r.view.center(p)
    square(a, r.line, color)
    if i > 0:
      let b = r.view.center(pts[i - 1])
      let h = r.line / 2
      drawRectangle(Rectangle(x: min(a.x, b.x) - h, y: min(a.y, b.y) - h,
                              width: abs(a.x - b.x) + r.line, height: abs(a.y - b.y) + r.line), color)

proc drawRobot(r: Region, at: Vector2, robot: int) =
  let n = r.view.pitch / px
  square(at, r.view.pitch - 2 * px * floor(n / 5), robotColor(robot))

proc track(r: Region, robot, upto: int): seq[Pos] =
  for i in 0 .. upto:
    let p = r.pos(r.path[i], robot)
    if result.len == 0 or result[^1] != p: result.add(p)

proc drawTape(r: Region, upto: int, alpha: float32) =
  ## The broadcast instructions, the current one in the middle.
  if r.moves.len == 0: return
  let slots = 22                       # left of the hud
  let first = clamp(upto - slots div 2, 0, max(0, r.moves.len - slots))
  let x0 = 40'f32
  for i in first ..< min(r.moves.len, first + slots):
    let x = x0 + float32(i - first) * tapePitch
    let now = i == upto - 1
    let done = i < upto
    drawRectangle(Rectangle(x: x, y: tapeY, width: tapeW, height: 50),
                  withAlpha(if now: theme.gold elif done: theme.wall else: theme.floor, alpha))
    text($r.moves[i], Vector2(x: x, y: tapeY + 5), 16,
         withAlpha(if now: theme.bg elif done: theme.text else: theme.dim, alpha))
  text($upto & "/" & $r.moves.len, Vector2(x: x0, y: tapeY + 70), 16, withAlpha(theme.dim, alpha))

proc play(s: Show, v: Vis, r: Region, t: float32, phase: Phase) =
  let n = r.path.len - 1
  let x = if phase == Play: easeInOutSine(t) * n.float32 elif phase == Done: n.float32 else: 0
  let i = min(int(x), n)
  let frac = x - i.float32
  if phase == Play:
    while s.played < i:                # sounds for the instructions just played
      inc(s.played)
      let k = Instr.find(r.moves[s.played - 1])
      v.audio.note(scaleNote(k * 2, Pentatonic, 64), 0.08, 0.06 * min(1.0, sqrt(70 / r.moves.len)), Waveform.Square)
      for robot in 0 ..< r.f.cells.len:
        let a = r.f.exit[robot][r.f.cell(r.path[s.played - 1], robot)]
        let b = r.f.exit[robot][r.f.cell(r.path[s.played], robot)]
        if b == 0 and a > 0:
          let c = r.view.center(r.pos(r.path[s.played], robot))
          v.audio.pluck(76 + 2 * (robot mod 5), 0.12, panX(c.x, v.width))
  let ghost = if phase == Collapse: t else: 1
  for robot in 0 ..< r.f.cells.len:
    let col = robotColor(robot)
    r.drawTrack(r.track(robot, n), lerpColor(theme.floor, col, 0.3 * ghost))
    r.drawTrack(r.track(robot, i), lerpColor(theme.floor, col, 0.6))
  for robot in 0 ..< r.f.cells.len:
    let a = r.view.center(r.pos(r.path[i], robot))
    let b = r.view.center(r.pos(r.path[min(i + 1, n)], robot))
    r.drawRobot(lerp(a, b, frac), robot)
  r.drawTape(if phase == Done: r.moves.len else: i, if phase == Collapse: t else: 1)

proc step*(s: Show, v: Vis): bool =
  let (si, f, t) = s.tl.at(v.frame)
  let ri = si div (Phase.high.ord + 1)
  let phase = Phase(si mod (Phase.high.ord + 1))
  let r = s.regions[ri]
  if s.cur != ri: s.resetSearch(ri, r.durations(v)[Search])

  text("Day 10: Icy Expanse", Vector2(x: 40, y: 25), 16, theme.green)
  text("region " & $(ri + 1) & "/" & $s.regions.len, Vector2(x: 1880, y: 25), 16, theme.gold, TopRight)

  r.drawMaze()
  case phase
  of Search:
    s.replay(v, r)
    s.drawCloud(r, 1)
    r.drawShelters()
    for robot in 0 ..< r.f.cells.len:
      square(r.view.center(r.pos(s.last, robot)), r.line, White)
  of Collapse, Play, Done:
    if phase == Collapse and f == 0:
      if s.steps.len == ri: s.steps.add(r.moves.len)
    if phase == Collapse: s.drawCloud(r, 1 - t)
    r.drawShelters()
    s.play(v, r, t, phase)
    if phase == Done and f == 0:
      v.audio.chord([57, 61, 64, 69], 0.9, 0.1)
      if ri == s.regions.high: v.audio.stopMusic()

  v.hud(BottomRight, 760):
    h.stat("expanded", insertSep($min(s.taken, r.events.len), ','))
    h.stat("horizon", insertSep($s.horizon.len, ','))
    h.stat("f bound", s.bound)
    var product = 1
    for x in s.steps: product *= x
    if s.steps.len == s.regions.len: h.check("part 2", product, s.expected)
    elif s.steps.len > ri: h.stat("instructions", s.steps[ri], theme.gold)
  s.tl.done(v.frame)
