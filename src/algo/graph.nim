## Graphs: a search protocol, dense per-state storage, ready-made graph types
## and the searches – BFS, Dijkstra (bucket queue / heap), A*, search trees
## and paths, pairwise distances, components.
##
## **Protocol.** Anything `g` can be searched once you define for it
##
##   iterator adj(g: G, s: S): S             # neighbours (unit cost)
##   iterator edges(g: G, s: S): (S, int)    # or: weighted, non-negative ints
##
## (`edges` falls back to `adj` with cost 1, so weighted searches work on
## unweighted graphs). States `S` are anything hashable; per-state data is
## stored densely when possible – much faster than hashing:
##   S = int  → arrays of `len(g)` (define `len`; pack states yourself:
##              `pos.y * w * 4 + pos.x * 4 + dir` is the classic)
##   S = Pos  → arrays of g.w × g.h (Grid, Maze and CostGrid have them)
##   else     → hash tables.
##
## The searches are iterators yielding each state when it's settled, nearest
## first, with its distance and parent – solutions stop early with `break`,
## visualisations replay them frame by frame. Dijkstra and A* use Dial's
## bucket queue (small integer costs, the AoC norm); `dijkstraHeap` for huge
## costs.

import std/[tables, sequtils, algorithm]
import ../grids, queues

export tables

# ---------------------------------------------------------------------------
# Storage

type NodeMap*[S, V] = object
  ## Per-state values with a default for unseen states (see module doc).
  when S is SomeInteger:
    data*: seq[V]
  elif S is Pos:
    w*: int
    data*: seq[V]
  else:
    tab*: Table[S, V]
    fill*: V

proc initNodeMap*[S, V, G](g: G, fill: V): NodeMap[S, V] =
  ## A map over the states of `g`, every entry `fill`: a flat array for int states (with `len(g)`), a table otherwise.
  mixin len
  when S is SomeInteger:
    result.data = newSeqWith(g.len, fill)
  elif S is Pos:
    result.w = g.w
    result.data = newSeqWith(g.w * g.h, fill)
  else:
    result.fill = fill

func `[]`*[S, V](m: NodeMap[S, V], s: S): V {.inline.} =
  when S is SomeInteger: m.data[s]
  elif S is Pos: m.data[s[1] * m.w + s[0]]  # (positional: also for anonymous (x, y) tuples)
  else: m.tab.getOrDefault(s, m.fill)

proc `[]=`*[S, V](m: var NodeMap[S, V], s: S, v: V) {.inline.} =
  when S is SomeInteger: m.data[s] = v
  elif S is Pos: m.data[s[1] * m.w + s[0]] = v
  else: m.tab[s] = v

proc slot[S, V](m: var NodeMap[S, V], s: S): var V {.inline.} =
  when S is SomeInteger: m.data[s]
  elif S is Pos: m.data[s[1] * m.w + s[0]]
  else: m.tab.mgetOrPut(s, m.fill)

proc lower*[S, V](m: var NodeMap[S, V], s: S, v: V): bool {.inline.} =
  ## Set `s` to `v` if that's below its current value (one lookup); whether it was.
  let x = addr(m.slot(s))
  result = v < x[]
  if result: x[] = v

# ---------------------------------------------------------------------------
# Ready-made graphs

type
  Maze* = object
    ## A character grid where `walls` are blocked; 4-neighbour moves.
    grid*: Grid[char]
    walls*: set[char]

  CostGrid* = object
    ## Entering a cell costs its value; negative cells are walls.
    grid*: Grid[int]

  Edge* = tuple[a, b, w: int]

  Graph* = object
    ## Compressed adjacency (CSR) over nodes 0 ..< len: all edges in one
    ## array, grouped by source. Build with `initGraph` or a `GraphBuilder`.
    off: seq[int32]
    dst: seq[int32]
    wt: seq[int]   # empty when all weights are 1

func maze*(g: Grid[char], walls = {'#'}): Maze =
  ## A character grid as a graph: 4-neighbour moves between non-`walls` cells.
  Maze(grid: g, walls: walls)
