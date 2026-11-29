## Eye candy: pooled particles, pulse rings, screen shake and fades.
##
## Everything is driven by the frame counter (call `update` once per frame)
## and randomness comes from a `Rand` you pass in (normally `v.rng`), so
## recordings stay deterministic.
##
##   var fx = initEffects()
##   fx.particles.burst(v.rng, p, 40, 6, Gold)   # on some event
##   fx.pulse(p, 80, 40, Gold)
##   fx.shake(12, 20)
##   fx.update()
##   beginMode2D(fx.camera); ...scene...; fx.draw(); endMode2D()

import std/[math, random]
import raylib, raymath, anim, palette

type
  ParticleShape* {.pure.} = enum
    Dot     ## filled circle
    Quad    ## axis-aligned square
    Spark   ## streak along the velocity

  Mote* = object
    pos*, vel*: Vector2
    age*, life*: int32           ## frames lived / total
    size*, sizeEnd*: float32     ## radius (half side), interpolated over life
    color*, colorEnd*: Color

  ParticleSystem* = object
    ## Fixed-capacity pool: no allocation after init, dead particles are
    ## swap-removed, emitting into a full pool is ignored.
    items: seq[Mote]
    n: int
    gravity*: Vector2            ## added to the velocity every frame
    drag*: float32               ## fraction of velocity lost per frame
    bounds*: Rectangle           ## particles that leave it (and keep going) die,
                                 ## in the space they are drawn in; empty = no culling
    shape*: ParticleShape
    additive*: bool              ## additive blending (glow)

  PulseShape* {.pure.} = enum Ring, Diamond, Box

  Pulse = object
    pos: Vector2
    radius, width: float32
    age, frames: int32
    color: Color
    shape: PulseShape

  Effects* = object
    ## Particles + pulses + screen shake, updated and drawn together.
    particles*: ParticleSystem
    pulses: seq[Pulse]
    tick: int
    shakeStrength: float32
    shakeLeft, shakeFrames: int

# ---------------------------------------------------------------------------
# Particles

func culls(ps: ParticleSystem): bool {.inline.} = ps.bounds.width > 0 and ps.bounds.height > 0

proc initParticles*(capacity = 4096, bounds = Rectangle(), gravity = Vector2(), drag = 0.02'f32,
                    shape = Dot, additive = false): ParticleSystem =
  ## A pool of `capacity` particles. With `bounds` (in the coordinates they
  ## are drawn in, e.g. world space under a camera) escaping particles are
  ## culled early; without, they only die of age.
  ParticleSystem(items: newSeq[Mote](capacity), gravity: gravity, drag: drag,
                 bounds: bounds, shape: shape, additive: additive)

func len*(ps: ParticleSystem): int {.inline.} = ps.n
  ## Live particles.
func capacity*(ps: ParticleSystem): int {.inline.} = ps.items.len
proc clear*(ps: var ParticleSystem) = ps.n = 0

