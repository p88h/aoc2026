## Advent of Code 2026, day 3: https://adventofcode.com/2026/day/3

import common, par

type Data* = object
  lines*: seq[string]

proc parse*(input: string): Data =
  Data(lines: input.lines)

# Export the steps of the algorithm (an iterator or a `step` proc on a state
# object) when they're worth visualising: vis/vis03.nim can then
# replay exactly the code that produced the answer.

## Every grid-aligned square with trees on all four corners, as (top row, left
## column, side). Each pair of trees in a row is a candidate top edge; the row
## `side` lines below must have trees under both ends.
iterator squares*(d: Data): tuple[row, col, side: int] =
  for r, line in d.lines:
    var trees: seq[int]
    for c, ch in line:
      if ch == '#': trees.add c
    for i in 0 ..< trees.len:
      for j in i + 1 ..< trees.len:
        let (a, b) = (trees[i], trees[j])
        let side = b - a
        if r + side >= d.lines.len: break  # sides only grow from here
        let below = d.lines[r + side]
        if b < below.len and below[a] == '#' and below[b] == '#':
          yield (r, a, side)

proc part1*(d: Data): int =
  for _ in d.squares: inc result

proc tree(d: Data, x, y: int): bool =
  y >= 0 and y < d.lines.len and x >= 0 and x < d.lines[y].len and d.lines[y][x] == '#'

## All trees as (x, y) in reading order, so a later tree is never above an earlier one.
proc trees(d: Data): seq[(int, int)] =
  for y, line in d.lines:
    for x, ch in line:
      if ch == '#': result.add (x, y)

## Squares at any rotation whose top-left corner A is trees[i], as A = (row,
## col) and the edge vector (dx, dy) to the next corner B. Brute force over
## the later trees: A→B is the edge pointing right and (weakly) down – exactly
## one per square – and the other two corners sit at B and A moved by (-dy, dx).
iterator rotatedFrom(d: Data, trees: seq[(int, int)], i: int): tuple[row, col, dx, dy: int] =
  let (x1, y1) = trees[i]
  for j in i + 1 ..< trees.len:
    let (x2, y2) = trees[j]
    let (dx, dy) = (x2 - x1, y2 - y1)
    if dx > 0 and d.tree(x2 - dy, y2 + dx) and d.tree(x1 - dy, y1 + dx):
      yield (y1, x1, dx, dy)

iterator rotated*(d: Data): tuple[row, col, dx, dy: int] =
  let trees = d.trees
  for i in 0 ..< trees.len:
    for sq in d.rotatedFrom(trees, i): yield sq

const nShards = 64

type Work = object
  d: ptr Data
  trees: seq[(int, int)]
  counts: array[nShards, int]

proc part2*(d: Data): int =
  # Shard s takes corners A = trees[s], trees[s + nShards], ...: early trees
  # have the most partners, so striding keeps the shards evenly loaded.
  var w = Work(d: d.addr, trees: d.trees)
  shards(nShards, w.addr) do (s: int, w: ptr Work):
    var n = 0
    for i in countup(s, w.trees.high, nShards):
      for _ in w.d[].rotatedFrom(w.trees, i): inc n
    w.counts[s] = n
  w.counts.sum

when isMainModule:
  import std/unittest

  test "part 1":
    const examples = [
      ("#...#\n.....\n.....\n.....\n#...#", 1),
      (".#..#\n.....\n.....\n.#..#\n.....", 1),
      (".....\n.....\n.##..\n.##..\n.....", 1),
      ("#.###\n.##.#\n##.##\n.#.#.\n.##.#", 1),
      ("#..#\n.##.\n.##.\n#..#", 2),
      ("#...#\n.....\n..#.#\n.....\n#.#.#", 2),
      ("#...#..\n.......\n..#...#\n.......\n#...#..\n.......\n..#...#", 2),
      (".##..\n.##.#\n.....\n#.##.\n..##.", 2),
      ("#.#.#\n.....\n#.#.#\n.....\n#.#.#", 5),
      ("#####\n#####\n#####\n#####\n#####", 30),
    ]
    for (map, count) in examples:
      check part1(parse(map)) == count

  const sample2 = """
..#....
....#..
.#....#
...#...
#....#.
..#....
....#..
"""

  test "part 2":
    check $part2(parse(sample2)) == "6"
    const examples = [
      ("#...#\n.....\n.....\n.....\n#...#", 1),
      (".#...\n....#\n.....\n#....\n...#.", 1),
      ("..#..\n.....\n#...#\n.....\n..#..", 1),
      ("....#..\n.......\n#......\n.......\n......#\n.......\n..#....", 1),
      ("#..#..#\n.......\n.......\n#..#..#\n.......\n.......\n#..#..#", 6),
      ("#.###\n.##.#\n##.##\n.#.#.\n.##.#", 5),
      ("#######\n#######\n#######\n#######\n#######\n#######\n#######", 196),
    ]
    for (map, count) in examples:
      check part2(parse(map)) == count
