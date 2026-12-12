## Day 12 visualisation: `nimble vis 12` (add `sample` for the example input)
##
## All rooms, level by level, side by side. Level 0: each room's mundane map,
## BFS from each live door (cells coloured by distance) and the shortest
## routes between its doors (gold). Level k: each room is its recursive grid
## of level-(k-1) rooms, each drawn as a glyph of what's left of it – arms from
## its live doors to a hub (a block is one connected piece in practice) – and
## the solution's Dijkstra runs over those doors (`wire`, exactly the graph
## `expand` searches), from each live outer door in turn, then the shortest
## routes between them. The table at the bottom fills in one row per level:
## each room's block as the level above will see it. The shapes stop changing
## after level 0 – only the distances grow, 19× per level – which is why the
## whole 19^10-cell workshop collapses to a few numbers. Part 1 is room T's
## left-to-right distance at level 9.

import std/[math, strutils], vislib, day12, algo/graph

const window* = WindowCfg(fps: 60, fontSize: 16, hold: 4)

const
  Levels = 9
  Unit = 2'f32                 # a glyph is 5×5 units
  Pitch = 5 * Unit             # px per sub-room
  NameH = 18'f32               # room name above each grid
  GapX = 16'f32
  GapY = 6'f32
  Margin = 8'f32
  TableY = 872'f32             # the shapes table
  TableUnit = 3'f32
  TablePitch = 18'f32
  Route = rgb(0xffd23f)
  Arm = rgb(0x4a4a78)
  Dead = rgb(0x24243f)

type
  Flood = object
    marks: seq[int]            # slots settled, in order (cells at level 0, door nodes above)
    dist: seq[int]
    far: int                   # the largest distance
  Room = object
    first: seq[int]            # level ≥ 1: door nodes of sub-room q start at first[q]
    floods: seq[Flood]
    total: int
    routes: seq[seq[int]]      # slots, door to door
    routeLen: int
  Stage = object
    rooms: seq[Room]
    start, flood, trace, frames: int
  Show = ref object
    d: Data
    g, n: int                  # recursive and mundane sizes
    blocks: seq[seq[Block]]    # [level][room]
    stages: seq[Stage]
    total: int
    expected: int
    paint: seq[seq[Color]]     # per room: the current level's slots
    painted: seq[int]          # marks applied so far, per room
    stage: int                 # whose marks `paint` holds
    origin: seq[Vector2]

func nodeCount(r: Room, g: int): int = (if r.first.len > 0: r.first[^1] else: g * g)

## Walks the parents back from `t` to the source.
func trail(parent: seq[int], t: int): seq[int] =
  var u = t
  while true:
    result.add(u)
    if parent[u] == u: break
    u = parent[u]

proc levelZero(s: Show, i: int): Room =
  let m = s.d.mundane[i]
  let (doors, cells) = openings(m)
  let live = s.blocks[0][i].doors
  for a, door in live:
    let src = cells[doors.find(door)]
    var f: Flood
    var parent = newSeq[int](s.n * s.n)
    for (p, dist, par) in bfs(maze(m), src):
      f.marks.add(p.y * s.n + p.x)
      f.dist.add(dist)
      f.far = dist
      parent[p.y * s.n + p.x] = par.y * s.n + par.x
    for b in a + 1 ..< live.len:
      let t = cells[doors.find(live[b])]
      if s.blocks[0][i].dist[a][b] >= 0: result.routes.add(trail(parent, t.y * s.n + t.x))
    result.total += f.marks.len
    result.floods.add(f)

proc level(s: Show, k, i, side: int): Room =
  let w = wire(s.d, s.blocks[k - 1], s.d.recursive[i], side)
  result.first = w.first
  let b = s.blocks[k][i]
  for a, door in b.doors:
    var f: Flood
    var parent = newSeq[int](w.graph.len)
    for (u, dist, par) in dijkstraHeap(w.graph, w.outer[w.doors.find(door)]):
      f.marks.add(u)
      f.dist.add(dist)
      f.far = dist
      parent[u] = par
    for e in a + 1 ..< b.doors.len:
      if b.dist[a][e] >= 0: result.routes.add(trail(parent, w.outer[w.doors.find(b.doors[e])]))
    result.total += f.marks.len
    result.floods.add(f)

