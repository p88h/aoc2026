## Advent of Code 2026, day 12: https://adventofcode.com/2026/day/12
##
## A room expanded k times and then deployed is a huge square, but a path only
## ever touches it through doors on its boundary, so all that matters is the
## distance between each pair of its doors. A mundane room has 4 doors (BFS
## inside it). A level-k room is a G×G grid of level-(k-1) rooms: Dijkstra over
## their doors – linked inside a sub-room by its distance table, across a
## shared wall by one step – gives the table between its own boundary doors.
## Doors that reach no other door can't be on any path and are dropped, which
## keeps every table tiny (in practice only the 4 centre doors survive).

import common, par, grids, algo/graph, std/strutils

type
  Door* = tuple[side, pos: int]   ## side 0 left, 1 right, 2 top, 3 bottom; pos in cells along it
  Block* = object
    ## A room at some expansion level, reduced to its live doors.
    doors*: seq[Door]
    dist*: seq[seq[int]]          ## between doors, -1 if not connected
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

## Keep only the doors that reach some other door.
proc prune(doors: seq[Door], dist: seq[seq[int]]): Block =
  var keep: seq[int]
  for a in 0 ..< doors.len:
    for b in 0 ..< doors.len:
      if a != b and dist[a][b] >= 0:
        keep.add(a)
        break
  for a in keep:
    result.doors.add(doors[a])
    var row: seq[int]
    for b in keep: row.add(dist[a][b])
    result.dist.add(row)

## Level 0: a mundane room, by BFS between its openings.
proc mundaneBlock*(m: Grid[char]): Block =
  let n = m.w
  var doors: seq[Door]
  var cells: seq[Pos]
  template door(side, pos: int, cell: Pos) =
    if m[cell] == '.':
      doors.add((side, pos))
      cells.add(cell)
  for i in 0 ..< n:
    door(0, i, (0, i))
    door(1, i, (n - 1, i))
    door(2, i, (i, 0))
    door(3, i, (i, n - 1))
  prune(doors, pairwiseDistances(maze(m), cells))

## One level up: a room whose recursive grid is `grid`, built from the blocks
## of the level below (`sub`, indexed like Data.names) each `side` cells wide.
proc expand*(d: Data, sub: seq[Block], grid: seq[string], side: int): Block =
  let g = grid.len
  # node ids: the doors of sub-block (r, c) start at first[r * g + c]
  var first = newSeq[int](g * g + 1)
  for k in 0 ..< g * g:
    first[k + 1] = first[k] + sub[d.index[grid[k div g][k mod g]]].doors.len
  proc blk(r, c: int): lent Block = sub[d.index[grid[r][c]]]
  var edges: seq[Edge]
  var outer: seq[int]                  # nodes on the outer boundary
  var doors: seq[Door]                 # and their doors there
  for r in 0 ..< g:
    for c in 0 ..< g:
      let b = blk(r, c)
      let base = first[r * g + c]
      for a, door in b.doors:
        for e in 0 ..< b.doors.len:
          if e != a and b.dist[a][e] >= 0: edges.add((base + a, base + e, b.dist[a][e]))
        let (nr, nc, opp) =
          case door.side
          of 0: (r, c - 1, 1)
          of 1: (r, c + 1, 0)
          of 2: (r - 1, c, 3)
          else: (r + 1, c, 2)
        if nr in 0 ..< g and nc in 0 ..< g:
          for e, other in blk(nr, nc).doors:
            if other == (opp, door.pos): edges.add((base + a, first[nr * g + nc] + e, 1))
        else:
          outer.add(base + a)
          doors.add((door.side, (if door.side < 2: r else: c) * side + door.pos))
  prune(doors, pairwiseDistances(initGraph(first[^1], edges), outer, heap = true))

type Level = object
  d: ptr Data
  cur: seq[Block]    ## the level below
  next: seq[Block]   ## being built, one slot per room
  side: int          ## width of a block below, in cells

## All rooms reduced to blocks after each level, 0 (mundane) to `levels`;
## the rooms of a level are independent, one shard each.
iterator levels*(d: Data, levels: int): seq[Block] =
  var w = Level(d: d.addr, next: newSeq[Block](d.names.len), side: d.mundane[0].w)
  shards(d.names.len, w.addr) do (i: int, w: ptr Level):
    w.next[i] = mundaneBlock(w.d.mundane[i])
  yield w.next
  for _ in 1 .. levels:
    w.cur = move(w.next)
    w.next = newSeq[Block](d.names.len)
    shards(d.names.len, w.addr) do (i: int, w: ptr Level):
      w.next[i] = expand(w.d[], w.cur, w.d.recursive[i], w.side)
    w.side *= d.recursive[0].len
    yield w.next

## Fewest steps across a block from its left side to its right side.
proc across*(b: Block): int =
  result = -1
  for a, x in b.doors:
    for e, y in b.doors:
      let w = b.dist[a][e]
      if x.side == 0 and y.side == 1 and w >= 0 and (result < 0 or w < result): result = w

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

  # @part2 – `nimble part2 12` adds the part 2 test here
