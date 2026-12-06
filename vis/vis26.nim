## Day 6 by simulation: `nimble vis 26` (add `sample` for the example input)
##
## The same puzzle as vis06, solved by physics instead of a BFS, with both
## answers read off live while it runs. The lights start scattered, every wire
## drawn.
## * smoothing: each light is pulled along the sum of the vectors to its
##   neighbours (towards their average); the cloud is re-centred and re-scaled
##   every step so it can't shrink to a point. This irons out the global tangle:
##   what's left is a warped, but unfolded grid.
## * relaxing: springs of rest length 1, a push from unconnected lights in the
##   neighbouring cells of a quantization grid (grey dots) – its radius reaches
##   the diagonals, so the cells come out square – and a minimum distance
##   between any two lights, ramped in.
## Every frame, light 2026's offset from light 1 is written in the basis of the
## arrows 1→2 and 1→3 (the inverse of their matrix); the same combination of the
## arrows the rules want gives 2026's coordinates – part 2, right long before
## the grid has settled. The light nearest the centre of mass is part 1.
## Plots: lights whose coordinates (by the same map) are one step from each of
## their neighbours', lights crowded within the minimum distance of another, and
## the forces. Lights are coloured by their true row (from the solution).

import std/math, vislib, day06

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.EGA)

const
  smoothIters = 4000
  relaxIters = 1500
  mix = 0.9            # smoothing: share of the way to the neighbours' average, per step
  kSpring = 0.5        # relaxing: spring strength (rest length 1)
  kRepel = 0.3         # push from unconnected lights closer than rRepel
  rRepel = 1.5         # = the quantization grid's cell; > √2 reaches the diagonals
  dMin = 0.6           # no two lights closer, ramped in over the first half of relaxing
  heat = 0.1           # largest step at the start of relaxing; cools to 0.01
  ruleColors = [rgb(0xff5555), rgb(0x55ff55), rgb(0x5555ff)]
  # rows (EGA colours): blue to cyan to green to yellow to orange
  ramp = [0x5500ff, 0x0055ff, 0x00aaff, 0x00ffff, 0x00ffaa, 0x00ff00, 0xaaff00, 0xffff00, 0xffaa00]
  egaDay = [0x000000, 0x555555, 0xffffff, 0xff5555, 0x55ff55, 0x5555ff, 0xffff55,
            0x5500ff, 0x0055ff, 0x00aaff, 0x00ffff, 0x00ffaa, 0x00ff00, 0xaaff00, 0xffff00, 0xffaa00]

type
  P = tuple[x, y: float]

  Series = enum sPull, sRescale, sSpring, sRepel, sStep, sMinDist

  State = ref object
    d: Data
    side: int
    nodes: seq[int]
    row: seq[int]              # true row of each light (colour only), from the solution
    p, q, f: seq[P]            # positions in lattice units, scratch
    head, next: seq[int32]     # quantization grid: bucket lists
    bx0, by0, bw, bh: int
    smoothed, relaxed: int     # iterations done
    force: array[Series, float]          # the latest step's values
    logs: array[Series, seq[float]]      # by frame since tSmooth; NaN while not in use
    placedLog, crowdedLog: seq[int]      # by frame since tSmooth; -1 before
    placed, crowded: int
    # the live map from current positions to the rules' coordinates
    haveRules, have2026: bool
    mapOk: bool
    c1: P                      # light 1 now
    inv: array[4, float]       # inverse of [1→2 | 1→3] (row-major)
    gx, gy: seq[int]           # every light's coordinates by the map, rounded
    ab: P                      # 2026's offset from 1 in the basis 1→2, 1→3
    est: P                     # 2026's coordinates by the map
    vis1, vis2: string
    answers: (int, string)
    middle: int
    rightSince: int            # frame since which part 2 has been right; -1: it isn't
    # display
    area: Rectangle
    pitch, px, zoom: float32
    gc: Vector2
    rowCols: seq[Color]
    rc: array[3, Color]
    pos: seq[Vector2]
    fx: Effects
    hum: VoiceId
    humming: bool
    tSmooth, tRelax, tRelaxEnd, tEnd: int

