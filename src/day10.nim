import common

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
    maze*: Maze
    exit*: Grid[int]          ## distance to the shelter
    local*: Grid[int]         ## a tile's index within its compartment
    cells*: seq[seq[Pos]]     ## robot -> the tiles of its compartment
    radix*: seq[int]          ## place value of each robot in a packed state
  State* = object
    k*: int                   ## packed positions (wrapped: hashed, not array-indexed)

func hash*(s: State): Hash = hash(s.k)

proc initFleet*(g: Grid[char]): tuple[f: Fleet, start: State] =
  var f = Fleet(maze: maze(g), exit: exitDist(g), local: newGrid[int](g.w, g.h))
  var place = 1
  for p, c in g:
    if c == '@':
      let cells = reachable(f.maze, p)  # BFS order: the start is cell 0, so packs to 0
      for i, q in cells: f.local[q] = i
      f.cells.add(cells)
      f.radix.add(place)
      place *= cells.len
  (f, State())

func pos*(f: Fleet, s: State, r: int): Pos =
  f.cells[r][s.k div f.radix[r] mod f.cells[r].len]

## Broadcast one instruction to every robot; robots facing a wall stay put.
func move*(f: Fleet, s: State, dir: Pos): State =
  for r in 0 ..< f.cells.len:
    let p = f.pos(s, r)
    let q = if f.maze.isOpen(p + dir): p + dir else: p
    result.k += f.local[q] * f.radix[r]

iterator adj*(f: Fleet, s: State): State =
  for dir in Dirs4:
    let t = f.move(s, dir)
    if t != s: yield t

## Lower bound on the instructions left: the robot furthest from its shelter.
func remaining*(f: Fleet, s: State): int =
  for r in 0 ..< f.cells.len: result = max(result, f.exit[f.pos(s, r)])

proc broadcast*(g: Grid[char]): int =
  let (f, start) = initFleet(g)
  for (s, d, _) in astar(f, start, proc(s: State): int = f.remaining(s)):
    if f.remaining(s) == 0: return d
  -1

proc part2*(d: Data): int =
  result = 1
  for g in d.mazes: result *= broadcast(g)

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
