## Compile-time registry of all `vis/visNN.nim` modules (see core/viewer.nim for
## the contract), plus the component demos in vis/demos (days 91+).
## `-d:aocDay=N` compiles only that day's visualisation.

import std/[macros, strutils, os]
import core/viewer

const aocDay {.intdefine.} = -1

proc scan(dir: string): seq[int] =
  for n in staticExec("ls " & quoteShell(dir)).splitLines:
    if n.len == 9 and n.startsWith("vis") and n.endsWith(".nim") and n[3..4].allCharsInSet(Digits):
      let d = parseInt(n[3..4])
      if aocDay < 0 or d == aocDay: result.add d

const
  here = currentSourcePath().parentDir
  dayVis = scan(here)
  demoVis = scan(here / "demos")
  visNumbers* = dayVis & demoVis

func visModule(d: int): string = "vis" & align($d, 2, '0')

macro importVis() =
  result = newStmtList()
  for d in dayVis: result.add nnkImportStmt.newTree(ident(visModule(d)))
  for d in demoVis: result.add nnkImportStmt.newTree(infix(ident"demos", "/", ident(visModule(d))))

importVis()

template windowOf(d: int, m: untyped): WindowCfg {.dirty.} =
  when compiles(m.window): m.window
  else:
    {.hint: "vis" & $d & ": no exported `window*`, using the default WindowCfg".}
    WindowCfg()

template makeEntry(d: int, m: untyped): VisEntry {.dirty.} =
  VisEntry(day: d, cfg: windowOf(d, m),
    start: proc(v: Vis): StepProc =
      var state = m.init(v)
      result = proc(v: Vis): bool = m.step(state, v))

macro buildEntries(): untyped =
  result = nnkBracket.newTree()
  for d in visNumbers:
    result.add newCall(bindSym"makeEntry", newLit(d), ident(visModule(d)))
  result = prefix(result, "@")

let entries*: seq[VisEntry] = buildEntries()
