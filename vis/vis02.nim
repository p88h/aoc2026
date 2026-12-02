## Day 2 visualisation: `nimble vis 2` (add `sample` for the example input)
##
## The endless `roygbv` waypoint strip, laid out as serpentine crop rows. The
## robot runs the program (the bar on top) hop by hop; then the program is
## rearranged into colour blocks – each colour used up before the furthest
## one left – and the same instructions carry it much further.

import vislib, day02

const window* = WindowCfg(fps: 60, fontSize: 16, look: Look.Amiga, screen: Screen.CRT)

const
  colors = [rgb(0xe8453c), rgb(0xf28c28), rgb(0xf5d33a), rgb(0x4cbb47), rgb(0x3d8ee8), rgb(0x9b59d0)]
  hopFrames = 8
  low = rgb(0x66ccff)

type
  Run = object
    program: string
    stepper: Stepper[int]
    pace: Pacer
    taken, pos: int            # instructions done, tile the robot is heading to
    shown, hopFrom: float32    # robot position (fractional tile) and where its hop started
    hopAt: int
  State = ref object
    d: Data
    p1, p2: int
    tiles: int
    cols, rows: int
    cell: float32
    field, bar: Rectangle
    state: seq[uint8]          # per tile: 0 untouched, 1 passed, 2 landed
    landedAt: seq[int]         # frame of the last landing, for a flash
    slot2: seq[int]            # instruction index -> position in the rearranged program
    run: Run
    part1End: int
    tl: Timeline
    fx: Effects
    lastNote, lastPitch: int

proc colorIdx(c: char): int = pattern.find(c)

proc rearranged(d: Data): string =
  ## The program with each colour used up in turn, in the solution's `changes` order.
  for c in d.changes: result.add c.repeat(d.program.count(c))

proc tileCenter(s: State, t: int): Vector2 =
  Vector2(x: s.field.x + (float32(t mod s.cols) + 0.5) * s.cell,
          y: s.field.y + (float32(t div s.cols) + 0.5) * s.cell)

proc centerAt(s: State, t: float32): Vector2 =
  ## Between tiles along a row; at the end of a row it jumps to the next one.
  let i = clamp(int(t), 0, s.tiles - 1)
  let frac = t - i.float32
  if (i + 1) mod s.cols == 0: s.tileCenter(if frac < 0.5: i else: min(i + 1, s.tiles - 1))
  else: lerp(s.tileCenter(i), s.tileCenter(min(i + 1, s.tiles - 1)), frac)

proc startRun(s: State, v: Vis, program: string) =
  s.run = Run(program: program, pace: forDuration(program.len, v.seconds(13)))
  s.run.stepper = stepper(hops(s.run.program))
  s.state.fill 0
  s.landedAt.fill -1000

proc init*(v: Vis): State =
  let d = parse(v.input)
  result = State(d: d, p1: part1(d), p2: part2(d))
  let s = result
  s.tiles = max(s.p1, s.p2) + 1
  s.bar = Rectangle(x: 24, y: 28, width: v.width - 48, height: 44)
  let area = Rectangle(x: 24, y: 104, width: v.width - 48, height: 880)
  s.cell = floor(sqrt(area.width * area.height / s.tiles.float32))
  while true:
    s.cols = max(pattern.len, int(area.width / s.cell) div pattern.len * pattern.len)  # colours line up in stripes
    s.rows = (s.tiles + s.cols - 1) div s.cols
    if s.rows.float32 * s.cell <= area.height: break
    s.cell -= 1
  s.tiles = s.rows * s.cols  # whole rows
  s.field = Rectangle(x: area.x + (area.width - s.cols.float32 * s.cell) / 2, y: area.y,
                      width: s.cols.float32 * s.cell, height: s.rows.float32 * s.cell)
  s.state = newSeq[uint8](s.tiles)
  s.landedAt = newSeq[int](s.tiles)
  # where each instruction goes when the program is rearranged (k-th of a colour -> k-th of it)
  let re = d.rearranged
  var nth: array[char, seq[int]]
  for i, c in re: nth[c].add i
  var seen: array[char, int]
  s.slot2 = newSeq[int](d.program.len)
  for i, c in d.program:
    s.slot2[i] = nth[c][seen[c]]
    inc seen[c]
  s.tl = initTimeline({"part 1": v.seconds(14), "rearrange": v.seconds(5), "part 2": v.seconds(14),
                       "done": v.seconds(2)})
  s.fx = initEffects()
  s.startRun(v, d.program)
  v.audio.chip = Chip.Paula
  v.audio.musicVolume = 0.5
  v.audio.music(
    "t100 @wave(tri) v10 o2 l2 [d a b g]",
    "t100 @wave(square) @duty(25) @delay(0.36, 0.3) v4 o4 l16 [d f+ a > d <]4 [c+ e a > c+ <]4 [d f+ b > d <]4 [d g b > d <]4",
    "t100 v5 l8 [k h h h s h h h]4")

# ---- drawing ----

