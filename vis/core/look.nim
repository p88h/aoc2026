## Retro looks and screens: one post-processing pass over the finished frame.
##
## * A **look** (`WindowCfg(look: Look.C64)`, `look=c64`, the V key): pixelation,
##   reduced colour depth or a fixed palette with ordered dithering, an LCD grid.
##   Under a pixel look, text, the console and the hud widgets switch to the
##   Unscii pixel font and draw into a UI layer at the look's resolution, which
##   is composited after dithering in palette colours (see `overlay` in
##   asciiray.nim) – so they stay crisp and readable, only bigger.
## * A **screen** (`WindowCfg(screen: Screen.CRT)`, `screen=crt`, the T key) on
##   top of any look: `CRT` is soft (gentle curve, faint scanlines, glow), `TV`
##   the full 80s set (strong scanlines, aperture grille, bulge, fringes, noise).
##
## Both apply to what's shown, recorded and screenshotted. Presets are tweakable,
## read every frame: `looks[Look.C64].dither = 0.2`, `screens[Screen.CRT].bloom = 0.5`.

import std/math
import raylib, rlgl, palette

type
  Look* {.pure.} = enum
    Modern, Pixel, GameBoy, C64, CGA, EGA, NES, Pico8, AtariST, Amiga

  Screen* {.pure.} = enum
    Flat, CRT, TV

  LookInfo* = object
    name*: string
    pixel*: float32 = 1       ## block size in scene px (1 = off); > 1 also switches text to the pixel font
    colorBits*: int           ## bits per channel (0 = off): 3 = 512 colours (ST), 4 = 4096 (Amiga)
    palette*: seq[Color]      ## fixed palette, up to 64 entries (empty = off)
    byLuma*: bool             ## palette is a dark→light ramp: map by brightness (Game Boy)
    black*: float32           ## black point: input darker than this becomes black
    gamma*: float32 = 1       ## < 1 lifts the darks
    dither*: float32          ## ordered (Bayer 4x4) dither 0..1 between the two nearest colours
    grid*: float32            ## LCD pixel grid darkness 0..1
    res*: tuple[w, h: int]    ## native screen in look pixels (0 = the whole frame): a layout hint for
                              ## visualisations made for the look (`lookArea`), nothing is clipped.

  ScreenInfo* = object
    name*: string
    scanlines*: float32       ## darkness between scanlines 0..1
    lineHeight*: float32      ## scanline pitch in px; 0 = the look's pixel (at least 3)
    mask*: float32            ## aperture grille strength 0..1
    curvature*: float32       ## screen bulge, ~0.3-1.5
    vignette*: float32
    aberration*: float32      ## colour fringes at the edges, px
    bloom*: float32           ## glow around bright areas
    noise*: float32
    brightness*: float32 = 1  ## compensates scanlines and masks

func hexes(xs: openArray[int]): seq[Color] =
  for x in xs: result.add rgb(x.uint32)

const
  gameBoyPalette* = hexes([0x0f380f, 0x306230, 0x8bac0f, 0x9bbc0f])
  c64Palette* = hexes([0x000000, 0xffffff, 0x68372b, 0x70a4b2, 0x6f3d86, 0x588d43, 0x352879, 0xb8c76f,
                       0x6f4f25, 0x433900, 0x9a6759, 0x444444, 0x6c6c6c, 0x9ad284, 0x6c5eb5, 0x959595])
  cgaPalette* = hexes([0x000000, 0x55ffff, 0xff55ff, 0xffffff])  # mode 4, palette 1, high intensity
  egaPalette* = hexes([0x000000, 0x0000aa, 0x00aa00, 0x00aaaa, 0xaa0000, 0xaa00aa, 0xaa5500, 0xaaaaaa,
                       0x555555, 0x5555ff, 0x55ff55, 0x55ffff, 0xff5555, 0xff55ff, 0xffff55, 0xffffff])
  ega64Palette* = (func(): seq[Color] =
    ## all 64 colours an EGA could pick its 16 from: 2 bits per channel
    for r in 0 .. 3:
      for g in 0 .. 3:
        for b in 0 .. 3: result.add Color(r: uint8(r * 0x55), g: uint8(g * 0x55), b: uint8(b * 0x55), a: 255))()
  pico8Palette* = hexes([0x000000, 0x1d2b53, 0x7e2553, 0x008751, 0xab5236, 0x5f574f, 0xc2c3c7, 0xfff1e8,
                         0xff004d, 0xffa300, 0xffec27, 0x00e436, 0x29adff, 0x83769c, 0xff77a8, 0xffccaa])
  nesPalette* = hexes([  # the common 2C02 palette, unique entries
    0x7c7c7c, 0x0000fc, 0x0000bc, 0x4428bc, 0x940084, 0xa80020, 0xa81000, 0x881400, 0x503000, 0x007800,
    0x006800, 0x005800, 0x004058, 0x000000, 0xbcbcbc, 0x0078f8, 0x0058f8, 0x6844fc, 0xd800cc, 0xe40058,
    0xf83800, 0xe45c10, 0xac7c00, 0x00b800, 0x00a800, 0x00a844, 0x008888, 0xf8f8f8, 0x3cbcfc, 0x6888fc,
    0x9878f8, 0xf878f8, 0xf85898, 0xf87858, 0xfca044, 0xf8b800, 0xb8f818, 0x58d854, 0x58f898, 0x00e8d8,
    0x787878, 0xfcfcfc, 0xa4e4fc, 0xb8b8f8, 0xd8b8f8, 0xf8b8f8, 0xf8a4c0, 0xf0d0b0, 0xfce0a8, 0xf8d878,
    0xd8f878, 0xb8f8b8, 0xb8f8d8, 0x00fcfc, 0xf8d8f8])

