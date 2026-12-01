## Frame-driven pacing and tweening. Everything is a function of the frame
## counter (never wall time), so previews and recordings match.
##
## * easing functions, `lerp` (float32, Vector2/3/4, Color), `remap`, `hop`,
##   `pulse`, `approach`; raymath is re-exported
## * `lerp` / `remap` are pure Nim, so they also work in `const` expressions
##   (raymath's are importc; `clamp01` is the const-friendly `clamp`)
## * staged reveals: `window`, `segment`, `pathAt`
## * `Pacer`: how many solution steps to run this frame
## * `Stepper`: pulls events from a solution's iterator a few at a time
## * `Timeline` / `sequence`: named scenes back to back

import std/[math, macros]
import raylib
import raymath except lerp, remap

export raymath except lerp, remap

# ---------------------------------------------------------------------------
# Easing: t in [0, 1] -> [0, 1] (Back / Elastic overshoot in between)

type Easing* = proc(t: float32): float32 {.nimcall.}

const pi32 = PI.float32

func clamp01*(x: float32): float32 {.inline.} = min(max(x, 0'f32), 1'f32)
  ## Usable at compile time (raymath's `clamp` is importc).

func linear*(t: float32): float32 = t
func smoothstep*(t: float32): float32 = t * t * (3 - 2 * t)

func easeInQuad*(t: float32): float32 = t * t
func easeOutQuad*(t: float32): float32 = 1 - (1 - t) * (1 - t)
func easeInOutQuad*(t: float32): float32 =
  if t < 0.5: 2 * t * t else: 1 - (-2 * t + 2) ^ 2 / 2

func easeInCubic*(t: float32): float32 = t * t * t
func easeOutCubic*(t: float32): float32 = 1 - (1 - t) ^ 3
func easeInOutCubic*(t: float32): float32 =
  if t < 0.5: 4 * t * t * t else: 1 - (-2 * t + 2) ^ 3 / 2

func easeInQuart*(t: float32): float32 = t ^ 4
func easeOutQuart*(t: float32): float32 = 1 - (1 - t) ^ 4
func easeInOutQuart*(t: float32): float32 =
  if t < 0.5: 8 * t ^ 4 else: 1 - (-2 * t + 2) ^ 4 / 2

func easeInSine*(t: float32): float32 = 1 - cos(t * pi32 / 2)
func easeOutSine*(t: float32): float32 = sin(t * pi32 / 2)
func easeInOutSine*(t: float32): float32 = -(cos(pi32 * t) - 1) / 2

func easeOutBack*(t: float32): float32 =
  ## Overshoots by ~10% before settling.
  const c1 = 1.70158'f32
  const c3 = c1 + 1
  1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2

func easeOutElastic*(t: float32): float32 =
  if t <= 0: return 0
  if t >= 1: return 1
  pow(2'f32, -10 * t) * sin((t * 10 - 0.75) * (2 * pi32 / 3)) + 1

func easeOutBounce*(t: float32): float32 =
  const n1 = 7.5625'f32
  const d1 = 2.75'f32
  if t < 1 / d1: n1 * t * t
  elif t < 2 / d1: (let u = t - 1.5 / d1; n1 * u * u + 0.75)
  elif t < 2.5 / d1: (let u = t - 2.25 / d1; n1 * u * u + 0.9375)
  else: (let u = t - 2.625 / d1; n1 * u * u + 0.984375)

# ---------------------------------------------------------------------------
# Interpolation

func lerp*[T: float32 | Vector2 | Vector3 | Vector4](a, b: T, t: float32): T {.inline.} =
  ## Unclamped linear interpolation. Generic so that raymath's own `lerp`
  ## wins without ambiguity where both are imported.
  when T is float32: a + (b - a) * t
  elif T is Vector2: T(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t))
  elif T is Vector3: T(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t), z: lerp(a.z, b.z, t))
  else: T(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t), z: lerp(a.z, b.z, t), w: lerp(a.w, b.w, t))

func remap*[T: float32](v, inStart, inEnd: T, outStart, outEnd: float32): float32 {.inline.} =
  ## Maps `v` from one range to another (unclamped).
  outStart + (v - inStart) / (inEnd - inStart) * (outEnd - outStart)

func lerp*(a, b: Color, t: float32): Color =
  ## Per channel, alpha included; `t` is clamped.
  let t = clamp01(t)
  template ch(x, y: uint8): uint8 = uint8(round(x.float32 + (y.float32 - x.float32) * t))
  Color(r: ch(a.r, b.r), g: ch(a.g, b.g), b: ch(a.b, b.b), a: ch(a.a, b.a))

func approach*(cur, target, rate: float32): float32 =
  ## Moves `rate` (0..1) of the way to `target`: call once per frame for smoothing.
  cur + (target - cur) * rate

