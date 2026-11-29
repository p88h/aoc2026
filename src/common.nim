## Shared prelude for all days: `import common` gives you the usual std modules
## plus small parsing helpers and a generic 2D grid that the visualisations
## understand as well (see vis/core/grid2d.nim).

import std/[strutils, sequtils, tables, sets, algorithm, math, deques, heapqueue, hashes, options, strformat]
export strutils, sequtils, tables, sets, algorithm, math, deques, heapqueue, hashes, options, strformat

import std/os
import aocweb

const
  year* = 2026
  root* = currentSourcePath().parentDir.parentDir  ## the checkout; inputs/ and resources/ are relative to it

proc useRoot*() =
  ## Makes relative paths (inputs/, resources/, out/) work wherever a binary is started from.
  if dirExists(root): setCurrentDir(root)

# ---------------------------------------------------------------------------
# Input handling

proc inputPath*(day: int): string =
  ## inputs/dayNN.txt; day 0 is the bundled demo whose input lives in resources/.
  if day == 0: "resources/day00.txt" else: "inputs/day" & align($day, 2, '0') & ".txt"

proc readInput*(day: int): string =
  ## Contents of inputs/dayNN.txt, downloading it first if it's missing.
  let path = inputPath(day)
  if not fileExists(path):
    discard fetchInput(year, day, path)
  if not fileExists(path):
    raise newException(IOError, "missing input " & path & (if cookie().len == 0: " (put your session cookie into .cookie)"
                                                         else: " (`nimble fetch " & $day & "` once it's unlocked)"))
  readFile(path)

proc lines*(s: string): seq[string] =
  ## Split into lines, dropping `\r` and a single trailing newline.
  result = s.replace("\r", "").split('\n')
  if result.len > 0 and result[^1].len == 0: result.setLen(result.len - 1)

proc blocks*(s: string): seq[string] =
  ## Paragraphs separated by blank (or whitespace-only) lines, each without
  ## trailing newline.
  var cur: seq[string]
  for l in s.replace("\r", "").split('\n'):
    if l.strip.len == 0:
      if cur.len > 0: result.add cur.join("\n")
      cur.setLen(0)
    else:
      cur.add l
  if cur.len > 0: result.add cur.join("\n")

proc ints*(s: string, signed = true): seq[int] =
  ## All integers embedded in `s`. With `signed`, a '-' right before a number
  ## makes it negative unless it follows a digit, so "x=-3" gives -3 but the
  ## range "11-22" gives 11, 22.
  var i = 0
  while i < s.len:
    if s[i] in Digits:
      let neg = signed and i > 0 and s[i-1] == '-' and (i < 2 or s[i-2] notin Digits)
      var n = 0
      while i < s.len and s[i] in Digits:
        n = n * 10 + (ord(s[i]) - ord('0'))
        inc i
      result.add(if neg: -n else: n)
    else:
      inc i

# ---------------------------------------------------------------------------
# Points and directions

type Pos* = tuple[x, y: int]

func `+`*(a, b: Pos): Pos {.inline.} = (a.x + b.x, a.y + b.y)
func `-`*(a, b: Pos): Pos {.inline.} = (a.x - b.x, a.y - b.y)
func `*`*(a: Pos, k: int): Pos {.inline.} = (a.x * k, a.y * k)
func manhattan*(a, b: Pos): int {.inline.} = abs(a.x - b.x) + abs(a.y - b.y)
func turnRight*(d: Pos): Pos {.inline.} = (-d.y, d.x)  ## clockwise with y pointing down
func turnLeft*(d: Pos): Pos {.inline.} = (d.y, -d.x)

const
  Up*: Pos = (0, -1)
  Right*: Pos = (1, 0)
  Down*: Pos = (0, 1)
  Left*: Pos = (-1, 0)
  Dirs4*: array[4, Pos] = [Up, Right, Down, Left]  ## clockwise from up
  Dirs8*: array[8, Pos] = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)]

# ---------------------------------------------------------------------------
# Grid

type Grid*[T] = object
  ## Row-major 2D grid. `g[x, y]` / `g[p]` index it; x is the column.
  w*, h*: int
  data*: seq[T]

func newGrid*[T](w, h: int, fill: T = default(T)): Grid[T] =
  Grid[T](w: w, h: h, data: newSeqWith(w * h, fill))

func parseGrid*(s: string): Grid[char] =
  ## Rectangular character grid; short lines are padded with ' '.
  let ls = s.lines
  result.h = ls.len
  for l in ls: result.w = max(result.w, l.len)
  result.data = newSeqOfCap[char](result.w * result.h)
  for l in ls:
    for c in l: result.data.add c
    for _ in l.len ..< result.w: result.data.add ' '

proc parseGrid*[T](s: string, conv: proc(c: char): T): Grid[T] =
  ## Character grid converted cell by cell, e.g. digits: `parseGrid(s, proc(c: char): int = ord(c) - ord('0'))`.
  let g = parseGrid(s)
  result = Grid[T](w: g.w, h: g.h, data: newSeq[T](g.data.len))
  for i, c in g.data: result.data[i] = conv(c)

func contains*[T](g: Grid[T], p: Pos): bool {.inline.} = p.x >= 0 and p.y >= 0 and p.x < g.w and p.y < g.h
func `[]`*[T](g: Grid[T], x, y: int): T {.inline.} = g.data[y * g.w + x]
func `[]`*[T](g: var Grid[T], x, y: int): var T {.inline.} = g.data[y * g.w + x]
func `[]=`*[T](g: var Grid[T], x, y: int, v: T) {.inline.} = g.data[y * g.w + x] = v
func `[]`*[T](g: Grid[T], p: Pos): T {.inline.} = g.data[p.y * g.w + p.x]
func `[]`*[T](g: var Grid[T], p: Pos): var T {.inline.} = g.data[p.y * g.w + p.x]
func `[]=`*[T](g: var Grid[T], p: Pos, v: T) {.inline.} = g.data[p.y * g.w + p.x] = v
func get*[T](g: Grid[T], p: Pos, default: T): T {.inline.} =
  if p in g: g[p] else: default

iterator positions*[T](g: Grid[T]): Pos =
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: yield (x, y)

iterator items*[T](g: Grid[T]): T =
  for x in g.data: yield x

iterator pairs*[T](g: Grid[T]): (Pos, T) =
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: yield ((x, y), g.data[y * g.w + x])

iterator neighbors*[T](g: Grid[T], p: Pos, dirs: openArray[Pos] = Dirs4): Pos =
  for d in dirs:
    let q = p + d
    if q in g: yield q

func find*[T](g: Grid[T], v: T): Pos =
  ## First position holding `v`, or (-1, -1).
  for p, x in g:
    if x == v: return p
  (-1, -1)

func `$`*(g: Grid[char]): string =
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: result.add g[x, y]
    result.add '\n'
