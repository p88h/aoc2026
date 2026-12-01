## A red-black tree (CLRS 13) – the sorted map Nim's std lacks: insert,
## delete, lookups, in-order iteration, lower bounds, and order statistics
## (`kth`, `rank`, CLRS 14.1) from subtree sizes. Keyed by `Slice[int]` it is
## also an interval tree (CLRS 14.3): each node keeps the largest endpoint in
## its subtree and `overlapping` finds every stored interval meeting a query.
##
## Nodes live in one array (`nodes[0]` is the black nil sentinel), so the
## structure is cheap to copy and easy to draw: `root`, `left`, `right`, `red`.

type
  RBNode*[K, V] = object
    key*: K
    val*: V
    left*, right*, parent*: int32   ## 0 = nil
    red*: bool
    size*: int32                    ## nodes in this subtree
    hi*: int                        ## interval trees: largest `b` in this subtree

  RBTree*[K, V] = object
    nodes*: seq[RBNode[K, V]]
    root*: int32
    free: seq[int32]

func less[K](a, b: K): bool {.inline.} =
  when K is Slice[int]: a.a < b.a or (a.a == b.a and a.b < b.b)
  else: a < b

func initRBTree*[K, V](): RBTree[K, V] =
  ## An empty tree.
  RBTree[K, V](nodes: @[RBNode[K, V](hi: low(int))])

func len*[K, V](t: RBTree[K, V]): int = (if t.nodes.len == 0: 0 else: t.nodes[t.root].size.int)

template n(i: untyped): untyped = t.nodes[i]

proc pull[K, V](t: var RBTree[K, V], x: int32) {.inline.} =
  if x == 0: return
  n(x).size = 1 + n(n(x).left).size + n(n(x).right).size
  when K is Slice[int]:
    n(x).hi = max(n(x).key.b, max(n(n(x).left).hi, n(n(x).right).hi))

proc rotate[K, V](t: var RBTree[K, V], x: int32, leftward: bool) =
  ## Left rotation (x's right child rises) or right rotation.
  let y = if leftward: n(x).right else: n(x).left
  let inner = if leftward: n(y).left else: n(y).right
  if leftward: n(x).right = inner else: n(x).left = inner
  if inner != 0: n(inner).parent = x
  n(y).parent = n(x).parent
  let p = n(x).parent
  if p == 0: t.root = y
  elif x == n(p).left: n(p).left = y
  else: n(p).right = y
  if leftward: n(y).left = x else: n(y).right = x
  n(x).parent = y
  t.pull(x)
  t.pull(y)

proc find*[K, V](t: RBTree[K, V], k: K): int32 =
  ## Node index holding `k`, or 0.
  if t.nodes.len == 0: return 0
  var x = t.root
  while x != 0:
    if less(k, t.nodes[x].key): x = t.nodes[x].left
    elif less(t.nodes[x].key, k): x = t.nodes[x].right
    else: return x
  0

func contains*[K, V](t: RBTree[K, V], k: K): bool = t.find(k) != 0

proc `[]`*[K, V](t: RBTree[K, V], k: K): V =
  let x = t.find(k)
  if x == 0: raise newException(KeyError, "key not found")
  t.nodes[x].val

proc insert*[K, V](t: var RBTree[K, V], k: K, v: V): int32 {.discardable.} =
  ## Adds k → v (replacing the value if k is there); returns its node.
  if t.nodes.len == 0: t = initRBTree[K, V]()
  var y = 0'i32
  var x = t.root
  while x != 0:
    y = x
    if less(k, n(x).key): x = n(x).left
    elif less(n(x).key, k): x = n(x).right
    else:
      n(x).val = v
      return x
  var z: int32
  if t.free.len > 0: z = t.free.pop
  else:
    z = t.nodes.len.int32
    t.nodes.add RBNode[K, V]()
  n(z) = RBNode[K, V](key: k, val: v, parent: y, red: true, size: 1, hi: low(int))
  t.pull(z)
  if y == 0: t.root = z
  elif less(k, n(y).key): n(y).left = z
  else: n(y).right = z
  var w = y
  while w != 0: (t.pull(w); w = n(w).parent)
  # fix-up: recolour or rotate until no red node has a red parent
  var z2 = z
  while n(n(z2).parent).red:
    let p = n(z2).parent
    let g = n(p).parent
    let pIsLeft = p == n(g).left
    let u = if pIsLeft: n(g).right else: n(g).left
    if n(u).red:
      n(p).red = false
      n(u).red = false
      n(g).red = true
      z2 = g
    else:
      if z2 == (if pIsLeft: n(p).right else: n(p).left):
        z2 = p
        t.rotate(z2, pIsLeft)
      let p2 = n(z2).parent
      let g2 = n(p2).parent
      n(p2).red = false
      n(g2).red = true
      t.rotate(g2, not pIsLeft)
  n(t.root).red = false
  z