func hop*(t, height: float32): float32 = sin(pi32 * t) * height
  ## 0 -> height -> 0 over t in [0, 1] (jumps, arcs).

func pulse*(frame, period: int): float32 =
  ## 0 -> 1 -> 0 every `period` frames (blinking, breathing).
  let period = max(1, period)
  0.5 - 0.5 * cos(2 * pi32 * float32(frame mod period) / period.float32)

proc window*(frame, start, len: int, ease: Easing = linear): float32 =
  ## Progress 0..1 of a stage that runs `len` frames from `start`, clamped
  ## and eased: staged reveals like `alpha = window(f, 60, 30)`.
  if len <= 0: return (if frame >= start: 1 else: 0)
  ease(clamp01(float32(frame - start) / len.float32))

func segment*(frame, framesPerStep, count: int): tuple[i: int, t: float32, done: bool] =
  ## Which of `count` equal steps `frame` falls into and how far through it.
  ## Past the end it stays on the last step with t = 1 (`i` is always a valid index).
  let fps = max(1, framesPerStep)
  if count <= 0: return (0, 1'f32, true)
  let i = frame div fps
  if frame < 0: (0, 0'f32, false)
  elif i >= count: (count - 1, 1'f32, true)
  else: (i, float32(frame mod fps) / fps.float32, false)

proc pathAt*[T](path: openArray[T], frame, framesPerStep: int, ease: Easing = linear): T =
  ## Interpolates along consecutive states (`lerp(T, T, float32)` must exist),
  ## `framesPerStep` frames per move; holds the last state at the end.
  mixin lerp
  if path.len == 0: return default(T)
  if path.len == 1: return path[0]
  let s = segment(frame, framesPerStep, path.len - 1)
  lerp(path[s.i], path[s.i + 1], ease(s.t))

# ---------------------------------------------------------------------------
# Pacer: solution steps per frame. The count is derived from the frames since
# the first `take`, so skipping or repeating a call in a frame does no harm.

type
  PaceKind = enum pkRate, pkRamp, pkDuration
  Pacer* = object
    kind: PaceKind
    rate, rate1: float
    frames: int
    ease: Easing
    origin: int = -1
    total*: int       ## steps to run in all (-1 = unbounded)
    taken*: int       ## steps handed out so far

proc constant*(stepsPerFrame: float, total = -1): Pacer =
  ## Fixed speed; below 1 is slow motion (0.25 = one step every 4 frames).
  Pacer(kind: pkRate, rate: stepsPerFrame, total: total)

proc ramp*(fromRate, toRate: float, overFrames: int, total = -1): Pacer =
  ## Speed changes linearly from `fromRate` to `toRate` steps/frame, then stays.
  Pacer(kind: pkRamp, rate: fromRate, rate1: toRate, frames: max(1, overFrames), total: total)

proc monotone(ease: Easing): bool =
  result = abs(ease(1) - 1) < 1e-4
  for i in 1 .. 32:
    let (e0, e1) = (ease(float32(i - 1) / 32), ease(float32(i) / 32))
    result = result and e1 >= e0 - 1e-6 and e1 <= 1 + 1e-4

proc forDuration*(totalSteps, frames: int, ease: Easing = easeInOutSine): Pacer =
  ## Runs exactly `totalSteps` in `frames` frames, eased (slow start and end by
  ## default). `ease` must rise monotonically from 0 to 1: an overshooting one
  ## (`easeOutBack`, `easeOutElastic`) would hand out every step far too early.
  assert monotone(ease), "forDuration needs a monotone easing ending at 1"
  Pacer(kind: pkDuration, total: totalSteps, frames: max(1, frames), ease: ease)

proc target(p: Pacer, n: int): int =
  ## Steps that should have run after `n` frames.
  let n = n.float
  result = case p.kind
    of pkRate: int(floor(p.rate * n + 1e-9))
    of pkRamp:
      let f = p.frames.float
      let k = (p.rate1 - p.rate) / f
      if n <= f: int(floor(p.rate * n + k * n * n / 2 + 1e-9))
      else: int(floor(p.rate * f + k * f * f / 2 + p.rate1 * (n - f) + 1e-9))
    of pkDuration:
      int(round(p.total.float * p.ease(min(n / p.frames.float, 1).float32)))
  if p.total >= 0: result = min(result, p.total)

proc take*(p: var Pacer, frame: int): int =
  ## Steps to run in `frame` (0 once done).
  if p.origin < 0: p.origin = frame
  result = max(0, p.target(frame - p.origin + 1) - p.taken)
  p.taken += result

func done*(p: Pacer): bool =
  ## Whether all `total` steps have been handed out.
  p.total >= 0 and p.taken >= p.total
func progress*(p: Pacer): float32 =
  ## taken / total (0 when unbounded).
  if p.total <= 0: (if p.done: 1 else: 0) else: p.taken.float32 / p.total.float32

iterator steps*(p: var Pacer, frame: int): int =
  ## `for _ in pacer.steps(v.frame): sim.step()`
  for i in 0 ..< p.take(frame): yield i

# ---------------------------------------------------------------------------
# Stepper: the bridge to solutions exporting `iterator steps*(d: Data): Event`.
# It reads one event ahead, so `finished` is exact.

type Stepper*[T] = object
  it: iterator(): T {.closure.}
  next: T
  more: bool
  count*: int        ## events taken so far

proc advance[T](s: var Stepper[T]) =
  s.next = s.it()
  s.more = not finished(s.it)

proc initStepper*[T](it: iterator(): T {.closure.}): Stepper[T] =
  ## Wraps a closure iterator; `stepper(...)` does this for inline iterator calls.
  result = Stepper[T](it: it)
  result.advance()

template stepper*(iterCall: untyped): untyped =
  ## Wraps an inline iterator call: `stepper(steps(s.data))`.
  type E = typeof(iterCall, typeOfIter)
  initStepper[E](iterator(): E {.closure.} =
    for x in iterCall: yield x)

func finished*[T](s: Stepper[T]): bool =
  ## No events left.
  not s.more
func peek*[T](s: Stepper[T]): lent T = s.next
  ## The next event (only valid while not finished).

proc take*[T](s: var Stepper[T], k = 1): seq[T] =
  ## Up to `k` next events.
  while result.len < k and s.more:
    result.add move(s.next)
    inc s.count
    s.advance()

proc take*[T](s: var Stepper[T], p: var Pacer, frame: int): seq[T] =
  ## As many events as the pacer allows in this frame.
  s.take(p.take(frame))

# ---------------------------------------------------------------------------
# Timeline: named scenes back to back.

type
  Act* = object
    name*: string
    frames*: int
  Timeline* = object
    scenes*: seq[Act]

proc scene*(tl: var Timeline, name: string, frames: int) =
  ## Appends a scene of `frames` frames.
  tl.scenes.add Act(name: name, frames: frames)

func initTimeline*(scenes: openArray[(string, int)]): Timeline =
  ## `initTimeline({"intro": 90, "solve": 600, "outro": 120})`
  for (n, f) in scenes: result.scenes.add Act(name: n, frames: f)

func total*(tl: Timeline): int =
  ## Frames in all scenes.
  for s in tl.scenes: result += s.frames

func at*(tl: Timeline, frame: int): tuple[index, local: int, t: float32] =
  ## Act at `frame`, the frame within it and its progress; stays at the start
  ## before frame 0 and at the end of the last scene once over.
  if frame < 0: return (0, 0, 0'f32)
  var start = 0
  for i, s in tl.scenes:
    if frame < start + s.frames:
      return (i, frame - start, float32(frame - start) / max(1, s.frames).float32)
    start += s.frames
  if tl.scenes.len == 0: return (0, 0, 1'f32)
  (tl.scenes.high, tl.scenes[^1].frames, 1'f32)

func current*(tl: Timeline, frame: int): string =
  ## Name of the scene at `frame`.
  if tl.scenes.len > 0: tl.scenes[tl.at(frame).index].name else: ""
func done*(tl: Timeline, frame: int): bool =
  ## Whether `frame` is past the last scene.
  frame >= tl.total

func seqDone(done: bool): bool {.discardable.} = done

macro sequence*(frame: int, stages: untyped): bool =
  ## Back-to-back stages, each `stage frames: body`. The body active at
  ## `frame` runs with its progress `t` (0..1) injected; before frame 0 the
  ## first runs with t = 0, past the end the last one keeps running with
  ## t = 1 and the (discardable) result is true.
  ##
  ##   sequence v.frame:
  ##     stage 60: drawTitle(alpha = t)
  ##     stage 300: drawSolve(t)
  stages.expectKind nnkStmtList
  let (f, start, done, exit) = (genSym(nskLet, "f"), genSym(nskVar, "start"),
                                genSym(nskVar, "done"), genSym(nskLabel, "exit"))
  var chain = newStmtList()
  var last = newStmtList()
  for st in stages:
    if st.kind != nnkCommand or st.len != 3 or not st[0].eqIdent("stage"):
      error("expected `stage frames: body`", st)
    let (n, body) = (st[1], st[2])
    last = body
    chain.add quote do:
      if `f` < `start` + max(1, `n`):
        let t {.inject, used.} = clamp01(float32(`f` - `start`) / float32(max(1, `n`)))
        `body`
        break `exit`
      `start` += max(1, `n`)
  result = quote do:
    seqDone(block:
      var `done` = false
      block `exit`:
        let `f` = `frame`
        var `start` = 0
        `chain`
        let t {.inject, used.} = 1'f32
        `last`
        `done` = true
      `done`)
