## The visualisation runner: owns the window, the frame loop, the offscreen
## scene, recording, audio and the preview controls.
##
## A day's visualisation (vis/visNN.nim) exports
##
##   const window* = WindowCfg(...)           # optional, defaults below
##   proc init*(v: Vis): State                # any type; runs after the window exists
##   proc step*(s: State, v: Vis): bool       # draw frame `v.frame`, true when finished
##
## Each step draws into a fixed-size multisampled target (`window.width` x
## `window.height`, independent of the real window or Retina scale) which is
## then shown letterboxed and, when recording, piped to ffmpeg. The integer
## frame counter is the only clock: use `v.frame` / `v.seconds` and `v.rng`,
## never wall time, so recordings are deterministic. When `step` returns true
## the last frame is held for `window.hold` seconds.
##
## When recording, the hold is followed by up to a second more while sounds
## ring out.
##
## Preview keys (disabled while recording): Space pause, Right/N single step,
## Up/Down speed x2 / /2, R restart, S screenshot, H toggle status bar,
## C next sound chip mode (see chip.nim), V next retro look, T next screen (see look.nim).
## Q/Esc quit, also while recording (the file is then kept as `.partial.mp4`).

import std/[os, strutils, random, monotimes, times, posix]
import raylib, rlgl
import target, recorder, audio, asciiray, look
import common

export raylib, target, audio, asciiray, random, look

type
  WindowCfg* = object
    width*: int32 = 1920
    height*: int32 = 1080
    fps*: int32 = 60
    fontSize*: int32 = 16     ## ASCIIRay cell height in px
    msaa*: int32 = 4          ## samples, 0 to disable
    background*: Color = Color(r: 0x0f, g: 0x0f, b: 0x23, a: 255)  ## AoC navy
    clear*: bool = true       ## false keeps the previous frame's colour (accumulating canvas; depth is still cleared)
    hold*: float = 3.0        ## seconds to keep showing the final frame
    maxSeconds*: float = 0    ## stop after this long (0 = until step returns true)
    title*: string = ""
    seed*: uint32 = 2026
    look*: Look = Look.Modern ## retro look (look.nim); `v.look` changes it later
    screen*: Screen = Screen.Flat ## CRT or TV screen on top (look.nim); `v.screen` changes it later

  Options* = object
    ## Command line switches (see vis/vis.nim).
    record*, fast*, hidden*, sample*, mute*: bool
    frames*: int              ## stop after N frames (0 = no limit)
    shot*: string             ## save the final frame as PNG
    output*: string           ## recording path
    speed*: int = 1
    look*: string             ## overrides WindowCfg.look, e.g. "c64"
    screen*: string           ## overrides WindowCfg.screen, e.g. "crt"

  Vis* = ref object
    cfg*: WindowCfg
    day*: int
    frame*: int               ## index of the frame being drawn, from 0
    finished*: bool           ## step returned true; the final frame is being held
    term*: AsciiRay           ## text console over the whole scene, cursor reset each frame
    audio*: Synth
    rng*: Rand                ## seeded from cfg.seed; use instead of global random
    recording*: bool
    useSample*: bool
    look*: Look               ## retro look of the output (see look.nim)
    screen*: Screen           ## screen effect on top of the look
    scene: Target
    sceneRect: Rectangle      ## where the scene is shown in the window

  StepProc* = proc(v: Vis): bool
  VisEntry* = object
    day*: int
    cfg*: WindowCfg
    start*: proc(v: Vis): StepProc  ## runs init, returns the per-frame closure

# ---------------------------------------------------------------------------
# Helpers for day code

proc width*(v: Vis): float32 {.inline.} = v.cfg.width.float32
proc height*(v: Vis): float32 {.inline.} = v.cfg.height.float32
proc area*(v: Vis): Rectangle = Rectangle(x: 0, y: 0, width: v.width, height: v.height)
proc center*(v: Vis): Vector2 = Vector2(x: v.width / 2, y: v.height / 2)
proc lookArea*(v: Vis): Rectangle = lookArea(v.look, v.width, v.height)
proc fps*(v: Vis): int {.inline.} = v.cfg.fps.int
proc seconds*(v: Vis, s: float): int = int(s * v.cfg.fps.float + 0.5)
  ## Frames in `s` seconds.
proc time*(v: Vis): float32 = v.frame.float32 / v.cfg.fps.float32
  ## Seconds of animation so far (derived from the frame counter).

