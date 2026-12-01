## Colours: HSV, blending, gradients and colour maps, stable per-id colours and
## the AoC-flavoured `theme`.

import std/[math, tables, hashes]
import raylib, anim

export tables

func hsv*(h: float32, s = 1'f32, v = 1'f32, a = 1'f32): Color =
  ## Hue in degrees (wraps), saturation, value and alpha in 0..1.
  let h = floorMod(h, 360'f32) / 60
  let s = clamp01(s)
  let v = clamp01(v)
  let c = v * s
  let x = c * (1 - abs(floorMod(h, 2'f32) - 1))
  let (r, g, b) = case int(h)
    of 0: (c, x, 0'f32)
    of 1: (x, c, 0'f32)
    of 2: (0'f32, c, x)
    of 3: (0'f32, x, c)
    of 4: (x, 0'f32, c)
    else: (c, 0'f32, x)
  let m = v - c
  template u(f: float32): uint8 = uint8(round(clamp01(f) * 255))
  Color(r: u(r + m), g: u(g + m), b: u(b + m), a: u(a))

func rgb*(hex: uint32, a = 255'u8): Color =
  ## `rgb(0x00cc00)`
  Color(r: uint8(hex shr 16 and 0xff), g: uint8(hex shr 8 and 0xff), b: uint8(hex and 0xff), a: a)

func withAlpha*(c: Color, a: float32): Color =
  ## Same colour with alpha `a` (0..1, clamped).
  Color(r: c.r, g: c.g, b: c.b, a: uint8(round(clamp01(a) * 255)))

func lerpColor*(a, b: Color, t: float32): Color =
  ## Per-channel blend from `a` to `b` (`t` clamped).
  lerp(a, b, t)

func approach*(cur, target: Color, rate: float32): Color =
  ## Moves `rate` (0..1) of the way to `target`; call each frame for smooth fades.
  ## Always makes progress (rate <= 0 freezes it), so it reaches the target.
  if rate <= 0: return cur
  template ch(x, y: uint8): uint8 =
    let d = y.float32 - x.float32
    let s = d * clamp01(rate)
    uint8(x.float32 + (if d == 0: 0'f32 elif abs(s) < 1: sgn(d).float32 else: round(s)))
  Color(r: ch(cur.r, target.r), g: ch(cur.g, target.g), b: ch(cur.b, target.b), a: ch(cur.a, target.a))

func brighten*(c: Color, f: float32): Color = lerp(c, Color(r: 255, g: 255, b: 255, a: c.a), f)
  ## Mix `f` (0..1) of white in.
func darken*(c: Color, f: float32): Color = lerp(c, Color(r: 0, g: 0, b: 0, a: c.a), f)
  ## Mix `f` (0..1) of black in.
func gray*(v: float32, a = 1'f32): Color =
  ## Grey level `v` in 0..1.
  let g = uint8(round(clamp01(v) * 255))
  Color(r: g, g: g, b: g, a: uint8(round(clamp01(a) * 255)))

func gradient*(t: float32, stops: openArray[Color]): Color =
  ## Evenly spaced stops, `t` in 0..1 (clamped).
  if stops.len == 0: return Blank
  if stops.len == 1: return stops[0]
  let x = clamp01(t) * float32(stops.len - 1)
  let i = min(int(x), stops.len - 2)
  lerp(stops[i], stops[i + 1], x - i.float32)

func heat*(t: float32): Color =
  ## Black -> red -> orange -> yellow -> white.
  gradient(t, [rgb(0x000000), rgb(0x800000), rgb(0xff2000), rgb(0xffa000), rgb(0xffff40), rgb(0xffffff)])

func poly(t: float32, c: array[7, array[3, float32]]): Color =
  let t = clamp01(t)
  var v: array[3, float32]
  for k in 0 .. 2:
    var acc = c[6][k]
    for i in countdown(5, 0): acc = acc * t + c[i][k]
    v[k] = clamp01(acc)
  Color(r: uint8(round(v[0] * 255)), g: uint8(round(v[1] * 255)), b: uint8(round(v[2] * 255)), a: 255)

func viridis*(t: float32): Color =
  ## Matplotlib's viridis (polynomial fit): dark purple -> teal -> yellow.
  poly(t, [[0.2777273'f32, 0.0054073, 0.3340998], [0.1050930'f32, 1.4046135, 1.3845902],
           [-0.3308618'f32, 0.2148476, 0.0950952], [-4.6342305'f32, -5.7991010, -19.3324410],
           [6.2282699'f32, 14.1799334, 56.6905526], [4.7763850'f32, -13.7451454, -65.3530326],
           [-5.4354559'f32, 4.6458526, 26.3124352]])

func magma*(t: float32): Color =
  ## Matplotlib's magma (polynomial fit): black -> purple -> orange -> cream.
  poly(t, [[-0.0021365'f32, -0.0007497, -0.0053861], [0.2516605'f32, 0.6775232, 2.4940266],
           [8.3537173'f32, -3.5777195, 0.3144679], [-27.6687331'f32, 14.2647308, -13.6492132],
           [52.1761398'f32, -27.9436061, 12.9441694], [-50.7685254'f32, 29.0465828, 4.2341530],
           [18.6557051'f32, -11.4897735, -5.6019615]])

func idColor*(i: int, s = 0.7'f32, v = 0.95'f32): Color =
  ## Distinct bright colour for id `i` (golden-ratio hue spacing, never black).
  let h = floorMod(i.float * 0.6180339887498949, 1.0) * 360
  hsv(h.float32, (if i mod 2 == 0: s else: s * 0.8), (if i mod 3 == 1: v * 0.88 else: v))

func hashColor*[T](key: T): Color =
  ## Deterministic bright colour for any hashable key (names, positions...).
  let h = uint64(cast[uint](hash(key))) * 0x9E3779B97F4A7C15'u64
  hsv(float32(h shr 40 and 0xffff) / 65536 * 360, 0.55 + float32(h shr 20 and 0xff) / 255 * 0.3,
      0.8 + float32(h shr 8 and 0xff) / 255 * 0.2)

func threshold*(v: float, ladder: openArray[(float, Color)], default: Color): Color =
  ## Colour of the highest step <= `v` in an ascending ladder, `default` below the first:
  ## `threshold(x, [(10.0, Yellow), (100.0, Red)], Green)`.
  result = default
  for (limit, c) in ladder:
    if v >= limit: result = c

type
  Theme* = object
    bg*, panel*, text*, dim*, green*, gold*: Color
    ok*, bad*, accent*, highlight*: Color
    wall*, floor*, start*, goal*, path*, visited*: Color
  CharPalette* = Table[char, Color]

const theme* = Theme(
  bg: rgb(0x0f0f23),          # adventofcode.com background, = WindowCfg default
  panel: rgb(0x1e1e3a, 230),  # HUD backdrop, a shade lighter than bg once composited
  text: rgb(0xcccccc),
  dim: rgb(0x666666),
  green: rgb(0x00cc00),
  gold: rgb(0xffff66),
  ok: rgb(0x00cc00),
  bad: rgb(0xff5555),
  accent: rgb(0x009900),
  highlight: rgb(0xffffff),
  wall: rgb(0x3a3a5c),
  floor: rgb(0x17172f),
  start: rgb(0x00cc00),
  goal: rgb(0xffff66),
  path: rgb(0xff9933),
  visited: rgb(0x2e6b4e))

const mazePalette*: CharPalette = block:
  ## Typical puzzle-grid characters: walls, floor, S/E, robot, boxes, arrows,
  ## water, pipes, plus digits shading from dim to bright. `drawMap`'s default.
  const box = rgb(0xc08040)
  const arrow = rgb(0x66ccff)
  const pipe = rgb(0x8888aa)
  var t = {'#': theme.wall, '.': theme.floor, ' ': Blank, 'S': theme.start, 'E': theme.goal,
           '@': RayWhite, 'O': box, '[': box, ']': box, '^': arrow, '>': arrow, 'v': arrow,
           '<': arrow, 'X': theme.bad, '~': rgb(0x3366cc), '|': pipe, '-': pipe, '+': pipe,
           '*': theme.gold}.toTable
  for d in 0 .. 9: t[char(ord('0') + d)] = gradient(d / 9, [theme.dim, theme.green, theme.gold])
  t
