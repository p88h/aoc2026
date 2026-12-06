Visualisations core library
==========================

```nim
const window* = WindowCfg(width: 1920, height: 1080, fps: 60, fontSize: 16)   # optional
proc init*(v: Vis): State             # any type; the window exists already
proc step*(s: State, v: Vis): bool    # draw frame v.frame; true when done
```

and the framework does the rest:

* **Fixed-size, anti-aliased scene.** Every frame is drawn into a 4x MSAA offscreen framebuffer of exactly
  the configured size, shown letterboxed in a window that fits the screen, and recorded from there. Window
  size and Retina scaling never affect the output.
* **The frame counter is the clock** (`v.frame`, `v.seconds(2.5)`, `v.time`), randomness comes from the
  seeded `v.rng`: recordings are deterministic, and can run faster than real time.
* **Hold.** When `step` returns true the final frame stays up for `window.hold` seconds (3 by default),
  including in recordings (which then run up to a second longer if sounds are still ringing).
* **Recording** pipes frames to ffmpeg (H.264, CRF 18, yuv420p) and muxes in the audio track, which is
  rendered frame by frame alongside the video so the two can't drift.
* **Sound.** `v.audio` is a small synthesizer: `note`, `tone`, `pluck`, `click`, `thock` (a keyboard key – unpitched, sits well under music), `sweep`, `chord`, sustained
  `start`/`setFreq`/`stop` voices, ADSR envelopes, several waveforms (incl. a plucked string), stereo pan,
  placement inside the frame (`at`), plus `scaleNote`/`mapNote` to map any counter onto a musical scale.
  Any number of sounds can be triggered per frame; identical ones are merged and a limiter prevents
  clipping. It plays live and ends up in recordings.
