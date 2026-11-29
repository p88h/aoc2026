## Graph structure on CSR graphs (nodes 0 ..< n): topological order (in
## layers), path counting in DAGs, strongly connected components, bridges,
## Euler paths, minimum spanning trees (Kruskal, step by step), all-pairs
## distances (Floyd–Warshall), Bellman–Ford with negative cycles, cliques
## (Bron–Kerbosch), longest simple paths, and compressing a maze to its
## junction graph. Recursive ones are fine for AoC-sized graphs (~1e4 deep).

import std/[algorithm, sequtils]
import ../grids, graph, dsu, bits, sorting

const Unreachable* = high(int) div 4
  ## "No path" in distance matrices (safe to add two of).

iterator topoLayers*(g: Graph): seq[int] =
  ## Kahn's algorithm by layers: first the nodes without incoming edges, then
  ## those whose predecessors are all in earlier layers... Nodes on cycles are
  ## never yielded.
  var indeg = newSeq[int](g.len)
  for u in 0 ..< g.len:
    for v in g.adj(u): inc indeg[v]
  var layer: seq[int]
  for u in 0 ..< g.len:
    if indeg[u] == 0: layer.add u
  while layer.len > 0:
    yield layer
    var next: seq[int]
    for u in layer:
      for v in g.adj(u):
        dec indeg[v]
        if indeg[v] == 0: next.add v
    layer = next

proc topoSort*(g: Graph): seq[int] =
  ## A topological order; shorter than g.len if the graph has a cycle.
  for layer in topoLayers(g): result.add layer

proc countPaths*(g: Graph, src, dst: int): int =
  ## Number of distinct paths src → dst in a DAG.
  var ways = newSeq[int](g.len)
  ways[src] = 1
  for u in topoSort(g):
    if ways[u] == 0: continue
    for v in g.adj(u): ways[v] += ways[u]
  ways[dst]

proc scc*(g: Graph): seq[seq[int]] =
  ## Strongly connected components (Tarjan, iterative), sinks first – i.e.
  ## in reverse topological order of the condensed graph.
  let n = g.len
  var index = newSeqWith(n, -1)
  var low = newSeq[int](n)
  var onStack = newSeq[bool](n)
  var next = newSeq[int](n)       # next edge to look at, per node
  var stack, call: seq[int]
  var counter = 0
  for s in 0 ..< n:
    if index[s] >= 0: continue
    template enter(u: int) =
      index[u] = counter
      low[u] = counter
      inc counter
      stack.add u
      onStack[u] = true
      call.add u
    enter(s)
    while call.len > 0:
      let u = call[^1]
      if next[u] < g.degree(u):
        let v = g.neighbor(u, next[u])
        inc next[u]
        if index[v] < 0: enter(v)
        elif onStack[v]: low[u] = min(low[u], index[v])
      else:
        discard call.pop
        if call.len > 0: low[call[^1]] = min(low[call[^1]], low[u])
        if low[u] == index[u]:
          var comp: seq[int]
          while true:
            let w = stack.pop
            onStack[w] = false
            comp.add w
            if w == u: break
          result.add comp

proc bridges*(g: Graph): seq[(int, int)] =
  ## Edges whose removal disconnects an undirected graph (no parallel edges).
  let n = g.len
  var tin = newSeqWith(n, -1)
  var low = newSeq[int](n)
  var timer = 0
  var found: seq[(int, int)]
  proc dfs(u, parent: int) =
    tin[u] = timer
    low[u] = timer
    inc timer
    var skipped = false
    for v in g.adj(u):
      if v == parent and not skipped: (skipped = true; continue)
      if tin[v] >= 0: low[u] = min(low[u], tin[v])
      else:
        dfs(v, u)
        low[u] = min(low[u], low[v])
        if low[v] > tin[u]: found.add (min(u, v), max(u, v))
  for s in 0 ..< n:
    if tin[s] < 0: dfs(s, -1)
  found

proc eulerPath*(g: Graph, start = -1): seq[int] =
  ## Hierholzer: a walk using every directed edge exactly once (an Euler
  ## circuit if one exists), as a node sequence; @[] if there is none.
  ## Starts at `start`, or at the node with one more out- than in-edge.
  let n = g.len
  var indeg = newSeq[int](n)
  var edgesTotal = 0
  for u in 0 ..< n:
    for v in g.adj(u): (inc indeg[v]; inc edgesTotal)
  var s = start
  if s < 0:
    for u in 0 ..< n:
      if g.degree(u) - indeg[u] == 1: (s = u; break)
      if s < 0 and g.degree(u) > 0: s = u
  if s < 0: return
  var next = newSeq[int](n)
  var stack = @[s]
  while stack.len > 0:
    let u = stack[^1]
    if next[u] < g.degree(u):
      stack.add g.neighbor(u, next[u])
      inc next[u]
    else:
      result.add stack.pop
  result.reverse
  if result.len != edgesTotal + 1: result.setLen(0)

