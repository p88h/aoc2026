## Day 4 visualisation: `nimble vis 4` (add `sample` for the example input)
##
## Part 2: the whole list as one barcode, wrapped at the period being tried so
## every column is one instruction slot. The solution's loads – 8 positions at
## a time – slide down the columns (white frame); the slots above collect the
## colour each column needs, and a column with two colours (crossed out)
## rejects the period. At the period that fits, the scan runs across all the
## columns and the slots become the barcode the printer needs.

import std/[bitops, math], vislib, day04

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.Pixel)

const
  colors = [rgb(0xe8453c), rgb(0xf28c28), rgb(0xf5d33a), rgb(0x4cbb47), rgb(0x3d8ee8), rgb(0x9b59d0)]
  unknown = rgb(0x262a36)       # '?' not yet checked
  unknownSeen = rgb(0x454b5a)   # '?' checked
  anyColor = 0x3F
  px = 4'f32                    # the look's pixel: everything snaps to it
  slowRate = 1 / 12             # loads per frame while it starts

type
  Layout = object
    x, y, cw, ch: float32       # screen position of cell (0, 0) and the cell size
    clip: Rectangle             # where cells may be drawn (the slots go above `y`)
  State = ref object
    d: Data
    n, answer: int
    loads: seq[Load]            # the solution's loads, in order
    finalAt: int                # first load of the period that fits
    pace: Pacer
    cur, pStart: int            # loads shown: loads[0 .. cur]; first one of the current period
    camCol, camRow: float32     # camera, in cells
    checked: seq[bool]
    slots: seq[int]             # colors each slot can be (-1: not reached yet)
    lastSound: int

proc init*(v: Vis): State =
  let d = parse(v.input)
  result = State(d: d, n: d.ends[^1], answer: part2(d), cur: -1, lastSound: -100)
  for l in d.stepPeriod(0, result.n): result.loads.add l
  result.finalAt = result.loads.len
  while result.finalAt > 0 and result.loads[result.finalAt - 1].p == result.answer: dec result.finalAt
  result.checked = newSeq[bool](result.n)
  result.slots = newSeq[int](result.n)
  v.audio.chip = Chip.NES
  v.audio.musicVolume = 0.45
  v.audio.music(
    "t120 @wave(tri) v11 o2 l8 [e e >e< e c c >c< c d d >d< d < b b >b< b >]",
    "t120 @wave(square) @duty(12.5) @delay(0.25, 0.3) v4 o4 l16 [e g b g]4 [c e g e]4 [d f+ a f+]4 [< b > d f+ d]4",
    "t120 v5 l8 [k h s h k k s h]4")

func lane(l: Load, j: int): int = int((l.fits shr (8 * j)) and 0xFF)

func maskColor(m: int, seen: bool): Color =
  if m == anyColor: (if seen: unknownSeen else: unknown)
  elif seen: colors[countTrailingZeroBits(m)]
  else: lerp(theme.bg, colors[countTrailingZeroBits(m)], 0.3)

func snap(x: float32): float32 = round(x / px) * px

# ---- replaying the loads ----

proc advance(s: State, v: Vis) =
  let n = s.pace.take(v.frame)
  var rejected = false
  for _ in 0 ..< n:
    if s.cur >= s.loads.high: break
    inc s.cur
    if s.cur == 0 or s.loads[s.cur - 1].p != s.loads[s.cur].p: s.pStart = s.cur
    if s.loads[s.cur].rejects: rejected = true
    if s.cur == s.loads.high:
      v.audio.stopMusic()
      v.audio.chord([52, 59, 64, 67, 71], 1.6, 0.14)
  if n == 0 or s.cur < 0 or v.frame - s.lastSound < 4: return
  let e = s.loads[s.cur]
  if rejected:
    v.audio.click(500 + 2 * e.p.float32, vol = 0.16)
    s.lastSound = v.frame
  elif s.cur >= s.finalAt:  # the period that fits: notes rising as the scan moves right
    v.audio.pluck(mapNote(float(e.i mod e.p), 0, e.p.float, 3, MinorPentatonic, 52), vol = 0.06)
    s.lastSound = v.frame

# ---- drawing: the barcode wrapped at p, the slots above ----

proc cell(lay: Layout, row, col: int): Rectangle =
  let gx = if lay.cw >= 4 * px: px else: 0
  let gy = if lay.ch >= 4 * px: px else: 0
  Rectangle(x: lay.x + col.float32 * lay.cw, y: lay.y + row.float32 * lay.ch,
            width: lay.cw - gx, height: lay.ch - gy)

proc cross(r: Rectangle) =
  ## A white X with a dark rim: readable over any of the colours.
  let m = min(r.width, r.height) * 0.2
  let (a, b) = (Vector2(x: r.x + m, y: r.y + m), Vector2(x: r.x + r.width - m, y: r.y + r.height - m))
  let (c, d) = (Vector2(x: r.x + r.width - m, y: r.y + m), Vector2(x: r.x + m, y: r.y + r.height - m))
  for (w, col) in [(2 * px, theme.bg), (px, White)]:
    drawLine(a, b, w, col)
    drawLine(c, d, w, col)