proc `[]=`*[K, V](t: var RBTree[K, V], k: K, v: V) = discard t.insert(k, v)

proc incl*[K](t: var RBTree[K, bool], k: K) = discard t.insert(k, true)
  ## Set use: `RBTree[int, bool]`.

proc minNode[K, V](t: RBTree[K, V], x: int32): int32 =
  var x = x
  while t.nodes[x].left != 0: x = t.nodes[x].left
  x

proc transplant[K, V](t: var RBTree[K, V], u, v: int32) =
  let p = n(u).parent
  if p == 0: t.root = v
  elif u == n(p).left: n(p).left = v
  else: n(p).right = v
  n(v).parent = p

proc delete*[K, V](t: var RBTree[K, V], k: K): bool {.discardable.} =
  ## Removes k; false if it wasn't there.
  let z = t.find(k)
  if z == 0: return false
  var y = z
  var yWasRed = n(y).red
  var x: int32
  if n(z).left == 0:
    x = n(z).right
    t.transplant(z, x)
  elif n(z).right == 0:
    x = n(z).left
    t.transplant(z, x)
  else:
    y = t.minNode(n(z).right)
    yWasRed = n(y).red
    x = n(y).right
    if n(y).parent == z:
      n(x).parent = y
    else:
      t.transplant(y, x)
      n(y).right = n(z).right
      n(n(y).right).parent = y
    t.transplant(z, y)
    n(y).left = n(z).left
    n(n(y).left).parent = y
    n(y).red = n(z).red
  var w = n(x).parent
  while w != 0: (t.pull(w); w = n(w).parent)
  if not yWasRed:
    # fix-up: x carries an extra black
    while x != t.root and not n(x).red:
      let p = n(x).parent
      let xIsLeft = x == n(p).left
      var s = if xIsLeft: n(p).right else: n(p).left
      if n(s).red:
        n(s).red = false
        n(p).red = true
        t.rotate(p, xIsLeft)
        s = if xIsLeft: n(p).right else: n(p).left
      let (near, far) = if xIsLeft: (n(s).left, n(s).right) else: (n(s).right, n(s).left)
      if not n(near).red and not n(far).red:
        n(s).red = true
        x = p
      else:
        if not n(far).red:
          n(near).red = false
          n(s).red = true
          t.rotate(s, not xIsLeft)
          s = if xIsLeft: n(p).right else: n(p).left
        n(s).red = n(p).red
        n(p).red = false
        let far2 = if xIsLeft: n(s).right else: n(s).left
        n(far2).red = false
        t.rotate(p, xIsLeft)
        x = t.root
    n(x).red = false
  n(0) = RBNode[K, V](hi: low(int))  # the sentinel's parent was borrowed
  n(z) = RBNode[K, V](hi: low(int))
  t.free.add z
  true

iterator nodesInOrder*[K, V](t: RBTree[K, V]): int32 =
  ## Node indices by increasing key.
  var stack: seq[int32]
  var x = if t.nodes.len > 0: t.root else: 0
  while x != 0 or stack.len > 0:
    while x != 0:
      stack.add x
      x = t.nodes[x].left
    x = stack.pop
    yield x
    x = t.nodes[x].right

iterator keys*[K, V](t: RBTree[K, V]): K =
  ## Keys in order.
  for x in t.nodesInOrder: yield t.nodes[x].key

iterator pairs*[K, V](t: RBTree[K, V]): (K, V) =
  ## (key, value) in key order.
  for x in t.nodesInOrder: yield (t.nodes[x].key, t.nodes[x].val)

proc kth*[K, V](t: RBTree[K, V], i: int): K =
  ## The i-th smallest key (0-based).
  assert i >= 0 and i < t.len
  var x = t.root
  var i = i
  while true:
    let ls = t.nodes[t.nodes[x].left].size.int
    if i < ls: x = t.nodes[x].left
    elif i == ls: return t.nodes[x].key
    else:
      i -= ls + 1
      x = t.nodes[x].right

