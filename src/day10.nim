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
  Route = seq[tuple[next, k: int]]    ## cell -> next cell towards the shelter, step to it (-1 at the shelter)
  Duo = ref object
    ## Lower bounds for two robots, per pair of cells: the exact instructions
    ## they need (small pairs), or the shortest common supersequence of their
    ## routes to shelter (tree compartments), computed as the search asks.
    ra, rb: Route                     ## (SCS only)
    ea, eb: seq[int]                  ## exit distances = route lengths
    a, b: int
    memo: seq[int32]                  ## bound + 1, 0 = not computed yet
  Fleet* = object
    cells*: seq[seq[Pos]]             ## robot -> cell -> tile
    moves*: seq[seq[array[4, int]]]   ## robot -> cell -> cell after Up/Right/Down/Left
    exit*: seq[seq[int]]              ## robot -> cell -> distance to its shelter
    radix*: seq[int]                  ## place value of each robot in a packed state
    duos: seq[Duo]                    ## pair bounds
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

## A broadcast sequence contains each robot's route (its blocked steps
## skipped), so the SCS of two routes is a lower bound. A shared step advances
## both routes, otherwise one of them waits. Cell 0 is the shelter.
proc scs(d: Duo, i, j: int): int =
  let x = addr(d.memo[i + j * d.ea.len])
  if x[] > 0: return x[] - 1
  if i == 0: return d.eb[j]
  if j == 0: return d.ea[i]
  let (pi, ki) = d.ra[i]
  let (pj, kj) = d.rb[j]
  result = 1 + (if ki == kj: d.scs(pi, pj) else: min(d.scs(pi, j), d.scs(i, pj)))
  x[] = int32(result + 1)

## Lower bound on the instructions left: the slowest robot, or pair of robots.
proc remaining*(f: Fleet, s: State): int =
  for r in 0 ..< f.radix.len: result = max(result, f.exit[r][f.cell(s, r)])
  for d in f.duos: result = max(result, d.scs(f.cell(s, d.a), f.cell(s, d.b)))

## Whether robot `r`'s compartment is a tree with one shelter: then the robot
## has a unique route to it, along decreasing exit distance.
func isTree(f: Fleet, r: int): bool =
  var ends, shelters = 0
  for c, ms in f.moves[r]:
    for t in ms:
      if t != c: inc(ends)
    if f.exit[r][c] == 0: inc(shelters)
  ends == 2 * (f.moves[r].len - 1) and shelters == 1

## Fills `d` with the exact instructions its robots alone need: a BFS back from the goal.
proc exact(f: Fleet, d: Duo) =
  let duo = Fleet(moves: @[f.moves[d.a], f.moves[d.b]], radix: @[1, d.ea.len])
  var back: seq[Edge]
  var goals: seq[int]
  for s in 0 ..< duo.len:
    if d.ea[s mod d.ea.len] == 0 and d.eb[s div d.ea.len] == 0: goals.add(s)
    for t in duo.adj(s): back.add((t, s, 1))
  for x in d.memo.mitems: x = 1       # out of reach: 0 is still a lower bound
  for (s, dist, _) in bfsMulti(initGraph(duo.len, back), goals): d.memo[s] = int32(dist + 1)

func route(f: Fleet, r: int): Route =
  for c, ms in f.moves[r]:
    result.add((0, -1))
    for k, t in ms:
      if f.exit[r][t] == f.exit[r][c] - 1: result[^1] = (t, k)

const exactPairs = 512                  ## pair states up to which exact bounds pay off

proc initFleet*(g: Grid[char]): tuple[f: Fleet, start: State] =
  let m = maze(g)
  let dist = exitDist(g)
  var local = newGrid[int](g.w, g.h)  # a tile's cell index within its compartment
  var place = 1
  for p, c in g:
    if c == '@':
      let cells = reachable(m, p).sortedByIt(dist[it])  # exit order: the shelter is 0
      for i, q in cells: local[q] = i
      var moves = newSeq[array[4, int]](cells.len)
      for i, q in cells:
        for k, dir in Dirs4: moves[i][k] = (if m.isOpen(q + dir): local[q + dir] else: i)
      result.f.cells.add(cells)
      result.f.moves.add(moves)
      result.f.exit.add(cells.mapIt(dist[it]))
      result.f.radix.add(place)
      result.start.k += local[p] * place
      place *= cells.len
  let f = result.f
  for a in 0 ..< f.radix.len:
    for b in a + 1 ..< f.radix.len:
      let d = Duo(ea: f.exit[a], eb: f.exit[b], a: a, b: b, memo: newSeq[int32](f.moves[a].len * f.moves[b].len))
      if d.memo.len <= exactPairs: f.exact(d)
      elif f.isTree(a) and f.isTree(b): (d.ra = f.route(a); d.rb = f.route(b))
      else: continue
      result.f.duos.add(d)

## The A* over the group's states, as it settles them, up to the goal (all
## robots on shelters). With 1-2 robots the states are ints, kept in flat arrays.
iterator search*(f: Fleet, start: State): tuple[s: State, d: int, parent: State] =
  if f.radix.len <= 2:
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