func w*(m: Maze): int {.inline.} = m.grid.w
func h*(m: Maze): int {.inline.} = m.grid.h
func isOpen*(m: Maze, p: Pos): bool {.inline.} =
  ## Whether `p` is on the grid and not a wall.
  p in m.grid and m.grid[p] notin m.walls

iterator adj*(m: Maze, p: Pos): Pos =
  for d in Dirs4:
    let q = p + d
    if m.isOpen(q): yield q

func costGrid*(g: Grid[int]): CostGrid =
  ## An int grid as a weighted graph: entering a cell costs its value.
  CostGrid(grid: g)
func w*(c: CostGrid): int {.inline.} = c.grid.w
func h*(c: CostGrid): int {.inline.} = c.grid.h

iterator edges*(c: CostGrid, p: Pos): (Pos, int) =
  for q in c.grid.neighbors(p):
    if c.grid[q] >= 0: yield (q, c.grid[q])

proc initGraph*(n: int, edges: openArray[Edge], directed = true): Graph =
  ## Undirected graphs store each edge both ways.
  let m = if directed: edges.len else: 2 * edges.len
  result.off = newSeq[int32](n + 1)
  result.dst = newSeq[int32](m)
  var weighted = false
  for e in edges:
    inc result.off[e.a + 1]
    if not directed: inc result.off[e.b + 1]
    if e.w != 1: weighted = true
  for i in 1 .. n: result.off[i] += result.off[i - 1]
  if weighted: result.wt = newSeq[int](m)
  var fill = result.off[0 ..< n]
  template put(u, v, w: int) =
    result.dst[fill[u]] = v.int32
    if weighted: result.wt[fill[u]] = w
    inc fill[u]
  for e in edges:
    put(e.a, e.b, e.w)
    if not directed: put(e.b, e.a, e.w)

func len*(g: Graph): int {.inline.} = g.off.len - 1
func degree*(g: Graph, u: int): int {.inline.} =
  ## Number of edges out of `u`.
  int(g.off[u + 1] - g.off[u])

func neighbor*(g: Graph, u, i: int): int {.inline.} = g.dst[g.off[u] + i].int
  ## The i-th out-neighbour of u (0 ..< degree).

func weight*(g: Graph, u, i: int): int {.inline.} =
  ## Weight of the `i`-th edge out of `u`.
  if g.wt.len > 0: g.wt[g.off[u] + i] else: 1

iterator adj*(g: Graph, u: int): int =
  for i in g.off[u] ..< g.off[u + 1]: yield g.dst[i].int

iterator edges*(g: Graph, u: int): (int, int) =
  for i in g.off[u] ..< g.off[u + 1]:
    yield (g.dst[i].int, if g.wt.len > 0: g.wt[i] else: 1)

func edgeList*(g: Graph): seq[Edge] =
  ## All stored (directed) edges.
  for u in 0 ..< g.len:
    for (v, w) in g.edges(u): result.add (u, v, w)

func reversed*(g: Graph): Graph =
  ## Every edge turned around.
  var es = g.edgeList
  for e in es.mitems: swap(e.a, e.b)
  initGraph(g.len, es)

iterator edges*[G, S](g: G, s: S): (S, int) =
  ## Fallback: `adj` with unit costs.
  mixin adj
  for t in g.adj(s): yield (t, 1)

# ---------------------------------------------------------------------------
# Names → dense ids

type
  Ids*[K] = object
    ## Interns keys (names, coordinates...) as 0, 1, 2, ...
    index*: Table[K, int]
    keys*: seq[K]

  GraphBuilder*[K] = object
    ids*: Ids[K]
    edges*: seq[Edge]

proc id*[K](ix: var Ids[K], k: K): int =
  ## The id of `k`, assigning the next one if it's new.
  result = ix.index.mgetOrPut(k, ix.keys.len)
  if result == ix.keys.len: ix.keys.add k

