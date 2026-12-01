## 2D grids: the bread and butter of AoC visuals (mazes, maps, automata).
##
## * `GridView` maps cells of a `Grid[T]` (src/common.nim) to scene pixels.
##   `fitGrid` picks a square cell size that fits an area and centres the
##   grid, so there are no per-day magic offsets (`x*8 + 440`).
## * Drawing helpers: `fillCell`, `outlineCell`, `drawGrid`, `drawMap`,
##   `drawGlyphs`, `drawPoints`, `drawPath`, `drawStamp`, `highlight`.
## * `FlashMap`: cells that flash and fade over a number of frames.
## * `Trail[T]`: ring buffer of recent positions / paths that fade with age.
## * `Viewport`: Camera2D follower for grids larger than the screen
##   (`withCamera(vp): body`, `view.culled(vp)` to skip invisible cells).
## * `World2D`: fits a huge (float or integer) coordinate space into an area,
##   replacing hand-picked SCALE constants.
##
## For grids whose cells end up smaller than ~2px use `PixelPlot`
## (core/canvas.nim): one texture upload beats a million rectangles.

import std/[math, unicode]
import raylib, asciiray, palette
import common

# ---------------------------------------------------------------------------
# GridView

type GridView* = object
  ## Placement of a `cols` x `rows` grid in the scene.
  cols*, rows*: int
  origin*: Vector2   ## top-left corner of cell (0, 0)
  pitch*: float32    ## distance between neighbouring cells
  gap*: float32      ## empty space between cells; cell size = pitch - gap
  lo*, hi*: Pos      ## cells the multi-cell draw procs visit (hi exclusive), see `culled`