proc drawField(s: State, v: Vis, dim = 0'f32) =
  let sz = s.cell - max(1, s.cell * 0.14)
  for t in 0 ..< s.tiles:
    let c = colors[t mod pattern.len]
    let col = case s.state[t]
      of 0: darken(c, 0.72)
      of 1: darken(c, 0.55)
      else: lerpColor(White, c, window(v.frame, s.landedAt[t], 24))
    let p = s.tileCenter(t)
    drawRectangle(Rectangle(x: p.x - sz / 2, y: p.y - sz / 2, width: sz, height: sz), darken(col, dim))

proc drawRobot(s: State, v: Vis) =
  let p = s.centerAt(s.run.shown)
  let r = clamp(s.cell * 0.42, 4, 14)
  drawCircle(p, r + 2, theme.bg)
  drawCircle(p, r, White)

proc drawBar(s: State, v: Vis, order: proc(i: int): float32, used: proc(i: int): bool) =
  let n = s.d.program.len
  let w = s.bar.width / n.float32
  for i, c in s.d.program:
    let x = s.bar.x + order(i) * w
    let col = colors[c.colorIdx]
    drawRectangle(Rectangle(x: x, y: s.bar.y, width: max(1, w), height: s.bar.height),
                  if used(i): withAlpha(col, 0.22) else: col)

proc caption(parts: openArray[(string, Color)], pos: Vector2, size: int32) =
  var x = pos.x
  for (str, c) in parts:
    text(str, Vector2(x: x, y: pos.y), size, c)
    x += measure(str, size).x

proc markPart1(s: State) =
  ## Where part 1 stopped.
  let c = s.tileCenter(s.part1End)
  drawRectangleLines(Rectangle(x: c.x - s.cell / 2 - 1, y: c.y - s.cell / 2 - 1, width: s.cell + 2,
                               height: s.cell + 2), max(2'f32, uiPx()), theme.gold)
  let label = "part 1"
  let m = measure(label, 18)
  let at = Vector2(x: c.x + s.cell, y: c.y - m.y / 2)
  drawRectangle(Rectangle(x: at.x - 4, y: at.y - 2, width: m.x + 8, height: m.y + 4), withAlpha(theme.bg, 0.85))
  text(label, at, 18, theme.gold)

# ---- scenes ----

proc advance(s: State, v: Vis) =
  ## Takes this frame's instructions from the solution's `hops`, marks the field
  ## and moves the robot towards the last landing.
  let hops = s.run.stepper.take(s.run.pace, v.frame)
  if hops.len > 0:
    for h in hops:
      for t in s.run.pos + 1 ..< s.run.pos + h:
        if s.state[t] == 0: s.state[t] = 1
      s.run.pos += h
      s.state[s.run.pos] = 2
      s.landedAt[s.run.pos] = v.frame
      inc s.run.taken
    s.run.hopFrom = s.run.shown
    s.run.hopAt = v.frame
    let note = scaleNote(s.run.pos mod pattern.len, Pentatonic, 62)
    if v.frame - s.lastNote >= 4 and (note != s.lastPitch or v.frame - s.lastNote >= 12):
      v.audio.pluck(note, vol = 0.25, pan = panX(s.tileCenter(s.run.pos).x, v.width))
      (s.lastNote, s.lastPitch) = (v.frame, note)
  s.run.shown = lerp(s.run.hopFrom, s.run.pos.float32,
                     easeOutQuad(clamp01((v.frame - s.run.hopAt + 1) / hopFrames)))

proc running(s: State, v: Vis, part: int) =
  s.advance(v)
  let done = s.run.stepper.finished and v.frame >= s.run.hopAt + hopFrames - 1
  if done and s.run.taken > 0 and v.frame == s.run.hopAt + hopFrames - 1:
    let c = s.tileCenter(s.run.pos)
    s.fx.pulse(c, 60, 50, if part == 1: theme.gold else: low)
    s.fx.particles.burst(v.rng, c, 60, 5, if part == 1: theme.gold else: low)
    v.audio.chord([62, 66, 69, 74], 0.8, 0.1)
  s.drawField(v)
  if part == 2: s.markPart1()
  s.drawRobot(v)
  let taken = s.run.taken
  proc slot(i: int): int = (if part == 1: i else: s.slot2[i])
  s.drawBar(v, proc(i: int): float32 = slot(i).float32, proc(i: int): bool = slot(i) < taken)
  s.fx.update()
  s.fx.draw()
  let y = v.height - 72
  var parts = @{"part " & $part & "   ": theme.dim, $taken & "/" & $s.d.program.len & "   ": theme.text,
                "distance ": theme.dim, $s.run.pos: (if part == 1: theme.gold else: low)}
  let expected = if part == 1: s.p1 else: s.p2
  if done: parts.add (if s.run.pos == expected: ("  ✓", theme.ok) else: ("  ✗ " & $expected, theme.bad))
  if part == 2: parts.add ("     part 1: " & $s.p1, theme.dim)
  caption(parts, Vector2(x: 40, y: y), 32)

proc rearrange(s: State, v: Vis, f: int) =
  if f == 0:
    s.part1End = s.run.pos
    v.audio.sweep(300, 600, 1.2, 0.08)
  let n = s.d.program.len
  let fade = window(f, 0, v.seconds(0.8))
  s.drawField(v, 0.6 * fade)
  s.markPart1()
  let start = v.seconds(0.8)
  proc moveAt(i: int): int = start + i * v.seconds(1.5) div n
  s.drawBar(v, proc(i: int): float32 =
      lerp(i.float32, s.slot2[i].float32, window(f, moveAt(i), v.seconds(1.5), easeInOutCubic)),
    proc(i: int): bool = f < moveAt(i))
  var parts: seq[(string, Color)] = @{"rearranged: ": theme.dim}
  for ch in s.d.changes:
    parts.add ($ch & "×" & $s.d.program.count(ch) & "  ", colors[ch.colorIdx])
  caption(parts, Vector2(x: 40, y: v.height - 72), 32)

proc step*(s: State, v: Vis): bool =
  let (scene, f, _) = s.tl.at(v.frame)
  case scene
  of 0: s.running(v, 1)
  of 1: s.rearrange(v, f)
  of 2:
    if f == 0: s.startRun(v, s.d.rearranged)
    s.running(v, 2)
  else:
    if f == v.seconds(1): v.audio.stopMusic()
    s.running(v, 2)
  s.tl.done(v.frame)