func `[]`*[K](ix: Ids[K], k: K): int = ix.index[k]
func len*[K](ix: Ids[K]): int = ix.keys.len
func key*[K](ix: Ids[K], i: int): K =
  ## The key that got id `i`.
  ix.keys[i]

proc addEdge*[K](b: var GraphBuilder[K], x, y: K, w = 1) =
  ## Edge between named nodes `x` and `y` (created on first use).
  b.edges.add (b.ids.id(x), b.ids.id(y), w)

proc addNode*[K](b: var GraphBuilder[K], x: K): int {.discardable.} =
  ## Id of the named node `x`, creating it if needed.
  b.ids.id(x)

proc build*[K](b: GraphBuilder[K], directed = true): Graph =
  ## The CSR graph of everything added so far.
  initGraph(b.ids.len, b.edges, directed)

# ---------------------------------------------------------------------------
# Searches

type
  Settled*[S] = tuple[node: S, dist: int, parent: S]
    ## A settled state; `parent == node` for the starts.

  SearchTree*[S] = object
    ## Distances (-1: not reached) and parents of a finished search.
    dist*: NodeMap[S, int]
    parent*: NodeMap[S, S]

iterator bfsMulti*[G, S](g: G, starts: openArray[S]): Settled[S] =
  ## Breadth-first, by unit-cost distance from the nearest start.
  mixin adj
  var dist = initNodeMap[S, int, G](g, -1)
  var queue: seq[(S, S)]  # flat FIFO with a read index
  for s in starts:
    if dist[s] < 0:
      dist[s] = 0
      queue.add (s, s)
  var head = 0
  while head < queue.len:
    let (u, p) = queue[head]
    inc head
    let d = dist[u]
    yield (u, d, p)
    for v in g.adj(u):
      if dist[v] < 0:
        dist[v] = d + 1
        queue.add (v, u)

iterator bfs*[G, S](g: G, start: S): Settled[S] =
  ## States reachable from `start` in breadth-first order (unit costs), with distance and parent.
  for v in bfsMulti(g, [start]): yield v

template dijkstraImpl(Queue: untyped) =
  mixin edges
  var dist = initNodeMap[S, int, G](g, high(int))
  var done = initNodeMap[S, bool, G](g, false)
  var q: Queue[(S, S)]
  for s in starts:
    if dist[s] != 0:
      dist[s] = 0
      q.push(0, (s, s))
  while q.len > 0:
    let (d, e) = q.pop
    let (u, p) = e
    if done[u] or d > dist[u]: continue  # stale entry
    done[u] = true
    yield (u, d, p)
    for (v, w) in g.edges(u):
      let nd = d + w
      if nd < dist[v]:
        dist[v] = nd
        q.push(nd, (v, u))

iterator dijkstraMulti*[G, S](g: G, starts: openArray[S]): Settled[S] =
  ## Dijkstra with Dial's bucket queue: non-negative integer costs, total
  ## distances small enough to index an array (up to ~1e7).
  dijkstraImpl(BucketQueue)

iterator dijkstra*[G, S](g: G, start: S): Settled[S] =
  ## States reachable from `start`, nearest first (bucket queue: small non-negative costs).
  for v in dijkstraMulti(g, [start]): yield v

iterator dijkstraHeapMulti*[G, S](g: G, starts: openArray[S]): Settled[S] =
  ## Dijkstra with a binary heap, for large costs.
  dijkstraImpl(PrioQueue)

iterator dijkstraHeap*[G, S](g: G, start: S): Settled[S] =
  ## As `dijkstra`, with a binary heap for large costs.
  for v in dijkstraHeapMulti(g, [start]): yield v

iterator astar*[G, S](g: G, start: S, h: proc(s: S): int {.gcsafe.}): Settled[S] =
  ## A*: like Dijkstra but expands states in order of dist + h(state), where
  ## h never overestimates the remaining cost and is consistent (manhattan
  ## distance on grids). Stop at the goal with `break`.
  ## Consistency means a settled state never improves, so queue entries carry
  ## their distance and an entry is stale iff it's above the best known one.
  mixin edges
  var dist = initNodeMap[S, int, G](g, high(int))
  var q: BucketQueue[(S, S, int)]
  dist[start] = 0
  q.push(h(start), (start, start, 0))
  while q.len > 0:
    let (_, e) = q.pop()
    let (u, p, d) = e
    if d > dist[u]: continue  # stale entry
    yield (u, d, p)
    for (v, w) in g.edges(u):
      let nd = d + w
      if dist.lower(v, nd): q.push(nd + h(v), (v, u, nd))

