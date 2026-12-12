## Advent of Code 2026, day 12: https://adventofcode.com/2026/day/12
##
## A room expanded k times and then deployed is a huge square, but a path only
## ever touches it through doors on its boundary, so all that matters is the
## distance between each pair of its doors. Mundane rooms have one door in the
## middle of each side, and in practice only those middle doors ever lead
## anywhere at any level (the room in the middle of each edge of a recursive
## grid is the one that connects), so every room at every level is a 4×4 table
## of steps between its left, right, top and bottom doors (BFS in the mundane
## room at level 0).
##
## A level-k room is a G×G grid of level-(k-1) rooms, and those connect like a
## maze: no loops, so the route between two of its doors is unique, and BFS
## over the sub-rooms' doors finds it. The route is a recipe: the sub-room door
## pairs it crosses plus its steps over walls between sub-rooms, and the
## room's table is that recipe summed over the tables a level below. Routes
## only depend on which doors are live, and that settles after the first
## expansion (in the sample, T loses two doors there), so the recipes found at
## level 2 are reused for every level after that – no more searching, just sums.

import common, par, grids, algo/graph, std/strutils

type
  Block* = array[4, array[4, int]]
    ## Steps between a room's doors – 0 left, 1 right, 2 top, 3 bottom – at
    ## some expansion level; -1: no way through.
  Use* = tuple[room, a, b: int]
    ## A route crossing a sub-room of type `room` from its door a to door b
  Route* = tuple[steps: int, uses: seq[Use]]
    ## steps across walls between sub-rooms; steps -1: no route
  Recipe* = array[4, array[4, Route]]
    ## The routes between a room's doors through its sub-rooms.
  Data* = object
    names*: string                ## room names, in schematic order
    recursive*: seq[seq[string]]  ## G×G grids of room names
    mundane*: seq[Grid[char]]     ## n×n wall maps
    index*: array[char, int]      ## room name -> position in names, -1 if none

proc parse*(input: string): Data =
  for c in low(char) .. high(char): result.index[c] = -1
  let b = blocks(input)
  for i in countup(0, b.len - 3, 3):
    let name = b[i].split('"')[1][0]
    result.index[name] = result.names.len
    result.names.add(name)
    result.recursive.add(common.lines(b[i + 1]))
    result.mundane.add(parseGrid(b[i + 2]))

func live*(b: Block, s: int): bool =
  ## Whether door s leads to another door.
  for t in 0 .. 3:
    if t != s and b[s][t] >= 0: return true

func doorCell*(n, s: int): Pos =
  ## Where door s is in an n×n room.
  let m = n div 2
  [(0, m), (n - 1, m), (m, 0), (m, n - 1)][s]

## Level 0: a mundane room, by BFS between its doors.
proc mundaneBlock*(m: Grid[char]): Block =
  var cells: array[4, Pos]
  for s in 0 .. 3: cells[s] = doorCell(m.w, s)
  let dist = pairwiseDistances(maze(m), cells)
  for a in 0 .. 3:
    for b in 0 .. 3: result[a][b] = dist[a][b]

type Wiring* = object
  ## The doors of a room's sub-rooms and how they connect: door s of sub-room
  ## q = r * G + c is node q * 4 + s.
  graph*: Graph
  outer*: array[4, int]   ## the room's own doors: the middle sub-room's on each side

proc wire*(d: Data, sub: seq[Block], grid: seq[string]): Wiring =
  let g = grid.len
  template blk(r, c: int): Block = sub[d.index[grid[r][c]]]
  var edges: seq[Edge]
  for r in 0 ..< g:
    for c in 0 ..< g:
      let q = r * g + c
      let b = blk(r, c)
      for s in 0 .. 3:
        for t in 0 .. 3:
          if s != t and b[s][t] >= 0: edges.add((q * 4 + s, q * 4 + t, 1))
      if c + 1 < g and b.live(1) and blk(r, c + 1).live(0):
        edges.add((q * 4 + 1, (q + 1) * 4, 1))
        edges.add(((q + 1) * 4, q * 4 + 1, 1))
      if r + 1 < g and b.live(3) and blk(r + 1, c).live(2):
        edges.add((q * 4 + 3, (q + g) * 4 + 2, 1))
        edges.add(((q + g) * 4 + 2, q * 4 + 3, 1))
  result.graph = initGraph(g * g * 4, edges)
  let m = g div 2
  result.outer = [(m * g) * 4, (m * g + g - 1) * 4 + 1, m * 4 + 2, ((g - 1) * g + m) * 4 + 3]

