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

## Tree columns per row, ascending.
proc rows*(d: Data): seq[seq[int]] =
  result = newSeq[seq[int]](d.lines.len)
  for y, line in d.lines:
    for x, ch in line:
      if ch == '#': result[y].add x

## All squares with corner A in row y1, A left to right. Edge A→B, then both sides turned
## 90°: B lies right of A, at most x1 rows down (so D stays on the map) and less than
## h - y2 to the right (so C does). For each row below, `start` keeps the first tree right
## of the previous A – A only moves right, so the starts only move forward.
iterator rotatedRow(d: Data, rows: seq[seq[int]], y1: int): tuple[row, col, dx, dy: int] =
  let h = rows.len
  var start = newSeq[int](h - y1)
  for x1 in rows[y1]:
    for dy in 0 .. min(h - 1 - y1, x1):
      let y2 = y1 + dy
      template xs: untyped = rows[y2]
      var k = start[dy]
      while k < xs.len and xs[k] <= max(x1, dy - 1): inc k   # B right of A, C's column >= 0
      start[dy] = k
      while k < xs.len and xs[k] - x1 < h - y2:
        let dx = xs[k] - x1
        if d.valid(xs[k] - dy, y2 + dx) and d.valid(x1 - dy, y1 + dx): yield (y1, x1, dx, dy)
        inc k

## All rotated squares, corner A in reading order.
iterator rotated*(d: Data): tuple[row, col, dx, dy: int] =
  let rows = d.rows
  for y in 0 ..< rows.len:
    for sq in d.rotatedRow(rows, y): yield sq

type Work = object
  d: ptr Data
  rows: seq[seq[int]]
  counts: seq[int]

proc part2*(d: Data): int =
  # One shard per row of corner A; they're handed out in order, so the busiest (top) rows go first
  var w = Work(d: d.addr, rows: d.rows, counts: newSeq[int](d.lines.len))
  shards(w.rows.len, w.addr) do (y: int, w: ptr Work):
    var n = 0
    for _ in w.d[].rotatedRow(w.rows, y): inc n
    w.counts[y] = n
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
