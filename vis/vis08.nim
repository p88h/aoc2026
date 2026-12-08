## Day 8 visualisation: `nimble vis 8` (add `sample` for the example input)
##
## Where the password is, and where it came from. Top: the letter positions on a
## log scale, 1 to 10¹⁵. The password (a row of unknown tiles) was written by a
## single step – the reversed copy of the same number of letters about √(2p)
## in, so the solution's `hops` jump it back, halving the exponent each time,
## and every copy is one more row below, the reversal drawn as crossing lines.
## When the copy would straddle two steps, it stops: the string at the bottom
## is built for real, step by step as in part 1 (each step copies the letters
## from the Nth on, reversed, to the end), only that far – a few dozen letters
## – and kept: part 2 builds on what part 1 built (if it needs more at all).
## The copy is read there and carried back up the chain, flipping at each row,
## to the password. Part 1 first, then part 2 (10¹⁴ further in).

import std/[strutils, algorithm, math], vislib, day08

const window* = WindowCfg(fps: 60, fontSize: 16, hold: 3)

const
  Shift = 100000000000000
  lineY = 190'f32             # the number line
  lineX0 = 90'f32
  lineX1 = 1830'f32
  maxLog = 15'f32
  chainTop = 300'f32          # the rows of copies
  rowPitch = 104'f32
  maxTile = 48'f32            # every letter tile: as big as the built string allows
  tilesX = 660'f32            # left edge of the tiles (labels left of it)
  stringX0 = 90'f32           # the built string: across the screen,
  stringWidth = 1740'f32
  stringBottom = 1068'f32     # from below the deepest chain down to here

type
  SceneKind = enum Intro, Hop, Stop, Grow, Lift, Climb, Answer, Outro
  Scene = object
    kind: SceneKind
    part: int
    i: int                    # hop / step / row
  Part = object
    shift, length: int
    rows: seq[int]            # where each copy starts (row 0: the password itself), 0-based
    steps, built: int         # steps the string needs for this part, steps done before it
    letters: seq[string]      # each row's letters
    hopSteps: seq[int]        # the step that wrote row r (r ≥ 0) as a copy of row r+1
    stop: string              # why the hopping stops
    got, expected: string
  State = ref object
    d: Data
    parts: seq[Part]
    scenes: seq[Scene]
    tl: Timeline
    full: string              # the string, built as far as either part needs
    lens: seq[int]            # its length after each step (lens[0]: the seed)
    tile, pitch: float32      # letter tiles, and tile + gap
    cols: int                 # tiles per row of the built string
    stringX, stringY: float32

func sep(n: int): string = insertSep($n, ',')

func rev(s: string): string =
  result = s
  result.reverse

func letterColor(c: char): Color = idColor(ord(c) - ord('a'), 0.62, 0.86)

func rowColor(r: int): Color =
  [rgb(0xffd94a), rgb(0x66ccff), rgb(0xff8c5a), rgb(0x9be86b), rgb(0xd68cff), rgb(0x5ae0c8)][r mod 6]

func super(n: int): string =
  const digits = ["⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"]
  for c in $n: result.add digits[ord(c) - ord('0')]

proc makePart(d: Data, shift: int, expected: string): Part =
  ## Replays the solution's `hops` back from the password.
  result = Part(shift: shift, length: d.length, expected: expected)
  let start = d.start - 1 + shift
  result.rows = @[start]
  for h in d.seed.hops(start, d.length):
    result.hopSteps.add h.n
    result.rows.add h.start
  let last = result.rows[^1]
  if last < d.seed.len:
    result.stop = "it starts in the seed itself – no step wrote it"
  else:
    let (n, _) = d.seed.wrote(last)
    let b = d.seed.len + n * (n - 1) div 2
    result.stop = "step " & sep(n) & " wrote letters " & sep(b + 1) & "–" & sep(b + n) &
                  ", and these overlap: no single range"