# ---- the simulation ----

proc connected(s: State, u, w: int): bool =
  for x in s.d.neighbors(u):
    if x == w: return true

proc normalize(s: State): float =
  ## Centre at 0, take out the x-y correlation, and scale both axes to the
  ## spread of a side × side grid – the cloud can't collapse or go flat.
  ## Returns the scale factor applied (geometric mean of the axes).
  var mx, my = 0.0
  for u in s.nodes: (mx, my) = (mx + s.p[u].x, my + s.p[u].y)
  let n = float(s.nodes.len)
  (mx, my) = (mx / n, my / n)
  var sxx, sxy = 0.0
  for u in s.nodes:
    s.p[u] = (s.p[u].x - mx, s.p[u].y - my)
    sxx += s.p[u].x ^ 2
    sxy += s.p[u].x * s.p[u].y
  var vx, vy = 0.0
  for u in s.nodes:
    s.p[u].y -= sxy / sxx * s.p[u].x
    vx += s.p[u].x ^ 2
    vy += s.p[u].y ^ 2
  let want = float(s.side * s.side - 1) / 12 * n    # variance of 0 .. side-1, uniformly
  let (ax, ay) = (sqrt(want / vx), sqrt(want / vy))
  for u in s.nodes: s.p[u] = (s.p[u].x * ax, s.p[u].y * ay)
  sqrt(ax * ay)

proc smoothStep(s: State) =
  var pull = 0.0
  for u in s.nodes:
    var sx, sy = 0.0
    for w in s.d.neighbors(u): (sx, sy) = (sx + s.p[w].x, sy + s.p[w].y)
    let k = float(s.d.deg[u])
    let (dx, dy) = (mix * (sx / k - s.p[u].x), mix * (sy / k - s.p[u].y))
    pull += sqrt(dx * dx + dy * dy)
    s.q[u] = (s.p[u].x + dx, s.p[u].y + dy)
  swap(s.p, s.q)
  s.force[sPull] = pull / float(s.nodes.len)
  s.force[sRescale] = s.normalize()
  inc s.smoothed

proc bucketOf(s: State, u: int): (int, int) =
  (int(floor(s.p[u].x / rRepel)) - s.bx0, int(floor(s.p[u].y / rRepel)) - s.by0)

proc buckets(s: State) =
  ## Quantize: every light into its rRepel × rRepel cell.
  var lo: P = (Inf, Inf)
  var hi: P = (-Inf, -Inf)
  for u in s.nodes:
    lo = (min(lo.x, s.p[u].x), min(lo.y, s.p[u].y))
    hi = (max(hi.x, s.p[u].x), max(hi.y, s.p[u].y))
  s.bx0 = int(floor(lo.x / rRepel))
  s.by0 = int(floor(lo.y / rRepel))
  s.bw = int(floor(hi.x / rRepel)) - s.bx0 + 1
  s.bh = int(floor(hi.y / rRepel)) - s.by0 + 1
  s.head.setLen(s.bw * s.bh)
  for h in s.head.mitems: h = -1
  for u in s.nodes:
    let (cx, cy) = s.bucketOf(u)
    s.next[u] = s.head[cy * s.bw + cx]
    s.head[cy * s.bw + cx] = int32(u)

iterator near(s: State, u: int): int =
  ## Lights in u's cell and the 8 around it.
  let (cx, cy) = s.bucketOf(u)
  for y in max(0, cy - 1) .. min(s.bh - 1, cy + 1):
    for x in max(0, cx - 1) .. min(s.bw - 1, cx + 1):
      var w = s.head[y * s.bw + x]
      while w >= 0:
        if w != u: yield int(w)
        w = s.next[w]