## The route between each pair of a room's doors, by BFS through its sub-rooms
## (whose tables are `sub`, indexed like Data.names).
proc routes*(d: Data, sub: seq[Block], grid: seq[string]): Recipe =
  let w = wire(d, sub, grid)
  let g = grid.len
  var parent = newSeq[int](w.graph.len)
  for a in 0 .. 3:
    for x in parent.mitems: x = -1
    for (u, _, p) in bfs(w.graph, w.outer[a]): parent[u] = p
    for b in 0 .. 3:
      result[a][b] = ((if a == b: 0 else: -1), @[])
      if a == b or parent[w.outer[b]] < 0: continue
      var r: Route = (0, @[])
      var v = w.outer[b]
      while v != w.outer[a]:
        let u = parent[v]
        if u div 4 == v div 4:
          let q = u div 4
          r.uses.add((d.index[grid[q div g][q mod g]], u mod 4, v mod 4))
        else: inc(r.steps)
        v = u
      result[a][b] = r

## A room's table one level up: its recipe summed over the tables below.
func replay*(sub: seq[Block], r: Recipe): Block =
  for a in 0 .. 3:
    for b in 0 .. 3:
      result[a][b] = r[a][b].steps
      if r[a][b].steps >= 0:
        for (room, x, y) in r[a][b].uses: result[a][b] += sub[room][x][y]

type Level = object
  d: ptr Data
  cur: seq[Block]        ## the level below
  recipes: seq[Recipe]   ## one per room

## All rooms' tables after each level, 0 (mundane) to `levels`; routes are
## searched for the first `search` levels (rooms in parallel) and reused
## after that.
iterator levels*(d: Data, levels: int, search = 2): seq[Block] =
  var w = Level(d: d.addr, cur: newSeq[Block](d.names.len), recipes: newSeq[Recipe](d.names.len))
  shards(d.names.len, w.addr) do (i: int, w: ptr Level):
    w.cur[i] = mundaneBlock(w.d.mundane[i])
  yield w.cur
  for k in 1 .. levels:
    if k <= search:
      shards(d.names.len, w.addr) do (i: int, w: ptr Level):
        w.recipes[i] = routes(w.d[], w.cur, w.d.recursive[i])
    var next: seq[Block]
    for r in w.recipes: next.add(replay(w.cur, r))
    w.cur = next
    yield w.cur

## Fewest steps across a room from its left door to its right door.
func across*(b: Block): int = b[0][1]

proc part1*(d: Data): int =
  # the workshop is room T recursive (level 1), then 8 more expansions
  var last: seq[Block]
  for blocks in levels(d, 9): last = blocks
  across(last[d.index['T']])

proc part2*(d: Data): int =
  0

when isMainModule:
  import std/unittest

  const sample1 = """
Room "T":

92tt9
2929t
TTt2T
ttt29
99t9t

##.##
##..#
..#..
#...#
##.##


Room "t":

t9tt9
9t2tt
t9t9t
tt22t
9tt29

##.##
##..#
..#..
#..##
##.##


Room "9":

92229
ttt9t
t2ttt
t9t29
9tt9t

##.##
###.#
..#..
#.###
##.##


Room "2":

92299
222t2
222t2
9t222
29229

##.##
#..##
..#..
##..#
##.##
"""

  test "part 1":
    check $part1(parse(sample1)) == "19472200"

  test "reused routes match searching every level":
    let d = parse(sample1)
    var full, fast: seq[seq[Block]]
    for b in levels(d, 9, search = 9): full.add(b)
    for b in levels(d, 9): fast.add(b)
    check fast == full

  # @part2 – `nimble part2 12` adds the part 2 test here