proc treeOf[G, S](g: G): SearchTree[S] =
  SearchTree[S](dist: initNodeMap[S, int, G](g, -1), parent: initNodeMap[S, S, G](g, default(S)))

proc bfsTree*[G, S](g: G, start: S): SearchTree[S] =
  ## Distances and parents of everything reachable from `start` (see `path`).
  result = treeOf[G, S](g)
  for (u, d, p) in bfs(g, start):
    result.dist[u] = d
    result.parent[u] = p

proc dijkstraTree*[G, S](g: G, start: S): SearchTree[S] =
  ## As `bfsTree`, by Dijkstra.
  result = treeOf[G, S](g)
  for (u, d, p) in dijkstra(g, start):
    result.dist[u] = d
    result.parent[u] = p

proc path*[S](t: SearchTree[S], goal: S): seq[S] =
  ## Start .. goal along the tree, or @[] if the goal wasn't reached.
  if t.dist[goal] < 0: return
  var s = goal
  result.add s
  while t.parent[s] != s:
    s = t.parent[s]
    result.add s
  result.reverse

proc distance*[G, S](g: G, start, goal: S): int =
  ## Shortest distance (Dijkstra, stopping at the goal), -1 if unreachable.
  for (u, d, _) in dijkstra(g, start):
    if u == goal: return d
  -1

proc shortestPath*[G, S](g: G, start, goal: S): tuple[dist: int, path: seq[S]] =
  ## Distance and one shortest path (-1 and @[] if unreachable).
  var t = treeOf[G, S](g)
  for (u, d, p) in dijkstra(g, start):
    t.dist[u] = d
    t.parent[u] = p
    if u == goal: return (d, t.path(goal))
  (-1, @[])

proc reachable*[G, S](g: G, start: S): seq[S] =
  ## States reachable from `start` (flood fill), in BFS order.
  for (u, _, _) in bfs(g, start): result.add u

proc pairwiseDistances*[G, S](g: G, points: openArray[S], heap = false): seq[seq[int]] =
  ## d[i][j] between the given points (-1 if unreachable) – shrink a big maze
  ## to the few places that matter, then search over those (e.g. `heldKarp`).
  ## `heap` searches with `dijkstraHeap`, for huge costs.
  var idx = initTable[S, seq[int]]()
  for j, b in points: idx.mgetOrPut(b, @[]).add j
  for i, a in points:
    var row = newSeqWith(points.len, -1)
    var left = points.len
    template visit(search: untyped) =
      for (u, d, _) in search(g, a):
        if u in idx:
          for j in idx[u]:
            row[j] = d
            dec left
          if left == 0: break
    if heap: visit(dijkstraHeap) else: visit(dijkstra)
    result.add row

proc components*[G, S](g: G, nodes: openArray[S]): seq[seq[S]] =
  ## Connected components among `nodes` (for undirected graphs: `adj` symmetric).
  var seen = initNodeMap[S, bool, G](g, false)
  for s in nodes:
    if seen[s]: continue
    var comp: seq[S]
    for (u, _, _) in bfs(g, s):
      seen[u] = true
      comp.add u
    result.add comp