proc relaxStep(s: State) =
  let it = float(s.relaxed)
  let temp = heat * (1 - it / relaxIters) + 0.01
  let dm = dMin * min(1.0, it / (relaxIters * 0.5))
  var spring, repel = 0.0
  for u in s.nodes:
    var f: P = (0.0, 0.0)
    for w in s.d.neighbors(u):           # springs
      let (dx, dy) = (s.p[w].x - s.p[u].x, s.p[w].y - s.p[u].y)
      let dist = max(1e-9, sqrt(dx * dx + dy * dy))
      let k = kSpring * (dist - 1) / dist
      f = (f.x + k * dx, f.y + k * dy)
    s.f[u] = f
    spring += sqrt(f.x * f.x + f.y * f.y)
  s.buckets()
  for u in s.nodes:                      # repulsion, from the neighbouring cells only
    var r: P = (0.0, 0.0)
    for w in s.near(u):
      let (dx, dy) = (s.p[u].x - s.p[w].x, s.p[u].y - s.p[w].y)
      let dist = max(1e-9, sqrt(dx * dx + dy * dy))
      if dist < rRepel and not s.connected(u, w):
        let k = kRepel * (rRepel - dist) / dist
        r = (r.x + k * dx, r.y + k * dy)
    s.f[u] = (s.f[u].x + r.x, s.f[u].y + r.y)
    repel += sqrt(r.x * r.x + r.y * r.y)
  for u in s.nodes:                      # move, at most `temp`
    let m = sqrt(s.f[u].x ^ 2 + s.f[u].y ^ 2)
    let k = if m > temp: temp / m else: 1.0
    s.p[u] = (s.p[u].x + s.f[u].x * k, s.p[u].y + s.f[u].y * k)
  if dm > 0:                             # minimum distance: push too-close pairs apart
    s.buckets()
    for u in s.nodes:
      for w in s.near(u):
        if w < u: continue
        let (dx, dy) = (s.p[u].x - s.p[w].x, s.p[u].y - s.p[w].y)
        let dist = sqrt(dx * dx + dy * dy)
        if dist < dm and dist > 1e-9:
          let k = (dm - dist) / 2 / dist
          s.p[u] = (s.p[u].x + dx * k, s.p[u].y + dy * k)
          s.p[w] = (s.p[w].x - dx * k, s.p[w].y - dy * k)
  let n = float(s.nodes.len)
  s.force[sSpring] = spring / n
  s.force[sRepel] = repel / n
  s.force[sStep] = temp
  s.force[sMinDist] = dm
  inc s.relaxed

# ---- reading the answers off the current positions ----

func want(k: int): P =
  ## The arrow 1→(k+1) the rules ask for.
  (float(rules[k].x - rules[0].x), float(rules[k].y - rules[0].y))

proc fitMap(s: State) =
  ## The matrix with columns 1→2, 1→3 as they are now, inverted.
  s.mapOk = false
  if not s.haveRules: return
  s.c1 = s.p[rules[0].id]
  let u = (s.p[rules[1].id].x - s.c1.x, s.p[rules[1].id].y - s.c1.y)
  let v = (s.p[rules[2].id].x - s.c1.x, s.p[rules[2].id].y - s.c1.y)
  let det = u[0] * v[1] - u[1] * v[0]
  if abs(det) < 1e-9: return
  s.inv = [v[1] / det, -v[0] / det, -u[1] / det, u[0] / det]
  s.mapOk = true

proc basis(s: State, c: P): P =
  ## c's offset from light 1 as a·(1→2) + b·(1→3).
  let (dx, dy) = (c.x - s.c1.x, c.y - s.c1.y)
  (s.inv[0] * dx + s.inv[1] * dy, s.inv[2] * dx + s.inv[3] * dy)

proc wanted(s: State, ab: P): P =
  ## The same combination of the wanted arrows, from light 1's wanted place.
  let (w12, w13) = (want(1), want(2))
  (float(rules[0].x) + ab.x * w12.x + ab.y * w13.x, float(rules[0].y) + ab.x * w12.y + ab.y * w13.y)