proc init*(v: Vis): Show =
  let d = parse(v.input)
  result = Show(d: d, g: d.recursive[0].len, n: d.mundane[0].w, expected: part1(d))
  for blocks in levels(d, Levels): result.blocks.add(blocks)
  var side = result.n
  var start = 0
  for k in 0 .. Levels:
    var st = Stage(start: start)
    for i in 0 ..< d.names.len:
      var r = if k == 0: result.levelZero(i) else: result.level(k, i, side)
      for rt in r.routes: r.routeLen = max(r.routeLen, rt.len)
      st.rooms.add(r)
    if k > 0: side *= result.g
    let secs = if k <= 1: 7.0 else: 3.0
    st.frames = v.seconds(secs)
    st.flood = int(st.frames.float * 0.62)
    st.trace = int(st.frames.float * 0.25)
    start += st.frames
    result.stages.add(st)
  result.total = start
  result.stage = -1
  # 9 grids per row, centred
  let g = result.g.float32 * Pitch
  let left = (v.width.float32 - 9 * g - 8 * GapX) / 2
  for i in 0 ..< d.names.len:
    result.origin.add(Vector2(x: left + float32(i mod 9) * (g + GapX),
                              y: Margin + NameH + float32(i div 9) * (g + NameH + GapY)))
  v.audio.musicVolume = 0.45
  v.audio.music(
    "t80 @wave(tri) @env(0.5, 0.4, 0.7, 1.5) @lpf(700) v10 l1 [o2 e c o1 g a]",
    "t80 @wave(sine) @delay(0.375, 0.45) v7 l8 [o4 e g b o5 e o4 b g  o4 e g c e g o5 c o4 g e" &
      "  o3 g o4 d g b g d  o3 a o4 c e a e c]")

## A block's glyph: arms from its live doors to the hub, `u` px per unit.
## `color(a)` per door, the hub `hub`.
proc glyph(b: Block, side: int, x, y, u: float32, color: proc(a: int): Color, hub: Color) =
  if b.doors.len == 0: return
  for a, door in b.doors:
    let c = color(a)
    let s = float32(clamp(int((door.pos.float + 0.5) / side.float * 5), 0, 4))
    case door.side
    of 0, 1:
      let x0 = if door.side == 0: x else: x + 2 * u
      drawRectangle(Rectangle(x: x0, y: y + s * u, width: 3 * u, height: u), c)
      drawRectangle(Rectangle(x: x + 2 * u, y: y + min(s, 2) * u, width: u, height: (abs(s - 2) + 1) * u), c)
    else:
      let y0 = if door.side == 2: y else: y + 2 * u
      drawRectangle(Rectangle(x: x + s * u, y: y0, width: u, height: 3 * u), c)
      drawRectangle(Rectangle(x: x + min(s, 2) * u, y: y + 2 * u, width: (abs(s - 2) + 1) * u, height: u), c)
  drawRectangle(Rectangle(x: x + 2 * u, y: y + 2 * u, width: u, height: u), hub)

func floodColor(f: Flood, j: int): Color =
  viridis(float32(0.12 + 0.6 * f.dist[j].float / max(1, f.far).float))

## Brings `paint` to `count` marks into stage k's floods (from scratch on a rewind).
proc catchUp(s: Show, k: int, counts: seq[int]) =
  if s.stage != k:
    s.stage = k
    s.paint.setLen(0)
    for r in s.stages[k].rooms: s.paint.add(newSeq[Color](r.nodeCount(s.g)))
    s.painted = newSeq[int](s.stages[k].rooms.len)
  for i, r in s.stages[k].rooms:
    var j = s.painted[i]
    if counts[i] < j:
      for c in s.paint[i].mitems: c = Blank
      j = 0
    var base = 0
    for f in r.floods:
      if j >= counts[i]: break
      while j < counts[i] and j - base < f.marks.len:
        s.paint[i][f.marks[j - base]] = f.floodColor(j - base)
        inc(j)
      base += f.marks.len
    s.painted[i] = counts[i]

proc drawRoom(s: Show, k, i: int, trace: float32) =
  let o = s.origin[i]
  let r = s.stages[k].rooms[i]
  let paint = s.paint[i]
  if k == 0:
    let m = s.d.mundane[i]
    for y in 0 ..< s.n:
      for x in 0 ..< s.n:
        let p = paint[y * s.n + x]
        let c = if m[(x, y)] == '#': theme.wall elif p.a > 0: p else: theme.floor
        drawRectangle(Rectangle(x: o.x + x.float32 * Pitch, y: o.y + y.float32 * Pitch, width: Pitch, height: Pitch), c)
  else:
    let sub = s.blocks[k - 1]
    let side = s.n * s.g ^ (k - 1)
    let grid = s.d.recursive[i]
    for q in 0 ..< s.g * s.g:
      let b = sub[s.d.index[grid[q div s.g][q mod s.g]]]
      let x = o.x + float32(q mod s.g) * Pitch
      let y = o.y + float32(q div s.g) * Pitch
      drawRectangle(Rectangle(x: x, y: y, width: Pitch, height: Pitch), if b.doors.len == 0: Dead else: theme.floor)
      let base = r.first[q]
      var hub = Arm
      for a in 0 ..< b.doors.len:
        if paint[base + a].a > 0: hub = paint[base + a]
      glyph(b, side, x, y, Unit, proc(a: int): Color =
        (let p = paint[base + a]; if p.a > 0: p else: Arm), hub)
  # the routes, growing from their first door
  let n = int(ceil(trace * r.routeLen.float32))
  for rt in r.routes:
    for j in 0 ..< min(n, rt.len):
      let u = rt[j]
      if k == 0:
        drawRectangle(Rectangle(x: o.x + float32(u mod s.n) * Pitch + 2, y: o.y + float32(u div s.n) * Pitch + 2,
                                width: Pitch - 4, height: Pitch - 4), Route)
      else:
        var q = 0
        while r.first[q + 1] <= u: inc(q)
        let b = s.blocks[k - 1][s.d.index[s.d.recursive[i][q div s.g][q mod s.g]]]
        let one = Block(doors: @[b.doors[u - r.first[q]]])
        glyph(one, s.n * s.g ^ (k - 1), o.x + float32(q mod s.g) * Pitch, o.y + float32(q div s.g) * Pitch, Unit,
              proc(a: int): Color = Route, Route)

