## Offscreen render target with real MSAA.
##
## raylib render textures are never multisampled, and drawing straight to the
## window ties output resolution to window size and HiDPI scale (the root of the
## `-s WxH` scale hacks in earlier years). Instead every frame is drawn into a
## multisampled framebuffer of the exact configured size, resolved into a plain
## RenderTexture which is then shown (letterboxed) in the window and read back
## for recording. The GL calls raylib's rlgl doesn't wrap are taken from the
## glad loader that raylib already links in.

import raylib, rlgl

{.emit: """/*INCLUDESECTION*/
typedef void (*aoc_PFNGLGENRB)(int, unsigned int*);
typedef void (*aoc_PFNGLDELRB)(int, const unsigned int*);
typedef void (*aoc_PFNGLBINDRB)(unsigned int, unsigned int);
typedef void (*aoc_PFNGLRBMS)(unsigned int, int, unsigned int, int, int);
typedef void (*aoc_PFNGLFBRB)(unsigned int, unsigned int, unsigned int, unsigned int);
typedef void (*aoc_PFNGLREADPIX)(int, int, int, int, unsigned int, unsigned int, void*);
typedef void (*aoc_PFNGLPIXST)(unsigned int, int);
typedef void (*aoc_PFNGLCLEAR)(unsigned int);
typedef void (*aoc_PFNGLGETINT)(unsigned int, int*);
extern aoc_PFNGLGENRB glad_glGenRenderbuffers;
extern aoc_PFNGLDELRB glad_glDeleteRenderbuffers;
extern aoc_PFNGLBINDRB glad_glBindRenderbuffer;
extern aoc_PFNGLRBMS glad_glRenderbufferStorageMultisample;
extern aoc_PFNGLFBRB glad_glFramebufferRenderbuffer;
extern aoc_PFNGLREADPIX glad_glReadPixels;
extern aoc_PFNGLPIXST glad_glPixelStorei;
extern aoc_PFNGLCLEAR glad_glClear;
extern aoc_PFNGLGETINT glad_glGetIntegerv;
""".}

var
  glGenRenderbuffers {.importc: "glad_glGenRenderbuffers", nodecl.}: proc(n: int32, ids: ptr uint32) {.cdecl, raises: [], gcsafe.}
  glDeleteRenderbuffers {.importc: "glad_glDeleteRenderbuffers", nodecl.}: proc(n: int32, ids: ptr uint32) {.cdecl, raises: [], gcsafe.}
  glBindRenderbuffer {.importc: "glad_glBindRenderbuffer", nodecl.}: proc(target, id: uint32) {.cdecl, raises: [], gcsafe.}
  glRenderbufferStorageMultisample {.importc: "glad_glRenderbufferStorageMultisample", nodecl.}:
    proc(target: uint32, samples: int32, fmt: uint32, w, h: int32) {.cdecl, raises: [], gcsafe.}
  glFramebufferRenderbuffer {.importc: "glad_glFramebufferRenderbuffer", nodecl.}:
    proc(target, attach, rbtarget, rb: uint32) {.cdecl, raises: [], gcsafe.}
  glReadPixels {.importc: "glad_glReadPixels", nodecl.}:
    proc(x, y, w, h: int32, fmt, typ: uint32, data: pointer) {.cdecl, raises: [], gcsafe.}
  glPixelStorei {.importc: "glad_glPixelStorei", nodecl.}: proc(pname: uint32, param: int32) {.cdecl, raises: [], gcsafe.}
  glClear {.importc: "glad_glClear", nodecl.}: proc(mask: uint32) {.cdecl, raises: [], gcsafe.}
  glGetIntegerv {.importc: "glad_glGetIntegerv", nodecl.}: proc(pname: uint32, data: ptr int32) {.cdecl, raises: [], gcsafe.}

const
  GL_RENDERBUFFER = 0x8D41'u32
  GL_FRAMEBUFFER = 0x8D40'u32
  GL_RGBA8 = 0x8058'u32
  GL_DEPTH24_STENCIL8 = 0x88F0'u32
  GL_COLOR_ATTACHMENT0 = 0x8CE0'u32
  GL_DEPTH_STENCIL_ATTACHMENT = 0x821A'u32
  GL_RGBA = 0x1908'u32
  GL_UNSIGNED_BYTE = 0x1401'u32
  GL_PACK_ALIGNMENT = 0x0D05'u32
  GL_COLOR_BUFFER_BIT = 0x4000'i32
  GL_DEPTH_BUFFER_BIT = 0x0100'u32
  GL_MAX_SAMPLES = 0x8D57'u32

type
  # Layout-compatible views of raylib's structs, so we can hand our MSAA
  # framebuffer to BeginTextureMode without naylib's destructor owning it.
  RawTexture {.importc: "Texture2D", header: "raylib.h", bycopy.} = object
    id: uint32
    width, height, mipmaps, format: int32
  RawRenderTexture {.importc: "RenderTexture2D", header: "raylib.h", bycopy.} = object
    id: uint32
    texture, depth: RawTexture

proc beginRawTextureMode(t: RawRenderTexture) {.importc: "BeginTextureMode", header: "raylib.h".}

type Target* = object
  ## Multisampled draw target + resolved texture of the same size.
  width*, height*: int32
  samples*: int32           ## 0 when MSAA isn't available (draws go to `resolved` directly)
  fbo: uint32
  rbs: array[2, uint32]
  resolved*: RenderTexture2D