proc rank*[K, V](t: RBTree[K, V], k: K): int =
  ## Number of keys smaller than k.
  if t.nodes.len == 0: return 0
  var x = t.root
  while x != 0:
    if less(t.nodes[x].key, k):
      result += t.nodes[t.nodes[x].left].size.int + 1
      x = t.nodes[x].right
    else:
      x = t.nodes[x].left

proc lowerBound*[K, V](t: RBTree[K, V], k: K): int32 =
  ## Node of the smallest key >= k, or 0.
  if t.nodes.len == 0: return 0
  var x = t.root
  while x != 0:
    if less(t.nodes[x].key, k): x = t.nodes[x].right
    else:
      result = x
      x = t.nodes[x].left

proc height*[K, V](t: RBTree[K, V]): int =
  ## Longest root-to-leaf path (for checking balance).
  proc h(x: int32): int = (if x == 0: 0 else: 1 + max(h(t.nodes[x].left), h(t.nodes[x].right)))
  if t.nodes.len == 0: 0 else: h(t.root)

iterator overlapping*[V](t: RBTree[Slice[int], V], q: Slice[int]): int32 =
  ## Nodes whose interval shares a point with q (interval tree search, pruned
  ## by each subtree's largest endpoint).
  var stack: seq[int32]
  if t.nodes.len > 0 and t.root != 0: stack.add t.root
  while stack.len > 0:
    let x = stack.pop
    let nd = t.nodes[x]
    if nd.hi < q.a: continue                  # everything below ends too early
    if nd.left != 0: stack.add nd.left
    if nd.key.a <= q.b:
      if nd.key.b >= q.a: yield x
      if nd.right != 0: stack.add nd.right    # (right keys start later still)

when isMainModule:
  import std/[unittest, random, algorithm, sequtils]

  proc check[K, V](t: RBTree[K, V]): bool =
    ## Red-black invariants, sizes and interval maxima.
    var ok = not t.nodes[t.root].red
    proc walk(x: int32): int =  # black height
      if x == 0: return 1
      let nd = t.nodes[x]
      if nd.red and (t.nodes[nd.left].red or t.nodes[nd.right].red): ok = false
      if nd.size != 1 + t.nodes[nd.left].size + t.nodes[nd.right].size: ok = false
      when K is Slice[int]:
        if nd.hi != max(nd.key.b, max(t.nodes[nd.left].hi, t.nodes[nd.right].hi)): ok = false
      let (l, r) = (walk(nd.left), walk(nd.right))
      if l != r: ok = false
      l + ord(not nd.red)
    discard walk(t.root)
    ok

  test "map / order statistics vs a sorted seq":
    var r = initRand(5)
    var t = initRBTree[int, int]()
    var model: seq[int]
    for step in 0 ..< 4000:
      let k = r.rand(500)
      if r.rand(2) < 2:
        t[k] = k * 10
        if k notin model: model.add k
      else:
        check t.delete(k) == (k in model)
        model.keepItIf(it != k)
      if step mod 97 == 0:
        model.sort
        check t.check and t.len == model.len and toSeq(t.keys) == model
        if model.len > 0:
          let i = r.rand(model.len - 1)
          check t.kth(i) == model[i] and t.rank(model[i]) == i
    check t.height <= 2 * 10
    check t[toSeq(t.keys)[0]] mod 10 == 0
    let lb = t.lowerBound(250)
    check lb == 0 or t.nodes[lb].key >= 250

  test "interval tree":
    var r = initRand(9)
    var t = initRBTree[Slice[int], int]()
    var all: seq[Slice[int]]
    for i in 0 ..< 300:
      let a = r.rand(1000)
      let s = a .. a + r.rand(40)
      t[s] = i
      if s notin all: all.add s
    for i in 0 ..< 100:
      let s = all[r.rand(all.len - 1)]
      t.delete(s)
      all.keepItIf(it != s)
    check t.check
    for _ in 0 ..< 50:
      let a = r.rand(1000)
      let q = a .. a + r.rand(30)
      var got: seq[Slice[int]]
      for x in t.overlapping(q): got.add t.nodes[x].key
      let want = all.filterIt(it.a <= q.b and q.a <= it.b)
      check got.len == want.len and got.allIt(it in want)
