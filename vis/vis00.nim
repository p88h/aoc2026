## Day 0 visualisation: the demo maze (`nimble vis 0`, `nimble rec 0`).
##
## A template for real days: it replays the solution's own `bfs` iterator
## (src/day00.nim) instead of re-implementing it, checks its results against
## part1/part2, and touches most of the framework along the way: ASCIIRay,
## GridView + FlashMap, Pacer/Stepper/Timeline, sound, HUD, effects and a 3D
## voxel finale.

import vislib, day00

const
  window* = WindowCfg(fps: 60, fontSize: 16)
  hScale = 0.03  # 3D height per BFS step

type State = ref object
  d: Data
  dist: Grid[int]          # distance from S, -1 for walls / unreachable
  maxDist, reachable: int
  best: seq[Pos]           # cells on some shortest path, nearest first
  route: seq[Pos]          # one shortest path S -> E
  tl: Timeline
  bfs: Stepper[Visit]      # the solution's iterator, pulled at our own pace
  pace: Pacer
  view: GridView
  flashes: FlashMap
  settled: Grid[Color]     # cells whose flash has finished
  visited, layer, found: int
  fx: Effects
  rig: CameraRig
  light: Lighting
  vox: Voxels
  drone: VoiceId

proc init*(v: Vis): State =
  let d = parse(v.input)
  result = State(d: d, found: -1, layer: -1)
  result.dist = distances(d.grid, d.start)
  for x in result.dist:
    result.maxDist = max(result.maxDist, x)
    if x >= 0: inc result.reachable
  let dist = result.dist
  result.best = d.onShortestPaths.sortedByIt(dist[it])
  # walk back from E along decreasing distance for one concrete route
  var p = d.goal
  result.route = @[p]
  while p != d.start:
    for q in d.grid.neighbors(p):
      if result.dist[q] == result.dist[p] - 1: (p = q; break)
    result.route.insert(p, 0)

  result.tl = initTimeline({"intro": v.seconds(3), "search": v.seconds(10), "paths": v.seconds(3),
                            "voxels": v.seconds(10)})
  result.bfs = stepper(bfs(d.grid, d.start))
  result.pace = forDuration(result.reachable, v.seconds(9))
  result.view = fitGrid(d.grid.w, d.grid.h, Rectangle(x: 0, y: 0, width: v.width - 420, height: v.height))
  result.flashes = initFlashMap(d.grid.w, d.grid.h)
  result.settled = newGrid[Color](d.grid.w, d.grid.h, Blank)
  result.fx = initEffects()
  # 3D: GPU resources are created here (the window exists) and live in the state
  result.light = initLighting()
  result.vox = newVoxels(d.grid.w * d.grid.h + 64)
  let hi = gridToRl(d.grid.w, d.grid.h, result.maxDist.float32 * hScale)
  result.rig = orbitRig(hi / 2, 0, 0, period = v.seconds(20))
  result.rig.fitBounds(Vector3(), hi, 1.05)
  result.light.studio(Vector3(), hi)
  # background music: Am - F - C - G, four bars, looping (see core/mml.nim)
  v.audio.chip = Chip.SID
  v.audio.musicVolume = 0.6
  v.audio.music(
    "t100 @wave(saw) @lpf(220, 900, 1.5) v10 o2 l8 [a a >a< a f f >f< f c c >c< c g g >g< g]",
    "t100 @wave(tri) @delay(0.45, 0.35) v6 o4 l16 [a >c e c<]4 [f a >c< a]4 [e g >c< g]4 [d g b g]4",
    "t100 v8 l8 [k h h h s h h h]4")

proc cellColor(s: State, p: Pos): Color = viridis(s.dist[p] / s.maxDist)

proc intro(s: State, v: Vis, f: int) =
  # the input as ASCII art, then the puzzle text typed out next to it
  let lines = s.d.grid.`$`.lines
  v.term.map(4, 3, lines, mazePalette)
  let col = s.d.grid.w + 10
  const story = ["Day 0: a demo maze.", "", "Part 1: shortest path from S to E?",
                 "Part 2: how many cells lie on some shortest path?", "",
                 "The visualisation replays the solution's", "own `bfs` iterator, so what you see is",
                 "exactly the code that produced the answers."]
  var budget = f div 2  # characters typed so far
  for i, l in story:
    if budget <= 0: break
    v.term.put(col, 4 + i, l[0 ..< min(l.len, budget)], if i == 0: theme.gold else: theme.text)
    budget -= l.len
  v.titleCard("Advent of Code 2026", "visualisation framework demo", v.seconds(2.5))

