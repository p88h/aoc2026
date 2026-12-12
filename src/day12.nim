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
##
## Past the first levels the blocks keep their shape and the shortest routes
## take the same turns at every level, only through bigger rooms: each route is
## kept as a recipe (the sub-room door pairs it crosses, plus its steps across
## walls), and once a level's recipes repeat the previous level's, the next
## tables are those recipes summed over the tables below – no more searching.
## (A route is only guaranteed shortest at the levels actually searched; the
## sample test checks the replayed tables against a full search.)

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

## The doors that reach some other door.
func live(dist: seq[seq[int]]): seq[int] =
  for a in 0 ..< dist.len:
    for b in 0 ..< dist.len:
      if a != b and dist[a][b] >= 0:
        result.add(a)
        break

## The block of the live doors.
func pick(doors: seq[Door], dist: seq[seq[int]], keep: seq[int]): Block =
  for a in keep:
    result.doors.add(doors[a])
    var row: seq[int]
    for b in keep: row.add(dist[a][b])
    result.dist.add(row)

## The openings of a mundane room: its doors and their cells.
proc openings*(m: Grid[char]): (seq[Door], seq[Pos]) =
  let n = m.w
  template door(side, pos: int, cell: Pos) =
    if m[cell] == '.':
      result[0].add((side, pos))
      result[1].add(cell)
  for i in 0 ..< n:
    door(0, i, (0, i))
    door(1, i, (n - 1, i))
    door(2, i, (i, 0))
    door(3, i, (i, n - 1))

## Level 0: a mundane room, by BFS between its openings.
proc mundaneBlock*(m: Grid[char]): Block =
  let (doors, cells) = openings(m)
  let dist = pairwiseDistances(maze(m), cells)
  pick(doors, dist, live(dist))

type
  Wiring* = object
    ## The graph inside a level-k room: the doors of its level-(k-1) sub-rooms.
    graph*: Graph
    first*: seq[int]     ## the doors of sub-room (r, c) are nodes first[r * G + c] ..
    outer*: seq[int]     ## nodes on the room's own boundary
    doors*: seq[Door]    ## and their doors there
    places*: seq[Place]  ## and where those come from
  Place* = tuple[side, along, room, door: int]
    ## An outer door: door `door` of sub-room type `room`, the `along`-th on `side`
  Use* = tuple[room, a, b: int]
    ## A route crossing a sub-room of type `room` from its door a to door b
  Route* = tuple[steps: int, uses: seq[Use]]
    ## steps across walls between sub-rooms; steps -1: no route
  Recipe* = object
    ## How a block is made from the blocks a level below.
    places*: seq[Place]
    routes*: seq[seq[Route]]

## The wiring of a room whose recursive grid is `grid`, from the blocks of the
## level below (`sub`, indexed like Data.names) each `side` cells wide.
proc wire*(d: Data, sub: seq[Block], grid: seq[string], side: int): Wiring =
  let g = grid.len
  result.first = newSeq[int](g * g + 1)
  for k in 0 ..< g * g:
    result.first[k + 1] = result.first[k] + sub[d.index[grid[k div g][k mod g]]].doors.len
  proc blk(r, c: int): lent Block = sub[d.index[grid[r][c]]]
  var edges: seq[Edge]
  for r in 0 ..< g:
    for c in 0 ..< g:
      let b = blk(r, c)
      let base = result.first[r * g + c]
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
            if other == (opp, door.pos): edges.add((base + a, result.first[nr * g + nc] + e, 1))
        else:
          let along = if door.side < 2: r else: c
          result.outer.add(base + a)
          result.doors.add((door.side, along * side + door.pos))
          result.places.add((door.side, along, d.index[grid[r][c]], a))
  result.graph = initGraph(result.first[^1], edges)

## One level up: Dijkstra between the boundary doors of the wiring, and the
## recipe of the routes it found.
proc expand*(d: Data, sub: seq[Block], grid: seq[string], side: int): (Block, Recipe) =
  let w = wire(d, sub, grid, side)
  let g = grid.len
  var cell = newSeq[int](w.graph.len)        # node -> sub-room
  for q in 0 ..< g * g:
    for u in w.first[q] ..< w.first[q + 1]: cell[u] = q
  var dist = newSeq[seq[int]](w.outer.len)
  var parents = newSeq[seq[int]](w.outer.len)
  for i, s in w.outer:
    dist[i] = newSeq[int](w.outer.len)
    parents[i] = newSeq[int](w.graph.len)
    var at = newSeq[int](w.graph.len)
    for x in at.mitems: x = -1
    for (u, du, p) in dijkstraHeap(w.graph, s):
      at[u] = du
      parents[i][u] = p
    for j, t in w.outer: dist[i][j] = at[t]
  let keep = live(dist)
  var recipe: Recipe
  for a in keep:
    recipe.places.add(w.places[a])
    var row: seq[Route]
    for b in keep:
      var r: Route = (dist[a][b].clamp(-1, 0), @[])   # -1 none, 0 a door to itself
      if a != b and dist[a][b] >= 0:
        r.steps = 0
        var v = w.outer[b]
        while v != w.outer[a]:
          let u = parents[a][v]
          if cell[u] == cell[v]:
            let q = cell[u]
            r.uses.add((d.index[grid[q div g][q mod g]], u - w.first[q], v - w.first[q]))
          else: inc(r.steps)
          v = u
      row.add(r)
    recipe.routes.add(row)
  (pick(w.doors, dist, keep), recipe)

## One level up by an earlier level's recipe.
func replay*(sub: seq[Block], r: Recipe, side: int): Block =
  for p in r.places: result.doors.add((p.side, p.along * side + sub[p.room].doors[p.door].pos))
  for row in r.routes:
    var dist: seq[int]
    for (steps, uses) in row:
      var x = steps
      if steps >= 0:
        for (room, a, b) in uses: x += sub[room].dist[a][b]
      dist.add(x)
    result.dist.add(dist)

type Level = object
  d: ptr Data
  cur: seq[Block]      ## the level below
  next: seq[Block]     ## being built, one slot per room
  recipes: seq[Recipe] ## and how
  side: int            ## width of a block below, in cells

## All rooms reduced to blocks after each level, 0 (mundane) to `levels`;
## the rooms of a level are independent, one shard each. With `replay`, once
## a level's recipes repeat, the rest are replayed instead of searched.
iterator levels*(d: Data, levels: int, replay = true): seq[Block] =
  var w = Level(d: d.addr, next: newSeq[Block](d.names.len), side: d.mundane[0].w)
  shards(d.names.len, w.addr) do (i: int, w: ptr Level):
    w.next[i] = mundaneBlock(w.d.mundane[i])
  yield w.next
  var stable = false
  for _ in 1 .. levels:
    w.cur = move(w.next)
    w.next = newSeq[Block](d.names.len)
    if stable:
      for i in 0 ..< d.names.len: w.next[i] = replay(w.cur, w.recipes[i], w.side)
    else:
      let before = move(w.recipes)
      w.recipes = newSeq[Recipe](d.names.len)
      shards(d.names.len, w.addr) do (i: int, w: ptr Level):
        (w.next[i], w.recipes[i]) = expand(w.d[], w.cur, w.d.recursive[i], w.side)
      stable = replay and w.recipes == before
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

  test "replayed levels match a full search":
    let d = parse(sample1)
    var full, fast: seq[seq[Block]]
    for b in levels(d, 9, replay = false): full.add(b)
    for b in levels(d, 9): fast.add(b)
    check fast == full

  # @part2 – `nimble part2 12` adds the part 2 test here
