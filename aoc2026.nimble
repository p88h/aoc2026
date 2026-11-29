# Package

version       = "0.1.0"
author        = "Staszek Pasko"
description   = "Advent of Code 2026"
license       = "Apache-2.0"
srcDir        = "src"
bin           = @["aoc2026"]


# Dependencies

requires "nim >= 2.4.2", "naylib"


# Tasks. Arguments go straight after the task name, e.g. `nimble vis 5 rec`.
# (`run` and `sync` are nimble built-ins, hence `day` and `answers`.)

import std/strutils  # not std/os: its commandLineParams would shadow nimble's

const words = ["all", "bench", "md", "debug", "rec", "live", "fast", "sample", "mute", "hidden", "wait", "paste",
               "novis", "force", "algo"]

proc args(): seq[string] =
  ## Task arguments (nimble prepends its own --flags). `day05` / `vis05` count
  ## as day 5; other unknown words (an editor's current file name, say) are
  ## ignored, which means "the latest day".
  for p in commandLineParams:
    if p.startsWith("-"): continue
    if p.len > 3 and p[0..2] in ["day", "vis"] and p[3..^1].allCharsInSet(Digits):
      result.add $parseInt(p[3..^1])
    elif p.allCharsInSet(Digits) or p in words or '=' in p:
      result.add p
    else:
      echo "(ignoring '", p, "')"

proc latest(dir, prefix: string): string =
  ## Highest NN among dir/prefixNN.nim.
  var best = -1
  for f in listFiles(dir):
    let n = f.split('/')[^1]
    if n.len == 9 and n.startsWith(prefix) and n.endsWith(".nim") and n[3..4].allCharsInSet(Digits):
      best = max(best, parseInt(n[3..4]))
  if best >= 0: $best else: ""

proc only(a: seq[string], dir = "src", prefix = "day"): string =
  ## `-d:aocDay=N` when one day is requested – or none, meaning the latest: faster
  ## builds, and other days' compile errors don't get in the way.
  var days: seq[string]
  for x in a:
    if x.len > 0 and x.allCharsInSet(Digits): days.add x
  if "all" in a or days.len > 1: return ""
  let d = if days.len == 1: days[0] else: latest(dir, prefix)
  if d.len == 0: return ""
  let file = dir & "/" & prefix & align($parseInt(d), 2, '0') & ".nim"
  if not fileExists(file) and parseInt(d) < 90:
    quit file & " doesn't exist" & (if prefix == "day": " – run `nimble new " & d & "`" else: "")
  " -d:aocDay=" & d

proc passing(a: seq[string], drop: openArray[string] = []): string =
  for x in a:
    if x notin drop: result.add " '" & x.replace("'", "'\\''") & "'"

proc run(cmd: string) =
  ## exec without NimScript's stack trace when the program fails.
  try: exec cmd
  except OSError: quit 1

task day, "Run solutions: nimble day [N...|all] [bench] [md] [debug]":
  let a = args()
  let mode = if "debug" in a: "-d:debug --debugger:native" elif "bench" in a: "-d:danger" else: "-d:release"
  run "nim c " & mode & only(a) & " -o:out/aoc2026 -r src/aoc2026.nim" & passing(a, ["debug"])

task bench, "Benchmark: nimble bench [N...|all] [md]":
  let a = args()
  run "nim c -d:danger" & only(a) & " -o:out/aoc2026 -r src/aoc2026.nim bench" & passing(a)

task test, "Run the sample tests in src/dayNN.nim: nimble test [N...] [algo]  (algo: the toolbelt's tests)":
  var days: seq[string]
  let a = args()
  if "algo" in a:
    var failed = false
    for f in listFiles("src/algo"):
      if not f.endsWith(".nim"): continue
      let m = f.split('/')[^1][0 ..< ^4]
      try: exec "nim c -r --hints:off -d:release --nimcache:nimcache/algo_" & m & " -o:out/test_" & m & " " & f
      except OSError: failed = true
    if failed: quit 1
    return
  for x in a:
    if x.allCharsInSet(Digits): days.add align(x, 2, '0')
  if days.len == 0:
    for f in listFiles("src"):
      let n = f.split('/')[^1]
      if n.len == 9 and n.startsWith("day") and n.endsWith(".nim"): days.add n[3..4]
  var failed = false
  for d in days:
    try: exec "nim c -r --hints:off -d:release -o:out/test" & d & " src/day" & d & ".nim"
    except OSError: failed = true
  if failed: quit 1

task vis, "Visualise: nimble vis [N] [sample] [fast] [mute] [hidden] [speed=K] [frames=K] [shot=F] [look=NAME] [screen=NAME] [rec [live] [out=F]]":
  let a = args()
  run "nim c -d:release" & only(a, "vis", "vis") & " -o:out/vis -r vis/vis.nim" & passing(a)

task rec, "Record a visualisation to out/dayNN.mp4: nimble rec N [live] [hidden] [sample] [look=NAME] [screen=NAME] [out=F]":
  let a = args()
  run "nim c -d:release" & only(a, "vis", "vis") & " -o:out/vis -r vis/vis.nim rec" & passing(a)

task new, "Start a day: nimble new N [wait] [paste] [novis] [force]":
  run "nim c -d:release -o:out/boilerplate -r src/boilerplate.nim new" & passing(args())

task part2, "Add the part 2 sample test: nimble part2 N [paste]":
  run "nim c -d:release -o:out/boilerplate -r src/boilerplate.nim part2" & passing(args())

task answers, "Record accepted answers (checked by the runner): nimble answers [N...|all]":
  run "nim c -d:release -o:out/boilerplate -r src/boilerplate.nim answers" & passing(args())

task fetch, "Download an input: nimble fetch N":
  run "nim c -d:release -o:out/boilerplate -r src/boilerplate.nim fetch" & passing(args())
