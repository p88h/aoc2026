## Points, directions and the generic 2D grid – shared by solutions, the
## algorithm toolbelt (src/algo) and the visualisations (vis/core/grid2d.nim).
## Normally reached through `import common`.

import std/[strutils, sequtils]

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
  var ls = s.replace("\r", "").split('\n')
  if ls.len > 0 and ls[^1].len == 0: ls.setLen(ls.len - 1)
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
