## Advent of Code 2026, day 3: https://adventofcode.com/2026/day/3

import common, par

type Data* = object
  lines*: seq[string]

proc parse*(input: string): Data =
  Data(lines: input.lines)

## Squares with side length 1, as (row, col, side).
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

proc valid(d: Data, x, y: int): bool =
  y >= 0 and y < d.lines.len and x >= 0 and x < d.lines[y].len and d.lines[y][x] == '#'

## All trees as (x, y) in reading order, so a later tree is never above an earlier one.
proc trees*(d: Data): seq[(int, int)] =
  for y, line in d.lines:
    for x, ch in line:
      if ch == '#': result.add (x, y)

## All rotated pairs of trees forming the top edge of a square.
iterator rotatedFrom(d: Data, trees: seq[(int, int)], i: int): tuple[row, col, dx, dy: int] =
  let (x1, y1) = trees[i]
  for j in i + 1 ..< trees.len:
    let (x2, y2) = trees[j]
    let (dx, dy) = (x2 - x1, y2 - y1)
    if dx > 0 and d.valid(x2 - dy, y2 + dx) and d.valid(x1 - dy, y1 + dx):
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
  # Stride to balance the work across shards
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

  test "part 2":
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
