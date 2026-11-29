## Day 0: the demo puzzle (input in resources/day00.txt) – a template for how a
## solution exposes its algorithm so vis/vis00.nim can replay the same code.
##
## A maze with a start `S` and an exit `E`. Part 1: length of the shortest
## path. Part 2: how many cells lie on at least one shortest path.

import common

type
  Data* = object
    grid*: Grid[char]
    start*, goal*: Pos
  Visit* = tuple[pos: Pos, dist: int]

proc parse*(input: string): Data =
  result.grid = parseGrid(input)
  result.start = result.grid.find('S')
  result.goal = result.grid.find('E')

iterator bfs*(g: Grid[char], src: Pos): Visit =
  ## Cells reachable from `src` in breadth-first order with their distance.
  ## Shared by the answers below and by the visualisation.
  var dist = newGrid[int](g.w, g.h, -1)
  var queue = [src].toDeque
  dist[src] = 0
  while queue.len > 0:
    let p = queue.popFirst
    yield (p, dist[p])
    for q in g.neighbors(p):
      if g[q] != '#' and dist[q] < 0:
        dist[q] = dist[p] + 1
        queue.addLast q

proc distances*(g: Grid[char], src: Pos): Grid[int] =
  result = newGrid[int](g.w, g.h, -1)
  for (p, d) in bfs(g, src): result[p] = d

proc onShortestPaths*(d: Data): seq[Pos] =
  ## Cells with dist(S, p) + dist(p, E) == dist(S, E).
  let fromS = distances(d.grid, d.start)
  let fromE = distances(d.grid, d.goal)
  let best = fromS[d.goal]
  for p in d.grid.positions:
    if fromS[p] >= 0 and fromE[p] >= 0 and fromS[p] + fromE[p] == best: result.add p

proc part1*(d: Data): int =
  for (p, dist) in bfs(d.grid, d.start):
    if p == d.goal: return dist
  -1

proc part2*(d: Data): int =
  d.onShortestPaths.len

when isMainModule:
  import std/unittest

  const sample1 = """
#######
#S..#.#
#.#.#.#
#.....#
###.#E#
#######
"""

  test "part 1":
    check $part1(parse(sample1)) == "7"

  test "part 2":
    check $part2(parse(sample1)) == "11"