proc build(s: State) =
  ## `extend` until the last copy of both parts is covered; then each part's
  ## rows from the bottom up.
  let need = s.parts.mapIt(it.rows[^1] + it.length)
  s.full = s.d.seed
  s.lens = @[s.full.len]
  for (_, x) in s.d.seed.extend:
    if s.full.len >= need.max: break
    s.full = x
    s.lens.add x.len
  var built = 0
  for pi, p in s.parts.mpairs:
    while s.lens[p.steps] < need[pi]: inc p.steps
    p.built = built
    built = max(built, p.steps)
    let last = p.rows[^1]
    p.letters = newSeq[string](p.rows.len)
    p.letters[^1] = s.full[last ..< last + p.length]
    for r in countdown(p.rows.high - 1, 0): p.letters[r] = p.letters[r + 1].rev
    p.got = p.letters[0]

# --- layout -------------------------------------------------------------------

func lineAt(p: int): float32 = lineX0 + log10(float32(p + 1)) / maxLog * (lineX1 - lineX0)

func rowY(r: int): float32 = chainTop + r.float32 * rowPitch

proc tileRect(s: State, p: Part, r, i: int): Rectangle =
  let w = p.length.float32 * s.pitch
  let x0 = tilesX + max(0, (16 * maxTile * 7 / 6 - w) / 2)   # centred where 16 full-size tiles go
  Rectangle(x: x0 + i.float32 * s.pitch, y: rowY(r), width: s.tile, height: s.tile)

func center(r: Rectangle): Vector2 = Vector2(x: r.x + r.width / 2, y: r.y + r.height / 2)

proc stringTile(s: State, i: int): Rectangle =
  Rectangle(x: s.stringX + float32(i mod s.cols) * s.pitch, y: s.stringY + float32(i div s.cols) * s.pitch,
            width: s.tile, height: s.tile)

proc layout(s: State) =
  ## The built string goes right below the deepest chain (and its note) – the
  ## fewer hops, the more room it gets – with the largest tiles that fit there.
  s.stringY = rowY(s.parts.mapIt(it.rows.high).max) + maxTile + 90
  s.tile = maxTile
  while true:
    s.pitch = s.tile * 7 / 6
    s.cols = int((stringWidth + s.pitch - s.tile) / s.pitch)
    if float32((s.full.len + s.cols - 1) div s.cols) * s.pitch - (s.pitch - s.tile) <= stringBottom - s.stringY: break
    s.tile -= 1
  s.stringX = stringX0 + (stringWidth - (float32(min(s.cols, s.full.len)) * s.pitch - (s.pitch - s.tile))) / 2

# --- scenes -------------------------------------------------------------------

proc frames(s: State, v: Vis, sc: Scene): int =
  let p = s.parts[sc.part]
  case sc.kind
  of Intro: v.seconds(2.6)
  of Hop: v.seconds(if sc.part == 1 and sc.i == 0: 3.0 else: 2.4)
  of Stop: v.seconds(2.6)
  of Grow: v.seconds(max(0.32, 1.1 * pow(0.82, float(sc.i - 1))))
  of Lift: v.seconds(1.6)
  of Climb: v.seconds(if p.rows.len > 3: 0.8 else: 1.1)
  of Answer: v.seconds(2.6)
  of Outro: v.seconds(1.0)

proc init*(v: Vis): State =
  let d = parse(v.input)
  result = State(d: d)
  let s = result
  s.parts = @[makePart(d, 0, part1(d)), makePart(d, Shift, part2(d))]
  s.build()
  s.layout()
  for pi, p in s.parts:
    s.scenes.add Scene(kind: Intro, part: pi)
    for i in 0 ..< p.hopSteps.len: s.scenes.add Scene(kind: Hop, part: pi, i: i)
    s.scenes.add Scene(kind: Stop, part: pi)
    for n in p.built + 1 .. p.steps: s.scenes.add Scene(kind: Grow, part: pi, i: n)
    s.scenes.add Scene(kind: Lift, part: pi)
    for r in countdown(p.rows.high - 1, 0): s.scenes.add Scene(kind: Climb, part: pi, i: r)
    s.scenes.add Scene(kind: Answer, part: pi)
  s.scenes.add Scene(kind: Outro, part: 1)
  for sc in s.scenes: s.tl.scene($sc.kind, s.frames(v, sc))
  v.audio.musicVolume = 0.4
  v.audio.music(
    "t84 @wave(sine) v7 l1 [o2 d o1 b o2 g a]",
    "t84 @wave(pluck) @delay(0.357, 0.3) v4 l8 [o4 d a o5 d f+ o4 a o5 d o4 a f+  o4 b o5 f+ b d f+ o4 b o5 d o4 f+" &
      "  o4 g o5 d g b d g o4 b g  o4 a o5 c+ e a e c+ o4 a e]")

