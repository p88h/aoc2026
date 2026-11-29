p88h x Advent of Code 2026 (Hello, Nim)
=======================================

Solutions for [Advent of Code 2026](https://adventofcode.com/2026) in [Nim](https://nim-lang.org/),
with [Raylib](https://www.raylib.com/) visualisations (via [naylib](https://github.com/planetis-m/naylib)).

Setup
=====

```
$ brew install nim ffmpeg      # ffmpeg only for recording
$ nimble setup                 # installs naylib, writes nimble.paths
$ echo "<session cookie>" > .cookie
```

The cookie is the `session` value from adventofcode.com (or set `AOC_COOKIE`). It's only used to download
inputs and puzzle pages, through `curl`.

Daily workflow
==============

```
$ nimble new 5 wait     # waits for the unlock, downloads the input, scrapes the sample + expected
                        # answer (asks you to confirm), creates src/day05.nim and vis/vis05.nim
$ nimble test 5         # runs the sample test(s) in src/day05.nim
$ nimble day 5          # runs on the real input, prints answers and timings
$ nimble part2 5        # after part 1 is accepted: adds the part 2 sample test
$ nimble vis 5 sample   # visualise on the sample, then without `sample` on the real input
$ nimble rec 5          # record out/day05.mp4
```

Part 1 puzzle text is public, so the sample is scraped even without a cookie; the input then has to come
later (`nimble fetch N`). With `paste`, or for a day that isn't unlocked yet (unless you pass `wait`), it asks
you to paste the sample and the expected result instead, so you can scaffold offline.
`nimble answers all` (and `nimble part2`, when it fetches the page) records the accepted answers in
`inputs/dayNN.ans`; the runner then marks results with ✓/✗, which keeps optimisation work honest.

All tasks
---------

| task | what it does |
|---|---|
| `nimble new N [wait] [paste] [novis] [force]` | scaffold day N |
| `nimble part2 N [paste]` | add the part 2 test (and record the accepted part 1 answer when fetched) |
| `nimble test [N...]` | the sample tests at the bottom of src/dayNN.nim (all days by default) |
| `nimble day [N...\|all] [debug]` | run solutions (latest day by default) |
| `nimble bench [N...\|all] [md]` | adaptive benchmark; `md` prints a table for BENCHMARKS.md |
| `nimble vis [N] [options]` | run a visualisation, see below |
| `nimble rec N [live] [hidden] [sample] [out=F]` | record a visualisation |
| `nimble answers [N...\|all]` | record accepted answers |
| `nimble fetch N` | download an input |

When one day (or none, meaning the latest) is given, only that day is compiled (`-d:aocDay=N`), so a
half-written day never breaks another. `day05`/`vis05` work as day numbers too and other words are ignored,
which is what the VS Code tasks rely on when they pass the current file name.

Solutions
=========

`src/dayNN.nim` modules are picked up automatically (no registry to edit). A day exports:

```nim
proc parse*(input: string): Data
proc part1*(d: Data): auto        # or (d: var Data); anything with `$`
proc part2*(d: Data): auto
```

Both parts run in order on the same parsed value, so part 1 may cache work for part 2. `import common`
brings the usual std modules plus `lines`, `blocks`, `ints`, `Pos`/`Dirs4`/`Dirs8` and a `Grid[T]` that
the visualisation components understand as well. `import par` gives `shards(n, data, fn)`, a fork-join
thread pool for the expensive days (`-d:single` turns it off).

**Visualisation-friendly solutions.** Rather than copying the algorithm into the visualisation (several
bugs in earlier years came from such copies), export its steps: an iterator, or a state object with a
`step` proc. `src/day00.nim` (the demo puzzle) shows the pattern: `bfs` is an exported iterator used both
by `part1` and by `vis/vis00.nim`.

Benchmarking
============

`nimble bench all` compiles with `-d:danger` and runs each day in growing chunks until the timings are
stable (±1%) or 2 seconds pass, reporting the median chunk. Reference results go to BENCHMARKS.md.

Visualisations
==============

`vis/visNN.nim` modules are picked up automatically as well. A visualisation exports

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
* **Sound.** `v.audio` is a small synthesizer: `note`, `tone`, `pluck`, `click`, `sweep`, `chord`, sustained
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
* **ASCIIRay.** `v.term` is a text console over the scene (cell grid from the real glyph advance, box
  drawing and block characters drawn as shapes so they join up), with `put`/`write`/`writeln`/`box`/`map`;
  `TextBuffer` and `LogPanel` keep text across frames. `text(s, pos, size, color, anchor)` draws
  free-positioned text in any size.

Options: `nimble vis [N] [sample] [fast] [mute] [hidden] [frames=K] [shot=F.png] [speed=K]`,
`nimble rec N [live] [hidden] [sample] [out=F.mp4]`. Recording runs as fast as possible unless `live` is
given; a failed or interrupted recording exits non-zero.

Keys (not while recording): <kbd>Space</kbd> pause, <kbd>→</kbd> single step, <kbd>↑</kbd>/<kbd>↓</kbd>
speed, <kbd>R</kbd> restart, <kbd>S</kbd> screenshot, <kbd>H</kbd> status bar, <kbd>C</kbd> next chip mode
(shown in the status bar). <kbd>Q</kbd>/<kbd>Esc</kbd> quit
(during a recording too – the file is then kept as `out/dayNN.partial.mp4`).

Names worth knowing in visualisation code: a day's own types and enum values win over the framework's
(whose enums are `{.pure.}`), but direction constants need a type there – `let d: Pos = Right` – since
raylib's key codes are called `Right` too.

Components
----------

`import vislib` brings all of them (plus `common`, raylib and std/random). `vis/vis00.nim` uses most of them on
the demo puzzle and is the best starting point; `nimble vis 91` … `95` run one demo per component group
(sources in `vis/demos/`).

| module | what's in it |
|---|---|
| `anim` | easing functions, `lerp`/`remap`, `window(frame, start, len, ease)` for staged reveals, `segment`/`pathAt` to tween between discrete states, **`Pacer`** (`constant`, `ramp`, `forDuration(steps, frames)` – how many solution steps to run this frame), **`Stepper`** (`stepper(solutionIterator(...))` pulls events at that pace), `Timeline` / `sequence` for scenes |
| `palette` | `theme` (AoC colours), `mazePalette`, `hsv`, `rgb`, `gradient`, `heat`/`viridis`/`magma`, `idColor`, `hashColor`, `threshold`, `withAlpha`, `brighten`/`darken` |
| `hud` | `v.hud(corner): h.stat(...); h.check("part 1", mine, part1(d))` panels, `progressBar`, `legend`, `panel`, `titleCard`, `label3D`, `v.check(label, got, expected)` |
| `grid2d` | `fitGrid` (auto-fitted cells, no magic offsets), `drawMap`/`drawGrid`/`drawGlyphs`/`drawPoints`/`drawPath`/`drawStamp`/`highlight`, `FlashMap` (cells fading between colours, with a settled grid so cost tracks the frontier), `Trail`, `Viewport` (Camera2D follow/zoom over big worlds), `World2D` (fit huge coordinates into an area) |
| `canvas` | `Canvas` – a persistent render texture to accumulate drawing (`c.draw: …`, `c.blit`), `PixelPlot` – CPU pixels + texture for 10^5–10^6 cells |
| `effects` | pooled, seeded `ParticleSystem` (`emit`, `burst`), `Effects` with `pulse` rings, `shake`, `fadeInOut` |
| `graph` | `GraphView`: nodes/edges by key or index, `forceStep` layout, `dagLayers` + `layeredLayout`, `highlight` paths, `pick`, `tween` |
| `scene3d` | `toRl`/`gridToRl` coordinate conventions, `CameraRig` (`orbitRig`, `followRig`, keyframed `pathRig`, `fitBounds`, opt-in mouse `interact`), `Lighting` (embedded GLSL, `studio` three-point setup), **`Voxels`** – instanced boxes with per-instance colour in one draw call (100k+ is fine), `view3D`, `drawPath`/`drawAxes`/`drawBounds`, `transparentPass` |
| `asciiray` | the text console (`v.term`), `text`, `measure`, `TextBuffer`, `LogPanel` |
| `audio` | the synthesizer (`v.audio`), drums, chip modes (`chip`), scales and `mapNote`/`scaleNote`/`panX` |
| `mml` | `music(...)` / `addChannel(...)`: background music from MML strings |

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


Copyright disclaimer
====================

Licensed under the Apache License, Version 2.0 (the "License");
you may not use these files except in compliance with the License.
You may obtain a copy of the License at

   https://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.

The bundled Inconsolata font is licensed under the SIL Open Font License (resources/Inconsolata-OFL.txt).
