## Example for core/paper.nim: a maze solved by hand on graph paper. The walls
## are outlined in fineliner (a `Sketch`, a pencil following the pen) and
## hatched in pencil, then BFS floods it the way you'd do it on paper (Lee's
## algorithm): every cell gets its distance written in, the frontier marked
## with a highlighter; the shortest path is traced back in red pen. On the side:
## a legend of marks and a small puzzle map drawn by `sketchMap`.
##   nimble vis 98        (-d:v98blue: on a blueprint, in chalk)

import vislib

const window* = WindowCfg(title: "graph paper", hold: 3)

const
  W = 41
  H = 25
  Pitch = 34'f32
  blue = defined(v98blue)
  style = when blue: blueprint else: graphPaper
  inkPen = when blue: chalk.sized(2.4) else: fineliner
  wallPen = when blue: chalk.tinted(rgb(0xc8d8f0, 150)).sized(1.2) else: pencil
  numPen = when blue: chalk.tinted(rgb(0xe8f0ff, 200)) else: pencil.tinted(rgb(0x55555f, 225))
  pathPen = when blue: chalk.tinted(rgb(0xffd060)).sized(3.5) else: redPen.sized(3.2)
  notePen = when blue: chalk else: ballpoint
  okPen = when blue: chalk.tinted(rgb(0x90ff90)) else: greenPen
  circlePen = when blue: chalk.tinted(rgb(0xff9090)) else: redPen
  fillPen = when blue: chalk.sized(4) else: marker.tinted(rgb(0x3a7bd5))
  glow = when blue: Pen(color: rgb(0x9fd0ff, 90), width: 14, wobble: 0.5, taper: 0) else: highlighter
  marks = when blue: sketchMarks.inked(chalk) else: sketchMarks
  warehouse = """
##########
#..O..O.O#
#......O.#
#.OO..O.O#
#..O@..O.#
#O#..O...#
#O..O..O.#
#.~~~~...#
#....O.1.#
##########"""

type
  Phase = enum Outline, Hatching, Flood, Trace, Notes, Done
  State = ref object
    maze: Grid[char]
    view: GridView
    paper: Paper
    sk: Sketch
    phase: Phase
    phaseStart: int
    layers: seq[seq[Pos]]
    path: seq[Pos]
    walls: seq[Pos]          # in hatching order
    hatched, layer: int
    tip: Vector2

proc genMaze(v: Vis): Grid[char] =
  ## Recursive backtracker on odd cells, a few extra openings for loops.
  result = newGrid[char](W, H, '#')
  var stack: seq[Pos] = @[(1, 1)]
  result[1, 1] = '.'
  while stack.len > 0:
    let p = stack[^1]
    var opts: seq[Pos]
    for d in Dirs4:
      let q = p + d * 2
      if q.x > 0 and q.y > 0 and q.x < W - 1 and q.y < H - 1 and result[q] == '#': opts.add q
    if opts.len == 0: (discard stack.pop; continue)
    let q = opts[v.rng.rand(opts.high)]
    result[(p.x + q.x) div 2, (p.y + q.y) div 2] = '.'
    result[q] = '.'
    stack.add q
  var n = 0
  while n < 14:
    let p: Pos = (v.rng.rand(1 .. W - 2), v.rng.rand(1 .. H - 2))
    if result[p] == '#' and (p.x + p.y) mod 2 == 1:
      result[p] = '.'
      inc n

proc bfs(g: Grid[char], s, e: Pos): (seq[seq[Pos]], seq[Pos]) =
  var prev = newGrid[Pos](g.w, g.h, (-1, -1))
  var seen = newGrid[bool](g.w, g.h)
  var layers = @[@[s]]
  seen[s] = true
  while layers[^1].len > 0 and not seen[e]:
    var next: seq[Pos]
    for p in layers[^1]:
      for q in g.neighbors(p):
        if g[q] != '#' and not seen[q]:
          seen[q] = true
          prev[q] = p
          next.add q
    layers.add next
  var path: seq[Pos]
  var p = e
  while p != (-1, -1):
    path.add p
    p = prev[p]
  path.reverse
  (layers, path)