proc progress(s: State, si: int, t: float32, part: int, kind: SceneKind, i = 0): float32 =
  ## 1 once scene (kind, i) of `part` is over, `t` while it runs, 0 before.
  for k, sc in s.scenes:
    if sc.part == part and sc.kind == kind and sc.i == i:
      return (if k < si: 1'f32 elif k == si: t else: 0)
  0

# --- drawing ------------------------------------------------------------------

proc quad(a, c, b: Vector2, t: float32): Vector2 =
  let u = 1 - t
  a * (u * u) + c * (2 * u * t) + b * (t * t)

proc arc(a, b: Vector2, t: float32, color: Color) =
  ## A hop over the number line, drawn up to `t`, with an arrowhead at the end.
  if t <= 0: return
  let c = Vector2(x: (a.x + b.x) / 2, y: a.y - clamp(abs(a.x - b.x) * 0.42, 40, 120))
  const n = 40
  var prev = a
  for k in 1 .. int(ceil(t * n)):
    let q = quad(a, c, b, min(t, k / n))
    drawLine(prev, q, 3, color)
    prev = q
  if t >= 1:
    let dir = normalize(b - quad(a, c, b, 0.93))
    let side = Vector2(x: -dir.y, y: dir.x)
    drawTriangle(b, b - dir * 14 + side * 7, b - dir * 14 - side * 7, color)
    drawTriangle(b, b - dir * 14 - side * 7, b - dir * 14 + side * 7, color)

proc drawTile(r: Rectangle, c: char, known: float32, alpha = 1'f32, outline = Blank) =
  ## `known`: 0 = a "?" tile, 1 = the letter (blending in between).
  let blank = withAlpha(theme.floor, alpha)
  let fill = withAlpha(darken(letterColor(c), 0.25), alpha)
  drawRectangleRounded(r, 0.18, 6, lerpColor(blank, fill, known))
  if outline.a > 0: drawRectangleRoundedLines(r, 0.18, 6, 3, outline)
  let size = int32(r.height * 0.62)
  if known < 0.5: text("?", r.center, size, withAlpha(theme.dim, alpha * (1 - known * 2)), Center)
  else: text($c, r.center, size, withAlpha(White, alpha * (known * 2 - 1)), Center)

proc numberLine(s: State, si: int, t: float32, p: Part, part: int) =
  drawLine(Vector2(x: lineX0, y: lineY), Vector2(x: lineX1, y: lineY), 2, theme.dim)
  for e in 0 .. maxLog.int:
    let x = lineX0 + e.float32 / maxLog * (lineX1 - lineX0)
    drawLine(Vector2(x: x, y: lineY - 6), Vector2(x: x, y: lineY + 6), 2, theme.dim)
    text("10" & super(e), Vector2(x: x, y: lineY + 12), 18, theme.dim, Top)
  text("letter", Vector2(x: lineX0 - 30, y: lineY + 12), 18, theme.dim, TopRight)
  for r, pos in p.rows:
    let shown = if r == 0: s.progress(si, t, part, Intro)
                else: window(int(s.progress(si, t, part, Hop, r - 1) * 1000), 300, 500)
    if r > 0:
      let a = Vector2(x: lineAt(p.rows[r - 1]), y: lineY)
      arc(a, Vector2(x: lineAt(pos), y: lineY), window(int(s.progress(si, t, part, Hop, r - 1) * 1000), 0, 600,
          easeInOutSine), withAlpha(rowColor(r), 0.9))
    if shown <= 0: continue
    let c = Vector2(x: lineAt(pos), y: lineY)
    drawCircle(c, 8, withAlpha(rowColor(r), shown))
    let up = if r mod 2 == 0: 36'f32 else: 62'f32   # neighbours can be close: alternate heights
    text(sep(pos + 1), c - Vector2(y: up), 19, withAlpha(rowColor(r), shown), Bottom)

proc chain(s: State, si: int, t: float32, p: Part, part: int) =
  let n = p.length
  for r in 0 ..< p.rows.len:
    let appear = if r == 0: s.progress(si, t, part, Intro)
                 else: window(int(s.progress(si, t, part, Hop, r - 1) * 1000), 350, 300)
    if appear <= 0: continue
    # crossing lines to the row it was copied from
    if r + 1 < p.rows.len:
      let draw = window(int(s.progress(si, t, part, Hop, r) * 1000), 500, 500, easeInOutSine)
      for i in 0 ..< n:
        let a = s.tileRect(p, r, i)
        let b = s.tileRect(p, r + 1, n - 1 - i)
        let pa = Vector2(x: a.center.x, y: a.y + a.height + 3)
        let pb = Vector2(x: b.center.x, y: b.y - 3)
        if draw > 0: drawLine(pa, lerp(pa, pb, draw), 1.6, withAlpha(rowColor(r + 1), 0.45))
      if draw > 0:
        let y = rowY(r) + s.tile + (rowPitch - s.tile) / 2
        text("↑ copied, reversed, by step " & sep(p.hopSteps[r]), Vector2(x: tilesX - 40, y: y), 19,
             withAlpha(rowColor(r + 1), draw), Right)
    # the row: its letters once they are read
    let known = if r == p.rows.high: s.progress(si, t, part, Lift)
                else: window(int(s.progress(si, t, part, Climb, r) * 1000), 700, 300)
    for i in 0 ..< n:
      drawTile(s.tileRect(p, r, i), p.letters[r][i], known, appear)
    let y = rowY(r) + s.tile / 2
    let label = if r == 0: "the password, letters" else: "copied from letters"
    text(label, Vector2(x: tilesX - 40, y: y - 2), 17, withAlpha(theme.dim, appear), BottomRight)
    text(sep(p.rows[r] + 1) & "–" & sep(p.rows[r] + n), Vector2(x: tilesX - 40, y: y), 21,
         withAlpha(rowColor(r), appear), TopRight)

proc climbing(s: State, si: int, t: float32, p: Part, part: int) =
  ## Letters travelling up the crossing lines, and up from the built string.
  let n = p.length
  let lift = s.progress(si, t, part, Lift)
  if lift > 0 and lift < 1:
    let last = p.rows[^1]
    for i in 0 ..< n:
      let a = s.stringTile(last + i).center
      let b = s.tileRect(p, p.rows.high, i).center
      let k = window(int(lift * 1000), 150 + i * 300 div n, 550, easeInOutCubic)
      if k > 0 and k < 1:
        let c = lerp(a, b, k)
        drawTile(Rectangle(x: c.x - s.tile / 2, y: c.y - s.tile / 2, width: s.tile, height: s.tile),
                 p.letters[^1][i], 1)
  for r in 0 ..< p.rows.high:
    let k = window(int(s.progress(si, t, part, Climb, r) * 1000), 0, 750, easeInOutCubic)
    if k <= 0 or k >= 1: continue
    for i in 0 ..< n:
      let a = s.tileRect(p, r + 1, n - 1 - i).center
      let b = s.tileRect(p, r, i).center
      let c = lerp(a, b, k)
      drawTile(Rectangle(x: c.x - s.tile * 0.4, y: c.y - s.tile * 0.4, width: s.tile * 0.8, height: s.tile * 0.8),
               p.letters[r][i], 1)

proc building(s: State, v: Vis, si: int, t: float32, p: Part, part: int) =
  ## The string, from the seed on, built step by step (as in part 1) whenever a
  ## part needs more of it – and kept.
  let last = p.rows[^1]
  let note = window(int(s.progress(si, t, part, Stop) * 1000), 100, 400)
  if note > 0:
    text("one hop further back: " & p.stop, Vector2(x: tilesX - 40, y: rowY(p.rows.high) + s.tile + 22), 19,
         withAlpha(theme.bad, note), TopLeft)
  # steps done so far, and the one running
  var done, n = 0
  var k = 1'f32
  for i, sc in s.scenes:
    if i > si: break
    if sc.kind == Grow:
      if i < si: done = sc.i
      else: (n, k) = (sc.i, t)
  let len = s.lens[done]
  let lift = s.progress(si, t, part, Lift)
  let seed = s.progress(si, t, 0, Intro)
  for i in 0 ..< len:
    let inWindow = n > 0 and i >= n - 1 and i <= 2 * n - 2
    let inPassword = lift > 0 and i >= last and i < last + p.length
    drawTile(s.stringTile(i), s.full[i], 1, if i < s.d.seed.len: seed else: 1,
             if inPassword: rowColor(p.rows.high) elif inWindow: theme.gold else: Blank)
  if n > 0:                   # step n's copies flying to the end
    for j in 0 ..< n:
      let q = window(int(k * 1000), j * 500 div n, 500, easeInOutCubic)
      if q <= 0: continue
      let a = s.stringTile(2 * n - 2 - j).center
      let b = s.stringTile(s.lens[n - 1] + j).center
      let c = lerp(a, b, q) - Vector2(y: sin(q * PI) * s.pitch * 0.8)
      drawTile(Rectangle(x: c.x - s.tile / 2, y: c.y - s.tile / 2, width: s.tile, height: s.tile),
               s.full[s.lens[n - 1] + j], 1)
  let (caption, color) =
    if lift > 0: ("letters " & sep(last + 1) & "–" & sep(last + p.length) & ", from expansion", rowColor(p.rows.high))
    elif n > 0: ("step " & $n & ": append reversed range " & $n & "–" & $(2 * n - 1) & " – " &
                 $s.lens[n] & " letters", theme.gold)
    elif done == 0: ("the seed", withAlpha(theme.dim, seed))
    else: ("the string so far: " & $len & " letters", theme.dim)
  text(caption, Vector2(x: stringX0, y: s.stringY - 12), 19, color, BottomLeft)

proc header(s: State, v: Vis, si: int, t: float32, p: Part, part: int) =
  text("PASSWORD MIXER 2026", Vector2(x: 40, y: 22), 40, theme.green)
 
proc sounds(s: State, v: Vis, sc: Scene, f, frames: int) =
  let p = s.parts[sc.part]
  let at = proc(x: float32): bool = f == int(x * frames.float32)
  case sc.kind
  of Intro:
    if f == 0: v.audio.chord([62, 66, 69], 0.6, 0.08)
  of Hop:
    if f == 0: v.audio.sweep(900 - 120 * sc.i.float32, 300 - 40 * sc.i.float32, 0.9, 0.1)
    if at(0.6): v.audio.click(1800, 0.15, panX(lineAt(p.rows[sc.i + 1]), 1920))
  of Stop:
    if at(0.1): v.audio.tone(146.8, 0.5, 0.15, Waveform.Triangle)
  of Grow:
    let n = sc.i
    for j in 0 ..< n:
      if at((j * 500 div n + 500) / 1000):
        v.audio.pluck(scaleNote(ord(s.full[s.lens[n - 1] + j]) - ord('a'), Pentatonic, 60), 0.2)
  of Lift:
    for i in 0 ..< p.length:
      if at((150 + i * 300 div p.length + 550) / 1000):
        v.audio.pluck(scaleNote(ord(p.letters[^1][i]) - ord('a'), Pentatonic, 67), 0.16)
  of Climb:
    if at(0.75): v.audio.chord([62 + 2 * (p.rows.high - sc.i), 69 + 2 * (p.rows.high - sc.i)], 0.3, 0.08)
  of Answer:
    if f == 0: v.audio.chord(if sc.part == 0: @[62, 66, 69, 74] else: @[62, 66, 69, 74, 78], 1.2, 0.12)
  of Outro:
    if f == 0: v.audio.stopMusic()

proc step*(s: State, v: Vis): bool =
  let (si, f, t) = s.tl.at(v.frame)
  let sc = s.scenes[si]
  let p = s.parts[sc.part]
  s.sounds(v, sc, f, s.frames(v, sc))
  s.numberLine(si, t, p, sc.part)
  s.chain(si, t, p, sc.part)
  s.building(v, si, t, p, sc.part)
  s.climbing(si, t, p, sc.part)
  s.header(v, si, t, p, sc.part)
  s.tl.done(v.frame)
