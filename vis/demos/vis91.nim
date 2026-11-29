## Example / test bed for anim, palette and hud: colour maps, easing curves,
## pacers driving progress bars, a stepper over an inline iterator, a
## timeline, 3D labels and the HUD widgets.

import vislib

const window* = WindowCfg(title: "anim · palette · hud")

iterator collatz(n: int): int =
  ## Stand-in for a solution's `iterator steps*(d: Data): Event`.
  var n = n
  yield n
  while n != 1:
    n = if n mod 2 == 0: n div 2 else: 3 * n + 1
    yield n

proc fade(t: float32): float32 = lerp(0.25'f32, 1, t)
  ## Scalar lerp as a module's first raylib-ish call (used to break the C build).

type State = ref object
  slow, ramped, timed, events: Pacer
  sim: Stepper[int]
  seen: seq[int]
  tl: Timeline
  glow: Color
  stats: Hud

const easings = [("linear", linear.Easing), ("smoothstep", smoothstep), ("easeInQuad", easeInQuad),
  ("easeOutQuad", easeOutQuad), ("easeInOutCubic", easeInOutCubic), ("easeInQuart", easeInQuart),
  ("easeOutQuart", easeOutQuart), ("easeInOutSine", easeInOutSine), ("easeOutBack", easeOutBack),
  ("easeOutElastic", easeOutElastic), ("easeOutBounce", easeOutBounce)]

proc init*(v: Vis): State =
  State(slow: constant(0.25, total = 100), ramped: ramp(0.1, 3, 240, total = 400),
        timed: forDuration(1000, 360), events: constant(0.5),
        sim: stepper(collatz(27)), glow: theme.dim, stats: initHud(Bottom, 20, "retained Hud"),
        tl: initTimeline({"intro": 150, "palettes": 210, "motion": 360}))

proc swatchRow(y: float32, name: string, f: proc(t: float32): Color) =
  for i in 0 ..< 256:
    drawRectangle(Rectangle(x: 220 + i.float32 * 2.6, y: y, width: 3, height: 26), f(i / 255))
  text(name, Vector2(x: 60, y: y + 2), 20, theme.text)

proc palettes(s: State, v: Vis) =
  panel(Rectangle(x: 40, y: 50, width: 880, height: 470), "palette", theme.green)
  swatchRow(80, "heat", heat)
  swatchRow(116, "viridis", viridis)
  swatchRow(152, "magma", magma)
  swatchRow(188, "hsv", proc(t: float32): Color = hsv(t * 360))
  swatchRow(224, "gradient", proc(t: float32): Color = gradient(t, [theme.bad, theme.gold, theme.ok]))
  swatchRow(260, "gray", proc(t: float32): Color = gray(t))
  text("idColor", Vector2(x: 60, y: 302), 20, theme.text)
  for i in 0 ..< 24:
    drawRectangle(Rectangle(x: 220 + i.float32 * 27.7, y: 300, width: 24, height: 24), idColor(i))
  text("hashColor", Vector2(x: 60, y: 342), 20, theme.text)
  for i, w in ["elf", "santa", "reindeer", "sleigh", "gift", "elf"]:
    text(w, Vector2(x: 220 + i.float32 * 110, y: 342), 20, hashColor(w))
  text("brighten", Vector2(x: 60, y: 382), 20, theme.text)
  for i in 0 ..< 6:
    let c = if i < 3: darken(Red, 0.3 * float32(3 - i)) else: brighten(Red, 0.3 * float32(i - 3))
    drawRectangle(Rectangle(x: 220 + i.float32 * 40, y: 380, width: 34, height: 24), c)
  text("threshold", Vector2(x: 500, y: 382), 20, theme.text)
  for i in 0 ..< 10:
    let c = threshold(i.float * 10, [(30.0, theme.gold), (70.0, theme.bad)], theme.ok)
    drawRectangle(Rectangle(x: 620 + i.float32 * 28, y: 380, width: 24, height: 24), c)
  text("theme", Vector2(x: 60, y: 422), 20, theme.text)
  let t = theme
  for i, c in [t.text, t.dim, t.green, t.gold, t.ok, t.bad, t.accent, t.highlight, t.wall, t.floor,
               t.start, t.goal, t.path, t.visited]:
    drawRectangle(Rectangle(x: 220 + i.float32 * 40, y: 420, width: 34, height: 24), c)
  # mazePalette through the console
  v.term.map(140, 45, ["#########", "#S..O..E#", "#.#####.#", "#0123456#", "#########"], mazePalette)
  # approach: the swatch eases towards a new colour every 60 frames
  s.glow = approach(s.glow, idColor(v.frame div 60), 0.08)
  drawRectangleRounded(Rectangle(x: 520, y: 462, width: 120, height: 40), 0.3, 6, s.glow)
  text("approach", Vector2(x: 660, y: 470), 20, theme.text)

proc motion(s: State, v: Vis) =
  panel(Rectangle(x: 40, y: 560, width: 850, height: 440), "easing", theme.green)
  let cycle = v.frame mod 150
  for i, (name, e) in easings:
    let y = 600 + i.float32 * 38
    let t = window(cycle, 20, 90, e)
    drawLine(Vector2(x: 260, y: y + 10), Vector2(x: 860, y: y + 10), theme.wall)
    drawCircle(Vector2(x: lerp(270'f32, 850, t), y: y + 10), 9, idColor(i))
    text(name, Vector2(x: 60, y: y), 20, theme.text)

proc pacing(s: State, v: Vis) =
  panel(Rectangle(x: 960, y: 50, width: 920, height: 300), "pacer · stepper", theme.green)
  discard s.slow.take(v.frame)
  discard s.ramped.take(v.frame)
  var n = 0
  for _ in s.timed.steps(v.frame): inc n
  progressBar(Rectangle(x: 1200, y: 80, width: 640, height: 32), s.slow.progress, theme.green, label = $s.slow.taken)
  progressBar(Rectangle(x: 1200, y: 125, width: 640, height: 32), s.ramped.progress, theme.gold, label = $s.ramped.taken)
  progressBar(Rectangle(x: 1200, y: 170, width: 640, height: 32), s.timed.progress, rgb(0x66ccff),
              label = $s.timed.taken & " (+" & $n & ")")
  text("constant 0.25", Vector2(x: 990, y: 86), 20, theme.text)
  text("ramp 0.1 → 3", Vector2(x: 990, y: 131), 20, theme.text)
  text("forDuration", Vector2(x: 990, y: 176), 20, theme.text)
  for x in s.sim.take(s.events, v.frame): s.seen.add x
  text("collatz(27) via stepper: " & $s.seen.len & " events" & (if s.sim.finished: ", finished" else: ""),
       Vector2(x: 990, y: 230), 20, theme.text)
  let m = if s.seen.len > 0: max(1, s.seen.max) else: 1
  for i, x in s.seen:
    let h = 70 * sqrt(x / m)
    drawRectangle(Rectangle(x: 990 + i.float32 * 7.4, y: 335 - h, width: 6, height: h), viridis(x / m))

proc path(s: State, v: Vis) =
  panel(Rectangle(x: 960, y: 390, width: 920, height: 300), "pathAt · hop · pulse · sequence", theme.green)
  let pts = [Vector2(x: 1020, y: 640), Vector2(x: 1220, y: 470), Vector2(x: 1420, y: 640),
             Vector2(x: 1620, y: 470), Vector2(x: 1820, y: 640)]
  for i in 0 ..< pts.high: drawLine(pts[i], pts[i + 1], 2, theme.wall)
  for p in pts: drawCircle(p, 6, theme.dim)
  let f = v.frame mod 260
  let p = pathAt(pts, f, 50, easeInOutCubic)
  drawCircle(p, 14 + 4 * pulse(v.frame, 30), theme.gold)
  let seg = segment(f, 50, pts.len - 1)
  let jump = hop(seg.t, 60)
  drawCircle(Vector2(x: p.x, y: 670 - jump), 8, theme.bad)
  # pathAt over scalars and colours in one module, remap, Vector2 lerp
  let r = pathAt([4'f32, 12, 4], f, 130)
  drawCircle(Vector2(x: 1840, y: 440), r, pathAt([theme.ok, theme.gold, theme.bad], f, 130))
  let rx = remap(pulse(v.frame, 90), 0, 1, 1500, 1780)
  drawCircle(lerp(Vector2(x: rx, y: 430), Vector2(x: rx, y: 450), fade(pulse(v.frame, 40))), 5, theme.text)
  sequence v.frame mod 180:
    stage 60: text("sequence: one", Vector2(x: 990, y: 410), 20, withAlpha(theme.gold, t))
    stage 60: text("sequence: two", Vector2(x: 990, y: 410), 20, lerp(theme.gold, theme.bad, t))
    stage 60: text("sequence: three", Vector2(x: 990 + 200 * easeOutBounce(t), y: 410), 20, theme.ok)

proc cubes(s: State, v: Vis) =
  let cam = Camera3D(position: Vector3(x: 0, y: 5, z: 13), target: Vector3(x: 0, y: 0, z: 0),
                     up: Vector3(x: 0, y: 1, z: 0), fovy: 45, projection: Perspective)
  let a = v.frame.float32 * 0.02
  let ps = [Vector3(x: 2.6 + cos(a), y: -3.6, z: 2 + sin(a)), Vector3(x: 4.4, y: -3.6, z: 1),
            Vector3(x: 2.4, y: -3.6, z: -0.5)]
  beginMode3D(cam)
  for i, p in ps:
    drawCube(p, 0.8, 0.8, 0.8, idColor(i + 3))
    drawCubeWires(p, 0.8, 0.8, 0.8, theme.highlight)
  endMode3D()
  for i, p in ps: v.label3D(cam, p + Vector3(y: 0.6), "cube " & $i, 20)

proc step*(s: State, v: Vis): bool =
  s.palettes(v)
  s.motion(v)
  s.pacing(v)
  s.path(v)
  s.cubes(v)
  legend({theme.green: "constant", theme.gold: "ramp", rgb(0x66ccff): "forDuration"},
         Vector2(x: v.width - 330, y: v.height - 16), 20, BottomRight)
  let at = s.tl.at(v.frame)
  s.stats.stat("taken", s.timed.taken)
  s.stats.stat("ramp", s.ramped.taken, theme.gold)
  s.stats.draw(v)
  v.hud(BottomRight, 260):
    h.title = "HUD"
    h.stat("time", v.elapsed)
    h.stat("frame", v.frame)
    h.stat("scene", s.tl.current(v.frame) & " " & $int(at.t * 100) & "%", theme.gold)
    h.stat("seconds", v.time)
    h.check("collatz len", s.seen.len, 112)
    h.check("wrong", 41, 42)
  v.check("stepper", s.seen.len, 112)
  v.titleCard("anim · palette · hud", "Advent of Code 2026 · vis toolkit", 150)
  s.tl.done(v.frame)
