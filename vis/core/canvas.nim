## Persistent drawing surfaces.
##
## * `Canvas`: a render texture you keep drawing into across frames (trails,
##   plots, accumulated paths) and blit into the scene, so history never has
##   to be redrawn. Its contents are kept premultiplied, which makes
##   semi-transparent strokes on a transparent canvas composite correctly
##   (raylib's default blending would darken their edges). No MSAA.
## * `PixelPlot`: a CPU pixel buffer + texture for dense per-pixel/per-cell
##   plots (10^5-10^6 cells); one texture upload per frame, drawn
##   nearest-neighbour.

import raylib, rlgl, viewer

# ---------------------------------------------------------------------------
# Canvas

type Canvas* = object
  rt*: RenderTexture2D

func width*(c: Canvas): int32 {.inline.} = c.rt.texture.width
func height*(c: Canvas): int32 {.inline.} = c.rt.texture.height
func rect*(c: Canvas): Rectangle = Rectangle(width: c.width.float32, height: c.height.float32)
  ## (0, 0, width, height)

func premultiplied(c: Color): Color =
  Color(r: uint8(c.r.int * c.a.int div 255), g: uint8(c.g.int * c.a.int div 255),
        b: uint8(c.b.int * c.a.int div 255), a: c.a)

proc clear*(c: Canvas, color = Blank) =
  ## Fills the whole canvas. Not inside `draw` (use clearBackground there).
  withTexture(c.rt): clearBackground(premultiplied(color))

proc newCanvas*(width, height: int, clear = Blank): Canvas =
  ## A canvas of the given size, cleared to `clear`.
  result.rt = loadRenderTexture(width.int32, height.int32)
  setTextureFilter(result.rt.texture, Bilinear)
  result.clear(clear)

proc newCanvas*(v: Vis, clear = Blank): Canvas =
  ## A canvas the size of the scene.
  newCanvas(v.cfg.width, v.cfg.height, clear)

template draw*(c: Canvas, body: untyped) =
  ## Draws `body` into the canvas (canvas pixel coordinates), then returns to
  ## the scene. Don't use inside beginMode2D/3D. raylib has no blend-mode
  ## stack: this leaves plain alpha blending on, and a beginBlendMode /
  ## endBlendMode inside `body` ends the premultiplied mode for the rest of it.
  withTexture(c.rt):
    setBlendFactorsSeparate(BlendFactor.SrcAlpha, BlendFactor.OneMinusSrcAlpha,
                            BlendFactor.One, BlendFactor.OneMinusSrcAlpha, FuncAdd, FuncAdd)
    beginBlendMode(CustomSeparate)
    body
    endBlendMode()

proc blit*(c: Canvas, dst: Rectangle, tint = White, restore = BlendMode.Alpha) =
  ## Draws the canvas stretched into `dst` (the y-flip is handled here).
  ## Afterwards the blend mode is `restore`: pass yours when blitting inside a
  ## beginBlendMode block (raylib has no blend-mode stack).
  let src = Rectangle(x: 0, y: 0, width: c.width.float32, height: -c.height.float32)
  beginBlendMode(AlphaPremultiply)
  drawTexture(c.rt.texture, src, dst, Vector2(), 0, premultiplied(tint))
  beginBlendMode(restore)

proc blit*(c: Canvas, pos = Vector2(), tint = White, restore = BlendMode.Alpha) =
  ## Draws the canvas at its own size with its top-left at `pos`.
  c.blit(Rectangle(x: pos.x, y: pos.y, width: c.width.float32, height: c.height.float32), tint, restore)

# ---------------------------------------------------------------------------
# PixelPlot

type PixelPlot* = object
  ## `w` x `h` pixels you set on the CPU; uploaded once per frame when changed.
  w*, h*: int
  pixels*: seq[Color]     ## row-major; mark `dirty` if you write it directly
  dirty*: bool
  tex: Texture2D

proc newPixelPlot*(w, h: int, clear = Blank): PixelPlot =
  ## A w x h plot filled with `clear`.
  result = PixelPlot(w: w, h: h, pixels: newSeq[Color](w * h))
  for c in result.pixels.mitems: c = clear
  result.tex = loadTextureFromData(result.pixels, w.int32, h.int32)
  setTextureFilter(result.tex, Point)

func contains*(p: PixelPlot, x, y: int): bool {.inline.} = x >= 0 and y >= 0 and x < p.w and y < p.h
func `[]`*(p: PixelPlot, x, y: int): Color {.inline.} = p.pixels[y * p.w + x]

proc `[]=`*(p: var PixelPlot, x, y: int, c: Color) {.inline.} =
  p.pixels[y * p.w + x] = c
  p.dirty = true

proc `[]=`*(p: var PixelPlot, pos: tuple[x, y: int], c: Color) {.inline.} = p[pos.x, pos.y] = c

proc fill*(p: var PixelPlot, c: Color) =
  for px in p.pixels.mitems: px = c
  p.dirty = true

proc flush*(p: var PixelPlot) =
  ## Uploads the pixels if anything changed (`draw` calls this).
  if p.dirty:
    updateTexture(p.tex, p.pixels)
    p.dirty = false

proc draw*(p: var PixelPlot, dst: Rectangle, tint = White) =
  ## Draws the plot scaled into `dst`, nearest-neighbour.
  p.flush()
  drawTexture(p.tex, Rectangle(width: p.w.float32, height: p.h.float32), dst, Vector2(), 0, tint)
