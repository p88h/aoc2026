## Day 1 visualisation: `nimble vis 1` (add `sample` for the example input)
##
## The crate list rolls off a conveyor; every crate flies into the bin of its ID
## (one row per hundred IDs) and stacks up. Empty bins go; then the solution's
## `pick` walks the crate counts down from the top and up from the bottom until
## each side holds three IDs, and everything in between is dropped.

import vislib, day01

const window* = WindowCfg(fps: 60, fontSize: 16)

const
  flight = 36        # frames a crate is in the air
  tapeSlots = 22
  woods = [rgb(0x5c3d24), rgb(0x9a6a3a), rgb(0xd8963c), rgb(0xffff66)]
  low = rgb(0x66ccff)
  tints = [rgb(0x7a6a20), rgb(0x24608a)]  # floors of the most / least common
  hidden = Rectangle(width: -1)

type
  Entry = tuple[id, count: int]
  Step = tuple[top: bool, count, total: int]  # a crate count `pick` went through
  Flyer = object
    e, level, start: int
    src: Vector2
  State = ref object
    d: Data
    nums: seq[int]                 # the crate list, in input order
    ents: seq[Entry]               # IDs with crates, in ID order
    eix: Table[int, int]           # ID -> entry
    base, hundreds, maxCount, k, p1, p2: int
    counts, landed: seq[int]       # per entry: crates sent / arrived
    flyers: seq[Flyer]
    taken, record, lastPluck, pending: int
    pace: Pacer
    tl: Timeline
    area, countArea: Rectangle
    compact, final: seq[Rectangle]
    finalOrder: seq[Entry]
    steps: seq[Step]
    side: seq[int]                 # by count: 0 most / 1 least common, -1 dropped
    survivor: seq[bool]            # by entry
    fx: Effects
    histScale: float32             # smoothed height of the tallest histogram bar

proc lerp(a, b: Rectangle, t: float32): Rectangle =
  Rectangle(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t), width: lerp(a.width, b.width, t),
            height: lerp(a.height, b.height, t))

proc slotIn(area: Rectangle, m, i: int): Rectangle =
  ## Slot `i` of `m` tall bins filling `area` in rows.
  let cols = max(1, min(m, int(ceil(sqrt(m.float * area.width / (area.height * 0.5))))))
  let rows = (m + cols - 1) div cols
  let (w, h) = (area.width / cols.float32, area.height / rows.float32)
  Rectangle(x: area.x + float32(i mod cols) * w, y: area.y + float32(i div cols) * h, width: w, height: h)

proc place(s: State, arr: seq[Entry], keep: proc(i: int): bool): seq[Rectangle] =
  ## Rectangles by entry for the kept positions of `arr`, packed in array order.
  result = newSeq[Rectangle](s.ents.len)
  result.fill hidden
  var m = 0
  for i in 0 ..< arr.len:
    if keep(i): inc m
  var j = 0
  for i, e in arr:
    if keep(i):
      result[s.eix[e.id]] = slotIn(s.area, m, j)
      inc j

proc countRect(s: State, e: int): Rectangle =
  let i = s.ents[e].id - s.base
  let (w, h) = (s.countArea.width / 100, s.countArea.height / s.hundreds.float32)
  Rectangle(x: s.countArea.x + float32(i mod 100) * w, y: s.countArea.y + float32(i div 100) * h, width: w, height: h)

proc elimTimes(s: State, v: Vis): (int, int, int) =
  let scanEnd = v.seconds(0.5) + s.steps.len * v.seconds(0.6)
  (v.seconds(0.5), scanEnd + v.seconds(0.8), scanEnd + v.seconds(1.8))

proc elimLen(s: State, v: Vis): int = s.elimTimes(v)[2] + v.seconds(2.2)

