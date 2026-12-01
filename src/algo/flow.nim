## Flows and matchings: max flow by shortest augmenting paths (Edmonds–Karp,
## exposed step by step), the min cut it certifies ("cut three wires to split
## the graph in two"), and maximum bipartite matching (Kuhn, greedy start)
## with König's minimum vertex cover.

import std/[sequtils, deques, algorithm]

type FlowNet* = object
  ## Edge i and i xor 1 are each other's reverse (residual) arcs.
  arcs*: seq[seq[int]] ## arc ids leaving each node
  to*, cap*: seq[int]  ## arc target and remaining capacity
  orig: seq[int]       ## capacity as added

func initFlowNet*(n: int): FlowNet =
  ## A network of `n` nodes and no arcs.
  FlowNet(arcs: newSeq[seq[int]](n))

func len*(f: FlowNet): int = f.arcs.len

proc addEdge*(f: var FlowNet, u, v, cap: int, undirected = false): int {.discardable.} =
  ## Arc u → v (both ways with `undirected`, e.g. unit-capacity wires); its id.
  result = f.to.len
  f.arcs[u].add result
  f.to.add v
  f.cap.add cap
  f.orig.add cap
  f.arcs[v].add result + 1
  f.to.add u
  let back = if undirected: cap else: 0
  f.cap.add back
  f.orig.add back

func flowOn*(f: FlowNet, e: int): int = f.orig[e] - f.cap[e]
  ## Flow currently on arc e (negative: flowing backwards).

iterator augmentingPaths*(f: var FlowNet, s, t: int): tuple[path: seq[int], amount: int] =
  ## Edmonds–Karp: repeatedly push flow along a shortest residual path;
  ## yields each path (nodes s .. t) and how much it carried.
  var via = newSeq[int](f.len)  # arc used to reach each node
  while true:
    for x in via.mitems: x = -1
    via[s] = -2
    var q = [s].toDeque
    while q.len > 0 and via[t] == -1:
      let u = q.popFirst
      for e in f.arcs[u]:
        let v = f.to[e]
        if f.cap[e] > 0 and via[v] == -1:
          via[v] = e
          q.addLast v
    if via[t] == -1: break
    var amount = high(int)
    var v = t
    while v != s:
      amount = min(amount, f.cap[via[v]])
      v = f.to[via[v] xor 1]
    var path = @[t]
    v = t
    while v != s:
      let e = via[v]
      f.cap[e] -= amount
      f.cap[e xor 1] += amount
      v = f.to[e xor 1]
      path.add v
    yield (path.reversed, amount)

proc maxFlow*(f: var FlowNet, s, t: int, limit = high(int)): int =
  ## Maximum s-t flow, or stop once it reaches `limit` (to test "is the cut
  ## at most k?" cheaply).
  for (_, amount) in augmentingPaths(f, s, t):
    result += amount
    if result >= limit: break

proc minCutSide*(f: FlowNet, s: int): seq[bool] =
  ## After maxFlow: the nodes still reachable from s in the residual graph –
  ## the source side of a minimum cut.
  result = newSeq[bool](f.len)
  result[s] = true
  var stack = @[s]
  while stack.len > 0:
    let u = stack.pop
    for e in f.arcs[u]:
      if f.cap[e] > 0 and not result[f.to[e]]:
        result[f.to[e]] = true
        stack.add f.to[e]

proc cutEdges*(f: FlowNet, s: int): seq[(int, int)] =
  ## After maxFlow: the edges (u, v) crossing the minimum cut.
  let side = f.minCutSide(s)
  for u in 0 ..< f.len:
    if not side[u]: continue
    for e in f.arcs[u]:
      if not side[f.to[e]] and f.orig[e] > 0: result.add (u, f.to[e])

type Matching* = object
  size*: int
  left*, right*: seq[int]  ## partner of each left/right node, or -1

proc bipartiteMatching*(nLeft, nRight: int, adj: seq[seq[int]]): Matching =
  ## Maximum matching; `adj[l]` lists the right nodes left node l may pair with.
  var m = Matching(left: newSeqWith(nLeft, -1), right: newSeqWith(nRight, -1))
  for l in 0 ..< nLeft:  # greedy first pass
    for r in adj[l]:
      if m.right[r] < 0:
        m.left[l] = r
        m.right[r] = l
        inc m.size
        break
  var seen = newSeq[int](nRight)
  var pass = 0
  proc augment(l: int): bool =
    for r in adj[l]:
      if seen[r] == pass: continue
      seen[r] = pass
      if m.right[r] < 0 or augment(m.right[r]):
        m.left[l] = r
        m.right[r] = l
        return true
    false
  for l in 0 ..< nLeft:
    if m.left[l] < 0:
      inc pass
      if augment(l): inc m.size
  m

proc minVertexCover*(m: Matching, adj: seq[seq[int]]): tuple[left, right: seq[int]] =
  ## König: a minimum set of nodes touching every edge (as big as the matching).
  var visL = newSeq[bool](m.left.len)
  var visR = newSeq[bool](m.right.len)
  var stack: seq[int]
  for l in 0 ..< m.left.len:
    if m.left[l] < 0: (visL[l] = true; stack.add l)
  while stack.len > 0:
    let l = stack.pop
    for r in adj[l]:
      if not visR[r] and m.left[l] != r:
        visR[r] = true
        let l2 = m.right[r]
        if l2 >= 0 and not visL[l2]: (visL[l2] = true; stack.add l2)
  for l in 0 ..< m.left.len:
    if not visL[l]: result.left.add l
  for r in 0 ..< m.right.len:
    if visR[r]: result.right.add r

when isMainModule:
  import std/[unittest, algorithm]
  test "max flow / min cut (CLRS 26.1)":
    var f = initFlowNet(6)
    for (u, v, c) in [(0, 1, 16), (0, 2, 13), (1, 3, 12), (2, 1, 4), (2, 4, 14), (3, 2, 9), (3, 5, 20),
                      (4, 3, 7), (4, 5, 4)]:
      f.addEdge(u, v, c)
    check f.maxFlow(0, 5) == 23
    let cut = f.cutEdges(0)
    check cut.sorted == @[(1, 3), (4, 3), (4, 5)]
  test "three wires":
    # two 4-cliques joined by 3 wires: the cut separates them
    var f = initFlowNet(8)
    for a in 0 ..< 4:
      for b in a + 1 ..< 4:
        f.addEdge(a, b, 1, undirected = true)
        f.addEdge(a + 4, b + 4, 1, undirected = true)
    for (a, b) in [(0, 4), (1, 5), (2, 6)]: f.addEdge(a, b, 1, undirected = true)
    check f.maxFlow(0, 7) == 3
    check f.minCutSide(0).countIt(it) == 4
  test "matching":
    let adj = @[@[0, 1], @[0], @[1, 2], @[2]]
    let m = bipartiteMatching(4, 3, adj)
    check m.size == 3
    let c = minVertexCover(m, adj)
    check c.left.len + c.right.len == 3
    for l in 0 ..< adj.len:
      for r in adj[l]: check l in c.left or r in c.right