func gridView*(cols, rows: int, pitch: float32, gap = 0'f32, origin = Vector2()): GridView =
  ## A grid with a fixed cell pitch, e.g. a world for a `Viewport`.
  GridView(cols: cols, rows: rows, origin: origin, pitch: pitch, gap: gap, hi: (cols, rows))

func fitGrid*(cols, rows: int, area: Rectangle, gap = 1.0, margin = 8.0, snap = true): GridView =
  ## Largest square cells that fit `area` (minus `margin`), centred. The gap is
  ## dropped when cells get smaller than 4px; `snap` rounds the pitch (from
  ## 3px) and origin to whole pixels for crisp edges. An empty grid gets
  ## pitch 0 at the centre of `area`.
  if cols <= 0 or rows <= 0:
    return gridView(max(cols, 0), max(rows, 0), 0, 0, Vector2(x: area.x + area.width / 2, y: area.y + area.height / 2))
  let w = area.width.float - 2 * margin
  let h = area.height.float - 2 * margin
  var g = gap
  var pitch = min((w + g) / cols.float, (h + g) / rows.float)
  if pitch < 4:
    g = 0
    pitch = min(w / cols.float, h / rows.float)
  if snap and pitch >= 3: pitch = floor(pitch)
  let gw = cols.float * pitch - g
  let gh = rows.float * pitch - g
  var o = Vector2(x: float32(area.x.float + (area.width.float - gw) / 2),
                  y: float32(area.y.float + (area.height.float - gh) / 2))
  if snap: o = Vector2(x: o.x.round, y: o.y.round)
  gridView(cols, rows, pitch.float32, g.float32, o)

func cellSize*(view: GridView): float32 {.inline.} =
  ## Side of a cell without the gap.
  view.pitch - view.gap

func bounds*(view: GridView): Rectangle =
  ## The whole grid's rectangle in scene pixels.
  Rectangle(x: view.origin.x, y: view.origin.y,
            width: view.cols.float32 * view.pitch - view.gap,
            height: view.rows.float32 * view.pitch - view.gap)

func cellRect*(view: GridView, x, y: int, inset = 0'f32): Rectangle {.inline.} =
  ## Pixel rectangle of cell (x, y), shrunk by `inset`.
  let s = view.pitch - view.gap - 2 * inset
  Rectangle(x: view.origin.x + x.float32 * view.pitch + inset,
            y: view.origin.y + y.float32 * view.pitch + inset, width: s, height: s)

func cellRect*(view: GridView, p: Pos, inset = 0'f32): Rectangle {.inline.} = view.cellRect(p.x, p.y, inset)

func center*(view: GridView, x, y: int): Vector2 {.inline.} =
  ## Centre of a cell in scene pixels.
  let h = (view.pitch - view.gap) / 2
  Vector2(x: view.origin.x + x.float32 * view.pitch + h, y: view.origin.y + y.float32 * view.pitch + h)

func center*(view: GridView, p: Pos): Vector2 {.inline.} = view.center(p.x, p.y)

func cellAt*(view: GridView, pt: Vector2): Option[Pos] =
  ## Cell under a scene point (e.g. `v.mouse`), if any.
  if view.pitch <= 0: return none(Pos)
  let x = floor((pt.x - view.origin.x) / view.pitch).int
  let y = floor((pt.y - view.origin.y) / view.pitch).int
  if x >= 0 and y >= 0 and x < view.cols and y < view.rows: some((x, y)) else: none(Pos)

func culled*(view: GridView, visible: Rectangle): GridView =
  ## Restricts drawing to cells overlapping `visible` (scene/world pixels).
  result = view
  if view.pitch <= 0: return
  result.lo = (max(0, floor((visible.x - view.origin.x) / view.pitch).int),
               max(0, floor((visible.y - view.origin.y) / view.pitch).int))
  result.hi = (min(view.cols, ceil((visible.x + visible.width - view.origin.x) / view.pitch).int),
               min(view.rows, ceil((visible.y + visible.height - view.origin.y) / view.pitch).int))

func inRange(view: GridView, p: Pos): bool {.inline.} =
  p.x >= view.lo.x and p.y >= view.lo.y and p.x < view.hi.x and p.y < view.hi.y

# ---------------------------------------------------------------------------
# Drawing

# Single-cell procs (fillCell, outlineCell, highlight) and drawPath ignore
# lo..hi; the multi-cell ones (drawGrid, drawMap, drawGlyphs, drawPoints,
# drawStamp, FlashMap, Trail[Pos]) only visit cells in range.

proc fillCell*(view: GridView, p: Pos, color: Color, inset = 0'f32) {.inline.} =
  ## Fills one cell.
  drawRectangle(view.cellRect(p, inset), color)

proc outlineCell*(view: GridView, p: Pos, color: Color, thick = 1'f32, inset = 0'f32) =
  ## Outlines one cell.
  drawRectangleLines(view.cellRect(p, inset), thick, color)

template fillRuns(view: GridView, grid: Grid, colorAt: untyped) =
  ## Fills the visible cells with `colorAt(x, y)`, skipping transparent ones.
  ## Without a gap, runs of equal colour in a row become one rectangle.
  let xe = min(view.hi.x, grid.w)
  for y in view.lo.y ..< min(view.hi.y, grid.h):
    var runStart = -1
    var runColor: Color
    template flush(x1: int) =
      if runStart >= 0 and runColor.a > 0:
        if view.gap > 0:
          for i in runStart ..< x1: drawRectangle(view.cellRect(i, y), runColor)
        else:
          let r = view.cellRect(runStart, y)
          drawRectangle(Rectangle(x: r.x, y: r.y, width: (x1 - runStart).float32 * view.pitch, height: r.height), runColor)
    for x in view.lo.x ..< xe:
      let c = colorAt(x, y)
      if runStart >= 0 and c == runColor: continue
      flush(x)
      (runStart, runColor) = (x, c)
    flush(xe)

proc drawGrid*[T](view: GridView, grid: Grid[T], colorOf: proc(v: T, p: Pos): Color) =
  ## Fills every cell with `colorOf(value, pos)`; transparent colours are skipped.
  template at(x, y: int): Color = colorOf(grid.data[y * grid.w + x], (x, y))
  view.fillRuns(grid, at)

proc drawGrid*[T](view: GridView, grid: Grid[T], colorOf: proc(v: T): Color) =
  template at(x, y: int): Color = colorOf(grid.data[y * grid.w + x])
  view.fillRuns(grid, at)

proc drawGrid*(view: GridView, grid: Grid[Color]) =
  ## A grid of colours as is, e.g. the `settled` grid of a `FlashMap`.
  template at(x, y: int): Color = grid.data[y * grid.w + x]
  view.fillRuns(grid, at)

proc drawMap*(view: GridView, grid: Grid[char], palette = mazePalette, default = Gray) =
  ## Character map coloured by `palette` (palette.mazePalette by default: walls,
  ## floor, start/end, robot, boxes, arrows, digits...); unknown characters get `default`.
  var lut: array[char, Color]
  for c in char.low .. char.high: lut[c] = palette.getOrDefault(c, default)
  template at(x, y: int): Color = lut[grid.data[y * grid.w + x]]
  view.fillRuns(grid, at)

proc drawGlyphs*[T](view: GridView, grid: Grid[T], colorOf: proc(v: T): Color, glyphOf: proc(v: T): Rune = nil,
                    scale = 0.9'f32) =
  ## Draws each cell's character centred in the cell (font sized to the cell).
  ## `T` is `char` / `Rune` or give `glyphOf`; ' ' and transparent colours are skipped.
  ## Box-drawing and block runes (U+2500-259F) are drawn as shapes like in
  ## `AsciiRay`, spanning the gap so lines join.
  let size = max(4'i32, int32(view.cellSize * scale))
  let f = font(size).unsafeAddr
  let adv = measure("M", size).x
  for y in view.lo.y ..< min(view.hi.y, grid.h):
    for x in view.lo.x ..< min(view.hi.x, grid.w):
      let v = grid.data[y * grid.w + x]
      let c = colorOf(v)
      if c.a == 0: continue
      let r = if glyphOf != nil: glyphOf(v)
              else:
                when T is char: Rune(ord(v))
                elif T is Rune: v
                else: Rune('?')
      if r == Rune(' ') or drawShape(r, view.cellRect(x, y, -view.gap / 2), c): continue
      let ctr = view.center(x, y)
      drawTextCodepoint(f[], r, Vector2(x: (ctr.x - adv / 2).round, y: (ctr.y - size.float32 / 2).round), size.float32, c)

proc drawPoints*(view: GridView, pts: openArray[Pos], color: Color, inset = 0'f32) =
  ## Fills the given cells.
  for p in pts:
    if view.inRange(p): drawRectangle(view.cellRect(p, inset), color)

proc drawPoints*(view: GridView, pts: HashSet[Pos], color: Color, inset = 0'f32) =
  for p in pts:
    if view.inRange(p): drawRectangle(view.cellRect(p, inset), color)

proc drawPath*(view: GridView, pts: openArray[Pos], color: Color, thick = 0'f32) =
  ## Polyline through cell centres with round joints; `thick` 0 = 30% of a cell.
  ## Animate with `pts.toOpenArray(0, n)`.
  let t = if thick > 0: thick else: max(1.5'f32, view.cellSize * 0.3)
  if pts.len == 0: return
  if pts.len == 1 or t > 2: drawCircle(view.center(pts[0]), t / 2, color)
  for i in 1 ..< pts.len:
    let a = view.center(pts[i - 1])
    let b = view.center(pts[i])
    drawLine(a, b, t, color)
    if t > 2: drawCircle(b, t / 2, color)

proc drawStamp*(view: GridView, at: Pos, pattern: openArray[string], color: Color, inset = 0'f32) =
  ## Fills cells where `pattern` (rows of text, top-left at `at`) has anything
  ## but ' ' or '.', e.g. a sprite or the shape of a rock.
  for dy, row in pattern:
    for dx, ch in row:
      if ch notin {' ', '.'}:
        let p = (at.x + dx, at.y + dy)
        if view.inRange(p): drawRectangle(view.cellRect(p, inset), color)

proc highlight*(view: GridView, p: Pos, color: Color, frame: int, period = 40) =
  ## Pulsing outline around a cell (cursor, current position).
  let t = 0.5'f32 + 0.5'f32 * sin(frame.float32 * 2 * PI / period.float32)
  let grow = view.pitch * (0.1 + 0.25 * t)
  var r = view.cellRect(p)
  r = Rectangle(x: r.x - grow, y: r.y - grow, width: r.width + 2 * grow, height: r.height + 2 * grow)
  drawRectangleLines(r, max(1.5'f32, view.pitch * 0.15), fade(color, 0.55 + 0.45 * t))

# ---------------------------------------------------------------------------
# FlashMap

type
  Flash = object
    p: Pos
    start, frames: int32
    a, b: Color
    keep: bool
  FlashMap* = object
    ## Cells that blend from one colour to another over a number of frames.
    w, h: int
    slot: seq[int32]      # cell -> index + 1 into `flashes`, 0 = none
    flashes: seq[Flash]

proc initFlashMap*(w, h: int): FlashMap =
  ## No flashes, for a w x h grid.
  FlashMap(w: w, h: h, slot: newSeq[int32](w * h))

func len*(fm: FlashMap): int = fm.flashes.len

proc clear*(fm: var FlashMap) =
  for f in fm.flashes: fm.slot[f.p.y * fm.w + f.p.x] = 0
  fm.flashes.setLen(0)

proc flash*(fm: var FlashMap, p: Pos, frame: int, frames = 30, fromColor = White, toColor = Blank, keep = false) =
  ## Starts a flash of cell `p` at `frame` (usually `v.frame`; a later frame
  ## delays it). With `keep` the cell stays `toColor` afterwards, otherwise it
  ## disappears. Re-flashing a cell replaces its flash.
  assert fm.w > 0, "FlashMap not initialised: use initFlashMap(w, h)"
  if p.x < 0 or p.y < 0 or p.x >= fm.w or p.y >= fm.h: return
  let f = Flash(p: p, start: frame.int32, frames: max(1, frames).int32, a: fromColor, b: toColor, keep: keep)
  let i = fm.slot[p.y * fm.w + p.x]
  if i > 0: fm.flashes[i - 1] = f
  else:
    fm.flashes.add f
    fm.slot[p.y * fm.w + p.x] = fm.flashes.len.int32

proc drawImpl(view: GridView, fm: var FlashMap, frame: int, inset: float32, settled: ptr Grid[Color]) =
  var i = 0
  while i < fm.flashes.len:
    let f = fm.flashes[i]
    let t = (frame - f.start).float32 / f.frames.float32
    if t >= 0 and (t < 1 or f.keep) and view.inRange(f.p):
      drawRectangle(view.cellRect(f.p, inset), colorLerp(f.a, f.b, min(t, 1)))
    if t >= 1 and (not f.keep or settled != nil):
      if f.keep: settled[][f.p] = f.b
      fm.slot[f.p.y * fm.w + f.p.x] = 0
      fm.flashes[i] = fm.flashes[^1]
      fm.flashes.setLen(fm.flashes.len - 1)
      if i < fm.flashes.len: fm.slot[fm.flashes[i].p.y * fm.w + fm.flashes[i].p.x] = int32(i + 1)
      continue
    inc i

proc draw*(view: GridView, fm: var FlashMap, frame: int, inset = 0'f32) =
  ## Draws all live flashes as of `frame` and forgets finished ones (`keep`
  ## flashes stay live; see the `settled` overload for many of them).
  view.drawImpl(fm, frame, inset, nil)

proc draw*(view: GridView, fm: var FlashMap, frame: int, settled: var Grid[Color], inset = 0'f32) =
  ## Like `draw`, but finished `keep` flashes are moved into `settled` (a
  ## `w` x `h` grid you draw with `drawGrid` *before* the flashes), so a BFS
  ## costs its frontier per frame, not everything it visited.
  assert settled.w == fm.w and settled.h == fm.h, "settled grid must match the FlashMap size"
  view.drawImpl(fm, frame, inset, settled.addr)

# ---------------------------------------------------------------------------
# Trail

type Trail*[T] = object
  ## Ring buffer of the last `capacity` items (positions, paths...).
  items: seq[T]
  head, count: int

proc initTrail*[T](capacity: int): Trail[T] =
  ## An empty trail keeping the last `capacity` items.
  Trail[T](items: newSeq[T](max(1, capacity)))

func len*[T](t: Trail[T]): int = t.count
func capacity*[T](t: Trail[T]): int = t.items.len

proc clear*[T](t: var Trail[T]) = (t.head, t.count) = (0, 0)

proc add*[T](t: var Trail[T], x: T) =
  ## Appends, dropping the oldest item when full (a default `Trail` holds 64).
  if t.items.len == 0: t.items.setLen(64)
  t.items[t.head] = x
  t.head = (t.head + 1) mod t.items.len
  t.count = min(t.count + 1, t.items.len)

iterator aged*[T](t: Trail[T]): (int, lent T) =
  ## (age, item), oldest first; the newest item has age 0.
  for age in countdown(t.count - 1, 0):
    yield (age, t.items[(t.head - 1 - age + 2 * t.items.len) mod t.items.len])

func alpha*[T](t: Trail[T], age: int): float32 =
  ## Fade factor for an item of `age`: 1 for the newest, towards 0 at capacity.
  1 - age.float32 / max(1, t.items.len).float32

proc draw*(view: GridView, t: Trail[Pos], color: Color, inset = 0'f32) =
  ## Cells, fading with age.
  for age, p in t.aged:
    if view.inRange(p): drawRectangle(view.cellRect(p, inset), fade(color, color.a.float32 / 255 * t.alpha(age)))

proc draw*(view: GridView, t: Trail[seq[Pos]], color: Color, thick = 0'f32) =
  ## Paths, fading with age.
  for age, path in t.aged:
    view.drawPath(path, fade(color, color.a.float32 / 255 * t.alpha(age)), thick)

# ---------------------------------------------------------------------------
# Viewport

type Viewport* = object
  ## A Camera2D showing part of a larger world in the scene rectangle `area`.
  cam*: Camera2D
  area*: Rectangle

proc initViewport*(area: Rectangle, zoom = 1'f32, target = Vector2()): Viewport =
  ## `target` (world point) is shown at the centre of `area`.
  Viewport(area: area, cam: Camera2D(offset: Vector2(x: area.x + area.width / 2, y: area.y + area.height / 2),
                                     target: target, zoom: zoom))

func toWorld*(vp: Viewport, pt: Vector2): Vector2 =
  ## World point under scene point `pt`.
  getScreenToWorld2D(pt, vp.cam)
func toScreen*(vp: Viewport, pt: Vector2): Vector2 =
  ## Scene point of world point `pt`.
  getWorldToScreen2D(pt, vp.cam)

func zoom(vp: Viewport): float32 {.inline.} = (if vp.cam.zoom > 0: vp.cam.zoom else: 1)

func visible*(vp: Viewport): Rectangle =
  ## The world rectangle currently shown (ignores rotation).
  let w = vp.area.width / vp.zoom
  let h = vp.area.height / vp.zoom
  Rectangle(x: vp.cam.target.x - w / 2, y: vp.cam.target.y - h / 2, width: w, height: h)

func culled*(view: GridView, vp: Viewport): GridView = view.culled(vp.visible)
  ## Only the cells the viewport shows.

proc follow*(vp: var Viewport, goal: Vector2, smoothing = 0.85'f32) =
  ## Moves the camera towards `goal` once per frame: 0 snaps, 0.95 is lazy.
  vp.cam.target = Vector2(x: goal.x + (vp.cam.target.x - goal.x) * smoothing,
                          y: goal.y + (vp.cam.target.y - goal.y) * smoothing)

proc follow*(vp: var Viewport, view: GridView, p: Pos, smoothing = 0.85'f32) =
  ## Follows the centre of cell `p`.
  vp.follow(view.center(p), smoothing)

proc zoomTo*(vp: var Viewport, zoom: float32, smoothing = 0.85'f32) =
  ## Eases the zoom (geometrically) towards `zoom`.
  vp.cam.zoom = exp(ln(zoom) + (ln(vp.zoom) - ln(zoom)) * smoothing)

proc clampTo*(vp: var Viewport, world: Rectangle) =
  ## Keeps the view inside `world` (centres it on an axis where it fits).
  let v = vp.visible
  template axis(t: var float32, lo, size, vsize: float32) =
    t = if vsize >= size: lo + size / 2 else: clamp(t, lo + vsize / 2, lo + size - vsize / 2)
  axis(vp.cam.target.x, world.x, world.width, v.width)
  axis(vp.cam.target.y, world.y, world.height, v.height)

template withCamera*(vp: Viewport, body: untyped) =
  ## Draws `body` in world coordinates, clipped to `vp.area`.
  beginScissorMode(vp.area.x.int32, vp.area.y.int32, vp.area.width.int32, vp.area.height.int32)
  beginMode2D(vp.cam)
  body
  endMode2D()
  endScissorMode()

# ---------------------------------------------------------------------------
# World2D

type World2D* = object
  ## Mapping of a (possibly huge) world rectangle into a scene area.
  area*: Rectangle
  sx*, sy*: float        ## scene pixels per world unit
  minX*, minY*: float    ## world point mapped to (ox, oy)
  ox*, oy*: float        ## scene position of (minX, minY): top-left, or bottom-left with flipY
  flipY*: bool           ## world y points up

func fitWorld*(minX, minY, maxX, maxY: float, area: Rectangle, margin = 8.0, flipY = false,
               uniform = true): World2D =
  ## Fits the world box into `area`, centred. `uniform` keeps the aspect
  ## ratio (maps, geometry); false stretches each axis (charts). An axis
  ## without extent (a single point, a constant series) is centred.
  const eps = 1e-12
  let ww = max(maxX - minX, 0.0)
  let wh = max(maxY - minY, 0.0)
  var sx = if ww > eps: (area.width.float - 2 * margin) / ww else: Inf
  var sy = if wh > eps: (area.height.float - 2 * margin) / wh else: Inf
  if uniform: (sx, sy) = (min(sx, sy), min(sx, sy))
  if sx == Inf: sx = (if sy != Inf: sy else: 1.0)
  if sy == Inf: sy = (if uniform: sx else: 1.0)
  World2D(area: area, sx: sx, sy: sy, minX: minX, minY: minY, flipY: flipY,
          ox: area.x.float + (area.width.float - ww * sx) / 2,
          oy: if flipY: area.y.float + (area.height.float + wh * sy) / 2
              else: area.y.float + (area.height.float - wh * sy) / 2)

func fitWorld*[P](pts: openArray[P], area: Rectangle, margin = 8.0, flipY = false, uniform = true): World2D =
  ## Fits the bounding box of points (anything with fields `x`, `y`: Pos,
  ## Vector2, named `tuple[x, y: float]`).
  var (x0, y0, x1, y1) = (Inf, Inf, -Inf, -Inf)
  for p in pts:
    x0 = min(x0, p.x.float); x1 = max(x1, p.x.float)
    y0 = min(y0, p.y.float); y1 = max(y1, p.y.float)
  if pts.len == 0: (x0, y0, x1, y1) = (0.0, 0.0, 1.0, 1.0)
  fitWorld(x0, y0, x1, y1, area, margin, flipY, uniform)

func toScreen*(w: World2D, x, y: float): Vector2 {.inline.} =
  ## Scene point of world point (x, y).
  Vector2(x: float32(w.ox + (x - w.minX) * w.sx),
          y: float32(if w.flipY: w.oy - (y - w.minY) * w.sy else: w.oy + (y - w.minY) * w.sy))

func toScreen*[P](w: World2D, p: P): Vector2 {.inline.} = w.toScreen(p.x.float, p.y.float)
  ## `p` has fields `x`, `y` (Pos, Vector2, named tuple).

func toWorld*(w: World2D, s: Vector2): tuple[x, y: float] =
  ## World point under scene point `s`.
  let x = w.minX + (s.x.float - w.ox) / w.sx
  let y = if w.flipY: w.minY + (w.oy - s.y.float) / w.sy else: w.minY + (s.y.float - w.oy) / w.sy
  (x, y)

func rect*(w: World2D, x0, y0, x1, y1: float): Rectangle =
  ## Scene rectangle of a world box (corners in any order).
  let a = w.toScreen(x0, y0)
  let b = w.toScreen(x1, y1)
  Rectangle(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))

proc drawRect*(w: World2D, x0, y0, x1, y1: float, color: Color) =
  ## Fills a world box.
  drawRectangle(w.rect(x0, y0, x1, y1), color)

proc drawDot*[P](w: World2D, p: P, radius: float32, color: Color) = drawCircle(w.toScreen(p), radius, color)
  ## A dot of `radius` scene pixels at a world point.

proc drawPolyline*[P](w: World2D, pts: openArray[P], color: Color, thick = 2'f32, closed = false) =
  ## Line through world points (thickness in scene pixels).
  if pts.len < 2: return
  var a = w.toScreen(pts[0])
  for i in 1 ..< pts.len:
    let b = w.toScreen(pts[i])
    drawLine(a, b, thick, color)
    a = b
  if closed: drawLine(a, w.toScreen(pts[0]), thick, color)