proc emit*(ps: var ParticleSystem, pos, vel: Vector2, life: int, color: Color, size = 3'f32,
           sizeEnd = -1'f32, colorEnd = Blank): bool {.discardable.} =
  ## Spawns one particle. `sizeEnd` < 0 keeps the size; `colorEnd` Blank
  ## fades `color` to transparent. False when the pool is full.
  if ps.n >= ps.items.len or life <= 0: return false
  ps.items[ps.n] = Mote(pos: pos, vel: vel, life: life.int32, size: size,
    sizeEnd: (if sizeEnd < 0: size else: sizeEnd), color: color,
    colorEnd: (if colorEnd == Blank: fade(color, 0) else: colorEnd))
  inc ps.n
  true

proc burst*(ps: var ParticleSystem, rng: var Rand, pos: Vector2, n: int, speed: float32,
            color: Color, life = 45, size = 3'f32, sizeEnd = 0'f32, colorEnd = Blank,
            spread = float32(2 * PI), angle = 0'f32) =
  ## `n` particles from `pos` with speeds in (0.3..1)*`speed` px/frame, directions
  ## within `spread` radians around `angle` (0 = right, y down), lives ±30 %.
  for _ in 0 ..< n:
    let a = angle + (rng.rand(1.0).float32 - 0.5) * spread
    let s = speed * (0.3 + 0.7 * rng.rand(1.0).float32)
    let l = max(1, int(life.float * (0.7 + 0.6 * rng.rand(1.0))))
    if not ps.emit(pos, Vector2(x: cos(a) * s, y: sin(a) * s), l, color, size, sizeEnd, colorEnd):
      return

proc update*(ps: var ParticleSystem) =
  ## Advances all particles one frame; removes dead or escaped ones.
  let b = ps.bounds
  let cull = ps.culls
  let keep = 1 - ps.drag
  var i = 0
  while i < ps.n:
    var p = addr ps.items[i]
    inc p.age
    p.vel = (p.vel + ps.gravity) * keep
    p.pos = p.pos + p.vel
    let m = max(p.size, p.sizeEnd)
    let gone = p.age >= p.life or cull and (
      (p.pos.x < b.x - m and p.vel.x <= 0 and ps.gravity.x <= 0) or
      (p.pos.x > b.x + b.width + m and p.vel.x >= 0 and ps.gravity.x >= 0) or
      (p.pos.y < b.y - m and p.vel.y <= 0 and ps.gravity.y <= 0) or
      (p.pos.y > b.y + b.height + m and p.vel.y >= 0 and ps.gravity.y >= 0))
    if gone:
      dec ps.n
      ps.items[i] = ps.items[ps.n]
    else:
      inc i

proc draw*(ps: ParticleSystem, restore = BlendMode.Alpha) =
  ## Draws the live particles (those overlapping `bounds`, if set). Additive
  ## systems switch the blend mode and afterwards set `restore`: pass
  ## `CustomSeparate` when drawing inside `Canvas.draw`.
  let b = ps.bounds
  let cull = ps.culls
  if ps.additive: beginBlendMode(Additive)
  for i in 0 ..< ps.n:
    let p = ps.items[i]
    let t = p.age.float32 / p.life.float32
    let r = lerp(p.size, p.sizeEnd, t)
    let c = colorLerp(p.color, p.colorEnd, t)
    if r <= 0 or c.a == 0: continue
    if cull and (p.pos.x + r < b.x or p.pos.y + r < b.y or
       p.pos.x - r > b.x + b.width or p.pos.y - r > b.y + b.height): continue
    case ps.shape
    of Dot:
      if r < 1.5: drawRectangle(Rectangle(x: p.pos.x - r, y: p.pos.y - r, width: 2 * r, height: 2 * r), c)
      else: drawCircle(p.pos, r, c)
    of Quad: drawRectangle(Rectangle(x: p.pos.x - r, y: p.pos.y - r, width: 2 * r, height: 2 * r), c)
    of Spark: drawLine(p.pos - p.vel * 3, p.pos, max(1, r), c)
  if ps.additive: beginBlendMode(restore)

# ---------------------------------------------------------------------------
# Shake and fades

func shakeOffset*(tick: int, strength: float32): Vector2 =
  ## Smooth pseudo-random jitter of about ±`strength` px for frame `tick`.
  let t = tick.float32
  Vector2(x: strength * (0.6 * sin(t * 1.31) + 0.4 * sin(t * 3.07 + 1.7)),
          y: strength * (0.6 * sin(t * 1.73 + 0.5) + 0.4 * sin(t * 2.69 + 4.1)))

proc fadeOverlay*(area: Rectangle, amount: float32, color = theme.bg) =
  ## Covers `area` with `color` at opacity `amount` (0 = invisible, 1 = solid).
  if amount > 0: drawRectangle(area, fade(color, clamp(amount, 0, 1)))

proc fadeInOut*(area: Rectangle, frame: int, total = 0, frames = 30, color = theme.bg) =
  ## Fades in over the first `frames` frames and, when `total` > 0, out over
  ## the last `frames` before frame `total`. Draw it last.
  var a = 1 - window(frame, 0, frames, smoothstep)
  if total > 0: a = max(a, window(frame, total - frames, frames, smoothstep))
  fadeOverlay(area, a, color)

# ---------------------------------------------------------------------------
# Effects container

proc initEffects*(capacity = 4096, bounds = Rectangle(), gravity = Vector2(), drag = 0.02'f32,
                  shape = Dot, additive = false): Effects =
  ## Effects with a particle pool configured as in `initParticles`.
  Effects(particles: initParticles(capacity, bounds, gravity, drag, shape, additive))

proc pulse*(fx: var Effects, pos: Vector2, maxRadius: float32, frames: int, color: Color,
            shape = Ring, width = 3'f32) =
  ## An outline that grows from `pos` to `maxRadius` (ease-out) and fades over `frames`.
  fx.pulses.add Pulse(pos: pos, radius: maxRadius, width: width, frames: max(1, frames).int32,
                      color: color, shape: shape)

func offsetStrength(fx: Effects): float32 =
  ## Current shake amplitude (quadratic decay).
  if fx.shakeLeft <= 0 or fx.shakeFrames <= 0: return 0
  let k = fx.shakeLeft.float32 / fx.shakeFrames.float32
  fx.shakeStrength * k * k

proc shake*(fx: var Effects, strength: float32, frames: int) =
  ## Starts a screen shake decaying from `strength` px to 0 over `frames`
  ## (a running shake that is currently stronger is kept).
  if strength >= fx.offsetStrength:
    (fx.shakeStrength, fx.shakeLeft, fx.shakeFrames) = (strength, frames, frames)

proc offset*(fx: Effects): Vector2 =
  ## Current shake offset; add it to positions or use `camera`.
  if fx.shakeLeft > 0: result = shakeOffset(fx.tick, fx.offsetStrength)

proc camera*(fx: Effects): Camera2D =
  ## A Camera2D applying the shake offset, for beginMode2D.
  Camera2D(offset: fx.offset, zoom: 1)

func active*(fx: Effects): bool =
  ## Anything still animating?
  fx.particles.len > 0 or fx.pulses.len > 0 or fx.shakeLeft > 0

proc update*(fx: var Effects) =
  ## Advances particles, pulses and shake by one frame.
  inc fx.tick
  if fx.shakeLeft > 0: dec fx.shakeLeft
  fx.particles.update()
  var j = 0
  for i in 0 ..< fx.pulses.len:
    inc fx.pulses[i].age
    if fx.pulses[i].age < fx.pulses[i].frames:
      fx.pulses[j] = fx.pulses[i]
      inc j
  fx.pulses.setLen(j)

proc draw*(fx: Effects, restore = BlendMode.Alpha) =
  ## Draws pulses, then particles (`restore` as for `ParticleSystem.draw`).
  for p in fx.pulses:
    let t = p.age.float32 / p.frames.float32
    let r = p.radius * (1 - (1 - t) * (1 - t))
    let w = max(1, p.width * (1 - 0.5 * t))
    let c = fade(p.color, (1 - t) * p.color.a.float32 / 255)
    case p.shape
    of Ring: drawRing(p.pos, max(0, r - w), r, 0, 360, 48, c)
    of Diamond: drawPolyLines(p.pos, 4, r, 0, w, c)
    of Box: drawPolyLines(p.pos, 4, r, 45, w, c)
  fx.particles.draw(restore)