proc `=destroy`(t: Target) =
  if t.fbo != 0:
    unloadFramebuffer(t.fbo)  # also deletes the depth renderbuffer it finds attached
    glDeleteRenderbuffers(1, t.rbs[0].addr)
  `=destroy`(t.resolved)

proc `=copy`(dest: var Target, src: Target) {.error.}

proc initTarget*(width, height: int32, samples: int32 = 4): Target =
  ## An offscreen width x height target with `samples` x MSAA (0 = none).
  result.width = width
  result.height = height
  result.resolved = loadRenderTexture(width, height)
  setTextureFilter(result.resolved.texture, Bilinear)
  var maxSamples: int32
  glGetIntegerv(GL_MAX_SAMPLES, maxSamples.addr)
  let samples = min(samples, maxSamples)
  if samples <= 1: return
  let fbo = loadFramebuffer()
  glGenRenderbuffers(2, result.rbs[0].addr)
  glBindRenderbuffer(GL_RENDERBUFFER, result.rbs[0])
  glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_RGBA8, width, height)
  glBindRenderbuffer(GL_RENDERBUFFER, result.rbs[1])
  glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH24_STENCIL8, width, height)
  glBindRenderbuffer(GL_RENDERBUFFER, 0)
  enableFramebuffer(fbo)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, result.rbs[0])
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, result.rbs[1])
  let ok = framebufferComplete(fbo)
  disableFramebuffer()
  if ok:
    result.fbo = fbo
    result.samples = samples
  else:
    traceLog(Warning, "MSAA framebuffer incomplete, rendering without anti-aliasing")
    unloadFramebuffer(fbo)
    glDeleteRenderbuffers(2, result.rbs[0].addr)

proc beginTarget*(t: Target) =
  ## Like beginTextureMode: subsequent drawing goes to the target.
  if t.fbo != 0:
    beginRawTextureMode(RawRenderTexture(id: t.fbo,
      texture: RawTexture(width: t.width, height: t.height), depth: RawTexture(width: t.width, height: t.height)))
  else:
    beginTextureMode(t.resolved)

proc drawFbo*(t: Target): uint32 =
  ## The framebuffer drawing goes to between beginTarget and endTarget.
  if t.fbo != 0: t.fbo else: t.resolved.id

proc endTarget*(t: Target) =
  ## Ends drawing and resolves the multisampled buffer into `resolved`.
  endTextureMode()
  if t.fbo != 0:
    bindFramebuffer(ReadFramebuffer, t.fbo)
    bindFramebuffer(DrawFramebuffer, t.resolved.id)
    blitFramebuffer(0, 0, t.width, t.height, 0, 0, t.width, t.height, GL_COLOR_BUFFER_BIT)
    disableFramebuffer()

proc readPixels*(rt: RenderTexture2D, dest: var seq[byte]) =
  ## RGBA8 pixels of a render texture, bottom row first (GL order; feed ffmpeg
  ## `-vf vflip`).
  let w = rt.texture.width
  let h = rt.texture.height
  dest.setLen(w.int * h.int * 4)
  enableFramebuffer(rt.id)
  glPixelStorei(GL_PACK_ALIGNMENT, 1)
  glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, dest[0].addr)
  disableFramebuffer()

proc readPixels*(t: Target, dest: var seq[byte]) =
  ## The resolved frame as RGBA bytes, top row first.
  t.resolved.readPixels(dest)

proc destRect*(t: Target, screenW, screenH: float32): Rectangle =
  ## Largest rectangle with the target's aspect ratio centred in the screen.
  let scale = min(screenW / t.width.float32, screenH / t.height.float32)
  let w = t.width.float32 * scale
  let h = t.height.float32 * scale
  Rectangle(x: (screenW - w) / 2, y: (screenH - h) / 2, width: w, height: h)

proc clearDepth*() =
  ## Clears only the depth buffer of the current target (for scenes that keep
  ## their colour between frames but still draw 3D).
  drawRenderBatchActive()
  glClear(GL_DEPTH_BUFFER_BIT)

proc present*(t: Target, rt: RenderTexture2D, screenW, screenH: float32) =
  ## Draws `rt` (the resolved scene, or a post-processed copy of it)
  ## letterboxed into the current (window) framebuffer. Blending is off:
  ## translucent drawing leaves the scene's alpha below 255 (raylib blends alpha
  ## like colour), which must not show through.
  let src = Rectangle(x: 0, y: 0, width: t.width.float32, height: -t.height.float32)
  drawRenderBatchActive()
  disableColorBlend()
  drawTexture(rt.texture, src, t.destRect(screenW, screenH), Vector2(), 0, White)
  drawRenderBatchActive()
  enableColorBlend()

proc present*(t: Target, screenW, screenH: float32) =
  ## Draws the resolved frame letterboxed into a screenW x screenH window.
  t.present(t.resolved, screenW, screenH)

proc saveScreenshot*(rt: RenderTexture2D, path: string): bool =
  ## PNG of a render texture (opaque, like the video).
  var img = loadImageFromTexture(rt.texture)
  imageFlipVertical(img)
  imageFormat(img, UncompressedR8g8b8)
  exportImage(img, path)

proc saveScreenshot*(t: Target, path: string): bool =
  ## Saves the resolved frame as PNG.
  t.resolved.saveScreenshot(path)