proc measure(s: State, v: Vis) =
  let f = v.frame
  s.fitMap()
  # placed: own coordinates exactly one step from each neighbour's, all different
  s.placed = 0
  if s.mapOk:
    for u in s.nodes:
      let c = s.wanted(s.basis(s.p[u]))
      (s.gx[u], s.gy[u]) = (int(round(c.x)), int(round(c.y)))
    for u in s.nodes:
      var dirs: set[0 .. 3]
      var ok = true
      for w in s.d.neighbors(u):
        let (dx, dy) = (s.gx[w] - s.gx[u], s.gy[w] - s.gy[u])
        let dir = if dx == 1 and dy == 0: 0 elif dx == -1 and dy == 0: 1
                  elif dx == 0 and dy == 1: 2 elif dx == 0 and dy == -1: 3 else: -1
        if dir < 0 or dir in dirs: ok = false
        else: dirs.incl dir
      if ok: inc s.placed
  # crowded: another light closer than the minimum distance
  s.buckets()
  s.crowded = 0
  for u in s.nodes:
    for w in s.near(u):
      if (s.p[u].x - s.p[w].x) ^ 2 + (s.p[u].y - s.p[w].y) ^ 2 < dMin * dMin:
        inc s.crowded
        break
  # part 1: the light nearest the centre of mass
  var c: P
  for u in s.nodes: c = (c.x + s.p[u].x, c.y + s.p[u].y)
  c = (c.x / float(s.nodes.len), c.y / float(s.nodes.len))
  var best = Inf
  for u in s.nodes:
    let d2 = (s.p[u].x - c.x) ^ 2 + (s.p[u].y - c.y) ^ 2
    if d2 < best: (best, s.middle) = (d2, u)
  s.vis1 = $s.middle
  # part 2: 2026 through the map
  if s.mapOk and s.have2026:
    s.ab = s.basis(s.p[2026])
    s.est = s.wanted(s.ab)
    let was = s.rightSince >= 0
    s.vis2 = $int(round(s.est.x)) & "," & $int(round(s.est.y))
    let right = s.vis2 == s.answers[1]
    if right and not was:
      s.rightSince = f
      if f > s.tSmooth: v.audio.note(81, 0.25, 0.12, Triangle)
    elif not right and was:
      s.rightSince = -1
      v.audio.note(45, 0.2, 0.12, Square)

# ---- display ----

func nearest(c: Color, pal: openArray[Color]): Color =
  var best = high(int)
  for p in pal:
    let d = (int(c.r) - int(p.r)) ^ 2 + (int(c.g) - int(p.g)) ^ 2 + (int(c.b) - int(p.b)) ^ 2
    if d < best: (best, result) = (d, p)