proc init*(v: Vis): State =
  let d = parse(v.input)
  result = State(d: d, nums: v.input.ints, p1: part1(d), p2: part2(d), maxCount: d.maxCount)
  let s = result
  for id, n in d.counts:
    if n > 0: s.ents.add (id, n)
  for i, e in s.ents: s.eix[e.id] = i
  s.base = 100 * (s.ents[0].id div 100)
  s.hundreds = s.ents[^1].id div 100 - s.base div 100 + 1
  s.counts = newSeq[int](s.ents.len)
  s.landed = newSeq[int](s.ents.len)
  s.area = Rectangle(x: 24, y: 210, width: v.width - 48, height: 745)
  s.countArea = s.area
  s.histScale = float32(100 * s.hundreds)
  s.compact = s.place(s.ents, proc(i: int): bool = true)
  s.k = 3
  # the solution's picks, and the crate counts it went through to find them
  let picks = [d.pick(d.maxCount, -1, s.k), d.pick(1, 1, s.k)]
  for side, ids in picks:
    for i, id in ids:
      let c = d.counts[id]
      if s.steps.len > 0 and s.steps[^1].top == (side == 0) and s.steps[^1].count == c: inc s.steps[^1].total
      else: s.steps.add (side == 0, c, i + 1)
  s.side = newSeq[int](s.maxCount + 1)
  s.side.fill -1
  for st in s.steps: s.side[st.count] = if st.top: 0 else: 1
  for side, ids in picks:
    s.finalOrder.add ids.mapIt((it, d.counts[it])).sortedByIt(-it[1])
  s.final = s.place(s.finalOrder, proc(i: int): bool = true)
  s.survivor = s.final.mapIt(it.width >= 0)
  let scenes = {"count": v.seconds(16), "drop empty": v.seconds(4), "eliminate": s.elimLen(v),
                "answer": v.seconds(8)}
  s.tl = initTimeline(scenes)
  s.pace = forDuration(s.nums.len, v.seconds(15))
  s.fx = initEffects()
  v.audio.chip = Chip.NES
  v.audio.musicVolume = 0.7
  v.audio.music(
    "t112 @wave(tri) v11 o2 l8 [c c >c< c a- a- >a-< a- e- e- >e-< e- b- b- >b-< b-]",
    "t112 @wave(square) @duty(25) @delay(0.4, 0.3) v5 o4 l16 [c e- g e-]4 [c e- a- e-]4 [b- e- g e-]4 [d f b- f]4",
    "t112 v6 l8 [k h h h s h h k]4")

# ---- drawing bins ----

proc stackBase(r: Rectangle): float32 = r.y + r.height * 0.84

proc crateRect(s: State, r: Rectangle, level: int): Rectangle =
  let h = min((stackBase(r) - r.y - 2) / s.maxCount.float32, r.width * 0.7)
  let w = min(r.width * 0.8, h * 4)
  Rectangle(x: r.x + (r.width - w) / 2, y: stackBase(r) - level.float32 * h, width: w, height: h)

proc crateColor(s: State, level: int): Color = gradient((level - 1) / max(1, s.maxCount - 1), woods)

proc drawCrate(r: Rectangle, c: Color) =
  let g = if r.height >= 6: 1'f32 else: 0
  let box = Rectangle(x: r.x, y: r.y + g, width: r.width, height: r.height - g)
  drawRectangle(box, c)
  if r.height >= 9:
    let edge = withAlpha(darken(c, 0.45), c.a.float32 / 255)
    drawRectangleLines(box, max(1, r.height * 0.08), edge)
    drawLine(Vector2(x: box.x, y: box.y + box.height / 2), Vector2(x: box.x + box.width, y: box.y + box.height / 2),
             max(1, r.height * 0.06), edge)

proc drawFloor(r: Rectangle, c: Color) =
  let b = stackBase(r)
  drawRectangle(Rectangle(x: r.x + 2, y: r.y + 2, width: r.width - 4, height: b - r.y - 2), c)
  drawLine(Vector2(x: r.x + 2, y: b + 1), Vector2(x: r.x + r.width - 2, y: b + 1), 2,
           withAlpha(theme.wall, c.a.float32 / 255))

proc drawBin(s: State, e: int, r: Rectangle, crates: int, alpha = 1'f32, floor = theme.floor,
             labelColor = theme.text) =
  if r.width <= 0: return
  if floor.a > 0: drawFloor(r, withAlpha(floor, alpha))
  for l in 1 .. crates: drawCrate(s.crateRect(r, l), withAlpha(s.crateColor(l), alpha))
  let la = alpha * clamp01((r.width - 60) / 30)  # IDs only once bins are wide
  if la > 0:
    text($s.ents[e].id, Vector2(x: r.x + r.width / 2, y: stackBase(r) + 6),
         int32(clamp(r.width * 0.15, 14, 32)), withAlpha(labelColor, la), Top)

proc caption(parts: openArray[(string, Color)], pos: Vector2, size: int32) =
  var x = pos.x
  for (s, c) in parts:
    text(s, Vector2(x: x, y: pos.y), size, c)
    x += measure(s, size).x