proc sample(s: State, cell: Pos, label: string, at: Vector2) =
  ## One legend line: a sample of the mark in `cell`, its name at `at`.
  let v = s.view
  let c = v.center(cell)
  case label
  of "wall":
    s.sk.add(Pitch * 2, proc(t: float32): Vector2 = wallPen.hatchCell(v, cell, 3, upTo = t))
    s.sk.add(Pitch * 4, proc(t: float32): Vector2 = inkPen.box(v.cellRect(cell), t))
  of "frontier":
    s.sk.add(Pitch, proc(t: float32): Vector2 =
      glow.sized(Pitch * 0.62).line(c - Vector2(x: Pitch * 0.32), c + Vector2(x: Pitch * 0.32), t))
  of "distance": s.sk.write(numPen, "17", c, 19, Center)
  else: s.sk.line(pathPen, c - Vector2(x: Pitch * 0.4), c + Vector2(x: Pitch * 0.4))
  s.sk.write(notePen, label, at, 24, Left)

proc legend(s: State) =
  ## The side panel, drawn by hand after the title.
  let v = s.view
  let x0 = 44
  template row(r: int): Vector2 = v.corner((x0 + 2, r)) + Vector2(x: 8, y: Pitch / 2)
  s.sk.write(notePen, "legend", v.corner((x0, 4)) + Vector2(y: 2), 30)
  s.sk.line(notePen.sized(1.4), v.corner((x0, 5)) + Vector2(y: 6), v.corner((x0 + 4, 5)) + Vector2(y: 4))
  let samples = [(6, "wall"), (8, "frontier"), (10, "distance"), (12, "path")]
  for (y, label) in samples: s.sample((x0, y), label, row(y))
  # a few more marks
  let y = 14
  let c = proc(dx: int): Vector2 = v.center((x0 + dx, y))
  s.sk.circle(circlePen, c(0), Pitch * 0.35)
  s.sk.add(Pitch, proc(t: float32): Vector2 = inkPen.cross(c(2), Pitch * 0.3, t))
  s.sk.add(Pitch, proc(t: float32): Vector2 = okPen.tick(c(4), Pitch * 0.3, t))
  s.sk.add(Pitch * 1.5, proc(t: float32): Vector2 = inkPen.arrow(c(6) - Vector2(x: 14), c(7) + Vector2(x: 6), upTo = t))
  s.sk.add(Pitch * 3, proc(t: float32): Vector2 = fillPen.scribble(v.cellRect((x0 + 9, y), 4), t))
  s.sk.add(1, proc(t: float32): Vector2 = inkPen.dot(c(11), 5))
  s.sk.write(notePen, "sketchMap:", v.corner((x0, 16)) + Vector2(y: 4), 26)

proc init*(v: Vis): State =
  result = State(maze: genMaze(v))
  result.maze[1, 1] = 'S'
  result.maze[W - 2, H - 2] = 'E'
  (result.layers, result.path) = bfs(result.maze, (1, 1), (W - 2, H - 2))
  result.view = gridView(W, H, Pitch, 0, Vector2(x: 2 * Pitch - 14, y: 4 * Pitch - 4))
  result.paper = newPaper(v, result.view, style)
  result.sk = Sketch(speed: 150, lift: 10)
  let s = result
  s.sk.write(notePen.sized(2.2), "A maze, solved by hand", s.view.corner((0, -3)) + Vector2(y: 8), 48)
  s.legend()
  # walls: the outline, long runs first
  var borders = outline(s.maze, proc(c: char): bool = c == '#')
  borders.sort(proc(a, b: Border): int = cmp(s.view.length(b), s.view.length(a)))
  for e in borders: s.sk.border(inkPen, s.view, e)
  for p, c in s.maze:
    if c == '#': s.walls.add p
  s.walls.sort(proc(a, b: Pos): int = cmp(a.x + a.y, b.x + b.y))
  # the small map on the side, drawn at once when the outline is done
  s.phase = Outline

