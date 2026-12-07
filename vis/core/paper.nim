## Graph paper and hand-drawn ink: grids sketched on squared paper.
##
## * `Paper` – a sheet of squared paper whose squares are the cells of a
##   `GridView` (`newPaper(v, view)`): tinted stock with grain, faint printed
##   lines, darker every few squares (`graphPaper`, `engineering`, `blueprint`).
##   It is a supersampled texture you keep drawing on (`paper.ink: ...`), so a
##   drawing accumulates like a real one and a frame costs only its new strokes;
##   `paper.draw()` puts it in the scene. Marks drawn outside `ink` go straight
##   into the scene: strokes in progress, cursors, things that move.
## * `Pen` – colour, width, wobble, taper, pencil grain, blend
##   (`fineliner`, `ballpoint`, `redPen`, `greenPen`, `pencil`, `marker`,
##   `highlighter`, `chalk`). Marks are deterministic: the wobble is seeded by
##   their coordinates and `pen.seed` (vary it every few frames for "line boil").
## * Marks, all `pen.mark(...)`, all taking `upTo` (0..1) to draw them partially
##   and returning the pen tip: `line`, `polyline`, `arrow`, `box`, `circle`,
##   `cross`, `tick`, `dot`, `hatch` (on a lattice, so neighbouring areas join
##   up), `scribble`, `write` (handwriting: Patrick Hand); `drawPencil` draws a
##   pencil whose tip is at a point.
## * Grids: `path` (through cell centres), `outline(grid, inside)` – region
##   borders merged into long strokes along the paper lines – `hatchCell`,
##   `hatchCells`, and `sketchMap`, which draws an AoC character map by hand
##   (`sketchMarks`: hatched walls, written letters, circled boxes...).
## * `Sketch` – a queue of marks drawn one after another at pen speed: finished
##   marks go onto the paper, the current one is drawn live, `sk.tip` is where
##   the pencil is.

import std/[algorithm, math, tables, unicode]
import raylib, rlgl, raymath, viewer, asciiray, palette, grid2d
import common

export tables

# ---------------------------------------------------------------------------
# Pens

type
  Pen* = object
    color*: Color
    width*: float32 = 2      ## px, in the middle of a stroke
    wobble*: float32 = 1     ## hand tremor and bow; 0 = ruler-straight
    taper*: float32 = 0.4    ## how much thinner the ends are (0..1)
    grain*: float32          ## pencil grain: random lighter patches (0..1)
    passes*: int = 1         ## 2: sketchy double stroke
    blend*: BlendMode = BlendMode.Alpha  ## `Multiplied` for highlighters
    seed*: int               ## changes every wobble

const
  fineliner* = Pen(color: rgb(0x1d1d27), width: 2.2)
  ballpoint* = Pen(color: rgb(0x22409a), width: 1.8)
  redPen* = Pen(color: rgb(0xc8262c), width: 2)
  greenPen* = Pen(color: rgb(0x1e7a3c), width: 2)
  pencil* = Pen(color: rgb(0x50505c, 175), width: 1.4, wobble: 1.3, taper: 0.5, grain: 0.45, passes: 2)
  marker* = Pen(color: rgb(0x26262e), width: 5, wobble: 0.8, taper: 0.15)
  highlighter* = Pen(color: rgb(0xfff07a), width: 14, wobble: 0.5, taper: 0, blend: BlendMode.Multiplied)
  chalk* = Pen(color: rgb(0xf4f6ff, 215), width: 2.2, wobble: 1.2, grain: 0.4, passes: 2)

func sized*(p: Pen, width: float32): Pen =
  ## The same pen with another width.
  result = p
  result.width = width

func scaled*(p: Pen, k: float32): Pen =
  ## Width times `k`.
  result = p
  result.width = p.width * k

func tinted*(p: Pen, c: Color): Pen =
  ## The same pen with another ink.
  result = p
  result.color = c

func boiling*(p: Pen, frame: int, every = 6): Pen =
  ## A new wobble every `every` frames: the "line boil" of hand-drawn animation.
  result = p
  result.seed = p.seed * 7919 + frame div max(1, every)

# ---------------------------------------------------------------------------
# Randomness from coordinates (marks look the same every frame)

type Rng = object
  s: uint64

proc next(r: var Rng): uint64 =
  r.s += 0x9E3779B97F4A7C15'u64
  var z = r.s
  z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9'u64
  z = (z xor (z shr 27)) * 0x94D049BB133111EB'u64
  z xor (z shr 31)

proc unit(r: var Rng): float32 = float32(r.next shr 40) / 16777216'f32
proc between(r: var Rng, lo, hi: float32): float32 = lo + (hi - lo) * r.unit

proc rngFor(pen: Pen, xs: varargs[float32]): Rng =
  result.s = uint64(pen.seed) * 0x2545F4914F6CDD1D'u64 + 0x5DEECE66D'u64
  for x in xs:
    result.s = (result.s xor uint64(cast[uint32](int32(round(x * 4))))) * 0x100000001B3'u64
    discard result.next

