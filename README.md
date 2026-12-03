Advent of Code 2026 (Hello, Nim)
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
$ nimble vis 5 [sample] # visualise on the sample or the real input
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

[src/algo/](src/algo/) holds some contest-tuned algorithms, re-exported by `common`. Overview in [src/algo/README.md](src/algo/README.md); each module documents itself and has its tests at the bottom (`nimble test algo` runs them all).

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

and the framework in [vis/core/](vis/core/) does the rest: a fixed-size anti-aliased scene, the frame counter as
the clock, recording with sound, a synth with MML music and chip modes, retro looks, a text console and a library
of components (`import vislib`). Overview, options, keys and the component table in
[vis/core/README.md](vis/core/README.md).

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

The bundled Inconsolata font is licensed under the SIL Open Font License (resources/Inconsolata-OFL.txt), as is
the Patrick Hand handwriting font by Patrick Wagesreiter (resources/PatrickHand-OFL.txt).
The bundled Unscii 8x8 pixel font (resources/unscii-8.hex, by Viznut) is in the public domain
(resources/unscii-LICENSE.txt).