# ---- scenes ----

proc tapePos(s: State, j: int): Vector2 = Vector2(x: 230 + j.float32 * 52, y: 128)

proc drawTape(s: State) =
  text("crate list", Vector2(x: 24, y: 128), 20, theme.dim, Left)
  for j in 0 ..< tapeSlots:
    let i = s.taken + j
    if i >= s.nums.len: break
    let p = s.tapePos(j)
    let a = 1 - j / tapeSlots
    let r = Rectangle(x: p.x - 23, y: p.y - 15, width: 46, height: 30)
    drawRectangle(r, withAlpha(woods[1], a * 0.8))
    drawRectangleLines(r, 1.5, withAlpha(woods[0], a))
    text($s.nums[i], p, 16, withAlpha(theme.text, a), Center)

proc drawShelves(s: State, alpha = 1'f32) =
  ## Every possible ID, one row per hundred.
  for row in 0 ..< s.hundreds:
    let h = s.countArea.height / s.hundreds.float32
    for c in 0 ..< 100:
      let w = s.countArea.width / 100
      drawFloor(Rectangle(x: s.countArea.x + c.float32 * w, y: s.countArea.y + row.float32 * h, width: w, height: h),
                withAlpha(theme.floor, alpha))

proc drawHistogram(s: State, kept: openArray[float32], going: openArray[float32] = [], grey = 0'f32,
                   marks: openArray[(int, Color)] = []) =
  ## Count of counts: how many candidate IDs have 0, 1, 2... crates. `going`
  ## (about to be dropped) is stacked on top, turning `grey`; `marks` outline bars.
  let r = Rectangle(x: 1400, y: 22, width: 496, height: 170)
  panel(r, "IDs per crate count", size = 18)
  var top = 0'f32
  for c in 0 .. s.maxCount: top = max(top, kept[c] + (if going.len > 0: going[c] else: 0))
  s.histScale = approach(s.histScale, max(top, 1), 0.1)
  let slot = (r.width - 32) / float32(s.maxCount + 1)
  let base = r.y + r.height - 28
  let maxH = r.height - 72
  for c in 0 .. s.maxCount:
    let x = r.x + 16 + c.float32 * slot
    let g = if going.len > 0: going[c] else: 0
    let hk = kept[c] / s.histScale * maxH
    let hg = g / s.histScale * maxH
    let bw = slot * 0.62
    let bx = x + (slot - bw) / 2
    let color = if c == 0: theme.wall else: s.crateColor(c)
    drawRectangle(Rectangle(x: bx, y: base - hk, width: bw, height: hk), color)
    if hg > 0:
      drawRectangle(Rectangle(x: bx, y: base - hk - hg, width: bw, height: hg), lerpColor(color, theme.dim, grey))
    let total = int(round(kept[c] + g))
    if total > 0:
      text($total, Vector2(x: x + slot / 2, y: base - hk - hg - 3), 16, theme.text, Bottom)
    var label = theme.dim
    for (m, mc) in marks:
      if m == c:
        label = mc
        drawRectangleLines(Rectangle(x: x + 2, y: base - maxH - 22, width: slot - 4, height: maxH + 48), 2, mc)
    text($c, Vector2(x: x + slot / 2, y: base + 4), 18, label, Top)

proc counting(s: State, v: Vis) =
  # launch this frame's crates off the head of the tape
  let n = s.pace.take(v.frame)
  for j in 0 ..< n:
    let e = s.eix[s.nums[s.taken + j]]
    inc s.counts[e]
    s.flyers.add Flyer(e: e, level: s.counts[e], start: v.frame + j * 2 div max(1, n), src: s.tapePos(j))
  s.taken += n
  # land the ones that arrived, fly the rest
  var keep = 0
  for f in s.flyers:
    if v.frame - f.start >= flight:
      s.landed[f.e] = max(s.landed[f.e], f.level)
      s.pending = max(s.pending, f.level)
      if f.level > s.record:
        s.record = f.level
        if f.level >= 4:
          let r = s.crateRect(s.countRect(f.e), f.level)
          let c = Vector2(x: r.x + r.width / 2, y: r.y + r.height / 2)
          s.fx.pulse(c, 40 + 8 * f.level.float32, 40, s.crateColor(f.level))
          v.audio.note(scaleNote(f.level + 6, Major, 60), 0.25, 0.18, Triangle, panX(c.x, v.width))
    else:
      s.flyers[keep] = f
      inc keep
  s.flyers.setLen(keep)
  if s.pending > 0 and v.frame - s.lastPluck >= 5:
    v.audio.pluck(mapNote(s.pending.float, 1, s.maxCount.float, 2, Pentatonic, 48), vol = 0.06)
    s.lastPluck = v.frame
    s.pending = 0
  s.drawShelves()
  for e in 0 ..< s.ents.len:
    let r = s.countRect(e)
    for l in 1 .. s.landed[e]: drawCrate(s.crateRect(r, l), s.crateColor(l))
  for f in s.flyers:
    let t = max(0'f32, (v.frame - f.start) / flight)
    let dst = s.crateRect(s.countRect(f.e), f.level)
    let pos = lerp(f.src, Vector2(x: dst.x, y: dst.y), easeInOutQuad(t)) - Vector2(y: hop(t, 80))
    drawCrate(Rectangle(x: pos.x, y: pos.y, width: dst.width, height: dst.height), s.crateColor(f.level))
  s.drawTape()
  var hist = newSeq[float32](s.maxCount + 1)
  hist[0] = float32(100 * s.hundreds)
  for e in 0 ..< s.ents.len:
    if s.landed[e] > 0:
      hist[0] -= 1
      hist[s.landed[e]] += 1
  s.drawHistogram(hist)
  s.fx.update()
  s.fx.draw()

proc finalHist(s: State, keep: proc(e: int): bool): seq[float32] =
  result = newSeq[float32](s.maxCount + 1)
  for e in 0 ..< s.ents.len:
    if keep(e): result[s.ents[e].count] += 1

proc dropEmpty(s: State, v: Vis, f: int) =
  s.drawShelves(1 - window(f, 0, v.seconds(1)))
  if f == v.seconds(1): v.audio.sweep(330, 660, 1.2, 0.1)
  var arrived = false
  for e in 0 ..< s.ents.len:
    let start = v.seconds(1) + e * v.seconds(1) div s.ents.len
    let t = window(f, start, v.seconds(1.5), easeInOutCubic)
    if f == start + v.seconds(1.5): arrived = true
    s.drawBin(e, lerp(s.countRect(e), s.compact[e], t), s.ents[e].count, floor = withAlpha(theme.floor, t))
  if arrived and f mod 3 == 0: v.audio.click(1800, 0.05)
  var going = newSeq[float32](s.maxCount + 1)
  going[0] = float32(100 * s.hundreds - s.ents.len) * (1 - window(f, 0, v.seconds(1.5), easeInQuad))
  s.drawHistogram(s.finalHist(proc(e: int): bool = true), going)

proc sideColor(side: int): Color = (if side == 0: theme.gold else: low)

proc marks(s: State, lit: int): seq[(int, Color)] =
  ## Outlines for the first `lit` bars the scan took.
  for st in s.steps[0 ..< min(lit, s.steps.len)]: result.add (st.count, sideColor(if st.top: 0 else: 1))

proc eliminate(s: State, v: Vis, f: int) =
  let (scanAt, dropAt, flowAt) = s.elimTimes(v)
  # the scan: bars taken from the top, then the bottom, until each side has k IDs
  var lit = 0
  var litAt = newSeq[int](s.maxCount + 1)  # frame each count's bar lights up
  litAt.fill int.high
  for i, st in s.steps:
    let at = scanAt + i * v.seconds(0.6)
    litAt[st.count] = at
    if f >= at: inc lit
    if f == at:
      v.audio.pluck(mapNote(st.count.float, 1, s.maxCount.float, 2, Pentatonic, 52), vol = 0.2)
      if st.total >= s.k: v.audio.chord(if st.top: @[67, 71, 74] else: @[57, 60, 64], 0.4, 0.08)
  if f == dropAt: v.audio.sweep(240, 60, 0.6, 0.18, Waveform.Square)
  if f == flowAt: v.audio.sweep(400, 800, 0.8, 0.08)
  let gone = window(f, dropAt, v.seconds(0.8), easeInQuad)
  let flow = window(f, flowAt, v.seconds(1.6), easeInOutCubic)
  for e in 0 ..< s.ents.len:
    let c = s.ents[e].count
    var rect = s.compact[e]
    var floor = theme.floor
    if s.side[c] >= 0:
      floor = lerpColor(theme.floor, tints[s.side[c]], window(f, litAt[c], v.seconds(0.4)))
    if not s.survivor[e]:
      if gone >= 1: continue
      rect.y += 40 * gone
      s.drawBin(e, rect, c, 1 - gone, floor)
    else:
      s.drawBin(e, lerp(rect, s.final[e], flow), c, 1, lerpColor(floor, theme.floor, flow))
  var going = newSeq[float32](s.maxCount + 1)
  for e in 0 ..< s.ents.len:
    if not s.survivor[e]: going[s.ents[e].count] += 1 - gone
  s.drawHistogram(s.finalHist(proc(e: int): bool = s.survivor[e]), going,
                  window(f, dropAt - v.seconds(0.6), v.seconds(0.6)), s.marks(lit))
  # running totals, in words
  var parts: seq[(string, Color)]
  for top in [true, false]:
    let taken = s.steps.filterIt(it.top == top)
    var shown = 0
    for i, st in s.steps:
      if st.top == top and f >= scanAt + i * v.seconds(0.6): shown = st.total
    if shown == 0: continue
    let cut = taken[^1].count
    parts.add ((if top: "most common: " else: "least common: "), theme.dim)
    parts.add ((if top: $cut & "+ crates" else: "≤ " & $cut & " crates") & ", " & $shown & " IDs     ",
               sideColor(if top: 0 else: 1))
  caption(parts, Vector2(x: 40, y: v.height - 100), 30)

proc typed(s: string, f, perChar: int): string = s[0 ..< clamp(f div perChar, 0, s.len)]

proc formula(es: openArray[Entry], answer: int): string =
  es.mapIt($it.id).join(" × ") & " = " & $answer

proc answers(s: State, v: Vis, f: int) =
  let n = s.finalOrder.len
  let lowStart = v.seconds(3)
  let top = s.finalOrder[0 ..< s.k]
  let bottom = s.finalOrder[n - s.k .. ^1]
  proc rectOf(en: Entry): Rectangle = s.final[s.eix[en.id]]
  if f == 0 or f == lowStart:
    let (group, color) = if f == 0: (top, theme.gold) else: (bottom, low)
    for en in group:
      let r = rectOf(en)
      let c = Vector2(x: r.x + r.width / 2, y: r.y + r.height / 2)
      s.fx.pulse(c, r.height * 0.6, 50, color)
      s.fx.particles.burst(v.rng, c, 40, 5, color)
    v.audio.chord(if f == 0: @[67, 71, 74, 79] else: @[57, 60, 64, 69], 0.8, 0.12)
  if f == v.seconds(6): v.audio.stopMusic()
  for i, en in s.finalOrder:
    let r = rectOf(en)
    if r.width < 0: continue
    let isTop = i < s.k
    let lit = isTop or f >= lowStart
    let color = if isTop: theme.gold else: low
    s.drawBin(s.eix[en.id], r, en.count, if lit: 1'f32 else: 0.35, labelColor = if lit: color else: theme.dim)
    if lit:
      drawRectangleLines(r, 2 + 2 * pulse(f, 40), color)
      let top = s.crateRect(r, en.count)
      text($en.count & "×", Vector2(x: r.x + r.width / 2, y: top.y - 6), 26, color, Bottom)
  let y = v.height - 112
  proc line(label: string, es: openArray[Entry], expected, start: int, color: Color, y: float32) =
    let got = es.foldl(a * b.id, 1)
    let shown = typed(formula(es, got), f - start, 2)
    let mark = if shown.len < formula(es, got).len: ("", color)
               elif got == expected: ("  ✓", theme.ok)
               else: ("  ✗ " & $expected, theme.bad)
    caption({label: theme.dim, shown: color, mark[0]: mark[1]}, Vector2(x: 40, y: y), 34)
  line("most common:  ", top, s.p1, v.seconds(0.5), theme.gold, y)
  if f >= lowStart: line("least common: ", bottom, s.p2, lowStart + v.seconds(0.5), low, y + 50)
  s.drawHistogram(s.finalHist(proc(e: int): bool = s.survivor[e]), marks = s.marks(s.steps.len))
  s.fx.update()
  s.fx.draw()

proc step*(s: State, v: Vis): bool =
  let (scene, f, _) = s.tl.at(v.frame)
  if scene == 0: s.counting(v)
  elif scene == 1: s.dropEmpty(v, f)
  elif scene == 2: s.eliminate(v, f)
  else: s.answers(v, f)
  s.tl.done(v.frame)
