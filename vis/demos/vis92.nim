## Example for core/grid2d.nim and core/canvas.nim: a generated maze solved by
## BFS (FlashMap frontier, drawPath, Trail), a Viewport following the action,
## glyphs (incl. box-drawing runes)/stamps, a Canvas accumulating a plot, a World2D polyline and a dense
## PixelPlot (rule 30).

import std/[random, unicode]
import vislib

const window* = when defined(v92small): WindowCfg(title: "grid2d / canvas demo", width: 1600, height: 900)
                 else: WindowCfg(title: "grid2d / canvas demo")

const N = 141
const LayersPerFrame = 3

type State = ref object
  maze: Grid[char]
  layers: seq[seq[Pos]]          # BFS cells by distance from S
  path: seq[Pos]                 # S..E
  view: GridView
  fm: FlashMap
  visited: Grid[Color]           # settled flashes
  tip: Trail[Pos]
  vp: Viewport
  glyphs: Grid[Rune]
  gview: GridView
  plotCanvas: Canvas
  history: seq[tuple[x, y: float]]
  ca: PixelPlot
  caRow: int
  lastPt: Vector2
  plotArea, canvasPos, worldArea: Rectangle  # layout, derived from the scene size

proc genMaze(v: Vis): Grid[char] =
  ## Recursive backtracker on odd cells, plus a few extra openings for loops.
  result = newGrid[char](N, N, '#')
  var stack: seq[Pos] = @[(1, 1)]
  result[1, 1] = '.'
  while stack.len > 0:
    let p = stack[^1]
    var opts: seq[Pos]
    for d in Dirs4:
      let q = p + d * 2
      if q.x > 0 and q.y > 0 and q.x < N - 1 and q.y < N - 1 and result[q] == '#': opts.add q
    if opts.len == 0: (discard stack.pop; continue)
    let q = opts[v.rng.rand(opts.high)]
    result[(p.x + q.x) div 2, (p.y + q.y) div 2] = '.'
    result[q] = '.'
    stack.add q
  for _ in 0 ..< 400:
    let x = v.rng.rand(1 .. N - 2)
    let y = v.rng.rand(1 .. N - 2)
    if (x + y) mod 2 == 1: result[x, y] = '.'
  result[1, 1] = 'S'
  result[N - 2, N - 2] = 'E'

proc runeGrid(s: string): Grid[Rune] =
  let rows = s.strip.splitLines
  result = newGrid[Rune](rows[0].runeLen, rows.len)
  for y, row in rows:
    for x, r in row.toRunes: result[x, y] = r

proc bfs(g: Grid[char], s, e: Pos): (seq[seq[Pos]], seq[Pos]) =
  var dist = newGrid[int](g.w, g.h, -1)
  var prev = newGrid[Pos](g.w, g.h, (-1, -1))
  var layers: seq[seq[Pos]] = @[@[s]]
  dist[s] = 0
  while layers[^1].len > 0:
    var next: seq[Pos]
    for p in layers[^1]:
      for q in g.neighbors(p):
        if g[q] != '#' and dist[q] < 0:
          dist[q] = dist[p] + 1
          prev[q] = p
          next.add q
    layers.add next
  layers.setLen(layers.len - 1)
  var path: seq[Pos]
  var p = e
  while p != (-1, -1):
    path.add p
    p = prev[p]
  path.reverse
  (layers, path)

