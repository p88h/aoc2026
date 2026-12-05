## Day 5 visualisation: `nimble vis 5` (add `sample` for the example input)
##
## The sieve: every number a 4-digit screen can show is one pixel of a 100x100
## grid (row = hundreds, column = the last two digits). The solution's presses
## are replayed one button at a time: the numbers a press reaches for the first
## time light up yellow, turn green for the rest of the round (one press of
## every button) and blue after it. Part 1 is the sum after three rounds,
## part 2 after the round that finds nothing new. Drawn on a "PICO-8+" screen,
## 192x128 in the PICO-8 palette, one look pixel per framebuffer pixel.

import std/[math, sequtils, unicode], vislib, day05

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.Pico8)

const
  W = 192                       # framebuffer, in PICO-8 pixels
  H = 128
  gx = 4                        # the grid's top-left corner
  gy = 16
  px0 = 110                     # the right panel: keypad, counters, legend
  pw = 80
  part1Rounds = 3
  intro = 60                    # frames before the first press
  slowPress = 20                # frames per press while part 1 runs
  fastPress = 12                # and after it
  checkpoint = 100              # frames the part 1 result stays up
  textSize = 64                 # one pixel-font glyph = 8 PICO-8 pixels

func pico(i: int): Color = pico8Palette[i]

let
  black = pico(0)
  navy = pico(1)
  darkGrey = pico(5)
  grey = pico(6)
  white = pico(7)
  orange = pico(9)
  yellow = pico(10)
  green = pico(11)
  blue = pico(12)

type
  State = ref object
    d: Data
    answers: array[2, int]
    numOps: int
    rounds: int                 # rounds until a round finds nothing new (the last one included)
    reachedAt: seq[int]         # press index that first reached each number (-1: not yet, -2: at the start)
    next: seq[int]              # the solution's next frontier, filled press by press
    pressed: int                # presses done
    news: seq[int]              # new numbers per press
    seenCount: int
    visP1: int                  # the sum after three rounds, as the replay saw it
    meter: float32              # the pulse bar, decays
    flash: int                  # frame of the last checkpoint
    pix: seq[Color]
    tex: Texture2D

func label(op: Op): string =
  ## Up to 3 characters, to fit a key.
  case op.kind
  of opAppend: $op.arg
  of opMul: "*" & $op.arg
  of opDiv: "/" & $op.arg
  of opReplace: $op.a & "→" & $op.b
  of opOct: "oct"
  of opBksp: "←"

proc init*(v: Vis): State =
  var a = parse(v.input)
  let p1 = part1(a)
  let p2 = part2(a)
  result = State(d: parse(v.input), answers: [p1, p2], reachedAt: newSeqWith(10_000, -1),
                 pix: newSeq[Color](W * H))
  result.numOps = result.d.ops.len
  result.reachedAt[0] = -2
  result.seenCount = 1
  # rounds: replay a copy until a round adds nothing (that round is shown too)
  var c = parse(v.input)
  while true:
    inc result.rounds
    c.step()
    if c.frontier.len == 0: break
  result.tex = loadTextureFromImage(genImageColor(W, H, Black))
  v.audio.chip = Chip.NES
  v.audio.musicVolume = 0.4
  v.audio.music(
    "t112 @wave(tri) v12 o2 l8 [a a >a< a f f >f< f c c >c< c g g >g< g]",
    "t112 @wave(square) @duty(25) @delay(0.27, 0.35) v4 o5 l16 [a >c e c< a >c e c<]2 [f a >c< a f a >c< a]2" &
      " [c e g e c e g e]2 [< b > d g d < b > d g d]2",
    "t112 v5 l8 [k h h h s h k h k h h h s h k s]2")

# ---- the replay ----

func pressFrames(s: State, p: int): int =
  if p < part1Rounds * s.numOps: slowPress else: fastPress