func hashUnit(seed: uint64, i: int): float32 =
  var r = Rng(s: seed xor (uint64(i) * 0xD1B54A32D192ED03'u64))
  r.unit

# ---------------------------------------------------------------------------
# Drawing state: inside `Paper.ink` (supersampled, separate alpha blending)

var
  inPaper = false
  inkScale = 1'f32

proc useBlend(m: BlendMode) =
  if inPaper and m == BlendMode.Alpha:
    setBlendFactorsSeparate(BlendFactor.SrcAlpha, BlendFactor.OneMinusSrcAlpha,
                            BlendFactor.One, BlendFactor.OneMinusSrcAlpha, FuncAdd, FuncAdd)
    beginBlendMode(CustomSeparate)
  else: beginBlendMode(m)

proc tri(a, b, c: Vector2, col: Color) {.inline.} =
  ## A triangle in whichever winding raylib draws.
  if (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) < 0: drawTriangle(a, b, c, col)
  else: drawTriangle(a, c, b, col)

func perp(v: Vector2): Vector2 {.inline.} = Vector2(x: -v.y, y: v.x)
func v2(x, y: float32): Vector2 {.inline.} = Vector2(x: x, y: y)
func withA(c: Color, k: float32): Color {.inline.} = Color(r: c.r, g: c.g, b: c.b, a: uint8(c.a.float32 * clamp(k, 0, 1)))

proc cap(p, n, outDir: Vector2, r: float32, col: Color) =
  ## Half disc on the `outDir` side of an end.
  if r < 0.35: return
  const k = 6
  var prev = p + n * r
  for i in 1 .. k:
    let a = PI.float32 * i.float32 / k
    let q = p + (n * cos(a) + outDir * sin(a)) * r
    tri(p, prev, q, col)
    prev = q

proc strip(pts: openArray[Vector2], ws: openArray[float32], col: Color, seed: uint64, grain: float32, capEnd: bool) =
  ## Variable-width ribbon along `pts`, round ends.
  let n = pts.len
  if n < 2: return
  var normals = newSeq[Vector2](n)
  for i in 0 ..< n:
    let d0 = if i > 0: normalize(pts[i] - pts[i - 1]) else: normalize(pts[1] - pts[0])
    let d1 = if i < n - 1: normalize(pts[i + 1] - pts[i]) else: d0
    var m = normalize(d0 + d1)
    if lengthSqr(m) < 1e-6: m = d1
    let k = max(0.5'f32, dotProduct(perp(m), perp(d1)))
    normals[i] = perp(m) * (1 / k)
  template alphaAt(i: int): Color =
    col.withA(1 - grain * hashUnit(seed, i) - 0.08 * hashUnit(seed + 1, i div 3))
  for i in 0 ..< n - 1:
    let l0 = pts[i] + normals[i] * (ws[i] / 2)
    let r0 = pts[i] - normals[i] * (ws[i] / 2)
    let l1 = pts[i + 1] + normals[i + 1] * (ws[i + 1] / 2)
    let r1 = pts[i + 1] - normals[i + 1] * (ws[i + 1] / 2)
    let c = alphaAt(i)
    tri(l0, l1, r1, c)
    tri(l0, r1, r0, c)
  cap(pts[0], perp(normalize(pts[1] - pts[0])), normalize(pts[0] - pts[1]), ws[0] / 2, alphaAt(0))
  if capEnd:
    cap(pts[n - 1], perp(normalize(pts[n - 1] - pts[n - 2])), normalize(pts[n - 1] - pts[n - 2]), ws[n - 1] / 2,
        alphaAt(n - 2))

proc stroke(base: openArray[Vector2], pen: Pen, upTo: float32, seed: Rng, wob = 1'f32): Vector2 =
  ## Draws the polyline `base` by hand (wobble, pressure, taper, passes) up to
  ## `upTo` of its length; returns the pen tip.
  if base.len == 0: return
  var lens = newSeq[float32](base.len)
  for i in 1 ..< base.len: lens[i] = lens[i - 1] + distance(base[i - 1], base[i])
  let total = lens[^1]
  let upTo = clamp(upTo, 0, 1)
  if upTo <= 0 or total < 0.01: return base[0]
  let sEnd = total * upTo
  # vertex normals (averaged at corners)
  var vn = newSeq[Vector2](base.len)
  for i in 0 ..< base.len:
    let d0 = if i > 0: base[i] - base[i - 1] else: v2(0, 0)
    let d1 = if i < base.high: base[i + 1] - base[i] else: v2(0, 0)
    vn[i] = perp(normalize(normalize(d0) + normalize(d1)))
  if pen.blend != BlendMode.Alpha: useBlend(pen.blend)
  var r = seed
  for pass in 0 ..< max(1, pen.passes):
    let w = pen.wobble * wob * (if pass > 0: 1.4 else: 1)
    let bow = r.between(-1, 1) * w * min(total * 0.012, 2.4)
    let a1 = w * clamp(total * 0.01, 0.25, 1.1)
    let (l1, p1) = (r.between(90, 170), r.between(0, 2 * PI))
    let (l2, p2) = (r.between(22, 40), r.between(0, 2 * PI))
    let (l3, p3) = (r.between(7, 11), r.between(0, 2 * PI))
    let (pl, pp) = (r.between(50, 90), r.between(0, 2 * PI))
    let shift = if pass > 0: r.between(-0.6, 0.6) * w else: 0
    let gseed = r.next
    let ramp = min(10'f32, total / 3)
    let step = clamp(total / 60, 2.5, 6)
    var pts: seq[Vector2]
    var ws: seq[float32]
    template sample(s: float32, p, n: Vector2) =
      let off = shift + bow * sin(PI * s / total) + a1 * sin(2 * PI * s / l1 + p1) +
                a1 * 0.3 * sin(2 * PI * s / l2 + p2) + w * 0.06 * sin(2 * PI * s / l3 + p3)
      let e = clamp(min(s, total - s) / ramp, 0, 1)
      let taper = 1 - pen.taper * (1 - e * e * (3 - 2 * e))
      pts.add p + n * off
      ws.add pen.width * (1 + 0.12 * sin(2 * PI * s / pl + pp)) * taper
    for i in 0 ..< base.high:
      let (s0, s1) = (lens[i], lens[i + 1])
      if s0 > sEnd: break
      let d = base[i + 1] - base[i]
      let segLen = s1 - s0
      if segLen <= 0: continue
      let n = perp(d * (1 / segLen))
      sample(s0, base[i], (if i == 0: n else: vn[i]))
      var s = s0 + step
      while s < min(s1, sEnd) - step * 0.3:
        sample(s, base[i] + d * ((s - s0) / segLen), n)
        s += step
      if s1 >= sEnd:
        sample(sEnd, base[i] + d * ((sEnd - s0) / segLen), n)
        break
    if pts.len >= 2: strip(pts, ws, pen.color, gseed, pen.grain, capEnd = sEnd >= total)
    if pass == 0 and pts.len > 0: result = pts[^1]
  if pen.blend != BlendMode.Alpha: useBlend(BlendMode.Alpha)

# ---------------------------------------------------------------------------
# Marks

proc polyline*(pen: Pen, pts: openArray[Vector2], upTo = 1'f32, closed = false): Vector2 {.discardable.} =
  ## One continuous stroke through `pts` (closed: back to the first).
  if pts.len == 0: return
  var base = @pts
  if closed and pts.len > 2: base.add pts[0]
  var r = rngFor(pen, pts[0].x, pts[0].y, pts[^1].x, pts[^1].y, pts.len.float32)
  stroke(base, pen, upTo, r)

proc line*(pen: Pen, a, b: Vector2, upTo = 1'f32): Vector2 {.discardable.} =
  ## A hand-drawn line: slightly bowed, starting a bit early or late.
  var r = rngFor(pen, a.x, a.y, b.x, b.y)
  let len = distance(a, b)
  if len < 0.01: return a
  let d = (b - a) * (1 / len)
  let n = perp(d)
  let w = pen.wobble
  let a2 = a - d * (r.between(-0.4, 1.4) * w) + n * (r.between(-0.5, 0.5) * w)
  let b2 = b + d * (r.between(-0.4, 1.4) * w) + n * (r.between(-0.5, 0.5) * w)
  stroke([a2, b2], pen, upTo, r)

template parts(upTo: float32, lens: openArray[float32], body: untyped) =
  ## Runs `body` with `i` and `t` (0..1) for each part reached by `upTo`.
  var total = 0'f32
  for l in lens: total += l
  var s = clamp(upTo, 0, 1) * total
  for i {.inject.}, l in lens:
    if s <= 0 and i > 0: break
    let t {.inject.} = if l > 0: clamp(s / l, 0, 1) else: 1'f32
    body
    s -= l

proc arrow*(pen: Pen, a, b: Vector2, head = 0'f32, upTo = 1'f32): Vector2 {.discardable.} =
  ## A line with an arrowhead at `b` (head length 0 = automatic).
  let len = distance(a, b)
  if len < 0.01: return a
  let h = if head > 0: head else: clamp(len * 0.3, 5, 14)
  let back = normalize(a - b) * h
  let h1 = b + rotate(back, 0.45)
  let h2 = b + rotate(back, -0.45)
  parts(upTo, [len, h, h]):
    case i
    of 0: result = pen.line(a, b, t)
    of 1: result = pen.line(h1, b, t)
    else: result = pen.line(h2, b, t)

proc box*(pen: Pen, r: Rectangle, upTo = 1'f32): Vector2 {.discardable.} =
  ## A rectangle drawn side by side, corners overshooting.
  let tl = v2(r.x, r.y)
  let tr = v2(r.x + r.width, r.y)
  let br = v2(r.x + r.width, r.y + r.height)
  let bl = v2(r.x, r.y + r.height)
  parts(upTo, [r.width, r.height, r.width, r.height]):
    result = case i
      of 0: pen.line(tl, tr, t)
      of 1: pen.line(tr, br, t)
      of 2: pen.line(br, bl, t)
      else: pen.line(bl, tl, t)

proc circle*(pen: Pen, c: Vector2, radius: float32, upTo = 1'f32): Vector2 {.discardable.} =
  ## A hand-drawn circle: a bit oval, not quite closing on itself.
  var r = rngFor(pen, c.x, c.y, radius)
  let w = pen.wobble
  let a0 = r.between(0, 2 * PI)
  let over = r.between(0.15, 0.45)
  let squash = 1 + r.between(-0.07, 0.07) * w
  let tilt = r.between(0, PI)
  let drift = r.between(-0.07, 0.07) * w * radius
  let k = max(16, int(radius * 0.9))
  var pts: seq[Vector2]
  for i in 0 .. k:
    let f = i.float32 / k.float32
    let a = a0 + f * (2 * PI + over)
    let rr = radius + drift * f + w * 0.04 * radius * sin(3 * a + tilt)
    let p = v2(cos(a) * rr * squash, sin(a) * rr / squash)
    pts.add c + rotate(p, tilt)
  stroke(pts, pen, upTo, r, 0.3)

proc cross*(pen: Pen, c: Vector2, radius: float32, upTo = 1'f32): Vector2 {.discardable.} =
  ## An X.
  let d = radius * 0.7071
  parts(upTo, [1'f32, 1]):
    result = if i == 0: pen.line(c + v2(-d, -d), c + v2(d, d), t)
             else: pen.line(c + v2(d, -d), c + v2(-d, d), t)

proc tick*(pen: Pen, c: Vector2, radius: float32, upTo = 1'f32): Vector2 {.discardable.} =
  ## A check mark.
  var p = pen
  p.taper = max(p.taper, 0.6)
  p.polyline([c + v2(-radius, 0), c + v2(-0.3 * radius, 0.65 * radius), c + v2(radius, -0.85 * radius)], upTo)

proc dot*(pen: Pen, c: Vector2, radius: float32): Vector2 {.discardable.} =
  ## A filled, slightly irregular blob.
  var r = rngFor(pen, c.x, c.y, radius, 7'f32)
  const k = 12
  var pts: array[k, Vector2]
  let a0 = r.between(0, 2 * PI)
  for i in 0 ..< k:
    let a = a0 + i.float32 * 2 * PI / k
    pts[i] = c + v2(cos(a), sin(a)) * (radius * (1 + r.between(-0.12, 0.12) * pen.wobble))
  if pen.blend != BlendMode.Alpha: useBlend(pen.blend)
  for i in 0 ..< k: tri(c, pts[i], pts[(i + 1) mod k], pen.color)
  if pen.blend != BlendMode.Alpha: useBlend(BlendMode.Alpha)
  c

type HatchDir* {.pure.} = enum
  Rising    ## /
  Falling   ## \

proc hatch*(pen: Pen, area: Rectangle, step: float32, dir = HatchDir.Rising, origin = Vector2(),
            upTo = 1'f32): Vector2 {.discardable.} =
  ## Parallel diagonal strokes over `area`, `step` px apart along an edge. The
  ## strokes lie on a lattice anchored at `origin`, so hatching neighbouring
  ## areas with the same step and origin gives continuous lines.
  if step <= 0: return
  let x0 = area.x - origin.x
  let y0 = area.y - origin.y
  let x1 = x0 + area.width
  let y1 = y0 + area.height
  let (cmin, cmax) = if dir == HatchDir.Rising: (x0 + y0, x1 + y1) else: (x0 - y1, x1 - y0)
  let k0 = ceil(cmin / step - 0.5).int
  let k1 = floor(cmax / step - 0.5).int
  if k1 < k0: return
  var p = pen
  p.wobble = pen.wobble * 0.35
  let n = k1 - k0 + 1
  let shown = clamp(upTo, 0, 1) * n.float32
  for k in k0 .. k1:
    let i = (k - k0).float32
    if i >= shown: break
    let c = (k.float32 + 0.5) * step
    var a, b: Vector2
    if dir == HatchDir.Rising:
      let xa = max(x0, c - y1)
      let xb = min(x1, c - y0)
      if xb - xa < 0.3: continue
      (a, b) = (v2(xa, c - xa), v2(xb, c - xb))
    else:
      let xa = max(x0, c + y0)
      let xb = min(x1, c + y1)
      if xb - xa < 0.3: continue
      (a, b) = (v2(xa, xa - c), v2(xb, xb - c))
    let o = v2(origin.x, origin.y)
    var r = rngFor(p, a.x + o.x, a.y + o.y, b.x + o.x, b.y + o.y)
    result = stroke([a + o, b + o], p, min(1, shown - i), r)

proc scribble*(pen: Pen, area: Rectangle, upTo = 1'f32, density = 1'f32): Vector2 {.discardable.} =
  ## Fills `area` with one zigzag stroke, like colouring it in with a marker.
  var r = rngFor(pen, area.x, area.y, area.width, area.height, 3'f32)
  let gap = max(1'f32, pen.width * 0.75 / density)
  let inset = pen.width * 0.4
  let slant = area.height * 0.35
  var pts: seq[Vector2]
  var x = area.x + inset
  var top = false
  while x < area.x + area.width - inset + gap:
    let xx = min(x, area.x + area.width - inset)
    let j = r.between(-0.5, 0.5) * pen.wobble
    if top: pts.add v2(min(xx + slant, area.x + area.width - inset), area.y + inset + j)
    else: pts.add v2(xx, area.y + area.height - inset + j)
    top = not top
    x += gap
  var p = pen
  p.taper = 0.1
  stroke(pts, p, upTo, r, 0.4)

proc write*(pen: Pen, s: string, pos: Vector2, size: float32, anchor = TopLeft, upTo = 1'f32): Vector2 {.discardable.} =
  ## Handwriting (Patrick Hand), each letter a little rotated and off the
  ## baseline; `upTo` writes the first letters. Returns where the next letter goes.
  ## UTF-8, but the font has Latin-1 only (½ · × ° yes; − → ✓ no).
  if s.len == 0: return pos
  let fsize = int32(round(size * inkScale))
  let f = handFont(fsize).unsafeAddr
  let spacing = size * 0.02
  let total = measureText(f[], s, size, spacing)
  var p = anchored(pos, total, anchor)
  var r = rngFor(pen, pos.x, pos.y, size, s.len.float32)
  let shown = int(ceil(clamp(upTo, 0, 1) * s.runeLen.float32))
  if pen.blend != BlendMode.Alpha: useBlend(pen.blend)
  for i, ch in s.toRunes:
    let rot = r.between(-3, 3) * pen.wobble
    let dy = r.between(-0.035, 0.035) * size * pen.wobble
    let sc = 1 + r.between(-0.05, 0.05) * pen.wobble
    let g = $ch
    let adv = measureText(f[], g, size, 0).x
    if i < shown and ch != Rune(' '):
      let gs = size * sc
      let org = v2(adv * sc / 2, gs / 2)
      drawText(f[], g, p + v2(adv / 2, size / 2 + dy), org, rot, gs, 0, pen.color)
    p.x += adv + spacing
    if i + 1 == shown: result = p + v2(0, size * 0.7)
  if pen.blend != BlendMode.Alpha: useBlend(BlendMode.Alpha)

proc textWidth*(s: string, size: float32): float32 =
  ## Width of `s` written with `write` at `size`.
  let fsize = int32(round(size))
  measureText(handFont(fsize), s, size, size * 0.02).x

proc drawPencil*(tip: Vector2, scale = 1'f32, angle = -55'f32, body = rgb(0xf2c230)) =
  ## A pencil whose point is at `tip`, the rest towards `angle` (degrees),
  ## with its shadow: a cursor for live drawing.
  let a = angle * PI / 180
  let u = v2(cos(a), sin(a))
  let n = perp(u)
  proc at(base: Vector2, s, t: float32): Vector2 = base + u * (s * scale) + n * (t * scale)
  proc quadAt(base: Vector2, s0, s1, t0, t1: float32, c: Color) =
    let (p0, p1, p2, p3) = (at(base, s0, t0), at(base, s1, t0), at(base, s1, t1), at(base, s0, t1))
    tri(p0, p1, p2, c)
    tri(p0, p2, p3, c)
  const W = 7'f32      # half width
  const cone = 19'f32
  const len = 110'f32
  for (base, shadow) in [(tip + v2(7, 9) * scale, true), (tip, false)]:
    let sh = rgb(0x000000, 40)
    template col(c: Color): Color = (if shadow: sh else: c)
    tri(at(base, 0, 0), at(base, cone, -W), at(base, cone, W), col(rgb(0xe8c9a0)))      # wood
    tri(at(base, 0, 0), at(base, 6, -W * 6 / cone), at(base, 6, W * 6 / cone), col(rgb(0x3a3a44)))  # lead
    quadAt(base, cone, len, -W, -W / 3, col(body.darken(0.18)))
    quadAt(base, cone, len, -W / 3, W / 3, col(body))
    quadAt(base, cone, len, W / 3, W, col(body.darken(0.32)))
    quadAt(base, len, len + 11, -W, W, col(rgb(0xb8bcc4)))                               # ferrule
    if not shadow:
      for s in [len + 3, len + 7]: drawLine(at(base, s, -W), at(base, s, W), 1.2 * scale, rgb(0x8a8e98))
    quadAt(base, len + 11, len + 21, -W, W, col(rgb(0xe88a96)))                         # eraser
    if not shadow:
      # the scalloped edge where paint meets wood
      for k in 0 .. 2:
        let t0 = -W + k.float32 * 2 * W / 3
        tri(at(base, cone, t0), at(base, cone + 3, t0 + W / 3), at(base, cone, t0 + 2 * W / 3),
            if k == 1: body else: body.darken(if k == 0: 0.18 else: 0.32))

# ---------------------------------------------------------------------------
# Grids

type Border* = tuple[a, b: Pos]
  ## A straight run of cell borders between lattice corners `a` and `b`.

func corner*(view: GridView, p: Pos): Vector2 {.inline.} =
  ## Scene position of lattice corner `p` (the top-left corner of cell `p`).
  Vector2(x: view.origin.x + p.x.float32 * view.pitch - view.gap / 2,
          y: view.origin.y + p.y.float32 * view.pitch - view.gap / 2)

func length*(view: GridView, e: Border): float32 =
  ## Length of a border in scene pixels.
  float32(abs(e.b.x - e.a.x) + abs(e.b.y - e.a.y)) * view.pitch

proc outline*[T](grid: Grid[T], inside: proc(v: T): bool): seq[Border] =
  ## The borders of the regions where `inside` holds (the grid's outside
  ## counts as outside), merged into maximal straight runs – horizontal runs
  ## first, top to bottom, then vertical ones.
  template ins(x, y: int): bool = x >= 0 and y >= 0 and x < grid.w and y < grid.h and inside(grid[x, y])
  for y in 0 .. grid.h:
    var start = -1
    for x in 0 .. grid.w:
      let b = x < grid.w and ins(x, y - 1) != ins(x, y)
      if b and start < 0: start = x
      elif not b and start >= 0:
        result.add ((start, y), (x, y))
        start = -1
  for x in 0 .. grid.w:
    var start = -1
    for y in 0 .. grid.h:
      let b = y < grid.h and ins(x - 1, y) != ins(x, y)
      if b and start < 0: start = y
      elif not b and start >= 0:
        result.add ((x, start), (x, y))
        start = -1

proc border*(pen: Pen, view: GridView, e: Border, upTo = 1'f32): Vector2 {.discardable.} =
  ## One border run.
  pen.line(view.corner(e.a), view.corner(e.b), upTo)

proc outline*(pen: Pen, view: GridView, borders: openArray[Border], upTo = 1'f32): Vector2 {.discardable.} =
  ## Border runs (from `outline(grid, inside)`), drawn in order.
  var lens = newSeq[float32](borders.len)
  for i, e in borders: lens[i] = view.length(e)
  parts(upTo, lens):
    result = pen.border(view, borders[i], t)

proc path*(pen: Pen, view: GridView, cells: openArray[Pos], upTo = 1'f32): Vector2 {.discardable.} =
  ## One stroke through the centres of `cells` (straight runs merged, so the
  ## wobble spans them).
  var pts: seq[Vector2]
  for i, p in cells:
    if i > 0 and i < cells.high and p - cells[i - 1] == cells[i + 1] - p: continue
    pts.add view.center(p)
  if pts.len == 1: return pen.dot(pts[0], pen.width)
  pen.polyline(pts, upTo)

proc hatchCell*(pen: Pen, view: GridView, p: Pos, perCell = 3'f32, dir = HatchDir.Rising,
                upTo = 1'f32): Vector2 {.discardable.} =
  ## Hatches one cell on the grid's lattice: hatched neighbours join up.
  pen.hatch(view.cellRect(p), view.pitch / perCell, dir, view.origin, upTo)

proc hatchCells*[T](pen: Pen, view: GridView, grid: Grid[T], inside: proc(v: T): bool, perCell = 3'f32,
                    dir = HatchDir.Rising) =
  ## Hatches every cell where `inside` holds, with one long stroke per run of
  ## such cells along each hatch line (cheaper and more natural than per cell).
  let pitch = view.pitch
  if pitch <= 0: return
  let step = pitch / perCell
  let (wpx, hpx) = (grid.w.float32 * pitch, grid.h.float32 * pitch)
  let (cmin, cmax) = if dir == HatchDir.Rising: (0'f32, wpx + hpx) else: (-hpx, wpx)
  var p = pen
  p.wobble = pen.wobble * 0.35
  var cuts: seq[float32]
  for k in ceil(cmin / step - 0.5).int .. floor(cmax / step - 0.5).int:
    let c = (k.float32 + 0.5) * step
    let (xa, xb) = if dir == HatchDir.Rising: (max(0'f32, c - hpx), min(wpx, c))
                   else: (max(0'f32, c), min(wpx, c + hpx))
    if xb - xa < 0.3: continue
    template yOf(x: float32): float32 = (if dir == HatchDir.Rising: c - x else: x - c)
    cuts.setLen(0)
    cuts.add xa
    for m in ceil(xa / pitch).int .. floor(xb / pitch).int: cuts.add m.float32 * pitch
    for m in 0 .. grid.h:
      let x = if dir == HatchDir.Rising: c - m.float32 * pitch else: c + m.float32 * pitch
      if x > xa and x < xb: cuts.add x
    cuts.add xb
    cuts.sort()
    var runStart = -1'f32
    template flush(xe: float32) =
      if runStart >= 0 and xe - runStart > 0.3:
        let a = view.origin + v2(runStart, yOf(runStart))
        let b = view.origin + v2(xe, yOf(xe))
        var r = rngFor(p, a.x, a.y, b.x, b.y)
        discard stroke([a, b], p, 1, r)
      runStart = -1
    for i in 0 ..< cuts.high:
      let (u, v) = (cuts[i], cuts[i + 1])
      if v - u < 1e-4: continue
      let xm = (u + v) / 2
      let cell = (clamp(int(xm / pitch), 0, grid.w - 1), clamp(int(yOf(xm) / pitch), 0, grid.h - 1))
      if inside(grid[cell]):
        if runStart < 0: runStart = u
      else: flush(u)
    flush(xb)

type
  MarkKind* {.pure.} = enum
    None, Hatch, CrossHatch, Fill, Dot, Ring, Cross, Glyph
  Mark* = object
    ## How `sketchMap` draws one character.
    kind*: MarkKind
    pen*: Pen
    border*: Pen             ## outline of the character's regions (transparent ink: none)
    density*: float32 = 3   ## hatch strokes per cell
    glyph*: string          ## Glyph: what to write (empty: the character itself)

const sketchMarks*: Table[char, Mark] = block:
  ## Typical puzzle characters, by hand: hatched and outlined walls, written
  ## S/E and digits, circled boxes, a dot for the robot, crosses, coloured water.
  var t = {'#': Mark(kind: MarkKind.Hatch, pen: pencil, border: fineliner),
           'S': Mark(kind: MarkKind.Glyph, pen: greenPen),
           'E': Mark(kind: MarkKind.Glyph, pen: redPen),
           'O': Mark(kind: MarkKind.Ring, pen: fineliner),
           '[': Mark(kind: MarkKind.Glyph, pen: fineliner), ']': Mark(kind: MarkKind.Glyph, pen: fineliner),
           '@': Mark(kind: MarkKind.Dot, pen: fineliner),
           'X': Mark(kind: MarkKind.Cross, pen: redPen),
           '*': Mark(kind: MarkKind.Glyph, pen: redPen),
           '~': Mark(kind: MarkKind.Fill, pen: ballpoint.tinted(rgb(0x5a8fd8))),
           '^': Mark(kind: MarkKind.Glyph, pen: ballpoint), '>': Mark(kind: MarkKind.Glyph, pen: ballpoint),
           'v': Mark(kind: MarkKind.Glyph, pen: ballpoint), '<': Mark(kind: MarkKind.Glyph, pen: ballpoint),
           '|': Mark(kind: MarkKind.Glyph, pen: pencil), '-': Mark(kind: MarkKind.Glyph, pen: pencil),
           '+': Mark(kind: MarkKind.Glyph, pen: pencil)}.toTable
  for d in '0' .. '9': t[d] = Mark(kind: MarkKind.Glyph, pen: ballpoint)
  t

func inked*(marks: Table[char, Mark], pen: Pen): Table[char, Mark] =
  ## The same marks in one ink (e.g. `chalk` on a `blueprint`), widths kept in proportion.
  for c, m in marks:
    var m = m
    m.pen = pen.scaled(m.pen.width / fineliner.width)
    if m.border.color.a > 0: m.border = pen.scaled(m.border.width / fineliner.width)
    result[c] = m

proc sketchMark*(m: Mark, view: GridView, p: Pos, ch: char, upTo = 1'f32): Vector2 {.discardable.} =
  ## One cell's mark (not its outline). Pens are scaled to the cell size.
  let k = clamp(view.pitch / 28, 0.45, 1.6)
  let pen = m.pen.scaled(k)
  let c = view.center(p)
  let r = view.cellSize / 2
  result = c
  case m.kind
  of MarkKind.None: discard
  of MarkKind.Hatch: result = pen.hatchCell(view, p, m.density, HatchDir.Rising, upTo)
  of MarkKind.CrossHatch:
    parts(upTo, [1'f32, 1]):
      result = pen.hatchCell(view, p, m.density, (if i == 0: HatchDir.Rising else: HatchDir.Falling), t)
  of MarkKind.Fill: result = pen.scribble(view.cellRect(p, r * 0.15), upTo)
  of MarkKind.Dot: result = pen.dot(c, r * 0.45)
  of MarkKind.Ring: result = pen.circle(c, r * 0.68, upTo)
  of MarkKind.Cross: result = pen.cross(c, r * 0.65, upTo)
  of MarkKind.Glyph:
    let g = if m.glyph.len > 0: m.glyph else: $ch
    result = pen.write(g, c, view.cellSize * (if g.len == 1: 1.3 else: 1.6 / g.len.float32), Center, upTo)

proc sketchMap*(view: GridView, grid: Grid[char], marks = sketchMarks) =
  ## A character map drawn by hand: hatching and fills (merged into long
  ## strokes), outlines, then the per-cell marks. Unknown characters stay blank.
  ## Static – draw it once into a `Paper`; animate with `Sketch` if needed.
  let k = clamp(view.pitch / 28, 0.45, 1.6)
  var present: set[char]
  for c in grid.data: present.incl c
  for ch in present:
    if ch notin marks: continue
    let m = marks[ch]
    let pen = m.pen.scaled(k)
    let isCh = proc(c: char): bool = c == ch
    case m.kind
    of MarkKind.Hatch: pen.hatchCells(view, grid, isCh, m.density)
    of MarkKind.CrossHatch:
      pen.hatchCells(view, grid, isCh, m.density)
      pen.hatchCells(view, grid, isCh, m.density, HatchDir.Falling)
    of MarkKind.Fill:
      for p, c in grid:
        if c == ch: discard sketchMark(m, view, p, ch)
    else: discard
  for ch in present:
    if ch notin marks or marks[ch].border.color.a == 0: continue
    let edgePen = marks[ch].border.scaled(k)
    edgePen.outline(view, outline(grid, proc(c: char): bool = c == ch))
  for p, ch in grid:
    if ch in marks and marks[ch].kind notin {MarkKind.None, MarkKind.Hatch, MarkKind.CrossHatch, MarkKind.Fill}:
      discard sketchMark(marks[ch], view, p, ch)

# ---------------------------------------------------------------------------
# Paper

type
  PaperStyle* = object
    stock*: Color           ## the paper
    minor*, major*: Color   ## printed lines
    majorEvery*: int = 5    ## squares between major lines (0: none)
    grain*: float32 = 1     ## paper texture strength

  Paper* = object
    ## A sheet of squared paper you draw on: `paper.ink: ...`, `paper.draw()`.
    area*: Rectangle        ## scene rectangle the sheet covers
    view*: GridView         ## the squares (a square spans `squares` cells)
    squares*: int
    style*: PaperStyle
    ss*: float32            ## supersampling of the drawing
    fullScene: bool
    rt: RenderTexture2D
    grain: Texture2D

const
  graphPaper* = PaperStyle(stock: rgb(0xf7f4ea), minor: rgb(0x8db8e2, 120), major: rgb(0x6a9fd4, 175))
  engineering* = PaperStyle(stock: rgb(0xedf2df), minor: rgb(0x8cc493, 120), major: rgb(0x58a564, 170))
  blueprint* = PaperStyle(stock: rgb(0x1d4a86), minor: rgb(0xffffff, 34), major: rgb(0xffffff, 80), grain: 0.7)

proc sheet(p: Paper, region: Rectangle) =
  ## Blank paper over `region` (scene coordinates, inside the paper camera).
  let r = Rectangle(x: max(region.x, p.area.x), y: max(region.y, p.area.y),
                    width: min(region.x + region.width, p.area.x + p.area.width) - max(region.x, p.area.x),
                    height: min(region.y + region.height, p.area.y + p.area.height) - max(region.y, p.area.y))
  if r.width <= 0 or r.height <= 0: return
  drawRectangle(r, p.style.stock)
  beginBlendMode(BlendMode.Multiplied)
  let src = Rectangle(x: r.x - p.area.x, y: r.y - p.area.y, width: r.width, height: r.height)
  drawTexture(p.grain, src, r, Vector2(), 0, White)
  useBlend(BlendMode.Alpha)
  let pitch = p.view.pitch * p.squares.float32
  if pitch < 2: return
  let o = p.view.corner((0, 0))
  template lines(lo, hi, o0: float32, horizontal: bool) =
    for k in ceil((lo - o0) / pitch).int .. floor((hi - o0) / pitch).int:
      let x = o0 + k.float32 * pitch
      let maj = p.style.majorEvery > 0 and floorMod(k, p.style.majorEvery) == 0
      let (c, w) = if maj: (p.style.major, 1.4'f32) else: (p.style.minor, 1'f32)
      if horizontal: drawLine(v2(r.x, x), v2(r.x + r.width, x), w, c)
      else: drawLine(v2(x, r.y), v2(x, r.y + r.height), w, c)
  lines(r.x, r.x + r.width, o.x, false)
  lines(r.y, r.y + r.height, o.y, true)

proc beginPaper(p: Paper) =
  inPaper = true
  inkScale = p.ss
  useBlend(BlendMode.Alpha)
  beginMode2D(Camera2D(target: v2(p.area.x, p.area.y), zoom: p.ss))

proc endPaper() =
  endMode2D()
  endBlendMode()
  inPaper = false
  inkScale = 1

template ink*(p: Paper, body: untyped) =
  ## Draws `body` (scene coordinates) onto the paper, where it stays. Not
  ## inside beginMode2D/3D; marks with `Multiplied` and friends switch blending
  ## themselves.
  withTexture(p.rt):
    beginPaper(p)
    body
    endPaper()

proc erase*(p: Paper, region: Rectangle) =
  ## Blank paper again over `region` (scene coordinates).
  p.ink: p.sheet(region)

proc newPaper*(v: Vis, view: GridView, style = graphPaper, squares = 1, area = Rectangle(), ss = 2'f32): Paper =
  ## A sheet whose squares are `squares` x `squares` cells of `view`, covering
  ## `area` (default: the whole scene), drawn at `ss` x resolution.
  let area = if area.width > 0: area else: Rectangle(width: v.width.float32, height: v.height.float32)
  result = Paper(area: area, view: view, squares: max(1, squares), style: style, ss: ss,
                 fullScene: area.x <= 0 and area.y <= 0 and area.width >= v.width.float32 and
                            area.height >= v.height.float32)
  result.rt = loadRenderTexture(int32(ceil(area.width * ss)), int32(ceil(area.height * ss)))
  setTextureFilter(result.rt.texture, Bilinear)
  # grain: soft blotches plus fine speckle, fixed seed
  let (w, h) = (int(ceil(area.width)), int(ceil(area.height)))
  var r = Rng(s: 0x9a9e7)
  const cell = 96
  let (gw, gh) = (w div cell + 2, h div cell + 2)
  var lf = newSeq[float32](gw * gh)
  for x in lf.mitems: x = r.unit
  var px = newSeq[Color](w * h)
  let g = style.grain
  for y in 0 ..< h:
    let fy = y.float32 / cell
    let iy = int(fy)
    var ty = fy - iy.float32
    ty = ty * ty * (3 - 2 * ty)
    for x in 0 ..< w:
      let fx = x.float32 / cell
      let ix = int(fx)
      var tx = fx - ix.float32
      tx = tx * tx * (3 - 2 * tx)
      let a = lf[iy * gw + ix] + (lf[iy * gw + ix + 1] - lf[iy * gw + ix]) * tx
      let b = lf[(iy + 1) * gw + ix] + (lf[(iy + 1) * gw + ix + 1] - lf[(iy + 1) * gw + ix]) * tx
      let v = 1 - g * (0.035 * (a + (b - a) * ty) + 0.03 * r.unit)
      let c = uint8(clamp(v * 255, 0, 255))
      px[y * w + x] = Color(r: c, g: c, b: c, a: 255)
  # a few fibres
  for _ in 0 ..< int(w.float32 * h.float32 / 9000 * g):
    var (x, y) = (r.between(0, w.float32), r.between(0, h.float32))
    let a = r.between(0, 2 * PI)
    for _ in 0 ..< int(r.between(6, 22)):
      let (ix, iy) = (int(x), int(y))
      if ix in 0 ..< w and iy in 0 ..< h:
        let c = px[iy * w + ix].r
        px[iy * w + ix] = gray(c.float32 / 255 * 0.95)
      x += cos(a)
      y += sin(a)
  result.grain = loadTextureFromData(px, w.int32, h.int32)
  setTextureFilter(result.grain, Bilinear)
  result.ink: result.sheet(area)

proc newPaper*(v: Vis, pitch: float32, style = graphPaper, area = Rectangle(), ss = 2'f32): Paper =
  ## A sheet with `pitch` px squares starting at the top-left of `area`.
  let a = if area.width > 0: area else: Rectangle(width: v.width.float32, height: v.height.float32)
  let cols = int(ceil(a.width / pitch))
  let rows = int(ceil(a.height / pitch))
  newPaper(v, gridView(cols, rows, pitch, 0, v2(a.x, a.y)), style, 1, a, ss)

proc draw*(p: Paper, tint = White) =
  ## The sheet with everything inked on it, in its scene area (with a shadow
  ## if it doesn't fill the scene).
  if not p.fullScene:
    for i in 1 .. 4:
      let d = i.float32 * 2
      drawRectangle(Rectangle(x: p.area.x + d, y: p.area.y + d, width: p.area.width, height: p.area.height),
                    rgb(0x000000, 22))
  let src = Rectangle(width: p.rt.texture.width.float32, height: -p.rt.texture.height.float32)
  drawTexture(p.rt.texture, src, p.area, Vector2(), 0, tint)

# ---------------------------------------------------------------------------
# Sketch: marks drawn one after another

type
  SketchMark = object
    draw: proc(upTo: float32): Vector2
    cost: float32
  Sketch* = object
    ## A queue of marks drawn at pen speed: `add` them, `update` every frame.
    marks: seq[SketchMark]
    done*: int              ## marks already on the paper
    pos: float32            ## progress into marks[done], in cost units
    tip*: Vector2           ## where the pen is
    speed*: float32 = 40    ## cost units (≈ px of stroke) per frame
    lift*: float32 = 8      ## extra cost per mark: moving the pen between marks

func len*(sk: Sketch): int = sk.marks.len
func finished*(sk: Sketch): bool = sk.done >= sk.marks.len

proc add*(sk: var Sketch, cost: float32, draw: proc(upTo: float32): Vector2) =
  ## A mark that takes `cost` (≈ its length in px) to draw; `draw(upTo)`
  ## draws it partially and returns the pen tip.
  sk.marks.add SketchMark(draw: draw, cost: max(0.01'f32, cost))

proc line*(sk: var Sketch, pen: Pen, a, b: Vector2) =
  sk.add(distance(a, b), proc(t: float32): Vector2 = pen.line(a, b, t))

proc circle*(sk: var Sketch, pen: Pen, c: Vector2, radius: float32) =
  sk.add(2 * PI * radius * 1.2, proc(t: float32): Vector2 = pen.circle(c, radius, t))

proc write*(sk: var Sketch, pen: Pen, s: string, pos: Vector2, size: float32, anchor = TopLeft) =
  sk.add(size * 1.2 * s.runeLen.float32, proc(t: float32): Vector2 = pen.write(s, pos, size, anchor, t))

proc path*(sk: var Sketch, pen: Pen, view: GridView, cells: seq[Pos]) =
  sk.add(view.pitch * max(1, cells.high).float32, proc(t: float32): Vector2 = pen.path(view, cells, t))

proc border*(sk: var Sketch, pen: Pen, view: GridView, e: Border) =
  sk.add(view.length(e), proc(t: float32): Vector2 = pen.border(view, e, t))

proc hatchCell*(sk: var Sketch, pen: Pen, view: GridView, p: Pos, perCell = 3'f32, dir = HatchDir.Rising) =
  sk.add(view.pitch * perCell * 0.5, proc(t: float32): Vector2 = pen.hatchCell(view, p, perCell, dir, t))

proc update*(sk: var Sketch, paper: Paper, budget = -1'f32): bool {.discardable.} =
  ## Advances by `budget` (default `speed`): finished marks are inked onto the
  ## paper, the current one is drawn into the scene (call after `paper.draw()`).
  ## True when everything is drawn.
  var b = if budget >= 0: budget else: sk.speed
  let first = sk.done
  while b > 0 and sk.done < sk.marks.len:
    let m = sk.marks[sk.done]
    let need = m.cost + sk.lift - sk.pos
    if b >= need:
      b -= need
      sk.pos = 0
      inc sk.done
    else:
      sk.pos += b
      b = 0
  if sk.done > first:
    let marks = sk.marks.addr
    let (lo, hi) = (first, sk.done)
    var tip = sk.tip
    paper.ink:
      for i in lo ..< hi: tip = marks[][i].draw(1)
    sk.tip = tip
  if sk.done < sk.marks.len:
    let m = sk.marks[sk.done]
    let t = (sk.pos - sk.lift) / m.cost
    if t > 0: sk.tip = m.draw(t)
  sk.finished
