import common, par

type Data* = object
  mazes*: seq[Grid[char]]

proc parse*(input: string): Data =
  for b in input.blocks: result.mazes.add(parseGrid(b))

proc exitDist*(g: Grid[char]): Grid[int] =
  result = newGrid[int](g.w, g.h, -1)
  var shelters: seq[Pos]
  for p, c in g:
    if c == 'S': shelters.add(p)
  for (p, d, _) in bfsMulti(maze(g), shelters): result[p] = d

proc part1*(d: Data): int =
  result = 1
  for g in d.mazes:
    let dist = exitDist(g)
    var total = 0
    for p, c in g:
      if c == '@': total += dist[p]
    result *= total

type
  Fleet* = object
    cells*: seq[seq[Pos]]             ## robot -> cell -> tile
    moves*: seq[seq[array[4, int]]]   ## robot -> cell -> cell after Up/Right/Down/Left
    exit*: seq[seq[int]]              ## robot -> cell -> distance to its shelter
    radix*: seq[int]                  ## place value of each robot in a packed state
    duos*: seq[tuple[a, b: int, dist: seq[int]]]  ## exact distances of robot pairs (3+ robots)
  State* = object
    k*: int                           ## packed cells (wrapped: hashed, not array-indexed)

func hash*(s: State): Hash = hash(s.k)

## The number of packed states: few enough with 1-2 robots to search with flat arrays (int states).
func len*(f: Fleet): int = f.radix[^1] * f.moves[^1].len

func cell*(f: Fleet, s: State, r: int): int = s.k div f.radix[r] mod f.moves[r].len

## Broadcast instruction `k` (index into Dirs4) to every robot; robots facing a wall stay put.
func move*(f: Fleet, s: State, k: int): State =
  for r in 0 ..< f.radix.len: result.k += f.moves[r][f.cell(s, r)][k] * f.radix[r]

iterator adj*(f: Fleet, s: State): State =
  for k in 0 ..< 4:
    let t = f.move(s, k)
    if t != s: yield t

iterator adj*(f: Fleet, s: int): int =
  for t in f.adj(State(k: s)): yield t.k

## Lower bound on the instructions left: the slowest robot, or pair of robots.
func remaining*(f: Fleet, s: State): int =
  for r in 0 ..< f.radix.len: result = max(result, f.exit[r][f.cell(s, r)])
  for (a, b, dist) in f.duos: result = max(result, dist[f.cell(s, a) + f.cell(s, b) * f.moves[a].len])

## Instructions robots `a` and `b` alone need to both reach shelter, for every
## pair state cell(a) + cell(b) * cells(a): a BFS back from the goals.
proc duoDist(f: Fleet, a, b: int): seq[int] =
  let duo = Fleet(moves: @[f.moves[a], f.moves[b]], exit: @[f.exit[a], f.exit[b]], radix: @[1, f.moves[a].len])
  var back: seq[Edge]
  var goals: seq[int]
  for s in 0 ..< duo.len:
    if duo.remaining(State(k: s)) == 0: goals.add(s)
    for t in duo.adj(s): back.add((t, s, 1))
  result = newSeq[int](duo.len)       # 0 (still a lower bound) where the goal is out of reach
  for (s, d, _) in bfsMulti(initGraph(duo.len, back), goals): result[s] = d

proc initFleet*(g: Grid[char]): tuple[f: Fleet, start: State] =
  let m = maze(g)
  let dist = exitDist(g)
  var local = newGrid[int](g.w, g.h)  # a tile's cell index within its compartment
  var place = 1
  for p, c in g:
    if c == '@':
      let cells = reachable(m, p)     # BFS order: the start is cell 0, so packs to 0
      for i, q in cells: local[q] = i
      var moves = newSeq[array[4, int]](cells.len)
      for i, q in cells:
        for k, dir in Dirs4: moves[i][k] = (if m.isOpen(q + dir): local[q + dir] else: i)
      result.f.cells.add(cells)
      result.f.moves.add(moves)
      result.f.exit.add(cells.mapIt(dist[it]))
      result.f.radix.add(place)
      place *= cells.len
  let n = result.f.radix.len
  if n >= 3:
    for a in 0 ..< n:
      for b in a + 1 ..< n: result.f.duos.add((a, b, result.f.duoDist(a, b)))

## The A* over the group's states, as it settles them, up to the goal (all
## robots on shelters). With 1-2 robots the states are ints, kept in flat arrays.
iterator search*(f: Fleet, start: State): tuple[s: State, d: int, parent: State] =
  if f.duos.len == 0:
    for (s, d, p) in astar(f, start.k, proc(s: int): int = f.remaining(State(k: s))):
      yield (State(k: s), d, State(k: p))
      if f.remaining(State(k: s)) == 0: break
  else:
    for (s, d, p) in astar(f, start, proc(s: State): int = f.remaining(s)):
      yield (s, d, p)
      if f.remaining(s) == 0: break

proc broadcast*(g: Grid[char]): int =
  let (f, start) = initFleet(g)
  for (s, d, _) in f.search(start):
    if f.remaining(s) == 0: return d
  -1

type Work = object
  d: ptr Data
  steps: seq[int]             ## per maze

proc part2*(d: Data): int =
  var w = Work(d: d.addr, steps: newSeq[int](d.mazes.len))
  shards(d.mazes.len, w.addr) do (i: int, w: ptr Work):
    w.steps[i] = broadcast(w.d.mazes[i])
  w.steps.prod

when isMainModule:
  import std/unittest

  const sample1 = """
###################
#@#...#@....#@....#
#.#.#.#.###.#.#####
#...#.#.#.#.#.#...#
#.#####.#.#.#.#.#.#
#....S#...#S#...#S#
###################

#########################
#@..#.#@....#@..#.#@....#
#.###.#.#####.#.#.#####.#
#.....#.#...#.#.#.#.#...#
#####.#.#.###.###.#.#.###
#....S#....S#....S#....S#
#########################

#########################
#@..#...#@....#.#@......#
#.#.#.#.#.#####.#.#.#####
#.#...#.#.#.....#.#.....#
#.#######.#.###.#.#####.#
#...#...#.#...#.#.#...#.#
#.#.#.###.###.#.#.###.#.#
#.#....S#.....#S#...#..S#
#########################
"""

  test "part 1":
    check $part1(parse(sample1)) == "48384"

  test "part 2":
    check $part2(parse(sample1)) == "11424"