when isMainModule:
  import std/unittest

  # 2024 day 16 (reindeer maze): states pos*4+dir, moving costs 1, turning 1000
  type Reindeer = object
    m: Maze
  func len(r: Reindeer): int = r.m.w * r.m.h * 4
  func encode(r: Reindeer, p: Pos, d: int): int = (p.y * r.m.w + p.x) * 4 + d
  iterator edges(r: Reindeer, s: int): (int, int) =
    let d = s and 3
    let c = s shr 2
    let p: Pos = (c mod r.m.w, c div r.m.w)
    let q = p + Dirs4[d]
    if r.m.isOpen(q): yield (r.encode(q, d), 1)
    yield (r.encode(p, (d + 1) and 3), 1000)
    yield (r.encode(p, (d + 3) and 3), 1000)

  # states as strings: words one letter apart (protocol iterators must be top level)
  type Words = object
    dict: seq[string]
  iterator adj(w: Words, s: string): string =
    for t in w.dict:
      var diff = 0
      for i in 0 ..< s.len: diff += ord(s[i] != t[i])
      if diff == 1: yield t

  const sample = """
###############
#.......#....E#
#.#.###.#.###.#
#.....#.#...#.#
#.###.#####.#.#
#.#.#.......#.#
#.#.#####.###.#
#...........#.#
###.#.#####.#.#
#...#.....#.#.#
#.#.#.###.#.#.#
#.....#...#.#.#
#.###.#.#.#.#.#
#S..#.....#...#
###############
"""

  test "maze bfs / astar / dijkstra agree":
    let g = parseGrid(sample)
    let m = maze(g)
    let (s, e) = (g.find('S'), g.find('E'))
    var bfsD = -1
    for (u, d, _) in bfs(m, s):
      if u == e: (bfsD = d; break)
    check bfsD == 28 and distance(m, s, e) == 28
    var astarD = -1
    for (u, d, _) in astar(m, s, proc(p: Pos): int = manhattan(p, e)):
      if u == e: (astarD = d; break)
    check astarD == 28
    let (d, path) = shortestPath(m, s, e)
    check d == 28 and path.len == 29 and path[0] == s and path[^1] == e
    check bfsTree(m, s).path(e).len == 29
    check reachable(m, s).len == components(m, [s])[0].len

  test "packed int states (2024 day 16)":
    let g = parseGrid(sample)
    let r = Reindeer(m: maze(g))
    let start = r.encode(g.find('S'), 1)  # facing east
    var best = high(int)
    for (u, d, _) in dijkstra(r, start):
      if u shr 2 == (g.find('E').y * g.w + g.find('E').x): (best = d; break)
    check best == 7036
    var heapBest = high(int)
    for (u, d, _) in dijkstraHeap(r, start):
      if u shr 2 == (g.find('E').y * g.w + g.find('E').x): (heapBest = d; break)
    check heapBest == 7036

  test "cost grid (2021 day 15)":
    let g = parseGrid("1163751742\n1381373672\n2136511328\n3694931569\n7463417111\n1319128137\n" &
                      "1359912421\n3125421639\n1293138521\n2311944581\n", proc(c: char): int = ord(c) - ord('0'))
    check distance(costGrid(g), (0, 0), (9, 9)) == 40

  test "graph builder / csr":
    var b: GraphBuilder[string]
    b.addEdge("a", "b", 4); b.addEdge("a", "c", 1); b.addEdge("c", "b", 2); b.addEdge("b", "d", 5)
    let g = b.build(directed = false)
    check g.len == 4 and g.degree(b.ids["b"]) == 3
    check distance(g, b.ids["a"], b.ids["d"]) == 8
    check shortestPath(g, b.ids["a"], b.ids["d"]).path.mapIt(b.ids.key(it)) == @["a", "c", "b", "d"]
    let pd = pairwiseDistances(g, [b.ids["a"], b.ids["b"], b.ids["d"]])
    check pd == @[@[0, 3, 8], @[3, 0, 5], @[8, 5, 0]]
    check pairwiseDistances(g, [b.ids["a"], b.ids["b"], b.ids["d"]], heap = true) == pd
    check g.reversed.len == 4
    check components(initGraph(5, [(0, 1, 1), (3, 4, 1)], directed = false), [0, 1, 2, 3, 4]).len == 3

  test "hashed states":
    let w = Words(dict: @["hot", "dot", "dog", "lot", "log", "cog", "hit"])
    check distance(w, "hit", "cog") == 4
