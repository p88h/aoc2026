## Greedy algorithms (CLRS 16) and approximations (CLRS 35): activity
## selection (most non-overlapping intervals), Huffman codes, and the classic
## approximations – vertex cover (factor 2), metric TSP by walking a minimum
## spanning tree (factor 2), greedy set cover (factor ln n). The step-wise ones
## are iterators, for watching.

import std/[algorithm, sequtils, tables]
import queues

type
  ActivityStep* = tuple[index: int, chosen: bool]

  HuffNode* = object
    weight*: int
    left*, right*: int   ## child nodes, -1 for leaves
    symbol*: int         ## leaf: index of the symbol, else -1

  Huffman* = object
    nodes*: seq[HuffNode]  ## leaves first (in symbol order), then each merge
    root*: int

iterator activitySteps*(acts: openArray[Slice[int]]): ActivityStep =
  ## Activities by finishing time, each taken if it starts after the last
  ## taken one ends (half-open: `a.b` is the end, `a.a >= end` is compatible).
  var order = toSeq(0 ..< acts.len)
  let ends = acts.mapIt(it.b)
  order.sort(proc(i, j: int): int = cmp(ends[i], ends[j]))
  var last = low(int)
  for i in order:
    let ok = acts[i].a >= last
    if ok: last = acts[i].b
    yield (i, ok)

proc activitySelection*(acts: openArray[Slice[int]]): seq[int] =
  ## Indices of a largest set of mutually compatible activities.
  for (i, ok) in activitySteps(acts):
    if ok: result.add i

proc huffman*(weights: openArray[int]): Huffman =
  ## Optimal prefix code tree for symbol weights (frequencies): repeatedly merge
  ## the two lightest trees. Node `n + k` is the k-th merge.
  var q: PrioQueue[int]
  for i, w in weights:
    result.nodes.add HuffNode(weight: w, left: -1, right: -1, symbol: i)
    q.push(w, i)
  while q.len > 1:
    let (wa, a) = q.pop
    let (wb, b) = q.pop
    result.nodes.add HuffNode(weight: wa + wb, left: a, right: b, symbol: -1)
    q.push(wa + wb, result.nodes.len - 1)
  result.root = result.nodes.len - 1

proc codes*(h: Huffman): seq[string] =
  ## The code word of each symbol ("0" = left).
  result = newSeq[string](h.nodes.len)
  var stack = @[(h.root, "")]
  while stack.len > 0:
    let (x, c) = stack.pop
    let nd = h.nodes[x]
    if nd.symbol >= 0: result[nd.symbol] = (if c.len == 0: "0" else: c)
    else:
      stack.add (nd.left, c & "0")
      stack.add (nd.right, c & "1")
  result.setLen(h.nodes.countIt(it.symbol >= 0))

iterator vertexCoverSteps*(edges: openArray[(int, int)]): (int, int) =
  ## APPROX-VERTEX-COVER: take any edge not yet covered, add both its ends.
  var inCover = initTable[int, bool]()
  for (a, b) in edges:
    if not inCover.getOrDefault(a) and not inCover.getOrDefault(b):
      inCover[a] = true
      inCover[b] = true
      yield (a, b)

proc vertexCoverApprox*(edges: openArray[(int, int)]): seq[int] =
  ## A vertex cover at most twice the minimum.
  for (a, b) in vertexCoverSteps(edges): result.add [a, b]

proc tspApprox*(dist: seq[seq[int]]): seq[int] =
  ## A tour (node order, start = 0, closing edge implied) at most twice the
  ## optimum for metric distances: preorder walk of a minimum spanning tree
  ## (Prim, O(n²)).
  let n = dist.len
  if n == 0: return
  var parent = newSeqWith(n, -1)
  var best = newSeqWith(n, high(int))
  var done = newSeq[bool](n)
  var children = newSeq[seq[int]](n)
  best[0] = 0
  for _ in 0 ..< n:
    var u = -1
    for v in 0 ..< n:
      if not done[v] and (u < 0 or best[v] < best[u]): u = v
    done[u] = true
    if parent[u] >= 0: children[parent[u]].add u
    for v in 0 ..< n:
      if not done[v] and dist[u][v] < best[v]:
        best[v] = dist[u][v]
        parent[v] = u
  var stack = @[0]
  while stack.len > 0:
    let u = stack.pop
    result.add u
    for c in children[u].reversed: stack.add c

iterator setCoverSteps*(universe: int, sets: seq[seq[int]]): tuple[set: int, newly: seq[int]] =
  ## GREEDY-SET-COVER: always take the set covering most still-uncovered
  ## elements (0 ..< universe); stops when all are covered or nothing helps.
  var covered = newSeq[bool](universe)
  var left = universe
  while left > 0:
    var best = -1
    var gain = 0
    for i, s in sets:
      var g = 0
      for e in s:
        if not covered[e]: inc g
      if g > gain: (gain = g; best = i)
    if best < 0: break
    var newly: seq[int]
    for e in sets[best]:
      if not covered[e]:
        covered[e] = true
        newly.add e
        dec left
    yield (best, newly)

proc setCover*(universe: int, sets: seq[seq[int]]): seq[int] =
  ## Greedy set cover of 0 ..< universe: indices of the chosen sets (ln n-approximate).
  for (i, _) in setCoverSteps(universe, sets): result.add i

when isMainModule:
  import std/unittest
  test "activity selection (CLRS 16.1)":
    let s = [1, 3, 0, 5, 3, 5, 6, 8, 8, 2, 12]
    let f = [4, 5, 6, 7, 9, 9, 10, 11, 12, 14, 16]
    var acts: seq[Slice[int]]
    for i in 0 ..< s.len: acts.add s[i] .. f[i]
    check activitySelection(acts) == @[0, 3, 7, 10]
  test "huffman (CLRS 16.3)":
    let h = huffman([45, 13, 12, 16, 9, 5])
    let c = codes(h)
    check c[0].len == 1 and c[1].len == 3 and c[4].len == 4 and c[5].len == 4
    var cost = 0
    for i, w in [45, 13, 12, 16, 9, 5]: cost += w * c[i].len
    check cost == 224
  test "approximations":
    let es = @[(0, 1), (1, 2), (2, 3), (3, 4), (1, 5), (5, 6)]
    let vc = vertexCoverApprox(es)
    for (a, b) in es: check a in vc or b in vc
    let pts = @[(0, 0), (0, 2), (2, 2), (2, 0), (1, 5)]
    var d = newSeqWith(pts.len, newSeq[int](pts.len))
    for i in 0 ..< pts.len:
      for j in 0 ..< pts.len: d[i][j] = abs(pts[i][0] - pts[j][0]) + abs(pts[i][1] - pts[j][1])
    let tour = tspApprox(d)
    check tour.len == 5 and tour[0] == 0 and tour.sorted == @[0, 1, 2, 3, 4]
    let sc = setCover(6, @[@[0, 1, 2], @[2, 3], @[3, 4, 5], @[0, 5], @[1]])
    check sc == @[0, 2]
