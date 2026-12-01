## Overlay widgets in scene coordinates, drawn with the embedded font:
## a stacking stat panel (`Hud` / `hud` template), panels, progress bars,
## legends, 3D labels, title cards and answer checks. Under a pixel look they
## draw into the UI layer with the pixel font, and grow to fit it.

import std/[strutils, math]
import raylib, viewer, palette, anim

type Hud* = object
  ## Label/value lines stacked in a corner over a translucent panel.
  corner*: Anchor
  size*: int32 = 22         ## font size
  pad*: float32 = 12        ## inside the panel
  margin*: float32 = 16     ## from the scene edge
  backdrop*: Color = theme.panel
  outline*: Color = theme.wall
  minWidth*: float32        ## content width floor; grows to the widest frame
                            ## so far, so a retained Hud never jitters
  title*: string
  lines: seq[(string, string, Color)]

func initHud*(corner = TopLeft, size = 22'i32, title = "", minWidth = 0'f32): Hud =
  ## An empty panel for `corner` (`v.hud(...)` makes and draws one for you).
  Hud(corner: corner, size: size, title: title, minWidth: minWidth)

func fmtValue[T](x: T): string =
  when T is SomeFloat: formatFloat(x.float, ffDecimal, 2)
  elif T is string: x
  else: $x

proc stat*[T](h: var Hud, label: string, value: T, color = theme.text) =
  ## Adds a `label  value` line; floats get 2 decimals.
  h.lines.add (label, fmtValue(value), color)

proc line*(h: var Hud, text: string, color = theme.text) =
  ## A full-width line without a value column.
  h.lines.add ("", text, color)

proc check*[T](h: var Hud, label: string, got, expected: T): bool {.discardable.} =
  ## `label  got ✓` in green, or `got ✗ (expected)` in red.
  result = got == expected
  if result: h.lines.add (label, fmtValue(got) & " ✓", theme.ok)
  else: h.lines.add (label, fmtValue(got) & " ✗ (" & fmtValue(expected) & ")", theme.bad)

proc cornerPos(v: Vis, corner: Anchor, margin: float32): Vector2 =
  let fx = case corner
    of TopLeft, Left, BottomLeft: 0'f32
    of Top, Center, Bottom: 0.5
    else: 1
  let fy = case corner
    of TopLeft, Top, TopRight: 0'f32
    of Left, Center, Right: 0.5
    else: 1
  Vector2(x: margin + fx * (v.width - 2 * margin), y: margin + fy * (v.height - 2 * margin))

proc drawImpl(h: var Hud, v: Vis) =
  let ts = lineSize(h.size)
  let lh = snapUi(ts * 1.25)
  var lw, vw = 0'f32
  for (l, val, _) in h.lines:
    if l.len > 0:
      lw = max(lw, measure(l, h.size).x)
      vw = max(vw, measure(val, h.size).x)
  let gap = if lw > 0: ts else: 0
  var w = lw + gap + vw
  for (l, val, _) in h.lines:
    if l.len == 0: w = max(w, measure(val, h.size).x)
  if h.title.len > 0: w = max(w, measure(h.title, h.size).x)
  w = max(w, h.minWidth)
  h.minWidth = w
  let rows = h.lines.len + ord(h.title.len > 0)
  let pad = snapUi(h.pad)
  let size = Vector2(x: w + 2 * pad, y: rows.float32 * lh + 2 * pad - (lh - ts))
  let p = anchored(v.cornerPos(h.corner, h.margin), size, h.corner)
  let rect = Rectangle(x: snapUi(p.x), y: snapUi(p.y), width: size.x, height: size.y)
  drawRectangleRounded(rect, 0.12, 8, h.backdrop)
  drawRectangleRoundedLines(rect, 0.12, 8, max(1.5, uiPx()), h.outline)
  var y = rect.y + pad
  let x = rect.x + pad
  if h.title.len > 0:
    text(h.title, Vector2(x: x, y: y), h.size, theme.gold)
    y += lh
  for (l, val, c) in h.lines:
    if l.len == 0: text(val, Vector2(x: x, y: y), h.size, c)
    else:
      text(l, Vector2(x: x, y: y), h.size, theme.dim)
      text(val, Vector2(x: x + w, y: y), h.size, c, TopRight)
    y += lh
  h.lines.setLen(0)