proc samplePath*(day: int): string =
  ## Where `nimble new` saves the example input (the demo's lives in resources/).
  (if day == 0: "resources" else: "inputs") & "/day" & align($day, 2, '0') & ".sample.txt"

proc input*(v: Vis): string =
  ## The puzzle input – or the sample saved by `nimble new`, when run with `sample`.
  if v.useSample:
    if not fileExists(samplePath(v.day)): raise newException(IOError, "no sample at " & samplePath(v.day))
    readFile(samplePath(v.day))
  else:
    readInput(v.day)

proc mouse*(v: Vis): Vector2 =
  ## Mouse position in scene coordinates (accounts for window scaling).
  let m = getMousePosition()
  let r = v.sceneRect
  if r.width <= 0: return m
  Vector2(x: (m.x - r.x) * v.width / r.width, y: (m.y - r.y) * v.height / r.height)

var activeScene: ptr Target

template withTexture*(rt: RenderTexture2D, body: untyped) =
  ## Draws into another render texture from inside `step`, then returns to the
  ## scene (endTextureMode alone would fall back to the window framebuffer).
  ## Don't use inside beginMode2D/3D. Text drawn here stays in the texture
  ## (no UI layer).
  let ui = (uiBegin, uiEnd)
  uiBegin = nil; uiEnd = nil
  beginTextureMode(rt)
  body
  endTextureMode()
  (uiBegin, uiEnd) = ui
  if activeScene != nil: activeScene[].beginTarget()

# ---------------------------------------------------------------------------
# Main loop

proc fitWindow(cfg: WindowCfg) =
  ## Shrinks the window to fit the monitor (the scene keeps its size).
  let m = getCurrentMonitor()
  let mw = getMonitorWidth(m).float
  let mh = getMonitorHeight(m).float
  if mw <= 0 or mh <= 0: return
  let s = min([1.0, 0.92 * mw / cfg.width.float, 0.85 * mh / cfg.height.float])
  let w = int32(cfg.width.float * s)
  let h = int32(cfg.height.float * s)
  setWindowSize(w, h)
  let mp = getMonitorPosition(m)
  setWindowPosition(int32(mp.x + (mw - w.float) / 2), int32(mp.y + (mh - h.float) / 2))

proc statusLine(v: Vis, paused: bool, speed: int, fpsShown: float, holdLeft: int): string =
  result = "day " & align($v.day, 2, '0') & "  frame " & $v.frame & "  t=" & formatFloat(v.time, ffDecimal, 1) & "s"
  result.add "  " & formatFloat(fpsShown, ffDecimal, 0) & " fps"
  result.add "  sound: " & $v.audio.chip & "  look: " & $v.look & "  screen: " & $v.screen
  if speed != 1: result.add "  x" & $speed
  if paused: result.add "  PAUSED"
  if v.recording: result.add "  ● REC"
  if v.finished: result.add(if holdLeft > 0: "  done (hold " & $holdLeft & ")" else: "  done — R restart, Q quit")

var interrupted = false

proc onSignal(sig: cint) {.noconv.} = interrupted = true

proc parseName[T: enum](s, what: string): T =
  for x in T:
    if cmpIgnoreCase($x, s) == 0: return x
  var names: seq[string]
  for x in T: names.add toLowerAscii($x)
  raise newException(ValueError, "unknown " & what & " '" & s & "' – have " & names.join(", "))

proc parseLook*(s: string): Look =
  ## A look by (case-insensitive) name, e.g. "gameboy", "c64".
  parseName[Look](s, "look")

proc parseScreen*(s: string): Screen =
  ## A screen by (case-insensitive) name: "flat", "crt", "tv".
  parseName[Screen](s, "screen")