var looks*: array[Look, LookInfo] = [
  LookInfo(name: "modern"),
  LookInfo(name: "pixel art", pixel: 4),
  LookInfo(name: "Game Boy", pixel: 6, palette: gameBoyPalette, byLuma: true, black: 0.11, gamma: 0.55,
           dither: 0.2, grid: 0.15),
  LookInfo(name: "C64", pixel: 5, palette: c64Palette, dither: 0.4),
  LookInfo(name: "CGA", pixel: 5, palette: cgaPalette, black: 0.06, dither: 0.4),
  LookInfo(name: "EGA", pixel: 3, palette: egaPalette, black: 0.06, dither: 0.5),
  LookInfo(name: "NES", pixel: 4, palette: nesPalette, dither: 0.4),
  LookInfo(name: "PICO-8", pixel: 8, palette: pico8Palette, black: 0.06, res: (192, 128)),
  LookInfo(name: "Atari ST", pixel: 5, colorBits: 3, black: 0.06, dither: 0.25),
  LookInfo(name: "Amiga", pixel: 4, colorBits: 4, dither: 0.5)]

var screens*: array[Screen, ScreenInfo] = [
  ScreenInfo(name: "flat"),
  ScreenInfo(name: "CRT", scanlines: 0.12, curvature: 0.35, vignette: 0.3, aberration: 0.6, bloom: 0.35,
             noise: 0.01, brightness: 1.06),
  ScreenInfo(name: "TV", scanlines: 0.35, lineHeight: 3, mask: 0.2, curvature: 1, vignette: 0.45,
             aberration: 1.5, bloom: 0.15, noise: 0.025, brightness: 1.25)]

proc pixelOf*(look: Look): float32 =
  ## The look's block size, or 0 if it doesn't pixelate (text stays as is).
  if looks[look].pixel > 1: looks[look].pixel.round else: 0

proc lookArea*(look: Look, width, height: float32): Rectangle =
  ## Where a visualisation made for a look with a native resolution (`res`,
  ## PICO-8's 192x128) should draw: centred, on the look's pixel grid; the
  ## whole frame otherwise. The rest of the frame is still shown.
  let li = looks[look]
  let pixel = pixelOf(look)
  if li.res.w <= 0 or pixel <= 0: return Rectangle(x: 0, y: 0, width: width, height: height)
  let (cols, rows) = (floor(width / pixel), floor(height / pixel))
  let (w, h) = (min(li.res.w.float32, cols), min(li.res.h.float32, rows))
  Rectangle(x: floor((cols - w) / 2) * pixel, y: floor((rows - h) / 2) * pixel, width: w * pixel,
            height: h * pixel)

const shaderSrc = staticRead("../../resources/shaders/look.fs")

const uniforms = ["size", "pixel", "levels", "palN", "pal", "byLuma", "black", "gamma", "dither", "grid",
                  "scan", "lineH", "mask", "curve", "vignette", "aberr", "bloom", "noise", "bright", "frame",
                  "uiTex", "useUi", "uiSize"]

type Post* = object
  ## The look/screen pass: its shader, the UI layer and the output texture.
  shader: Shader
  rt*: RenderTexture2D      ## output, scene-sized
  ui: RenderTexture2D       ## UI layer at the look's resolution (premultiplied alpha)
  uiPixel: float32          ## block size the UI layer was made for
  projection: Matrix        ## saved while drawing into the UI layer
  locs: array[uniforms.len, ShaderLocation]