proc init*(v: Vis): State =
  result = State(maze: genMaze(v))
  (result.layers, result.path) = bfs(result.maze, (1, 1), (N - 2, N - 2))
  # maze: a square on the left; panels in the column to its right
  let (W, H) = (v.width, v.height)
  let x0 = H + 20
  let rw = W - x0 - 20
  let top = (H * 0.27).round
  let y1 = 40 + top + 50
  let ph = (H * 0.5).round
  result.view = fitGrid(N, N, Rectangle(x: 0, y: 0, width: H, height: H), gap = 0)
  result.fm = initFlashMap(N, N)
  result.visited = newGrid[Color](N, N, Blank)
  result.tip = initTrail[Pos](40)
  result.vp = initViewport(Rectangle(x: x0, y: 40, width: rw / 2 - 10, height: top), zoom = 3)
  result.glyphs = runeGrid("""
┌──────┬───────┐
│......│.......│
├──AoC.2026──┤▓▒
│......│.......│
│..S~~~~~~~~E..│
│░▒▓█▄▀▌▐▁▃▅▇..│
└──────┴───────┘""")
  result.gview = fitGrid(result.glyphs.w, result.glyphs.h, Rectangle(x: x0 + rw / 2 + 10, y: 40, width: rw / 2 - 10, height: top), gap = 2)
  result.plotArea = Rectangle(x: x0 + (rw - 240 - ph) / 2, y: y1, width: ph, height: ph)
  result.canvasPos = Rectangle(x: x0 + rw - 220, y: y1, width: 220, height: ph)
  result.worldArea = Rectangle(x: x0, y: y1 + ph + 20, width: rw, height: H - (y1 + ph + 20) - 10)
  result.plotCanvas = newCanvas(220, ph.int, Color(r: 10, g: 10, b: 28, a: 255))
  result.ca = newPixelPlot(600, 600, Color(r: 8, g: 8, b: 20, a: 255))
  result.ca[300, 0] = White