proc run*(e: VisEntry, opts: Options): bool {.discardable.} =
  ## Runs a visualisation; false if a recording failed or was cut short.
  var cfg = e.cfg
  if opts.look.len > 0: cfg.look = parseLook(opts.look)
  if opts.screen.len > 0: cfg.screen = parseScreen(opts.screen)
  let flags = if opts.hidden: flags(WindowResizable, WindowHighdpi, WindowHidden)
              else: flags(WindowResizable, WindowHighdpi)
  setTraceLogLevel(Warning)
  setConfigFlags(flags)
  let title = if cfg.title.len > 0: cfg.title else: "Advent of Code 2026 · Day " & $e.day
  # the scene has its own fixed size, so a hidden window can be tiny
  if opts.hidden: initWindow(64, 64, title) else: initWindow(cfg.width, cfg.height, title)
  setExitKey(Escape)
  setControlCHook(proc() {.noconv.} = interrupted = true)
  for sig in [SIGTERM, SIGHUP]: discard signal(sig, onSignal)  # finish recordings on kill / hang-up too
  let batch = opts.hidden or opts.record or opts.frames > 0 or opts.shot.len > 0
  let realtime = not (opts.fast or (opts.hidden and batch))
  setTargetFPS(if realtime: cfg.fps else: 0)
  let liveAudio = realtime and not opts.mute and not opts.hidden

  let v = Vis(cfg: cfg, day: e.day, recording: opts.record, useSample: opts.sample, look: cfg.look, screen: cfg.screen,
              audio: newSynth(cfg.fps.int, cfg.seed))
  var rec: Recorder
  var step: StepProc
  var post: Post
  var posted = (frame: -1, look: Look.Modern, screen: Screen.Flat)  # what post.rt holds
  var drawnLook = cfg.look  # the look the last frame's text was routed for
  var pixels: seq[byte]
  var paused = false
  var speed = max(1, opts.speed)
  var showStatus = not opts.hidden
  var holdLeft = -1        # frames of hold remaining once finished
  var tailLeft = 0         # extra frames for ringing sounds at the end of a recording
  var fpsShown = 0.0
  var lastTick = getMonoTime()
  var stepsRun = 0
  var complete = false
  let holdFrames = int(cfg.hold * cfg.fps.float)
  let maxFrames = int(cfg.maxSeconds * cfg.fps.float)

  proc output(): ptr RenderTexture2D =
    ## What is shown and recorded: the scene, or the scene through the look and screen.
    # a new look shows right away (V while paused) unless the frame's text went
    # elsewhere (into the UI layer or not, or a different pixel size): then next frame
    let look = if pixelOf(v.look) == pixelOf(drawnLook): v.look else: drawnLook
    if look == Look.Modern and v.screen == Screen.Flat: return v.scene.resolved.addr
    if posted != (v.frame, look, v.screen):
      post.apply(v.scene.resolved.texture, look, v.screen, v.frame, ui = pixelScale > 1)
      posted = (v.frame, look, v.screen)
    post.rt.addr

  proc beginUiHook() = post.beginUi()
  proc endUiHook() = post.endUi(v.scene.drawFbo, cfg.width, cfg.height)

  proc startUi() =
    ## Under a pixel look, text and widgets go to a fresh UI layer (asciiray's `overlay`).
    drawnLook = v.look
    pixelScale = pixelOf(v.look)
    if pixelScale > 0:
      post.prepareUi(pixelScale)
      (uiBegin, uiEnd) = (beginUiHook, endUiHook)
      post.clearUi(v.scene.drawFbo, cfg.width, cfg.height)
    else:
      uiBegin = nil; uiEnd = nil

  proc restart() =
    step = nil
    posted.frame = -1
    GC_fullCollect()           # release the old state's GPU resources now
    v.audio.reset()
    v.rng = initRand(cfg.seed.int64)
    v.frame = 0
    v.finished = false
    holdLeft = -1
    v.scene.beginTarget()      # init may draw into the scene (e.g. a static background)
    clearBackground(cfg.background)
    startUi()
    activeScene = v.scene.addr
    try:
      step = e.start(v)
    finally:
      activeScene = nil
      v.scene.endTarget()

  try:
    if not opts.hidden: fitWindow(cfg)
    v.scene = initTarget(cfg.width, cfg.height, cfg.msaa)
    v.term = newAsciiRay(cfg.fontSize, v.width, v.height)
    post = initPost(cfg.width, cfg.height)
    if liveAudio: v.audio.startLive()
    if opts.record:
      let path = if opts.output.len > 0: opts.output else: "out/day" & align($e.day, 2, '0') & ".mp4"
      let bg = cfg.background
      rec = startRecorder(path, cfg.width, cfg.height, cfg.fps,
                          padColor = "0x" & toHex(bg.r.int, 2) & toHex(bg.g.int, 2) & toHex(bg.b.int, 2))
      v.recording = rec.running
      if not rec.running: return false
    restart()
    var running = true
    while running and not windowShouldClose() and not interrupted:
      var single = false
      if not v.recording:
        if isKeyPressed(Space): (paused = not paused; v.audio.clearLive())
        if isKeyPressed(Right) or isKeyPressed(N): (single = true; paused = true)
        if isKeyPressed(Up): speed = min(speed * 2, 64)
        if isKeyPressed(Down): speed = max(speed div 2, 1)
        if isKeyPressed(H): showStatus = not showStatus
        if isKeyPressed(C): v.audio.chip = Chip((v.audio.chip.ord + 1) mod (Chip.high.ord + 1))
        if isKeyPressed(V): v.look = Look((v.look.ord + 1) mod (Look.high.ord + 1))
        if isKeyPressed(T): v.screen = Screen((v.screen.ord + 1) mod (Screen.high.ord + 1))
        if isKeyPressed(R): (restart(); paused = false; v.audio.clearLive())
        if isKeyPressed(S):
          createDir("out")
          let p = "out/day" & align($e.day, 2, '0') & "-" & align($max(0, v.frame - 1), 5, '0') & ".png"
          if output()[].saveScreenshot(p): echo "Saved ", p
      if isKeyPressed(Q): break
      # live sound follows the audio clock at normal speed; otherwise (recording,
      # fast-forward, stepping, no device) audio is rendered frame by frame
      let audioClock = liveAudio and not v.recording and speed == 1 and not single

      let runs = if single: 1 elif paused: 0 else: speed
      for _ in 0 ..< runs:
        if not v.finished:
          v.scene.beginTarget()
          activeScene = v.scene.addr
          if cfg.clear: clearBackground(cfg.background) else: clearDepth()
          startUi()
          v.term.home()
          let done = step(v)
          activeScene = nil
          v.scene.endTarget()
          inc v.frame
          inc stepsRun
          if done or (maxFrames > 0 and v.frame >= maxFrames):
            v.finished = true
            holdLeft = holdFrames
            tailLeft = v.fps  # up to 1s more while sounds ring out
        elif holdLeft > 0:
          dec holdLeft
        elif tailLeft > 0:
          dec tailLeft
        if not audioClock:
          let pcm = v.audio.renderFrame()
          if v.recording:
            output()[].readPixels(pixels)
            rec.addFrame(pixels)
            rec.addAudio(pcm)
            v.recording = rec.running
            if rec.failed: (running = false; break)
          if liveAudio and speed == 1: v.audio.queueLive(pcm)
        if v.finished and holdLeft == 0 and batch and (not v.recording or tailLeft == 0 or not v.audio.busy):
          (running = false; complete = true; break)
        if opts.frames > 0 and v.frame >= opts.frames: (running = false; complete = true; break)
        if single: break
      if audioClock and not paused: v.audio.pumpLive()

      let now = getMonoTime()
      if now - lastTick >= initDuration(milliseconds = 500):
        fpsShown = stepsRun.float / ((now - lastTick).inMicroseconds.float / 1e6)
        (stepsRun, lastTick) = (0, now)

      beginDrawing()
      clearBackground(Black)
      let sw = getScreenWidth().float32
      let sh = getScreenHeight().float32
      v.sceneRect = v.scene.destRect(sw, sh)
      v.scene.present(output()[], sw, sh)
      if showStatus:   # drawn on the window only, never recorded
        let line = v.statusLine(paused, speed, fpsShown, holdLeft)
        let px = int32(16 * getWindowScaleDPI().y)  # rasterise at the real pixel size
        drawRectangle(Rectangle(x: 0, y: sh - 22, width: sw, height: 22), Color(r: 0, g: 0, b: 0, a: 170))
        drawText(font(px), line, Vector2(x: 8, y: sh - 19), 16, 0, Color(r: 0xcc, g: 0xcc, b: 0xcc, a: 255))
      endDrawing()
      if v.recording and v.frame mod 60 == 0:
        setWindowTitle(title & " — recording frame " & $v.frame)

    if opts.shot.len > 0:
      if opts.shot.parentDir.len > 0: createDir(opts.shot.parentDir)
      if output()[].saveScreenshot(opts.shot): echo "Saved ", opts.shot
    if v.finished and not batch: complete = true
    result = not opts.record or (complete and not interrupted and not rec.failed)
  finally:
    rec.finish(audio = v.audio.used, complete = complete and not interrupted)
    if rec.failed: result = false
    step = nil
    GC_fullCollect()          # day state (textures, models, shaders) dies before the GL context
    v.audio.closeLive()
    `=destroy`(v.scene)
    wasMoved(v.scene)
    uiBegin = nil; uiEnd = nil
    pixelScale = 0
    `=destroy`(post)
    wasMoved(post)
    unloadFonts()
    unloadPixelFont()
    closeWindow()