iterator kruskal*(n: int, edges: openArray[Edge]): tuple[edge: Edge, joined: bool] =
  ## Kruskal step by step: edges by increasing weight, each either joining
  ## two trees or rejected (closing a cycle); stops once everything is one tree.
  var es = @edges
  es.radixSortBy(proc(e: Edge): int = e.w)
  var d = initDSU(n)
  for e in es:
    if d.sets == 1: break
    yield (e, d.union(e.a, e.b))

proc mst*(n: int, edges: openArray[Edge]): seq[Edge] =
  ## Minimum spanning forest.
  for (e, joined) in kruskal(n, edges):
    if joined: result.add e

proc floydWarshall*(n: int, edges: openArray[Edge], directed = true): seq[seq[int]] =
  ## All-pairs shortest distances (Unreachable if none), O(n³).
  result = newSeqWith(n, newSeqWith(n, Unreachable))
  for i in 0 ..< n: result[i][i] = 0
  for e in edges:
    result[e.a][e.b] = min(result[e.a][e.b], e.w)
    if not directed: result[e.b][e.a] = min(result[e.b][e.a], e.w)
  for k in 0 ..< n:
    for i in 0 ..< n:
      let dik = result[i][k]
      if dik == Unreachable: continue
      for j in 0 ..< n:
        if dik + result[k][j] < result[i][j]: result[i][j] = dik + result[k][j]

proc bellmanFord*(n: int, edges: openArray[Edge], src: int): tuple[dist: seq[int], negCycle: seq[int]] =
  ## Shortest distances allowing negative weights. If a negative cycle is
  ## reachable, `negCycle` lists its nodes (and `dist` is meaningless).
  var dist = newSeqWith(n, Unreachable)
  var parent = newSeqWith(n, -1)
  dist[src] = 0
  var last = -1
  for _ in 0 ..< n:
    last = -1
    for e in edges:
      if dist[e.a] != Unreachable and dist[e.a] + e.w < dist[e.b]:
        dist[e.b] = dist[e.a] + e.w
        parent[e.b] = e.a
        last = e.b
    if last < 0: break
  if last < 0: return (dist, @[])
  var v = last
  for _ in 0 ..< n: v = parent[v]  # step back into the cycle
  var cyc = @[v]
  var u = parent[v]
  while u != v: (cyc.add u; u = parent[u])
  cyc.reverse
  (dist, cyc)

proc adjacencyBits*(g: Graph): seq[Bits] =
  ## One bit set of neighbours per node.
  result = newSeqWith(g.len, initBits(g.len))
  for u in 0 ..< g.len:
    for v in g.adj(u): result[u].incl v

proc maximalCliques*(g: Graph, minSize = 1): seq[seq[int]] =
  ## All maximal cliques of an undirected graph with at least `minSize`
  ## nodes (Bron–Kerbosch with pivoting over bit sets).
  let adj = adjacencyBits(g)
  var found: seq[seq[int]]
  proc bk(r: seq[int], p, x: Bits) =
    if p.isEmpty:
      if x.isEmpty and r.len >= minSize: found.add r
      return
    if r.len + p.card < minSize: return
    var pivot = -1
    var most = -1
    for u in (p + x).items:
      let c = p.cardAnd(adj[u])
      if c > most: (most = c; pivot = u)
    var p = p
    var x = x
    for v in (p - adj[pivot]).items:
      bk(r & v, p * adj[v], x * adj[v])
      p.excl v
      x.incl v
  var all = initBits(g.len)
  for i in 0 ..< g.len: all.incl i
  bk(@[], all, initBits(g.len))
  found

proc maxClique*(g: Graph): seq[int] =
  ## A largest clique (sorted), branch and bound over Bron–Kerbosch.
  let adj = adjacencyBits(g)
  var best: seq[int]
  proc bk(r: seq[int], p: Bits) =
    if r.len + p.card <= best.len: return
    if p.isEmpty:
      best = r
      return
    var p = p
    for v in p.items:
      if r.len + p.card <= best.len: return
      bk(r & v, p * adj[v])
      p.excl v
  var all = initBits(g.len)
  for i in 0 ..< g.len: all.incl i
  bk(@[], all)
  best.sorted

