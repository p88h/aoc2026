## Introduction to Algorithms – an advent calendar of 24 chapters, loaded
## from tape on a C64 and played to a lo-fi synth soundtrack that varies by the
## day: sorting, divide and conquer, randomisation, heaps, search trees,
## hashing, dynamic programming, greedy codes, B-trees, Fibonacci heaps,
## union-find, graphs and flows, linear programming, the FFT, number theory,
## string automata, geometry and approximation. Each chapter replays the
## algorithm's own steps (src/algo, or the traced textbook versions in
## clrs/traces.nim); the steps sound like keys being typed.
##   nimble vis 97        nimble rec 97

import vislib
import clrs/[ui, loader, soundtrack, ch_sorting, ch_structures, ch_design, ch_graphs, ch_advanced]

const window* = WindowCfg(title: "Introduction to Algorithms", hold: 1)

type State = ref object
  intro: Loader
  chapters: seq[Chapter]
  bars: seq[int]            ## each chapter's length in bars of the soundtrack
  tl: Timeline

proc init*(v: Vis): State =
  v.audio.chip = Chip.SID
  let bar = v.seconds(barSeconds)
  result = State(intro: initLoader(v, pickup = bar))
  result.chapters = @[sortRace(v), strassen(v), permutations(v), heapsort(v), quicksort(v), radixSelect(v),
                      hashTables(v), searchTrees(v), intervalTree(v), dynamicProgramming(v), greedy(v), bTree(v),
                      fibHeap(v), clustering(v), topological(v), spanningTree(v), shortestPaths(v), maxFlow(v),
                      simplexChapter(v), fftChapter(v), numberTheory(v), stringMatching(v), convexHullChapter(v),
                      approximation(v)]
  assert result.chapters.len == 24
  var scenes = @[("intro", result.intro.frames)]
  for i, c in result.chapters:
    # rounded up to whole bars, so each day's variation of the music starts with it
    result.bars.add (v.seconds(c.seconds) + bar - 1) div bar
    scenes.add ($(i + 1), result.bars[i] * bar)
  result.tl = initTimeline(scenes)

proc header(v: Vis, day: int, c: Chapter) =
  text("Day " & $day & "  ·  " & c.clrs, Vector2(x: 40, y: 30), 22, theme.dim)
  text(c.title, Vector2(x: 40, y: 58), 46, theme.green)
  text(c.note, Vector2(x: 40, y: 118), 22, theme.text)

proc step*(s: State, v: Vis): bool =
  let (i, f, _) = s.tl.at(v.frame)
  if i == 0:
    s.intro.draw(v, f)
    if f == s.intro.musicStart:
      v.audio.chip = Chip.Modern
      v.soundtrack(s.bars)
  else:
    let c = s.chapters[i - 1]
    v.header(i, c)
    c.draw(v, f)
  s.tl.done(v.frame)
