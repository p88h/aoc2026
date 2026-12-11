## Day 11 visualisation: `nimble vis 11` (add `sample` for the example input)
##
## Part 2 run forward (`Folding`): every input in a range wide enough to hold
## all that can reach 2026, each counted once, and after every line of the
## program how many inputs land on each value. The x axis is symmetric-log
## around 2026 (the target), the y axis log2 of the count, both fixed. A line
## moves the part of the range its guard lets through (gold; the guard Y is
## the red line): a translation slides it, a reflection folds it over through
## its fold line (c / 2, gold). It flows over to where it lands and climbs onto
## the inputs that were already there, settling as a cap: how much the bar
## grew (one step where two equal counts meet: it doubled). The folds stack
## nearly half of all inputs onto the single value 2026 at the end. The gold
## dot on the axis is item 2026 itself (part 1).

import std/[math, strutils, algorithm], vislib, day11

const window* = WindowCfg(fps: 60, fontSize: 16, hold: 3, look: Look.Pixel)

const
  Plot = Rectangle(x: 170, y: 300, width: 1690, height: 650)   # top: below the title and hud
  Moving = rgb(0xffc94a)
  Guard = rgb(0xff5a4e)
  Spike = rgb(0xfff2b0)
  Length = 90.0                  # seconds for the whole program

type
  View = tuple[xl, xr, ymax: float]
  Phase = enum Move, Land, Hold
  Stack = tuple[r: Slice[int], base, add: int]   ## moved inputs landing on `base` others
  Line = object
    op: Op
    text: string
    before, skip, run, after: seq[Piece]
    stacks: seq[Stack]
    acc0, acc1: int              # item 2026, part 1
    grows: bool                  # the tallest count grows
    start: int
    frames: array[Phase, int]
  Show = ref object
    d: Data
    lines: seq[Line]
    view: View                   # fixed: everything, start to end
    total: int
    expected1, expected2: int

## Symmetric log of the distance from 2026.
func sl(x: float): float =
  let d = x - 2026
  sgn(d).float * log10(1 + abs(d))

func tallest(ps: seq[Piece]): int =
  for p in ps: result = max(result, p.n)

func countAt(ps: seq[Piece], x: int): int =
  let i = ps.lowerBound(x, proc (p: Piece, x: int): int = cmp(p.r.b, x))
  if i < ps.len and x in ps[i].r: ps[i].n else: 0

func height(n: int): float = (if n <= 0: 0.0 else: log2(n.float) + 1)

## The moved pieces cut where they land on skipped ones.
func stacks(skip, run: seq[Piece]): seq[Stack] =
  for (r, n) in run:
    var x = r.a
    var i = skip.lowerBound(r.a, proc (p: Piece, x: int): int = cmp(p.r.b, x))
    while x <= r.b:
      if i < skip.len and skip[i].r.a <= x:
        let e = min(r.b, skip[i].r.b)
        result.add((x .. e, skip[i].n, n))
        x = e + 1
        inc(i)
      else:
        let e = if i < skip.len: min(r.b, skip[i].r.a - 1) else: r.b
        result.add((x .. e, 0, n))
        x = e + 1

proc init*(v: Vis): Show =
  result = Show(d: parse(v.input))
  let d = result.d
  result.expected1 = part1(d)
  result.expected2 = part2(d)
  let texts = common.lines(v.input)
  var f = initFolding(d)
  var acc = 2026
  for i, op in d.ops:
    var l = Line(op: op, text: texts[i], before: f.pieces, acc0: acc)
    f.step(op)
    acc = op.apply(acc)
    l.skip = f.skip
    l.run = f.run
    l.after = f.pieces
    l.acc1 = acc
    l.stacks = stacks(l.skip, l.run)
    l.grows = l.after.tallest > l.before.tallest
    l.frames =
      if l.run.len == 0: [0, 0, 4]                    # the guard let nothing through
      elif l.skip.len == 0:                           # everything moves
        if op.sign < 0: [36, 0, 0] else: [14, 0, 0]
      elif l.grows: [54, 22, 18]
      else: [32, 14, 4]
    result.lines.add(l)
  var lo, hi = 0.0
  for l in result.lines:
    lo = min(lo, sl(l.after[0].r.a.float - 0.5))
    hi = max(hi, sl(l.after[^1].r.b.float + 0.5))
  result.view = (lo - 0.2, hi + 0.2, height(f.pieces.tallest) * 1.04)
  # scale the phases to `Length` in total
  var raw, start = 0
  for l in result.lines:
    for n in l.frames: raw += n
  let k = v.seconds(Length) / raw
  for l in result.lines.mitems:
    l.start = start
    for n in l.frames.mitems:
      if n > 0: n = max(1, int(round(n.float * k)))
      start += n
  result.total = start
  # background: Dm - F - C - Am, a slow pad under a delayed arpeggio
  v.audio.musicVolume = 0.5
  v.audio.music(
    "t92 @wave(tri) @env(0.4, 0.3, 0.7, 1.2) @lpf(600) v10 l1 [o2 d f c o1 a]",
    "t92 @wave(sine) @delay(0.49, 0.4) v8 l8 [o4 d f a o5 d o4 a f d f  o4 f a o5 c f c o4 a f a" &
      "  o4 c e g o5 c o4 g e c e  o3 a o4 c e a e c o3 a o4 c]")