proc align(s: State, v: Vis) =
  ## Grid pitch and centre on whole look pixels (no moiré in EGA), row colours
  ## and the colours of lights 1-3 snapped to the look's palette.
  s.px = max(1'f32, pixelOf(v.look))
  s.pitch = floor(s.area.width / float32(s.side + 1) / s.px) * s.px
  let c = float32(s.side - 1) / 2
  let x0 = s.area.x + s.area.width / 2 - c * s.pitch
  let y0 = s.area.y + s.area.height / 2 - c * s.pitch
  s.gc = Vector2(x: floor(x0 / s.px) * s.px + s.px / 2 + c * s.pitch,
                 y: floor(y0 / s.px) * s.px + s.px / 2 + c * s.pitch)
  let pal = looks[v.look].palette
  s.rowCols.setLen(s.side)
  for y in 0 ..< s.side:
    s.rowCols[y] =
      if pal.len > 0: rgb(uint32(ramp[y * ramp.len div s.side])).nearest(pal)
      else: viridis(0.15 + 0.8 * float32(y) / float32(max(1, s.side - 1)))
  for k in 0 .. 2:
    s.rc[k] = if pal.len > 0: ruleColors[k].nearest(pal) else: ruleColors[k]

proc init*(v: Vis): State =
  let input = if v.useSample: readFile(samplePath(6)) else: readInput(6)
  let d = parse(input)
  for c in egaDay: doAssert rgb(uint32(c)) in ega64Palette
  looks[Look.EGA].palette = @egaDay.mapIt(rgb(uint32(it)))
  result = State(d: d, side: d.side, middle: -1, rightSince: -1)
  let s = result
  let n = d.deg.len
  for u in 0 ..< n:
    if d.deg[u] > 0: s.nodes.add u
  let c0 = d.corners[0]
  s.row = d.layout(c0, int(d.adj[c0][0])).y
  s.haveRules = rules.allIt(it.id < n and d.deg[it.id] > 0)
  s.have2026 = n > 2026 and d.deg[2026] > 0
  s.answers = (part1(d), if s.haveRules and s.have2026: part2(d) else: "")
  s.p = newSeq[P](n)
  s.q = newSeq[P](n)
  s.f = newSeq[P](n)
  s.next = newSeq[int32](n)
  s.gx = newSeq[int](n)
  s.gy = newSeq[int](n)
  s.pos = newSeq[Vector2](n)
  for u in s.nodes: s.p[u] = (v.rng.rand(float(s.side)), v.rng.rand(float(s.side)))
  discard s.normalize()
  let sz = v.height - 60
  s.area = Rectangle(x: 40, y: 30, width: sz, height: sz)
  s.align(v)
  s.tSmooth = v.seconds(1.5)
  s.tRelax = s.tSmooth + v.seconds(9)
  s.tRelaxEnd = s.tRelax + v.seconds(7)
  s.tEnd = s.tRelaxEnd + v.seconds(3)
  let frames = s.tRelaxEnd - s.tSmooth
  for k in Series: s.logs[k] = newSeqWith(frames, NaN)
  s.placedLog = newSeqWith(frames, -1)
  s.crowdedLog = newSeqWith(frames, -1)
  s.fx = initEffects()
  v.audio.chip = Chip.SID
  v.audio.musicVolume = 0.3
  v.audio.music(
    "t100 @wave(tri) v9 o2 l4 [e e b b c c g g a a e e b b b b]",
    "t100 @wave(sine) @delay(0.45, 0.4) v4 o5 l8 [e g b g e g b g c e g e d f+ a f+]2")

proc advance(s: State, v: Vis) =
  ## Runs the iterations due by this frame, measures, logs.
  let f = v.frame
  if f >= s.tSmooth and s.smoothed < smoothIters:
    let due = int(round(smoothIters * window(f, s.tSmooth, s.tRelax - s.tSmooth, easeInQuad)))
    while s.smoothed < due: s.smoothStep()
  if f >= s.tRelax and s.relaxed < relaxIters:
    let due = int(round(relaxIters * window(f, s.tRelax, s.tRelaxEnd - s.tRelax, easeInQuad)))
    while s.relaxed < due: s.relaxStep()
  if f < s.tRelaxEnd: s.measure(v)
  let i = f - s.tSmooth
  if i in 0 ..< s.placedLog.len:
    s.placedLog[i] = s.placed
    s.crowdedLog[i] = s.crowded
    let relaxing = f >= s.tRelax
    for k in Series:
      if (k in {sPull, sRescale}) != relaxing and (relaxing or s.smoothed > 0):
        s.logs[k][i] = s.force[k]

proc placeAll(s: State) =
  ## Screen positions: centred on the centre of mass, zoomed out while the cloud is big.
  var c: P
  for u in s.nodes: c = (c.x + s.p[u].x, c.y + s.p[u].y)
  c = (c.x / float(s.nodes.len), c.y / float(s.nodes.len))
  var reach = 0.0
  for u in s.nodes: reach = max(reach, max(abs(s.p[u].x - c.x), abs(s.p[u].y - c.y)))
  s.zoom = min(s.pitch, (s.area.width / 2 - s.pitch / 2) / float32(reach))
  for u in s.nodes:
    s.pos[u] = s.gc + Vector2(x: float32(s.p[u].x - c.x), y: float32(s.p[u].y - c.y)) * s.zoom

proc drawQuantization(s: State, v: Vis) =
  ## The quantization grid while relaxing: the corners of its cells, as dots
  ## (solid: translucent lines dither away in EGA).
  let f = v.frame
  if f < s.tRelax: return
  let a = window(f, s.tRelax, 30) * (1 - window(f, s.tRelaxEnd, 30))
  if a <= 0: return
  var c: P
  for u in s.nodes: c = (c.x + s.p[u].x, c.y + s.p[u].y)
  c = (c.x / float(s.nodes.len), c.y / float(s.nodes.len))
  let r = max(2'f32, s.px) * a
  for y in s.by0 - 1 .. s.by0 + s.bh + 1:
    for x in s.bx0 - 1 .. s.bx0 + s.bw + 1:
      drawCircle(Vector2(x: s.gc.x + float32(float(x) * rRepel - c.x) * s.zoom,
                         y: s.gc.y + float32(float(y) * rRepel - c.y) * s.zoom), r, rgb(0x555555))

proc drawLights(s: State) =
  let pixelated = s.px > 1
  let wire = if pixelated: s.px else: 2'f32
  let gridWire = if pixelated: rgb(0x555555) else: gray(0.42)
  for u in s.nodes:
    for w in s.d.neighbors(u):
      if w > u:
        let e = length(s.pos[u] - s.pos[w]) / s.zoom
        if e <= 1.6: drawLine(s.pos[u], s.pos[w], wire, gridWire)
        else: drawLine(s.pos[u], s.pos[w], 1, gray(0.6, clamp(1.6 / e, 0.06, 0.5)))
  let r = max(clamp(s.pitch * 0.17, 2.5, 14), 2 * s.px)
  for u in s.nodes: drawCircle(s.pos[u], r, s.rowCols[s.row[u]])

proc arrow(a, b: Vector2, color: Color, thick = 3'f32, head = 16'f32) =
  let d = b - a
  let len = length(d)
  if len < 1: return
  let dir = d / len
  let n = Vector2(x: -dir.y, y: dir.x)
  let tip = b - dir * 8
  let back = tip - dir * head
  drawLine(a, back, thick, color)
  drawTriangle(tip, back - n * (head * 0.45), back + n * (head * 0.45), color)
  drawTriangle(tip, back + n * (head * 0.45), back - n * (head * 0.45), color)

proc marker(p: Vector2, color: Color, size = 1'f32) =
  drawCircle(p, 12 * size, color)
  drawCircleLines(p, 12 * size + 3, theme.bg)

proc tag(s: string, pos: Vector2, size: int32, color: Color, anchor = TopLeft) =
  ## Text on a dark backdrop, readable over the grid.
  let sz = measure(s, size)
  let tl = anchored(pos, sz, anchor)
  drawRectangle(Rectangle(x: tl.x - 4, y: tl.y - 2, width: sz.x + 8, height: sz.y + 4), theme.bg.withAlpha(0.85))
  text(s, tl, size, color)

proc label(s: State, text: string, p: Vector2, size: int32, color: Color) =
  ## A tag beside a light: to its left on the right side of the grid, so it stays off the panels.
  if p.x > s.gc.x + s.area.width * 0.15: tag(text, p + Vector2(x: -18, y: -30), size, color, TopRight)
  else: tag(text, p + Vector2(x: 18, y: -30), size, color)

proc drawMarks(s: State, v: Vis) =
  let f = v.frame
  let thick = max(3, s.px)
  if s.middle >= 0:
    marker(s.pos[s.middle], theme.gold, 0.8)
    s.label("middle " & s.vis1, s.pos[s.middle], 22, theme.gold)
  if not s.haveRules: return
  let p1 = s.pos[rules[0].id]
  for k in 1 .. 2: arrow(p1, s.pos[rules[k].id], s.rc[k], thick, max(16, 6 * s.px))
  if s.have2026: arrow(p1, s.pos[2026], White, thick, max(16, 6 * s.px))
  for k, r in rules:
    marker(s.pos[r.id], s.rc[k])
    s.label($r.id & " → " & $r.x & "," & $r.y, s.pos[r.id], 22, s.rc[k])
  if s.have2026 and s.mapOk:
    let p = s.pos[2026]
    if f == s.tRelaxEnd:
      s.fx.pulse(p, 90, 60, White)
      v.audio.stopMusic()
      v.audio.chord([52, 64, 71, 76, 80, 83], 2.0, 0.14)
    drawCircle(p, 13, White)
    drawCircleLines(p, 17 + 3 * pulse(f, 40), White)
    s.label("2026 → " & s.vis2, p, 26, if s.rightSince >= 0: theme.ok else: White)

proc frameX(s: State, r: Rectangle, f: int): float32 =
  r.x + float32(f - s.tSmooth) / float32(s.tRelaxEnd - s.tSmooth) * r.width

proc phaseLine(s: State, r: Rectangle) =
  let x = s.frameX(r, s.tRelax)
  drawLine(Vector2(x: x, y: r.y), Vector2(x: x, y: r.y + r.height), 1, theme.dim)

proc countPlot(s: State, box: Rectangle, title: string, log: seq[int], now: int, color: Color) =
  ## A count of lights (0 .. all) over the frames of the simulation.
  panel(box, title, theme.dim, 22)
  let r = Rectangle(x: box.x + 16, y: box.y + 44, width: box.width - 32, height: box.height - 84)
  s.phaseLine(r)
  if s.rightSince >= 0:      # since when part 2 has been right
    let x = s.frameX(r, max(s.rightSince, s.tSmooth))
    drawLine(Vector2(x: x, y: r.y), Vector2(x: x, y: r.y + r.height), max(2, s.px), theme.ok)
    let note = "2026 ✓"
    if x + 6 + measure(note, 18).x < r.x + r.width: text(note, Vector2(x: x + 6, y: r.y), 18, theme.ok)
    else: text(note, Vector2(x: x - 6, y: r.y), 18, theme.ok, TopRight)
  let n = float32(s.nodes.len)
  for i in 1 ..< log.len:
    if log[i] < 0 or log[i - 1] < 0: continue
    let x0 = r.x + float32(i - 1) / float32(log.len) * r.width
    let x1 = r.x + float32(i) / float32(log.len) * r.width
    drawLine(Vector2(x: x0, y: r.y + r.height - float32(log[i - 1]) / n * r.height),
             Vector2(x: x1, y: r.y + r.height - float32(log[i]) / n * r.height), max(2, s.px), color)
  text($now & " / " & $s.nodes.len, Vector2(x: box.x + box.width - 16, y: box.y + box.height - 34), 20, color,
       TopRight)

proc sparkline(s: State, r: Rectangle, log: seq[float], color: Color) =
  ## Log scale: the series' largest value so far at the top, 1/1000 of it at the bottom.
  var top = 0.0
  for x in log:
    if not x.isNaN: top = max(top, x)
  if top <= 0: return
  let lo = log10(top) - 3
  proc y(x: float): float32 =
    r.y + r.height - float32(clamp((log10(max(x, 1e-12)) - lo) / 3, 0, 1)) * r.height
  for i in 1 ..< log.len:
    if log[i].isNaN or log[i - 1].isNaN: continue
    drawLine(Vector2(x: r.x + float32(i - 1) / float32(log.len) * r.width, y: y(log[i - 1])),
             Vector2(x: r.x + float32(i) / float32(log.len) * r.width, y: y(log[i])), max(2, s.px), color)

proc drawWork(s: State, v: Vis, x0, w: float32) =
  ## The map for 2026, the counts, the forces.
  let fmt = proc(x: float): string = formatFloat(x, ffDecimal, 2)
  if s.haveRules and s.have2026:
    let box = Rectangle(x: x0, y: 230, width: w, height: 180)
    panel(box, "2026 from 1, 2, 3", theme.dim, 22)
    var y = box.y + 40
    let (w12, w13) = (want(1), want(2))
    text("now  1→2026 = a·1→2 + b·1→3", Vector2(x: box.x + 16, y: y), 18, theme.text)
    y += 32
    if s.mapOk:
      text("     a = " & fmt(s.ab.x) & ",  b = " & fmt(s.ab.y), Vector2(x: box.x + 16, y: y), 18, theme.gold)
    y += 32
    text("want (" & $rules[0].x & "," & $rules[0].y & ")+a·(" & $int(w12.x) & "," & $int(w12.y) &
         ")+b·(" & $int(w13.x) & "," & $int(w13.y) & ")", Vector2(x: box.x + 16, y: y), 18, theme.text)
    y += 32
    if s.mapOk:
      text("     = (" & fmt(s.est.x) & ", " & fmt(s.est.y) & ")  ≈ " & s.vis2, Vector2(x: box.x + 16, y: y), 18,
           if s.rightSince >= 0: theme.ok else: theme.gold)
  let half = (w - 20) / 2
  s.countPlot(Rectangle(x: x0, y: 430, width: half, height: 200), "placed", s.placedLog, s.placed, theme.ok)
  s.countPlot(Rectangle(x: x0 + half + 20, y: 430, width: half, height: 200), "crowded", s.crowdedLog,
              s.crowded, theme.bad)
  # forces: what each step applies, per light on average
  let box = Rectangle(x: x0, y: 650, width: w, height: 410)
  panel(box, "forces (log scale)", theme.dim, 22)
  let rows = [(sPull, "neighbour pull ×" & $mix), (sRescale, "rescale"),
              (sSpring, "springs k " & $kSpring), (sRepel, "repulsion k " & $kRepel & " r " & $rRepel),
              (sStep, "step limit"), (sMinDist, "min distance")]
  let rowH = (box.height - 50) / float32(rows.len)
  for i, (k, label) in rows:
    let ry = box.y + 40 + float32(i) * rowH
    let col = s.rowCols[(i * 2 + 1) * s.side div (2 * rows.len)]
    text(label, Vector2(x: box.x + 16, y: ry), 18, col)
    let x = s.logs[k][max(0, min(s.logs[k].high, v.frame - s.tSmooth))]
    if not x.isNaN:
      text(if k == sRescale: "×" & formatFloat(x, ffDecimal, 4) else: formatFloat(x, ffDecimal, 3),
           Vector2(x: box.x + box.width - 16, y: ry), 18, col, TopRight)
    let r = Rectangle(x: box.x + 16, y: ry + 30, width: box.width - 32, height: rowH - 38)
    s.phaseLine(r)
    s.sparkline(r, s.logs[k], col)

proc sound(s: State, v: Vis) =
  let f = v.frame
  if f == s.tSmooth:
    s.hum = v.audio.start(110, 0.05, Triangle)
    s.humming = true
  if s.humming:
    v.audio.setFreq(s.hum, 110 * pow(2'f32, 2 * float32(s.placed) / float32(s.nodes.len)), 4)
    if f >= s.tRelaxEnd:
      v.audio.stop(s.hum)
      s.humming = false
  if f == s.tRelax: v.audio.sweep(220, 440, 0.5, 0.1)

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  s.align(v)
  s.advance(v)
  s.placeAll()
  s.drawQuantization(v)
  s.drawLights()
  s.drawMarks(v)
  s.sound(v)
  s.fx.update()
  s.fx.draw()
  let x0 = s.area.x + s.area.width + 60
  let w = v.width - x0 - 40
  s.drawWork(v, x0, w)
  let stage =
    if f < s.tSmooth: "scattered"
    elif f < s.tRelax: "smoothing"
    elif f < s.tRelaxEnd: "relaxing"
    else: "done"
  v.hud(TopRight, w):
    h.title = "Day 6: Obscured Airfield"
    h.stat("stage", stage)
    h.stat("iteration", if f < s.tRelax: "smooth " & $s.smoothed & " / " & $smoothIters
                        else: "relax " & $s.relaxed & " / " & $relaxIters)
    let ok1 = s.vis1 == $s.answers[0]
    h.stat("part 1", s.vis1 & (if ok1: " ✓" else: ""), if ok1: theme.ok else: theme.text)
    if s.answers[1].len > 0:
      let ok2 = s.vis2 == s.answers[1]
      h.stat("part 2", s.vis2 & (if ok2: " ✓" else: ""), if ok2: theme.ok else: theme.text)
  f >= s.tEnd