proc longestPath*(g: Graph, src, dst: int): int =
  ## Longest simple path (sum of weights) from src to dst by exhaustive DFS
  ## over a visited bit mask – for junction graphs of up to 64 nodes; -1 if
  ## dst is unreachable.
  assert g.len <= 64
  var best = -1
  proc dfs(u: int, mask: uint64, length: int) =
    if u == dst:
      best = max(best, length)
      return
    for i in 0 ..< g.degree(u):
      let v = g.neighbor(u, i)
      if (mask and (1'u64 shl v)) == 0:
        dfs(v, mask or (1'u64 shl v), length + g.weight(u, i))
  dfs(src, 1'u64 shl src, 0)
  best

proc compressMaze*(m: Maze, keep: openArray[Pos]): tuple[graph: Graph, nodes: seq[Pos]] =
  ## The maze as a weighted graph between its junctions (open cells with 3+
  ## open neighbours) and the `keep` cells; corridors become edges whose
  ## weight is their length. Node i is at `nodes[i]`.
  var index = newGrid[int](m.w, m.h, -1)
  var nodes = @keep
  for p in m.grid.positions:
    if m.isOpen(p):
      var n = 0
      for _ in m.adj(p): inc n
      if n >= 3 and p notin nodes: nodes.add p
  for i, p in nodes: index[p] = i
  var edges: seq[Edge]
  for i, start in nodes:
    for first in m.adj(start):
      var (prev, cur, length) = (start, first, 1)
      while index[cur] < 0:
        var nxt: Pos = (-1, -1)
        for q in m.adj(cur):
          if q != prev: (nxt = q; break)
        if nxt.x < 0: break  # dead end
        (prev, cur) = (cur, nxt)
        inc length
      if index[cur] >= 0 and cur != start: edges.add (i, index[cur], length)
  (initGraph(nodes.len, edges), nodes)

when isMainModule:
  import std/[unittest, strutils]
  test "topo / paths in DAGs":
    let g = initGraph(6, [(5, 2, 1), (5, 0, 1), (4, 0, 1), (4, 1, 1), (2, 3, 1), (3, 1, 1)])
    var layers: seq[seq[int]]
    for l in topoLayers(g): layers.add l.sorted
    check layers == @[@[4, 5], @[0, 2], @[3], @[1]]
    check topoSort(g).len == 6 and topoSort(initGraph(2, [(0, 1, 1), (1, 0, 1)])).len == 0
    check countPaths(g, 5, 1) == 1 and countPaths(initGraph(4, [(0, 1, 1), (0, 2, 1), (1, 3, 1), (2, 3, 1)]), 0, 3) == 2
  test "scc":
    let g = initGraph(8, [(0, 1, 1), (1, 2, 1), (2, 0, 1), (2, 3, 1), (3, 4, 1), (4, 5, 1), (5, 3, 1), (6, 5, 1), (6, 7, 1)])
    let comps = scc(g).mapIt(it.sorted)
    check comps.len == 4 and comps[0] == @[3, 4, 5] and @[0, 1, 2] in comps and @[6] in comps
  test "bridges / euler":
    let g = initGraph(5, [(0, 1, 1), (1, 2, 1), (2, 0, 1), (1, 3, 1), (3, 4, 1)], directed = false)
    check bridges(g).sorted == @[(1, 3), (3, 4)]
    let e = eulerPath(initGraph(4, [(0, 1, 1), (1, 2, 1), (2, 0, 1), (0, 3, 1)]))
    check e.len == 5 and e[0] == 0 and e[^1] == 3
  test "mst / all pairs / bellman-ford":
    let es: seq[Edge] = @[(0, 1, 4), (0, 2, 3), (1, 2, 1), (1, 3, 2), (2, 3, 4), (3, 4, 2), (4, 5, 6)]
    check mst(6, es).mapIt(it.w).foldl(a + b) == 1 + 2 + 2 + 3 + 6
    var steps = 0
    for _ in kruskal(6, es): inc steps
    check steps == 7  # five joins, (0,1) and (2,3) rejected
    let d = floydWarshall(6, es, directed = false)
    check d[0][5] == 3 + 1 + 2 + 2 + 6 and d[5][0] == d[0][5]
    let bf = bellmanFord(4, [(0, 1, 4), (0, 2, 5), (2, 1, -3), (1, 3, 1)], 0)
    check bf.dist == @[0, 2, 5, 3] and bf.negCycle.len == 0
    check bellmanFord(3, [(0, 1, 1), (1, 2, -2), (2, 1, 1)], 0).negCycle.sorted == @[1, 2]
  test "cliques (2024 day 23 shape)":
    var b: GraphBuilder[string]
    for p in ["kh-tc", "qp-kh", "de-cg", "ka-co", "yn-aq", "qp-ub", "cg-tb", "vc-aq", "tb-ka", "wh-tc", "yn-cg",
              "kh-ub", "ta-co", "de-co", "tc-td", "tb-wq", "wh-td", "ta-ka", "td-qp", "aq-cg", "wq-ub", "ub-vc",
              "de-ta", "wq-aq", "wq-vc", "wh-yn", "ka-de", "kh-ta", "co-tc", "wh-qp", "tb-vc", "td-yn"]:
      b.addEdge(p[0 .. 1], p[3 .. 4])
    let g = b.build(directed = false)
    check maxClique(g).mapIt(b.ids.key(it)).sorted.join(",") == "co,de,ka,ta"
    check maximalCliques(g, 4).len == 1
  test "maze compression / longest path":
    let m = maze(parseGrid("#S#####\n#.....#\n#.###.#\n#.....#\n#####E#\n"))
    let (g, nodes) = compressMaze(m, [m.grid.find('S'), m.grid.find('E')])
    check nodes.len == 4  # S, E and the two junctions of the loop
    check longestPath(g, 0, 1) == 1 + 6 + 1  # S, either side of the loop, E