proc stepCA(s: State) =
  ## Rule 30, a few rows per frame.
  for _ in 0 ..< 6:
    if s.caRow >= s.ca.h - 1: return
    let y = s.caRow
    for x in 0 ..< s.ca.w:
      let l = x > 0 and s.ca[x - 1, y].r > 128
      let c = s.ca[x, y].r > 128
      let r = x < s.ca.w - 1 and s.ca[x + 1, y].r > 128
      let on = l xor (c or r)
      s.ca[x, y + 1] = if on: White else: colorFromHSV(float32(x xor (y + 1)) mod 360, 0.6, 0.25)
    inc s.caRow

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  let maxLayer = min(s.layers.high, (f + 1) * LayersPerFrame - 1)
  let found = s.path.len > 0 and maxLayer >= s.path.high
  # new BFS layers flash white -> visited blue (kept); delayed by their order inside the frame
  for d in f * LayersPerFrame .. maxLayer:
    for p in s.layers[d]:
      s.fm.flash(p, f + (d mod LayersPerFrame), 24, White, Color(r: 40, g: 70, b: 150, a: 255), keep = true)
  let traced = if found: (f - s.path.high div LayersPerFrame) * 4 else: 0   # path cells traced so far
  let tipIdx = min(s.path.high, traced)
  var tip: Pos = (1, 1)
  if found: tip = s.path[tipIdx]
  else:  # the frontier cell closest to E
    for p in s.layers[maxLayer]:
      if p.x + p.y > tip.x + tip.y: tip = p
  if found: s.tip.add tip     # the trail follows the path tracer

  # main maze
  s.view.drawMap(s.maze)
  s.view.drawGrid(s.visited)
  s.view.draw(s.fm, f, s.visited)
  s.view.drawPoints([(1, 1)], theme.green)
  s.view.fillCell((N - 2, N - 2), theme.gold)
  if found and tipIdx > 0: s.view.drawPath(s.path.toOpenArray(0, tipIdx), theme.gold)
  s.view.draw(s.tip, Pink)
  s.view.highlight(tip, RayWhite, f)
  let mouseCell = s.view.cellAt(v.mouse)
  if mouseCell.isSome: s.view.outlineCell(mouseCell.get, Yellow, 2)

  # zoomed viewport following the tip
  s.vp.follow(s.view, tip, 0.6)
  s.vp.zoomTo(if found: 5 else: 3, 0.97)
  s.vp.clampTo(s.view.bounds)
  let cv = s.view.culled(s.vp)
  drawRectangle(s.vp.area, Black)
  withCamera(s.vp):
    cv.drawMap(s.maze)
    cv.drawGrid(s.visited)
    cv.draw(s.fm, f)
    if found and tipIdx > 0: cv.drawPath(s.path.toOpenArray(0, tipIdx), theme.gold)
    cv.draw(s.tip, Pink, inset = 1)
    cv.highlight(tip, RayWhite, f)
  drawRectangleLines(s.vp.area, 2, Gray)
  text("Viewport zoom " & formatFloat(s.vp.cam.zoom, ffDecimal, 1) & "  live flashes " & $s.fm.len,
       Vector2(x: s.vp.area.x, y: 12), 20, LightGray)

  # glyph panel
  let colorOf = proc(c: Rune): Color =
    if c.int >= 0x2500: return (if c.int >= 0x2580: Orange else: Color(r: 140, g: 140, b: 220, a: 255))
    case c.int
    of '.'.ord: Blank
    of 'S'.ord: theme.green
    of 'E'.ord: theme.gold
    of '~'.ord: SkyBlue
    else: RayWhite
  s.gview.drawGrid(s.glyphs, proc(c: Rune, p: Pos): Color = (if c.int in 0x2500 .. 0x257F: Color(r: 30, g: 30, b: 60, a: 255) else: theme.floor))
  s.gview.drawStamp((10, 1), ["X.X", ".X.", "X.X"], fade(Red, 0.5), inset = 3)
  s.gview.drawPath([(1, 3), (5, 3)], fade(Lime, 0.6), s.gview.cellSize * 0.6)
  s.gview.drawGlyphs(s.glyphs, colorOf)
  s.gview.highlight((3 + (f div 10) mod 9, 4), Orange, f)
  text("drawGlyphs / drawStamp", Vector2(x: s.gview.origin.x, y: 12), 20, LightGray)

  # canvas: frontier size over time, accumulated (no history redraw)
  let frontier = if maxLayer < s.layers.len: s.layers[maxLayer].len else: 0
  let ch = s.plotCanvas.height.float32
  let pt = Vector2(x: 10 + min(200'f32, frontier.float32 * 4), y: 10 + min(ch - 20, f.float32 * 1.5))
  if f > 0 and pt.y < ch - 10:
    s.plotCanvas.draw:
      drawLine(Vector2(x: 10, y: pt.y), pt, 2, fade(SkyBlue, 0.25))
      drawLine(s.lastPt, pt, 3, fade(Gold, 0.7))
  s.lastPt = pt
  beginBlendMode(Additive)   # glow on top of the canvas: blit must hand Additive back
  drawCircle(Vector2(x: s.canvasPos.x + 60, y: s.canvasPos.y + s.canvasPos.height - 40), 30, fade(Red, 0.6))
  s.plotCanvas.blit(s.canvasPos, restore = Additive)
  drawCircle(Vector2(x: s.canvasPos.x + 80, y: s.canvasPos.y + s.canvasPos.height - 40), 30, fade(Red, 0.6))
  drawCircle(Vector2(x: s.canvasPos.x + 110, y: s.canvasPos.y + s.canvasPos.height - 40), 30, fade(Lime, 0.6))
  endBlendMode()
  text("Canvas", Vector2(x: s.canvasPos.x, y: s.canvasPos.y - 20), 16, LightGray)

  # world2d: visited cells (scaled to millions) vs frame, refit every frame
  var visited = 0
  for d in 0 .. maxLayer: visited += s.layers[d].len
  s.history.add (f.float * 1e5, visited.float * 1e6)
  let w = fitWorld(s.history, s.worldArea, margin = 12, flipY = true, uniform = false)
  drawRectangle(w.area, Color(r: 20, g: 20, b: 40, a: 255))
  w.drawPolyline(s.history, Lime, 2)
  w.drawDot(s.history[^1], 5, Lime)
  text("World2D", Vector2(x: s.worldArea.x + 8, y: s.worldArea.y + 4), 16, LightGray)

  # pixel plot
  s.stepCA()
  s.ca.draw(s.plotArea)
  text("PixelPlot 600x600", Vector2(x: s.plotArea.x, y: s.plotArea.y - 20), 16, LightGray)

  traced >= s.path.high + 120 and s.caRow >= s.ca.h - 1