proc toX(w: View, x: float): float32 = Plot.x + float32((x - w.xl) / (w.xr - w.xl)) * Plot.width
proc toY(w: View, h: float): float32 = Plot.y + Plot.height - float32(h / w.ymax) * Plot.height

proc bar(w: View, x0, x1: float, h0, h1: float, color: Color, lift = 0'f32) =
  ## A bar between symlog positions x0, x1 (any order) and heights h0 < h1
  ## (log2 count + 1), at least 3 px wide, clipped to the plot.
  if h1 <= h0: return
  var a = clamp(w.toX(min(x0, x1)), Plot.x, Plot.x + Plot.width)
  var b = clamp(w.toX(max(x0, x1)), Plot.x, Plot.x + Plot.width)
  if b - a < 3:
    if a >= Plot.x + Plot.width or b <= Plot.x: return
    let m = (a + b) / 2
    (a, b) = (m - 1.5, m + 1.5)
  let bottom = w.toY(h0) - lift
  let top = max(w.toY(h1) - lift, 0)
  if bottom > top: drawRectangle(Rectangle(x: a, y: top, width: b - a, height: bottom - top), color)

func colorOf(h: float): Color = viridis(float32(clamp(0.25 + 0.75 * h / 49, 0, 1)))

proc edges(r: Slice[int]): (float, float) = (sl(r.a.float - 0.5), sl(r.b.float + 0.5))

proc drawPieces(w: View, ps: seq[Piece]) =
  for p in ps:
    let (a, b) = edges(p.r)
    w.bar(a, b, 0, height(p.n), colorOf(height(p.n)))

proc vline(w: View, x: float, color: Color, thick = 2'f32) =
  let sx = w.toX(sl(x))
  if sx >= Plot.x and sx <= Plot.x + Plot.width:
    drawLine(Vector2(x: sx, y: Plot.y), Vector2(x: sx, y: Plot.y + Plot.height), thick, color)

proc axes(w: View) =
  let base = Plot.y + Plot.height
  drawLine(Vector2(x: Plot.x, y: base), Vector2(x: Plot.x + Plot.width, y: base), 1, theme.dim)
  drawLine(Vector2(x: Plot.x, y: Plot.y), Vector2(x: Plot.x, y: base), 1, theme.dim)
  # x: 2026 and 2026 ± 10^k, spaced so the labels don't collide
  let perDecade = Plot.width / float32(w.xr - w.xl)
  let gap = measure("-1e14", 16).x * 2           # a label and as much space again
  var every = 1
  for e in [1, 2, 3, 5]:
    every = e
    if e.float32 * perDecade >= gap: break
  for k in 0 .. 15:
    if k mod every != 0: continue
    for s in [-1.0, 1.0]:
      if k == 0 and s < 0: continue
      let x = if k == 0: 0.0 else: s * log10(1 + pow(10.0, k.float))
      let sx = w.toX(x)
      if sx < Plot.x or sx > Plot.x + Plot.width: continue
      drawLine(Vector2(x: sx, y: base), Vector2(x: sx, y: base + 6), 1, theme.dim)
      let label = if k == 0: "2026" else: (if s < 0: "-" else: "+") & "1e" & $k
      text(label, Vector2(x: sx, y: base + 10), 16, if k == 0: theme.gold else: theme.dim, Top)
  # y: powers of two
  var e = 0
  while e.float + 1 < w.ymax:
    let sy = w.toY(e.float + 1)
    drawLine(Vector2(x: Plot.x - 6, y: sy), Vector2(x: Plot.x, y: sy), 1, theme.dim)
    text(if e == 0: "1" else: "2^" & $e, Vector2(x: Plot.x - 10, y: sy), 16, theme.dim, Right)
    e += 8

proc step*(s: Show, v: Vis): bool =
  let lh = measure("L", 16).y * 1.15
  for k, w in ["Logistics", "Folding", "Analyzer"]:
    let at = Vector2(x: 40, y: 25 + lh * k.float32)
    text(w[0 .. 0], at, 16, Moving)
    text(w[1 .. ^1], Vector2(x: at.x + measure(w[0 .. 0], 16).x, y: at.y), 16, theme.green)
  text("v2.0.26", Vector2(x: 40, y: 25 + lh * 3), 16, theme.dim)
  let finished = v.frame >= s.total
  let i = if finished: s.lines.high
          else: s.lines.upperBound(v.frame, proc (l: Line, f: int): int = cmp(l.start, f)) - 1
  let l = s.lines[i]
  # the phase and its progress
  var phase = Hold
  var t = 1'f32
  if not finished:
    var f = v.frame - l.start
    for ph in Phase:
      if f < l.frames[ph]:
        phase = ph
        t = easeInOutSine(f.float32 / l.frames[ph].float32)
        break
      f -= l.frames[ph]
  let w = s.view
  let landed = finished or phase == Hold or (phase == Move and l.frames[Land] == 0 and t >= 1)

  let num = align($(i + 1), 3) & "  "
  let below = Vector2(x: 40, y: Plot.y + Plot.height + 56)
  text(num, below, 24, theme.dim)
  text(l.text, Vector2(x: below.x + measure(num, 24).x, y: below.y), 24, theme.text)
  w.axes()

  let partial = l.skip.len > 0          # gold: only a part moves
  case phase
  of Move:
    w.drawPieces(l.skip)
    let lift = float32(sin(PI * t)) * 30
    let back = proc (x: float): float = l.op.sign.float * (x - l.op.c.float)
    for p in l.run:
      let (a, b) = (p.r.a.float - 0.5, p.r.b.float + 0.5)
      let x0 = sl(back(a)) + (sl(a) - sl(back(a))) * t
      let x1 = sl(back(b)) + (sl(b) - sl(back(b))) * t
      w.bar(x0, x1, 0, height(p.n), if partial: Moving else: colorOf(height(p.n)), lift)
    if l.op.sign < 0 and partial: w.vline(l.op.c / 2, Moving, 1)
    if l.op.cmp != ' ': w.vline(l.op.y.float + (if l.op.cmp == '<': -0.5 else: 0.5), Guard)
  of Land, Hold:
    # the moved inputs climb onto the ones already there and settle as a cap
    # (how much the bar grew), then take on the colour of the sum
    if finished: w.drawPieces(l.after)
    else:
      w.drawPieces(l.skip)
      for (r, base, add) in l.stacks:
        let (a, b) = edges(r)
        let k = if phase == Land: t else: 1
        let lo = height(base) * k
        let hi = height(add) + (height(base + add) - height(add)) * k
        let c = if phase == Hold: lerpColor(Moving, colorOf(height(base + add)), t) else: Moving
        w.bar(a, b, lo, hi, c)

  # item 2026 on its way (part 1)
  let tm = if phase == Move: t else: 1
  let ax = sl(l.acc0.float) + (sl(l.acc1.float) - sl(l.acc0.float)) * tm
  let sx = w.toX(ax)
  if sx >= Plot.x and sx <= Plot.x + Plot.width:
    drawCircle(Vector2(x: sx, y: Plot.y + Plot.height), 7, theme.gold)

  # sound: a pluck as the moved part lands, pitched by the tallest count
  if not finished and l.run.len > 0:
    let f = v.frame - l.start
    let mid = w.toX(sl((l.run[0].r.a + l.run[^1].r.b) / 2))
    let pan = panX(mid, v.width.float)
    let top = l.after.tallest
    if partial and f == l.frames[Move]:
      v.audio.pluck(mapNote(log2(top.float), 0, 48, 3), (if l.grows: 0.4 else: 0.25), pan)
    elif not partial and f == l.frames[Move] div 2:
      v.audio.click(1800, 0.1, pan)
  if v.frame == s.total:
    v.audio.stopMusic()
    v.audio.chord([62, 65, 69, 74], 1.6, 0.18)

  let now = if landed: l.after else: l.before
  let top = now.tallest
  let at = now.countAt(2026)
  if finished: w.bar(sl(2025.5), sl(2026.5), 0, height(at), Spike)
  v.hud(TopRight, 470):
    h.stat("pieces", now.len)
    h.stat("tallest", top)
    h.stat("item 2026", (if phase == Move: l.acc0 else: l.acc1))
    if finished:
      h.check("part 1", l.acc1, s.expected1)
      h.check("part 2", at, s.expected2)
    else:
      h.stat("at 2026", at)
  v.frame >= s.total + v.seconds(1.5)