proc drawTable(s: Show, v: Vis, rows: int) =
  let left = s.origin[0].x + 26
  text("T left → right", Vector2(x: left + s.d.names.len.float32 * TablePitch + 190, y: TableY), 16, theme.dim, TopRight)
  for i, name in s.d.names:
    let x = left + i.float32 * TablePitch
    text($name, Vector2(x: x + TablePitch / 2 - 1, y: TableY), 16, if name == 'T': theme.gold else: theme.dim, Top)
  for k in 0 .. Levels:
    let y = TableY + 20 + k.float32 * TablePitch
    text($k, Vector2(x: left - 10, y: y + TablePitch / 2 - 1), 16, if k < rows: theme.text else: theme.dim, Right)
    if k >= rows: continue
    let side = s.n * s.g ^ k
    for i, b in s.blocks[k]:
      let c = if s.d.names[i] == 'T': theme.gold else: theme.text
      glyph(b, side, left + i.float32 * TablePitch, y, TableUnit, proc(a: int): Color = c, c)
    let across = across(s.blocks[k][s.d.index['T']])
    text(insertSep($across, ','), Vector2(x: left + s.d.names.len.float32 * TablePitch + 190, y: y + TablePitch / 2 - 1),
         16, theme.gold, Right)

proc step*(s: Show, v: Vis): bool =
  let f = min(v.frame, s.total - 1)
  var k = 0
  while k < Levels and s.stages[k + 1].start <= f: inc(k)
  let st = s.stages[k]
  let local = f - st.start
  let t = easeInOutSine(clamp(local / st.flood, 0, 1))
  let trace = clamp((local - st.flood) / st.trace, 0, 1)
  let done = v.frame >= s.total or local >= st.flood + st.trace
  var counts: seq[int]
  for r in st.rooms: counts.add(int(round(t * r.total.float32)))
  s.catchUp(k, counts)
  for i, name in s.d.names:
    let o = s.origin[i]
    let live = s.blocks[k][i].doors.len
    text($name, Vector2(x: o.x, y: o.y - NameH + 1), 16, if name == 'T': theme.gold else: theme.text)
    if s.g.float32 * Pitch >= 120:
      text($live & " doors", Vector2(x: o.x + s.g.float32 * Pitch, y: o.y - NameH + 1), 16, theme.dim, TopRight)
    s.drawRoom(k, i, trace)
  s.drawTable(v, if done: k + 1 else: k)
  # sound: a pluck as each room's searches move on, a chord when a level is done
  if v.frame < s.total:
    if local < st.flood and local mod 6 == 0:
      let i = (local div 6) mod s.d.names.len
      v.audio.pluck(scaleNote(k + i mod 7, root = 57), vol = 0.12, pan = panX(s.origin[i].x, v.width))
    if local == st.flood + st.trace:
      v.audio.chord([scaleNote(k, root = 48), scaleNote(k + 2, root = 48), scaleNote(k + 4, root = 48)], dur = 0.6)
    if v.frame == s.total - 1: v.audio.sweep(220, 880, dur = 0.8)
  let ti = s.d.index['T']
  let across = across(s.blocks[k][ti])
  let side = s.n * s.g ^ k
  v.hud(BottomRight, 420):
    h.stat("level", $k & " / " & $Levels)
    h.stat("workshop side", insertSep($side, ','))
    h.stat("T left → right", if done: insertSep($across, ',') else: "…", if done: theme.gold else: theme.dim)
    if k == Levels and done: h.check("part 1", across, s.expected)
  legend([(viridis(0.6), "settled (by distance)"), (Route, "shortest door to door")],
         Vector2(x: s.origin[0].x + 26 + s.d.names.len.float32 * TablePitch + 230, y: TableY + 20), 16)
  v.frame >= s.total