proc initPost*(width, height: int32): Post =
  ## Shaders and buffers for looks and screens at the scene size (the viewer makes this).
  result.shader = loadShaderFromMemory("", shaderSrc)
  result.rt = loadRenderTexture(width, height)
  setTextureFilter(result.rt.texture, Bilinear)
  for i, u in uniforms: result.locs[i] = getShaderLocation(result.shader, u)

proc prepareUi*(p: var Post, pixel: float32) =
  ## Makes the UI layer match a block size (call before drawing into it).
  if p.uiPixel == pixel: return
  p.uiPixel = pixel
  let w = p.rt.texture.width.float32
  let h = p.rt.texture.height.float32
  p.ui = loadRenderTexture(int32(ceil(w / pixel)), int32(ceil(h / pixel)))
  setTextureFilter(p.ui.texture, Point)

proc beginUi*(p: var Post) =
  ## Drawing in scene coordinates now lands in the UI layer, one texel per look
  ## pixel, blended with premultiplied alpha.
  drawRenderBatchActive()
  p.projection = getMatrixProjection()
  enableFramebuffer(p.ui.id)
  viewport(0, 0, p.ui.texture.width, p.ui.texture.height)
  matrixMode(Projection)
  loadIdentity()
  ortho(0, p.ui.texture.width.float * p.uiPixel, p.ui.texture.height.float * p.uiPixel, 0, 0, 1)
  matrixMode(ModelView)
  setBlendFactorsSeparate(SrcAlpha, OneMinusSrcAlpha, BlendFactor.One, OneMinusSrcAlpha, FuncAdd, FuncAdd)
  setBlendMode(CustomSeparate)

proc endUi*(p: var Post, sceneFbo: uint32, width, height: int32) =
  ## Back to the scene (framebuffer `sceneFbo` of `width` x `height`).
  drawRenderBatchActive()
  setBlendMode(BlendMode.Alpha)
  enableFramebuffer(sceneFbo)
  viewport(0, 0, width, height)
  setMatrixProjection(p.projection)

proc clearUi*(p: var Post, sceneFbo: uint32, width, height: int32) =
  ## Empties the UI layer (each frame, before drawing).
  p.beginUi()
  clearBackground(Blank)
  p.endUi(sceneFbo, width, height)

proc apply*(p: var Post, src: Texture2D, look: Look, screen: Screen, frame: int, ui: bool) =
  ## Renders `src` (the resolved scene) plus the UI layer (if `ui`) through the
  ## look and screen into `p.rt`.
  template li: untyped = looks[look]
  template si: untyped = screens[screen]
  template s: untyped = p.shader
  let w = p.rt.texture.width.float32
  let h = p.rt.texture.height.float32
  let pixel = max(1'f32, li.pixel.round)
  setShaderValue(s, p.locs[0], Vector2(x: w, y: h))
  setShaderValue(s, p.locs[1], pixel)
  setShaderValue(s, p.locs[2], (if li.colorBits > 0: float32(1 shl li.colorBits) else: 0'f32))
  let n = min(li.palette.len, 64)
  setShaderValue(s, p.locs[3], n.int32)
  if n > 0:
    var pal = newSeq[Vector3](n)
    for i in 0 ..< n:
      let c = li.palette[i]
      pal[i] = Vector3(x: c.r.float32 / 255, y: c.g.float32 / 255, z: c.b.float32 / 255)
    setShaderValueV(s, p.locs[4], pal)
  setShaderValue(s, p.locs[5], li.byLuma.int32)
  let lineH = if si.lineHeight > 0: si.lineHeight else: max(3'f32, pixel)
  for i, x in [li.black, li.gamma, li.dither, li.grid, si.scanlines, lineH, si.mask, si.curvature, si.vignette,
               si.aberration, si.bloom, si.noise, si.brightness, frame.float32]:
    setShaderValue(s, p.locs[6 + i], x)
  let useUi = ui and p.uiPixel > 0
  setShaderValue(s, p.locs[21], useUi.int32)
  if useUi: setShaderValue(s, p.locs[22], Vector2(x: p.ui.texture.width.float32, y: p.ui.texture.height.float32))
  beginTextureMode(p.rt)
  clearBackground(Black)
  beginShaderMode(s)
  if useUi: setShaderValueTexture(s, p.locs[20], p.ui.texture)  # after the flushes: they unbind it
  drawTexture(src, Rectangle(x: 0, y: 0, width: w, height: -h), Rectangle(x: 0, y: 0, width: w, height: h),
              Vector2(), 0, White)
  endShaderMode()
  endTextureMode()