proc drawPeriod(s: State, lay: Layout) =
  if s.cur < 0: return
  let e = s.loads[s.cur]
  let (p, n) = (e.p, s.n)
  let rows = (n + p - 1) div p
  for i in 0 ..< n: s.checked[i] = false
  for c in 0 ..< p: s.slots[c] = -1
  for k in s.pStart .. s.cur:
    let l = s.loads[k]
    for j in 0 ..< 8:
      if l.i + j >= n: break
      s.checked[l.i + j] = true
      if l.i mod p + j < p: s.slots[(l.i + j) mod p] = l.lane(j)  # lanes past p look a row ahead
  var bad, was = -1   # the cell that broke the period, and what its lane held before
  if e.rejects:
    for j in 0 ..< 8:
      if e.lane(j) == 0:
        bad = e.i + j
        was = if s.cur > s.pStart and s.loads[s.cur - 1].i == e.i - p: s.loads[s.cur - 1].lane(j) else: anyColor
        break
  let c0 = max(0, int((lay.clip.x - lay.x) / lay.cw))
  let c1 = min(p - 1, int((lay.clip.x + lay.clip.width - lay.x) / lay.cw) - 1)
  let r0 = max(0, int((lay.clip.y - lay.y) / lay.ch))
  let r1 = min(rows - 1, int((lay.clip.y + lay.clip.height - lay.y) / lay.ch) - 1)
  # the slots: the instructions this period would need so far
  let hh = snap(lay.ch * 1.5)
  let top = lay.y - hh - 3 * px
  for c in c0 .. c1:
    var r = lay.cell(0, c)
    (r.y, r.height) = (top, hh)
    let m = s.slots[c]
    if bad >= 0 and c == bad mod p:  # both colours, crossed out
      var half = r
      half.width = snap(r.width / 2)
      drawRectangle(half, maskColor(was, true))
      half.x += half.width
      half.width = r.width - half.width
      drawRectangle(half, maskColor(s.d.masks[bad].int, true))
      cross(r)
    elif m == 0: (drawRectangle(r, unknown); cross(r))  # another lane emptied by the same load
    elif m < 0: drawRectangleLines(r, px / 2, theme.wall)
    else: drawRectangle(r, maskColor(m, true))
  if not e.rejects and s.cur == s.loads.high:
    let x0 = lay.x + c0.float32 * lay.cw
    drawRectangleLines(Rectangle(x: x0 - 2 * px, y: top - 2 * px,
                                 width: (c1 - c0 + 1).float32 * lay.cw + 3 * px, height: hh + 4 * px),
                       px, theme.gold)
  # the barcode, wrapped
  for row in r0 .. r1:
    for c in c0 .. c1:
      let i = row * p + c
      if i >= n: break
      drawRectangle(lay.cell(row, c), maskColor(s.d.masks[i].int, s.checked[i]))
  # the current load (it may wrap onto the next row) and the cell that broke it
  var i = e.i
  while i < min(n, e.i + 8):
    let (row, c) = (i div p, i mod p)
    let len = min(min(n, e.i + 8) - i, p - c)
    if row in r0 .. r1:
      drawRectangleLines(Rectangle(x: lay.x + c.float32 * lay.cw - px, y: lay.y + row.float32 * lay.ch - px,
                                   width: len.float32 * lay.cw + px, height: lay.ch + px), px, White)
    i += len
  if bad >= 0 and bad div p in r0 .. r1: cross(lay.cell(bad div p, bad mod p))

proc view(s: State, v: Vis, zoom: float32): Layout =
  ## Zoom 0: cells of 7 pixels; 1: one pixel wide, so the scan runs along the whole barcode.
  let clip = Rectangle(x: 15 * px, y: 80 * px, width: v.width - 30 * px, height: v.height - 90 * px)
  let e = s.loads[max(s.cur, 0)]
  let cw = px * round(lerp(7'f32, 1, zoom))
  let ch = px * round(lerp(7'f32, 12, zoom))
  let rows = (s.n + e.p - 1) div e.p
  let (vc, vr) = (clip.width / cw, clip.height / ch)
  let tc = clamp(float32(e.i mod e.p) - vc * 0.4, 0, max(0, e.p.float32 - vc))
  let tr = clamp(float32(e.i div e.p) - vr * 0.5, 0, max(0, rows.float32 - vr))
  if s.cur == s.pStart: (s.camCol, s.camRow) = (tc, tr)
  else: (s.camCol, s.camRow) = (lerp(s.camCol, tc, 0.15), lerp(s.camRow, tr, 0.15))
  Layout(x: snap(clip.x - s.camCol * cw), y: snap(clip.y - s.camRow * ch), cw: cw, ch: ch, clip: clip)

proc phase(s: State, v: Vis, f, total: int, slow, frames: float, ease: Easing) =
  ## Paces up to `total` loads: one every 12 frames for `slow` seconds, the rest eased over `frames` seconds.
  if f == 0: s.pace = constant(slowRate)
  elif f == v.seconds(slow): s.pace = forDuration(total - s.cur - 1, v.seconds(frames), ease)

proc step*(s: State, v: Vis): bool =
  let tl = initTimeline({"search": v.seconds(13), "final": v.seconds(14)})
  let (scene, f, _) = tl.at(v.frame)
  if scene == 0: s.phase(v, f, s.finalAt, 4, 8, proc(t: float32): float32 = t ^ 4)
  else: s.phase(v, f, s.loads.len, 2.5, 10, easeInCubic)
  s.advance(v)
  let zoom = if scene == 1: smoothstep(clamp01((f - v.seconds(3)) / v.seconds(4))) else: 0
  s.drawPeriod(s.view(v, zoom))
  v.hud(TopRight, 360):
    h.title = "Day 4 · part 2"
    h.stat("length", s.n)
    h.stat("period", if s.cur >= 0: s.loads[s.cur].p else: 0)
    if s.cur == s.loads.high: h.check("part 2", s.loads[s.cur].p, s.answer)
  tl.done(v.frame)