* **Music.** MML strings for background tracks, one per channel, played sample-accurately by the same mixer
  (so they're in recordings and pause with the visualisation):

  ```nim
  v.audio.music(
    "t124 @wave(saw) @lpf(300, 1800) o2 l8 [c c >c< c f f >f< f]4",   # bass, filter sweeping open per note
    "t124 @wave(tri) @delay(0.3, 0.4) o4 l16 [c e g b >c< b g e]8",   # arpeggio with a ping-pong echo
    "t124 l8 [k h s h k k s h]4")                                      # kick / hat / snare
  ```

  Notes `a`–`g` (`+`/`-`, lengths, dots, `&`/`^` ties), `r`, `n60`, drums `k s h x`, `o > < l t v q`, nested
  `[...]N` loops, and `@wave(...)`, `@env(a,d,s,r)`, `@lpf(cutoff[, sweepTo[, q]])`, `@delay(t, fb[, wet])`,
  `@pan(x)`, `@vol(x)`. `addChannel(mml, loop, vol)` adds one channel, `musicVolume`, `stopMusic` and
  `stopTrack` control them; full reference in `vis/core/mml.nim`. The drums are also sound effects:
  `v.audio.kick()`, `snare()`, `hat()`.
* **Chip modes.** `v.audio.chip = Chip.NES` (or `GameBoy`, `SID`, `YM2149`, `Pokey`, `Paula`) makes everything
  sound like that sound chip: pitches snapped to its clock dividers, its waveforms (pulse duties, stepped
  triangles, wave tables, YM buzzer tones, POKEY distortion, Amiga 8-bit loops), LFSR noise, volume in coarse
  steps and its output filters. Profiles are tweakable through `chips[...]` (see `vis/core/chip.nim`);
  `nimble vis 95` is a jukebox playing the same song through each, keys 1–7 switch live; in any
  visualisation <kbd>C</kbd> cycles through them.
* **Looks and screens.** A post-processing pass over the finished frame (shown, recorded and screenshotted
  alike), two independent settings:
  * the *look* – `WindowCfg(look: Look.C64)`, `look=c64`, <kbd>V</kbd> to cycle: `Pixel`, and palette looks
    with ordered dithering between the two nearest colours (flat areas stay solid, gradients and shading
    dither): `GameBoy` (4 greens by brightness, LCD grid), `C64`, `CGA`, `EGA`, `NES`, `Pico8`, `AtariST`
    (512 colours), `Amiga` (4096). Blocks take the dominant colour of their area, so thin lines don't alias.
  * the *screen* – `WindowCfg(screen: Screen.CRT)`, `screen=crt`, <kbd>T</kbd> to cycle: `CRT` is soft
    (gentle bulge, faint scanlines, glow in the look's colours), `TV` the full 80s set (strong scanlines,
    aperture grille, fringes, noise).

  Under a pixel look, text, the console and the hud widgets switch to the Unscii 8×8 pixel font (public
  domain, embedded) at the look's resolution: one font pixel = one look pixel, sizes round to integer
  multiples. They draw into a UI layer composited after dithering, in palette colours, so they stay crisp –
  and bigger: `measure`, `lineSize` and the console's `cols`/`rows` report the pixel sizes, so layouts
  computed from them adapt (`nimble vis 96` is a gallery built that way). Wrap custom UI in `overlay:` to
  put it in the same layer, and use `uiPx()` for line widths – features thinner than a look pixel vanish.
  Presets are tweakable through `looks[...]` and `screens[...]` (see `vis/core/look.nim`), e.g. a day's own
  16 of the EGA's 64 colours: `looks[Look.EGA].palette = ...` from `ega64Palette`.
* **ASCIIRay.** `v.term` is a text console over the scene (cell grid from the real glyph advance, box
  drawing and block characters drawn as shapes so they join up), with `put`/`write`/`writeln`/`box`/`map`;
  `TextBuffer` and `LogPanel` keep text across frames. `text(s, pos, size, color, anchor)` draws
  free-positioned text in any size.

Options: `nimble vis [N] [sample] [fast] [mute] [hidden] [frames=K] [shot=F.png] [speed=K] [look=NAME]
[screen=NAME]`, `nimble rec N [live] [hidden] [sample] [look=NAME] [screen=NAME] [out=F.mp4]`. Recording
runs as fast as possible unless `live` is given; a failed or interrupted recording exits non-zero.

Keys (not while recording): <kbd>Space</kbd> pause, <kbd>→</kbd> single step, <kbd>↑</kbd>/<kbd>↓</kbd>
speed, <kbd>R</kbd> restart, <kbd>S</kbd> screenshot, <kbd>H</kbd> status bar, <kbd>C</kbd> next chip mode,
<kbd>V</kbd> next look, <kbd>T</kbd> next screen (all shown in the status bar). <kbd>Q</kbd>/<kbd>Esc</kbd> quit
(during a recording too – the file is then kept as `out/dayNN.partial.mp4`).

Names worth knowing in visualisation code: a day's own types and enum values win over the framework's
(whose enums are `{.pure.}`), but direction constants need a type there – `let d: Pos = Right` – since
raylib's key codes are called `Right` too.

Components
----------

`import vislib` brings all of them (plus `common`, raylib and std/random). `vis/vis00.nim` uses most of them on
the demo puzzle and is the best starting point; `nimble vis 91` … `98` run one demo per component group
(sources in `vis/demos/`).

| module | what's in it |
|---|---|
| `anim` | easing functions, `lerp`/`remap`, `window(frame, start, len, ease)` for staged reveals, `segment`/`pathAt` to tween between discrete states, **`Pacer`** (`constant`, `ramp`, `forDuration(steps, frames)` – how many solution steps to run this frame), **`Stepper`** (`stepper(solutionIterator(...))` pulls events at that pace), `Timeline` / `sequence` for scenes |
| `palette` | `theme` (AoC colours), `mazePalette`, `hsv`, `rgb`, `gradient`, `heat`/`viridis`/`magma`, `idColor`, `hashColor`, `threshold`, `withAlpha`, `brighten`/`darken` |
| `hud` | `v.hud(corner): h.stat(...); h.check("part 1", mine, part1(d))` panels, `progressBar`, `legend`, `panel`, `titleCard`, `label3D`, `v.check(label, got, expected)` |
| `grid2d` | `fitGrid` (auto-fitted cells, no magic offsets), `drawMap`/`drawGrid`/`drawGlyphs`/`drawPoints`/`drawPath`/`drawStamp`/`highlight`, `FlashMap` (cells fading between colours, with a settled grid so cost tracks the frontier), `Trail`, `Viewport` (Camera2D follow/zoom over big worlds), `World2D` (fit huge coordinates into an area) |
| `canvas` | `Canvas` – a persistent render texture to accumulate drawing (`c.draw: …`, `c.blit`), `PixelPlot` – CPU pixels + texture for 10^5–10^6 cells |
| `paper` | hand-drawn grids on squared paper: `newPaper(v, view, graphPaper/engineering/blueprint)` – a supersampled sheet aligned to a `GridView` that you ink onto (`paper.ink: …`, `paper.draw()`); `Pen`s (`fineliner`, `ballpoint`, `redPen`, `pencil`, `highlighter`, `chalk`, …) with deterministic wobble, taper and grain; marks `line`/`polyline`/`arrow`/`box`/`circle`/`cross`/`tick`/`dot`/`hatch`/`scribble`/`write` (Patrick Hand handwriting), all with `upTo` for partial strokes; for grids `path`, `outline(grid, inside)` + `pen.outline`, `hatchCell(s)` (hatching on a lattice, so areas join up), `sketchMap` (char maps by hand, `sketchMarks`); `Sketch` – marks drawn one after another at pen speed (`sk.tip` for `drawPencil`) |
| `effects` | pooled, seeded `ParticleSystem` (`emit`, `burst`), `Effects` with `pulse` rings, `shake`, `fadeInOut` |
| `graph` | `GraphView`: nodes/edges by key or index, `forceStep` layout, `dagLayers` + `layeredLayout`, `highlight` paths, `pick`, `tween` |
| `scene3d` | `toRl`/`gridToRl` coordinate conventions, `CameraRig` (`orbitRig`, `followRig`, keyframed `pathRig`, `fitBounds`, opt-in mouse `interact`), `Lighting` (embedded GLSL, `studio` three-point setup), **`Voxels`** – instanced boxes with per-instance colour in one draw call (100k+ is fine), `view3D`, `drawPath`/`drawAxes`/`drawBounds`, `transparentPass` |
| `asciiray` | the text console (`v.term`), `text`, `measure`, `lineSize`, `TextBuffer`, `LogPanel`, `overlay` (the UI layer of pixel looks) |
| `audio` | the synthesizer (`v.audio`), drums, chip modes (`chip`), scales and `mapNote`/`scaleNote`/`panX` |
| `mml` | `music(...)` / `addChannel(...)`: background music from MML strings |
| `look` | retro looks and screens (`Look`, `Screen`, `looks[...]`, `screens[...]`, palettes `c64Palette`, `nesPalette`, `ega64Palette`, …); `pixfont` is their font |

A typical step: pace the solution, draw, report.

```nim
proc step*(s: State, v: Vis): bool =
  for e in s.events.take(s.pace, v.frame):       # Stepper over the solution's iterator
    s.flashes.flash(e.pos, v.frame, 20, White, viridis(e.dist / s.maxDist), keep = true)
    v.audio.pluck(mapNote(e.dist.float, 0, s.maxDist.float), pan = panX(s.view.center(e.pos).x, v.width))
  s.view.drawMap(s.data.grid)
  s.view.draw(s.flashes, v.frame, s.settled)
  v.hud(TopRight):
    h.stat("visited", s.events.count)
    if s.events.finished: h.check("part 1", s.answer, part1(s.data))
  s.events.finished
```

Caveats worth knowing: draw into another render texture only through `canvas.draw` / `withTexture` (raylib's
`endTextureMode` would otherwise leave the scene), call `beginMode3D` through `view3D` so clip planes from
`fitBounds` apply, and create GPU resources (`newVoxels`, `initLighting`, canvases) in `init`, keeping them in the
state.