## Compile-time registry of all `src/dayNN.nim` modules – no list to maintain.
##
## Every day module must export `parse(input: string): T` and
## `part1(d: T)` / `part2(d: T)` (either may take `var T`; any `$`-able result).
## Parts run in order on the same parsed value, so part1 may cache work for part2.
##
## Compile with `-d:aocDay=N` to include only that day: faster builds, and a
## broken day doesn't block running another one.

import std/[macros, strutils, os, monotimes, times]

const aocDay* {.intdefine.} = -1

const dayNumbers* = block:
  var r: seq[int]
  for n in staticExec("ls " & quoteShell(currentSourcePath().parentDir)).splitLines:
    if n.len == 9 and n.startsWith("day") and n.endsWith(".nim") and n[3..4].allCharsInSet(Digits):
      let d = parseInt(n[3..4])
      if aocDay < 0 or d == aocDay: r.add d
  r

func dayModule*(d: int): string = "day" & align($d, 2, '0')

macro importDays() =
  result = newStmtList()
  for d in dayNumbers: result.add nnkImportStmt.newTree(ident(dayModule(d)))

importDays()

type
  Answers* = tuple[p1, p2: string]
  Timings* = array[3, int64]  ## nanoseconds spent in parse / part1 / part2
  DayRunner* = object
    day*: int
    run*: proc(input: string, n: int): (Answers, Timings, int)
      ## Parses `n` copies, then runs part1 and part2 on each. Returns total
      ## times per phase and the memory held by the parsed copies.

template makeRunner(d: int, m: untyped): DayRunner {.dirty.} =
  DayRunner(day: d, run: proc(input: string, n: int): (Answers, Timings, int) =
    var datas = newSeq[typeof(m.parse(input))](n)
    let mem0 = getOccupiedMem()
    let t0 = getMonoTime()
    for i in 0 ..< n: datas[i] = m.parse(input)
    let t1 = getMonoTime()
    let mem = getOccupiedMem() - mem0
    var r1: typeof(m.part1(datas[0]))
    for i in 0 ..< n: r1 = m.part1(datas[i])
    let t2 = getMonoTime()
    var r2: typeof(m.part2(datas[0]))
    for i in 0 ..< n: r2 = m.part2(datas[i])
    let t3 = getMonoTime()
    (($r1, $r2), [inNanoseconds(t1 - t0), inNanoseconds(t2 - t1), inNanoseconds(t3 - t2)], mem))

macro buildRunners(): untyped =
  result = nnkBracket.newTree()
  for d in dayNumbers:
    result.add newCall(bindSym"makeRunner", newLit(d), ident(dayModule(d)))
  result = prefix(result, "@")

let runners*: seq[DayRunner] = buildRunners()