proc drawMaze(s: State, v: Vis) =
  s.view.drawMap(s.d.grid)
  s.view.drawGrid(s.settled)
  s.view.draw(s.flashes, v.frame, s.settled)
  s.view.highlight(s.d.start, theme.start, v.frame)
  s.view.highlight(s.d.goal, theme.goal, v.frame)

proc search(s: State, v: Vis) =
  let events = s.bfs.take(s.pace, v.frame)
  for i, (p, dist) in events:
    s.flashes.flash(p, v.frame, 20, White, s.cellColor(p), keep = true)
    inc s.visited
    if dist > s.layer:  # one plucked note per BFS layer, rising with the distance
      s.layer = dist
      v.audio.pluck(mapNote(dist.float, 0, s.maxDist.float, 3, Pentatonic, 48), vol = 0.15,
                    pan = panX(s.view.center(p).x, v.width), at = i / events.len)
    if p == s.d.goal:
      s.found = dist
      let c = s.view.center(p)
      s.fx.pulse(c, 90, 50, theme.gold)
      s.fx.particles.burst(v.rng, c, 120, 7, theme.gold)
      v.audio.sweep(440, 880, 0.4, 0.2)
  s.drawMaze(v)
  s.fx.update()
  s.fx.draw()

proc paths(s: State, v: Vis, t: float32) =
  s.drawMaze(v)
  let n = int(t * s.best.len.float)
  s.view.drawPoints(s.best.toOpenArray(0, max(n, 1) - 1), withAlpha(theme.path, 0.6), 1)
  s.view.drawPath(s.route.toOpenArray(0, max(1, int(t * s.route.len.float)) - 1), theme.path)
  if n > 0 and n mod 12 == 0: v.audio.click(2000 + 20 * float32(n mod 60), 0.08)

proc voxels(s: State, v: Vis, f: int) =
  # terrain rising out of the floor: height = BFS distance, walls stay low,
  # with a sustained drone rising along and fading out at the end
  let grow = window(f, 0, v.seconds(2.5), easeOutCubic)
  if f == 0: s.drone = v.audio.start(midiFreq(36), 0.12, Triangle)
  if grow < 1: v.audio.setFreq(s.drone, midiFreq(36 + 12 * grow), glideFrames = 2)
  if f == s.tl.scenes[^1].frames - v.seconds(1.5):
    v.audio.stop(s.drone)
    v.audio.stopMusic()
  let onBest = s.best.toHashSet
  s.vox.clear()
  for p, x in s.dist:
    if x < 0:
      if s.d.grid[p] == '#': s.vox.add(gridToRl(p, 0.2), Vector3(x: 1, y: 0.4, z: 1), theme.wall)
    else:
      let h = max(0.1, x.float32 * hScale * grow)
      let c = if p in onBest: theme.path else: s.cellColor(p)
      s.vox.add(gridToRl(p, h / 2), Vector3(x: 0.9, y: h, z: 0.9), c)
  let cam = s.rig.update(f)
  s.light.update(cam)
  view3D(s.rig):
    s.vox.draw(s.light)
  v.label3D(cam, gridToRl(s.d.start, 1.5), "S", 28, theme.start)
  v.label3D(cam, gridToRl(s.d.goal, s.maxDist.float32 * hScale * grow + 1.5), "E", 28, theme.goal)
  legend([(viridis(0), "near S"), (viridis(1), "far from S"), (theme.path, "on a shortest path")],
         Vector2(x: 24, y: v.height - 24), anchor = BottomLeft)

proc step*(s: State, v: Vis): bool =
  let (scene, f, t) = s.tl.at(v.frame)
  case scene
  of 0: s.intro(v, f)
  of 1: s.search(v)
  of 2: s.paths(v, t)
  else: s.voxels(v, f)
  if scene in 1..3:
    v.hud(TopRight, 380):
      h.title = "Day 0 · " & s.tl.current(v.frame)
      h.stat("visited", $s.visited & " / " & $s.reachable)
      h.stat("BFS layer", max(s.layer, 0))
      h.stat("time", v.elapsed)
      if s.found >= 0: h.check("part 1", s.found, part1(s.d))
      if scene >= 2: h.check("part 2", s.best.len, part2(s.d))
  s.tl.done(v.frame)
