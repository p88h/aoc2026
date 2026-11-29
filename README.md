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
| `nimble test [N...] [algo]` | the sample tests at the bottom of src/dayNN.nim (all days by default); `algo`: the toolbelt's tests |
| `nimble day [N...\|all] [debug]` | run solutions (latest day by default) |
| `nimble bench [N...\|all] [md]` | adaptive benchmark; `md` prints a table for BENCHMARKS.md |
| `nimble vis [N] [options]` | run a visualisation, see below |
| `nimble rec N [live] [hidden] [sample] [look=NAME] [screen=NAME] [out=F]` | record a visualisation |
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
brings the usual std modules plus `lines`, `blocks`, `ints`, `Pos`/`Dirs4`/`Dirs8`, a `Grid[T]` that
the visualisation components understand as well, and the algorithm toolbelt (below). `import par` gives `shards(n, data, fn)`, a fork-join
thread pool for the expensive days (`-d:single` turns it off).

**Visualisation-friendly solutions.** Rather than copying the algorithm into the visualisation (several
bugs in earlier years came from such copies), export its steps: an iterator, or a state object with a
`step` proc. `src/day00.nim` (the demo puzzle) shows the pattern: `bfs` is an exported iterator used both
by `part1` and by `vis/vis00.nim`.

Algorithm toolbelt
==================

`src/algo/` holds the contest-tuned algorithms worth having ready (CLRS, filtered for what AoC actually
asks), re-exported by `common`. Overview in `src/algo.nim`; each module documents itself and has its
tests at the bottom (`nimble test algo` runs them all).

| area | modules and highlights |
|---|---|
| shortest paths | `graph`: `bfs`, `dijkstra` on a bucket queue (Dial; `dijkstraHeap` for huge costs), `astar`, search trees and paths, `pairwiseDistances`; `structure`: `floydWarshall`, `bellmanFord` (+ negative cycle) |
| graph structure | `structure`: `topoLayers`, `countPaths` (DAG), `scc`, `bridges`, `eulerPath`, `kruskal`/`mst`, `maxClique`, `longestPath`, `compressMaze` (junction graph) |
| flows | `flow`: Edmonds–Karp `augmentingPaths`/`maxFlow` (with a `limit`), `cutEdges`, `bipartiteMatching`, `minVertexCover` |
| structures | `dsu` union-find, `queues` (`BucketQueue`, `PrioQueue`, O(1)-clear `Stamps`), `bits` bit sets, `trees` (`Fenwick`, `SegTree`), `rbtree` (ordered map with `kth`/`rank`/`lowerBound`; interval tree with `overlapping`) |
| ranges & order | `intervals` (merge, subtract, `remap` ranges through piecewise shifts), `search` (binary search on answers, galloping, ternary), `sorting` (`radixSort`, `compress`, `nthSmallest`/`median` selection) |
| repetition | `cycles` (`stateAt` jumps to step 10⁹ once a state repeats, Brent's `findCycle`), `numbers.extrapolate` (polynomial through samples) |
| DP & greedy | `dp`: `{.memo.}` pragma for recursive functions, `lcs`, `editDistance`, `lis`, `knapsack`, `heldKarp` (TSP); `greedy`: `activitySelection`, `huffman` codes, 2-approximate `vertexCoverApprox` and `tspApprox`, `setCover` |
| enumeration | `combinat`: `permutations` (Heap's), `combinations`, `subsets`, `fisherYates` |
| maths | `numbers` (`egcd`, `powMod`/`invMod`, `crt` for any moduli, `Affine` maps, primes, divisors), `linalg` (`solve`, exact `rref`, `solve2`, `minIntSolution` for press-the-buttons puzzles), `lp` (`simplex`), `fft` (`convolve`, `spectrum`) |
| geometry & grids | `geometry` (shoelace + Pick's theorem, point in polygon, segments, `convexHull`, `Pos3`, grid rotations), `gridtools` (`regions` with area/perimeter/sides, `prefixSums`, `bordered`), `strings` (KMP, Z, `period`, matching `automaton`) |

**Graph searches work on anything** that defines `iterator adj(g, s): S` (or `edges(g, s): (S, int)`
for costs) – the states can be ints, positions or any hashable value:

```nim
type Reindeer = object
  m: Maze
func len(r: Reindeer): int = r.m.w * r.m.h * 4           # int states → flat arrays, no hashing
iterator edges(r: Reindeer, s: int): (int, int) =         # s = cell * 4 + direction
  ...
for (s, d, parent) in dijkstra(r, start):                # settled nearest-first; `break` at the goal
  if s shr 2 == goalCell: return d
```

`Maze` (char grid with walls), `CostGrid` (enter-cost grid) and the CSR `Graph` (built from edge lists or
from names with `GraphBuilder`) implement the protocol already. Searches and step-wise algorithms
(`kruskal`, `hullSteps`, `topoLayers`, `augmentingPaths`) are iterators, so visualisations can replay them
exactly; `nimble vis 97` shows them off – *Introduction to Algorithms* as an advent calendar of 24 chapters
(sorting races, Strassen, red-black and B-trees, flows, simplex, FFT, KMP, approximations …), loaded from
tape on a Commodore 64, with a lo-fi synth soundtrack arranged per day (`vis/demos/clrs/soundtrack.nim`).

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
  Presets are tweakable through `looks[...]` and `screens[...]` (see `vis/core/look.nim`).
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
the demo puzzle and is the best starting point; `nimble vis 91` … `97` run one demo per component group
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
| `asciiray` | the text console (`v.term`), `text`, `measure`, `lineSize`, `TextBuffer`, `LogPanel`, `overlay` (the UI layer of pixel looks) |
| `audio` | the synthesizer (`v.audio`), drums, chip modes (`chip`), scales and `mapNote`/`scaleNote`/`panX` |
| `mml` | `music(...)` / `addChannel(...)`: background music from MML strings |
| `look` | retro looks and screens (`Look`, `Screen`, `looks[...]`, `screens[...]`, palettes `c64Palette`, `nesPalette`, …); `pixfont` is their font |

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
The bundled Unscii 8x8 pixel font (resources/unscii-8.hex, by Viznut) is in the public domain
(resources/unscii-LICENSE.txt).