func pressStart(s: State, p: int): int =
  ## Frame at which press `p` happens.
  result = intro
  for q in 0 ..< p:
    result += s.pressFrames(q)
    if q == part1Rounds * s.numOps - 1: result += checkpoint

func totalPresses(s: State): int = s.rounds * s.numOps

proc seenSum(s: State): int =
  for v, ok in s.d.seen:
    if ok: result += v

proc doPress(s: State, v: Vis) =
  let p = s.pressed
  let op = s.d.ops[p mod s.numOps]
  let before = s.next.len
  s.d.press(op, s.next)
  let n = s.next.len - before
  for w in s.next[before .. ^1]: s.reachedAt[w] = p
  s.seenCount += n
  s.news.add n
  inc s.pressed
  if p mod s.numOps == s.numOps - 1:   # the round is over
    s.d.frontier = move s.next
    s.next = @[]
  # sound: a key press, and a note that rises and swells with what it found
  let k = p mod s.numOps
  let pan = float32(k) / float32(max(1, s.numOps - 1)) * 1.2 - 0.6
  v.audio.thock(0.3, pan = pan)
  if n > 0:
    let l = log2(float(n + 1))
    v.audio.pluck(mapNote(l, 0, 12, 2, MinorPentatonic, 57), vol = 0.05 + 0.02 * l, pan = pan)
    s.meter = max(s.meter, float32(l / log2(4096.0)))
  if s.pressed == part1Rounds * s.numOps:
    s.visP1 = s.seenSum
    s.flash = v.frame + s.pressFrames(p)
    v.audio.chord([57, 64, 69, 72], 0.8, 0.1)
  if s.pressed == s.totalPresses:
    v.audio.stopMusic()
    v.audio.chord([45, 57, 64, 69, 72, 76], 1.8, 0.14)

# ---- the framebuffer ----

proc pset(s: State, x, y: int, c: Color) {.inline.} =
  if x in 0 ..< W and y in 0 ..< H: s.pix[y * W + x] = c

proc rect(s: State, x, y, w, h: int, c: Color) =
  for j in y ..< y + h:
    for i in x ..< x + w: s.pset(i, j, c)

proc frame(s: State, x, y, w, h: int, c: Color) =
  ## A 1-pixel outline around the w x h area at (x, y).
  for i in x - 1 .. x + w:
    s.pset(i, y - 1, c)
    s.pset(i, y + h, c)
  for j in y .. y + h - 1:
    s.pset(x - 1, j, c)
    s.pset(x + w, j, c)

proc cellColor(s: State, n, f: int): Color =
  ## The colour of number `n`, `f` frames into the current press.
  let p = s.reachedAt[n]
  if p == -1: return navy
  if p == -2: return blue
  let cur = s.pressed - 1
  if p == cur:
    if f < 2: return white
    if f < s.pressFrames(cur) * 2 div 3: return yellow
    return green
  if p div s.numOps == cur div s.numOps and s.pressed mod s.numOps != 0: green else: blue