proc start(s: State, p: Phase, v: Vis) =
  s.phase = p
  s.phaseStart = v.frame

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  let t = f - s.phaseStart
  s.paper.draw()
  var pencilBody = rgb(0xf2c230)
  case s.phase
  of Outline:
    if s.sk.update(s.paper):
      let side = parseGrid(warehouse)
      let sv = gridView(side.w, side.h, Pitch, 0, s.view.corner((44, 17)))
      s.paper.ink: sketchMap(sv, side, marks)
      s.start(Hatching, v)
    elif f mod 3 == 0: v.audio.click(2400 + 400 * (f mod 7).float32, 0.14, panX(s.sk.tip.x, v.width.float))
    s.tip = s.sk.tip
  of Hatching:
    let upto = min(s.walls.len, (t + 1) * s.walls.len div v.seconds(2))
    let (lo, hi) = (s.hatched, upto)
    s.paper.ink:
      for i in lo ..< hi: wallPen.hatchCell(s.view, s.walls[i])
    if hi > lo: s.tip = s.view.center(s.walls[hi - 1])
    s.hatched = hi
    if f mod 4 == 0: v.audio.click(1500, 0.1, panX(s.tip.x, v.width.float))
    if s.hatched >= s.walls.len:
      s.sk = Sketch(speed: 30, lift: 6)
      s.sk.write(okPen, "S", s.view.center((1, 1)), Pitch * 1.2, Center)
      s.sk.write(circlePen, "E", s.view.center((W - 2, H - 2)), Pitch * 1.2, Center)
      s.start(Flood, v)
  of Flood:
    if not s.sk.finished:
      s.sk.update(s.paper)
      s.tip = s.sk.tip
    else:
      # a layer every 4 frames: the previous frontier gets its numbers, the new one a highlighter
      let target = min(s.layers.high, t div 4)
      while s.layer < target:
        inc s.layer
        let layer = s.layers[s.layer - 1]
        let d = s.layer - 1
        if d > 0:
          s.paper.ink:
            for p in layer: numPen.write($d, s.view.center(p), (if d < 100: 19 else: 16), Center)
        if layer.len > 0:
          s.tip = s.view.center(layer[^1])
          v.audio.pluck(mapNote(d.float, 0, s.layers.len.float, 3), 0.28, panX(s.tip.x, v.width.float))
      for p in s.layers[s.layer]:
        glow.sized(Pitch * 0.62).boiling(f, 8).line(s.view.center(p) - Vector2(x: Pitch * 0.32),
                                                    s.view.center(p) + Vector2(x: Pitch * 0.32))
      if s.layer >= s.layers.high:
        s.sk = Sketch(speed: 14, lift: 0)
        s.sk.path(pathPen, s.view, s.path)
        s.sk.circle(pathPen.sized(2.4), s.view.center(s.path[0]), Pitch * 0.48)
        s.sk.circle(pathPen.sized(2.4), s.view.center(s.path[^1]), Pitch * 0.48)
        v.audio.sweep(300, 900, 0.4, 0.15)
        s.start(Trace, v)
  of Trace:
    pencilBody = rgb(0xd03a3a)
    if s.sk.update(s.paper):
      let p = s.view.corner((0, H)) + Vector2(y: 12)
      let note = "BFS: " & $s.layers.high & " layers, shortest path: " & $s.path.high & " steps"
      let w = textWidth(note, 28)
      s.sk = Sketch(speed: 12, lift: 6)
      s.sk.write(notePen, note, p, 28)
      s.sk.line(circlePen, p + Vector2(x: w * 0.47, y: 40), p + Vector2(x: w, y: 38))
      s.sk.add(Pitch, proc(t: float32): Vector2 = okPen.sized(3).tick(p + Vector2(x: w + 28, y: 18), 14, t))
      v.audio.chord([60, 64, 67, 72], 0.8, 0.12)
      s.start(Notes, v)
    elif f mod 5 == 0: v.audio.click(900, 0.14, panX(s.sk.tip.x, v.width.float))
    s.tip = s.sk.tip
  of Notes:
    if s.sk.update(s.paper): s.start(Done, v)
    s.tip = s.sk.tip
  of Done:
    s.tip = s.tip + (Vector2(x: v.width.float32 + 200, y: -200) - s.tip) * 0.06
  drawPencil(s.tip, body = pencilBody)
  s.phase == Done and f - s.phaseStart > v.seconds(1.5)