proc draw*(h: var Hud, v: Vis) =
  ## Draws the panel and clears the lines for the next frame. Right and
  ## centre corners jitter as values change width: keep the Hud in the
  ## State (it grows `minWidth`) or set `minWidth`.
  if h.lines.len == 0 and h.title.len == 0: return
  overlay: h.drawImpl(v)

template hud*(v: Vis, corner: Anchor, width: untyped, body: untyped) =
  ## Immediate panel: `body` adds lines to the injected `h`, drawn at the end.
  ## A content `width` wide enough for the values keeps right-hand panels still.
  ##
  ##   v.hud(TopRight, 300):
  ##     h.stat("steps", s.steps)
  ##     h.check("part 1", s.p1, part1(s.data))
  # (`width` is untyped so that the 3-argument form below never gets its block
  # type-checked against this overload first, before `h` exists)
  block:
    var h {.inject.} = initHud(corner, minWidth = float32(width))
    body
    h.draw(v)

template hud*(v: Vis, corner: Anchor, body: untyped) =
  ## `v.hud(corner): ...` – the panel sizes itself to its content.
  v.hud(corner, 0, body)

# ---------------------------------------------------------------------------
# Widgets

proc panel*(rect: Rectangle, title = "", color = theme.dim, size = 20'i32, backdrop = theme.panel) =
  ## Translucent box with an outline and an optional title on the top edge.
  ## The backdrop stays in the scene, under whatever is drawn into the panel
  ## next; outline and title go to the UI layer under a pixel look.
  drawRectangleRounded(rect, 0.04, 8, backdrop)
  overlay:
    drawRectangleRoundedLines(rect, 0.04, 8, max(2, uiPx()), color)
    if title.len > 0:
      let t = " " & title & " "
      let m = measure(t, size)
      let p = Vector2(x: snapUi(rect.x + 16), y: snapUi(rect.y - m.y / 2))
      drawRectangle(Rectangle(x: p.x, y: p.y, width: m.x, height: m.y), theme.bg)
      text(t, p, size, color)

proc progressBar*(rect: Rectangle, frac: float32, fg = theme.green, bg = theme.floor,
                  label = "", size = 0'i32) =
  ## Horizontal bar filled to `frac` (clamped); the label (with percentage)
  ## is centred, sized to the bar unless `size` is given.
  let f = clamp01(frac)
  let s = if size > 0: size else: max(10'i32, int32(rect.height * 0.7))
  let t = (if label.len > 0: label & "  " else: "") & $int(floor(f * 100)) & "%"
  let c = Vector2(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
  let o = uiPx()
  overlay:
    drawRectangle(rect, bg)
    drawRectangle(Rectangle(x: rect.x, y: rect.y, width: rect.width * f, height: rect.height), fg)
    drawRectangleLines(rect, o, theme.dim)
    for d in [(-o, 0'f32), (o, 0'f32), (0'f32, -o), (0'f32, o), (o, o)]:  # dark outline, legible on any fill
      text(t, Vector2(x: c.x + d[0], y: c.y + d[1]), s, Color(r: 0, g: 0, b: 0, a: 220), Center)
    text(t, c, s, theme.highlight, Center)

proc legend*(items: openArray[(Color, string)], pos: Vector2, size = 20'i32,
             anchor = TopLeft, backdrop = theme.panel, outline = theme.wall) =
  ## Colour swatches with labels, one per line.
  if items.len == 0: return
  let ts = lineSize(size)
  let lh = snapUi(ts * 1.3)
  let sw = snapUi(ts * 0.8)
  var w = 0'f32
  for (_, s) in items: w = max(w, measure(s, size).x)
  let pad = snapUi(ts * 0.5)
  let box = Vector2(x: sw + pad + w + 2 * pad, y: items.len.float32 * lh + 2 * pad - (lh - ts))
  let a = anchored(pos, box, anchor)
  let p = Vector2(x: snapUi(a.x), y: snapUi(a.y))
  let rect = Rectangle(x: p.x, y: p.y, width: box.x, height: box.y)
  overlay:
    drawRectangleRounded(rect, 0.12, 8, backdrop)
    drawRectangleRoundedLines(rect, 0.12, 8, max(1.5, uiPx()), outline)
    for i, (c, s) in items:
      let y = p.y + pad + i.float32 * lh
      drawRectangle(Rectangle(x: p.x + pad, y: snapUi(y + (ts - sw) / 2), width: sw, height: sw), c)
      text(s, Vector2(x: p.x + 2 * pad + sw, y: y), size, theme.text)

proc label3D*(v: Vis, cam: Camera3D, world: Vector3, s: string, size = 20'i32,
              color = theme.text, anchor = Bottom, outline = theme.bg) =
  ## Text at a 3D point, drawn in 2D (call after endMode3D); hidden behind the
  ## camera. The outline keeps it readable over geometry of a similar colour.
  if dotProduct(world - cam.position, cam.target - cam.position) <= 0: return
  let p = getWorldToScreen(world, cam, v.cfg.width, v.cfg.height)
  overlay:
    if outline.a > 0:
      let d = if pixelMode(): uiPx() else: max(1'f32, size.float32 / 14)
      for (dx, dy) in [(-d, 0'f32), (d, 0'f32), (0'f32, -d), (0'f32, d), (-d, -d), (d, d), (-d, d), (d, -d)]:
        text(s, Vector2(x: p.x + dx, y: p.y + dy), size, outline, anchor)
    text(s, p, size, color, anchor)

proc titleCard*(v: Vis, title: string, subtitle = "", frames = 150, start = 0,
                color = theme.green): bool {.discardable.} =
  ## Centred title over a darkened band, fading in and out over `frames`
  ## from `start`. True while showing.
  let f = v.frame - start
  if f < 0 or f >= frames: return false
  let fadeLen = max(1, min(frames div 4, v.seconds(0.6)))
  let a = min(window(f, 0, fadeLen, easeOutQuad), 1 - window(f, frames - fadeLen, fadeLen, easeInQuad))
  let ts = int32(v.height / 10)
  let ss = int32(v.height / 28)
  let (th, sh) = (lineSize(ts), lineSize(ss))
  let bandH = snapUi(th * 1.6 + (if subtitle.len > 0: sh * 1.6 else: 0))
  let cy = snapUi(v.height / 2)
  let rise = (1 - a) * 12
  let ty = cy - bandH / 2 + th * 0.3 + rise
  overlay:
    drawRectangle(Rectangle(x: 0, y: cy - bandH / 2, width: v.width, height: bandH), withAlpha(theme.bg, 0.85 * a))
    text(title, Vector2(x: v.width / 2, y: ty), ts, withAlpha(color, a), Top)
    if subtitle.len > 0:
      text(subtitle, Vector2(x: v.width / 2, y: ty + th * 1.25), ss, withAlpha(theme.text, a), Top)
  true

proc check*[T](v: Vis, label: string, got, expected: T, corner = BottomLeft): bool {.discardable.} =
  ## Stand-alone answer check (same argument order as `Hud.check`): compares a
  ## vis-computed answer with the solution's and shows it with ✓ / ✗ in a corner.
  var h = initHud(corner, 26)
  result = h.check(label, got, expected)
  h.draw(v)

func elapsed*(frame, fps: int): string =
  ## "mm:ss" for a frame count.
  let s = frame div max(1, fps)
  align($(s div 60), 2, '0') & ":" & align($(s mod 60), 2, '0')

proc elapsed*(v: Vis): string = elapsed(v.frame, v.fps)
  ## Animation time so far as "mm:ss".
