## Runner: `aoc2026 [N ...|all] [bench] [md]`
##
## * no day       – the latest day
## * `all`        – every day (day 0, the demo, only if nothing else exists)
## * `bench`      – adaptive benchmark instead of a single timed run
## * `md`         – with bench, print a Markdown table for BENCHMARKS.md
##
## Answers are checked against inputs/dayNN.ans when present (see `nimble answers`).

import std/[os, strutils, algorithm, sequtils, strformat, monotimes, times]
import days, common

proc fmtTime(ns: float): string =
  ## 4 significant characters, switching unit once the value reaches 0.1 of it.
  const units = [("ns", 1.0), ("µs", 1e3), ("ms", 1e6), ("s ", 1e9)]
  var (u, s) = units[0]
  for (uu, ss) in units:
    if ns / ss >= 0.1: (u, s) = (uu, ss)
  let v = ns / s
  let num = if v < 9.995: formatFloat(v, ffDecimal, 2) elif v < 99.95: formatFloat(v, ffDecimal, 1) else: formatFloat(v, ffDecimal, 0)
  align(num, 5) & " " & u

proc answersPath(day: int): string = "inputs/" & dayModule(day) & ".ans"

proc check(day: int, a: Answers): string =
  ## "✓"/"✗" marks against recorded answers, if any.
  let path = answersPath(day)
  if not fileExists(path): return ""
  let known = readFile(path).lines
  for i, got in [a.p1, a.p2]:
    if i < known.len and known[i].len > 0:
      result.add(if known[i] == got: " ✓" else: " ✗(" & known[i] & ")")
    else:
      result.add " ?"

proc runOnce(r: DayRunner, input: string): float =
  let (a, t, _) = r.run(input, 1)
  let total = float(t[0] + t[1] + t[2])
  echo &"day {r.day:02}: {fmtTime(float t[0])} {fmtTime(float t[1])} {fmtTime(float t[2])} {fmtTime(total)}" &
    &"   p1: {a.p1}   p2: {a.p2}{check(r.day, a)}"
  total

proc bench(r: DayRunner, input: string, md: bool): float =
  ## Runs chunks of `n` iterations – n grows (on warm runs) until a chunk takes
  ## ~5ms, unless the parsed copies would exceed 256MB – until the 20th–80th
  ## percentile spread of chunk totals is under 1% of the median, or 2s pass
  ## (10s for slow days). Reports the per-phase times of the median chunk.
  type Sample = array[3, float]  # ns per iteration
  proc total(s: Sample): float = s[0] + s[1] + s[2]
  var samples: seq[Sample]
  var n = 1
  var spread = 1.0
  var answers: Answers
  let start = getMonoTime()
  var lastPrint = start
  var cold = true
  while true:
    let (a, t, mem) = r.run(input, n)
    answers = a
    let tot = t[0] + t[1] + t[2]
    let elapsed = getMonoTime() - start
    if samples.len == 0 and tot < 5_000_000 and n < 1_000_000 and elapsed < initDuration(seconds = 1):
      if cold: (cold = false; continue)  # decide on a warm run, the first pays for page faults
      if mem div n * n * 10 < 256 shl 20:
        n *= 10
        cold = true
        continue
    samples.add [t[0] / n, t[1] / n, t[2] / n]
    if not md and getMonoTime() - lastPrint > initDuration(milliseconds = 100):
      stdout.write &"\rday {r.day:02}: chunks={samples.len} iter={samples.len * n}   "
      stdout.flushFile
      lastPrint = getMonoTime()
    let sorted = samples.sortedByIt(it.total)
    let ofs = sorted.len div 5
    spread = (sorted[^(ofs + 1)].total - sorted[ofs].total) / max(1.0, sorted[sorted.len div 2].total)
    if samples.len >= 10 and spread < 0.01: break
    if elapsed > initDuration(seconds = 2) and samples.len >= 3: break
    if elapsed > initDuration(seconds = 10): break
  let med = samples.sortedByIt(it.total)[samples.len div 2]
  let spreadStr = if samples.len >= 5: "±" & formatFloat(spread * 50, ffDecimal, 1) & "%" else: "n=" & $samples.len
  if md:
    echo &"| {r.day:02} | {fmtTime(med[0])} | {fmtTime(med[1])} | {fmtTime(med[2])} | {fmtTime(med.total)} |"
  else:
    echo &"\rday {r.day:02}: {fmtTime(med[0])} {fmtTime(med[1])} {fmtTime(med[2])} {fmtTime(med.total)}" &
      &" ({spreadStr}) iter={samples.len * n}   p1: {answers.p1}   p2: {answers.p2}{check(r.day, answers)}"
  med.total

proc main() =
  useRoot()
  var selected: seq[int]
  var all, doBench, md = false
  for arg in commandLineParams():
    case arg
    of "all": all = true
    of "bench": doBench = true
    of "md": md = true
    else:
      let digits = arg.filterIt(it in Digits).join
      if digits.len > 0: selected.add parseInt(digits)
      else: quit "unknown argument: " & arg
  if runners.len == 0: quit "no days found in src/"
  var todo: seq[DayRunner]
  if all:
    todo = runners.filterIt(it.day > 0)
    if todo.len == 0: todo = runners
  elif selected.len > 0:
    for d in selected:
      let r = runners.filterIt(it.day == d)
      if r.len == 0: quit &"day {d} is not compiled in (have: {runners.mapIt(it.day)})"
      todo.add r[0]
  else:
    todo = @[runners.sortedByIt(it.day)[^1]]

  if md: echo "| day | parse | part1 | part2 | total |\n|---|--:|--:|--:|--:|"
  else: echo "          parse    part1    part2    total"
  var total = 0.0
  var missing = false
  for r in todo:
    let input = try: readInput(r.day) except IOError as e: (echo e.msg; missing = true; continue)
    total += (if doBench: bench(r, input, md) else: runOnce(r, input))
  if todo.len > 1:
    if md: echo &"| **total** | | | | {fmtTime(total)} |"
    else: echo &"\ntotal: {fmtTime(total)}"
  if missing: quit 1

when isMainModule:
  main()