proc fb(v: Vis): tuple[x, y, k: float32] =
  ## Where the framebuffer goes and its scale: the look's area, whole pixels.
  let a = v.lookArea
  let k = max(1'f32, floor(min(a.width / W, a.height / H)))
  (a.x + floor((a.width - W * k) / 2), a.y + floor((a.height - H * k) / 2), k)

proc at(v: Vis, x, y: int): Vector2 =
  let (sx, sy, k) = v.fb
  Vector2(x: sx + x.float32 * k, y: sy + y.float32 * k)

proc txt(v: Vis, s: string, x, y: int, c: Color) = text(s, v.at(x, y), textSize, c)

proc txtRight(v: Vis, s: string, x, y: int, c: Color) =
  ## Right-aligned at x, in whole characters.
  v.txt(s, x - 8 * s.runeLen, y, c)

# ---- drawing ----

proc drawKeys(s: State, v: Vis, f: int, labels: bool) =
  ## The keypad: keys into the framebuffer, or (`labels`) their labels on top.
  let cur = if s.pressed > 0 and (s.pressed < s.totalPresses or f < fastPress): (s.pressed - 1) mod s.numOps
            else: -1
  for k, op in s.d.ops:
    let (x, y) = (px0 + (k mod 3) * 28, 16 + (k div 3) * 12)
    let down = k == cur and f < 6
    let (bg, fg) = if k == cur: (yellow, black) else: (darkGrey, grey)
    if labels:
      let l = op.label
      v.txt(l, x + 12 - 4 * l.runeLen, y + 1 + ord(down), fg)
    else:
      s.rect(x, y + ord(down), 24, 10, bg)
      if not down: s.rect(x, y + 10, 24, 1, navy)

proc step*(s: State, v: Vis): bool =
  # presses due by this frame
  while s.pressed < s.totalPresses and v.frame >= s.pressStart(s.pressed): s.doPress(v)
  let f = if s.pressed > 0: v.frame - s.pressStart(s.pressed - 1) else: 0
  let done = s.pressed == s.totalPresses
  s.meter *= 0.92

  for c in s.pix.mitems: c = black
  # the sieve
  for n in 0 ..< 10_000: s.pset(gx + n mod 100, gy + n div 100, s.cellColor(n, f))
  let since = v.frame - s.flash
  let edge = if s.flash > 0 and since < 30 and since mod 10 < 5: green else: darkGrey
  s.frame(gx, gy, 100, 100, edge)
  # the pulse: how much the last press found
  let bar = int(round(s.meter * 100))
  s.rect(gx + 102, gy + 100 - bar, 2, bar, if s.meter > 0.5: yellow else: orange)
  s.drawKeys(v, f, labels = false)
  # legend swatches
  let legend = [(yellow, "new"), (green, "round"), (blue, "seen"), (navy, "never")]
  if not done:
    for i, (c, _) in legend: s.rect(px0, 89 + i * 9, 6, 6, c)
  updateTexture(s.tex, s.pix)
  let (sx, sy, k) = v.fb
  drawTexture(s.tex, Rectangle(x: 0, y: 0, width: W, height: H),
              Rectangle(x: sx, y: sy, width: W * k, height: H * k), Vector2(), 0, White)

  # text (pixel font, on the look's grid)
  s.drawKeys(v, f, labels = true)
  v.txt("FUN COOKER 10000", 4, 3, yellow)
  v.txt("100x100 AREA", gx, gy + 103, darkGrey)
  let round = (max(s.pressed, 1) - 1) div s.numOps + 1
  let showP1 = s.pressed == part1Rounds * s.numOps and f >= slowPress
  if not done:
    for i, (c, l) in legend: v.txt(l, px0 + 9, 88 + i * 9, grey)
  if done:
    for i, got in [s.visP1, s.seenSum]:
      let ok = got == s.answers[i]
      v.txt("part " & $(i + 1), px0, 56 + i * 30, grey)
      v.txt($got & (if ok: " ✓" else: " ✗"), px0, 66 + i * 30, if ok: green else: pico(8))
  elif showP1:
    let ok = s.visP1 == s.answers[0]
    v.txt("part 1", px0, 56, grey)
    v.txt($s.visP1 & (if ok: " ✓" else: " ✗"), px0, 66, if ok: green else: pico(8))
  else:
    let n = if s.news.len > 0: s.news[^1] else: 0
    v.txt("round", px0, 56, grey)
    v.txtRight($round, px0 + pw, 56, white)
    v.txt("new", px0, 66, grey)
    v.txtRight("+" & $n, px0 + pw, 66, if n > 0: yellow else: darkGrey)
    v.txt("seen", px0, 76, grey)
    v.txtRight($s.seenCount, px0 + pw, 76, blue)
  done and v.frame >= s.pressStart(s.totalPresses - 1) + v.seconds(2)
