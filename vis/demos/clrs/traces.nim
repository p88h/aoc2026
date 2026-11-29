## Textbook algorithms for the "Introduction to Algorithms" demo that aren't
## worth having in the toolbelt (std or the toolbelt does them better), written
## as in CLRS and recording every step they take: the sorts as operation
## traces, a plain binary search tree, a B-tree and a Fibonacci heap as
## snapshots after each operation, hashing probe sequences, Strassen's products.

import std/[algorithm, sequtils, math]

type
  OpKind* = enum opCompare, opSwap, opWrite, opMark
  Op* = object
    kind*: OpKind
    i*, j*: int     ## positions (compare/swap), target (write), range (mark)
    v*: int         ## value written; for marks: a pivot or boundary (-1: none)
    lane*: int      ## worker of a parallel step
    tick*: int      ## ops with the same tick happen at once

  Trace = object
    ops: seq[Op]
    a: seq[int]

proc cmp(t: var Trace, i, j: int) = t.ops.add Op(kind: opCompare, i: i, j: j, tick: t.ops.len)
proc swp(t: var Trace, i, j: int) =
  swap(t.a[i], t.a[j])
  t.ops.add Op(kind: opSwap, i: i, j: j, tick: t.ops.len)
proc put(t: var Trace, i, v: int) =
  t.a[i] = v
  t.ops.add Op(kind: opWrite, i: i, v: v, tick: t.ops.len)
proc mark(t: var Trace, lo, hi: int, v = -1) = t.ops.add Op(kind: opMark, i: lo, j: hi, v: v, tick: t.ops.len)

proc insertionSort*(xs: seq[int]): seq[Op] =
  var t = Trace(a: xs)
  for j in 1 ..< t.a.len:
    let key = t.a[j]
    var i = j - 1
    while i >= 0:
      t.cmp(i, j)
      if t.a[i] <= key: break
      t.put(i + 1, t.a[i])
      dec i
    t.put(i + 1, key)
  t.ops

proc mergeSort*(xs: seq[int]): seq[Op] =
  var t = Trace(a: xs)
  proc sort(lo, hi: int) =
    if hi - lo < 1: return
    let mid = (lo + hi) div 2
    sort(lo, mid)
    sort(mid + 1, hi)
    let left = t.a[lo .. mid]
    let right = t.a[mid + 1 .. hi]
    var (i, j) = (0, 0)
    for k in lo .. hi:
      if j >= right.len or (i < left.len and left[i] <= right[j]):
        t.put(k, left[i]); inc i
      else:
        t.put(k, right[j]); inc j
  sort(0, t.a.len - 1)
  t.ops

proc parallelMergeSort*(xs: seq[int], lanes = 4): seq[Op] =
  ## Bottom-up merge sort where every level's output is split evenly between
  ## the lanes (each finds its starting point in both runs by binary search,
  ## as in a parallel merge), so all lanes write one element per tick.
  var a = xs
  let n = a.len
  var width = 1
  var tick = 0
  while width < n:
    var b = newSeq[int](n)
    var lo = 0
    while lo < n:
      let mid = min(lo + width, n)
      let hi = min(lo + 2 * width, n)
      var (i, j) = (lo, mid)
      for k in lo ..< hi:
        if j >= hi or (i < mid and a[i] <= a[j]): (b[k] = a[i]; inc i)
        else: (b[k] = a[j]; inc j)
      lo = hi
    let chunk = (n + lanes - 1) div lanes
    for step in 0 ..< chunk:
      for lane in 0 ..< lanes:
        let k = lane * chunk + step
        if k < n: result.add Op(kind: opWrite, i: k, v: b[k], lane: lane, tick: tick)
      inc tick
    a = b
    width *= 2

proc heapSort*(xs: seq[int]): seq[Op] =
  var t = Trace(a: xs)
  var size = t.a.len
  proc heapify(i: int) =
    var i = i
    while true:
      let (l, r) = (2 * i + 1, 2 * i + 2)
      var largest = i
      if l < size:
        t.cmp(l, largest)
        if t.a[l] > t.a[largest]: largest = l
      if r < size:
        t.cmp(r, largest)
        if t.a[r] > t.a[largest]: largest = r
      if largest == i: break
      t.swp(i, largest)
      i = largest
  t.mark(0, size - 1)
  for i in countdown(size div 2 - 1, 0): heapify(i)
  for last in countdown(t.a.len - 1, 1):
    t.swp(0, last)
    size = last
    t.mark(0, size - 1)
    heapify(0)
  t.mark(0, -1)
  t.ops

proc quickSort*(xs: seq[int], seed = 1): seq[Op] =
  ## Lomuto partitioning around the last element (CLRS 7.1), iteratively;
  ## marks show the range being partitioned and the pivot's value.
  var t = Trace(a: xs)
  var stack = @[(0, t.a.len - 1)]
  while stack.len > 0:
    let (p, r) = stack.pop
    if p >= r: continue
    let mid = (p + r) div 2                 # median-ish pivot: move the middle to the end
    t.swp(mid, r)
    t.mark(p, r, t.a[r])
    let x = t.a[r]
    var i = p - 1
    for j in p ..< r:
      t.cmp(j, r)
      if t.a[j] <= x:
        inc i
        if i != j: t.swp(i, j)
    t.swp(i + 1, r)
    stack.add (i + 2, r)
    stack.add (p, i)
  t.mark(0, -1)
  t.ops

proc radixPasses*(xs: seq[int], digits: int): seq[seq[int]] =
  ## LSD radix sort, base 10: the array after each stable counting sort pass.
  var a = xs
  var div10 = 1
  for _ in 0 ..< digits:
    var count: array[11, int]
    for x in a: inc count[x div div10 mod 10 + 1]
    for i in 1 .. 10: count[i] += count[i - 1]
    var b = newSeq[int](a.len)
    for x in a:
      let d = x div div10 mod 10
      b[count[d]] = x
      inc count[d]
    a = b
    result.add a
    div10 *= 10

proc quickSelect*(xs: seq[int], k: int): seq[Op] =
  ## RANDOMIZED-SELECT with middle pivots: the range narrows onto position k.
  var t = Trace(a: xs)
  var (p, r) = (0, t.a.len - 1)
  while p < r:
    let mid = (p + r) div 2
    t.swp(mid, r)
    t.mark(p, r, t.a[r])
    let x = t.a[r]
    var i = p - 1
    for j in p ..< r:
      t.cmp(j, r)
      if t.a[j] <= x:
        inc i
        if i != j: t.swp(i, j)
    t.swp(i + 1, r)
    let q = i + 1
    if q == k: break
    elif k < q: r = q - 1
    else: p = q + 1
  t.mark(k, k, t.a[k])
  t.ops

# ---------------------------------------------------------------------------
# Hashing

func divisionHash*(k, m: int): int = k mod m

func multHash*(k, m: int): int =
  ## Knuth's multiplicative method: m·frac(k·A), A = (√5 - 1)/2.
  let x = k.float * 0.6180339887498949
  int(m.float * (x - floor(x)))

func linearProbes*(table: seq[int], k: int): seq[int] =
  ## Slots tried when inserting k by linear probing (-1 = empty), ending at a free one.
  let m = table.len
  let h = multHash(k, m)
  for i in 0 ..< m:
    let s = (h + i) mod m
    result.add s
    if table[s] < 0: break

# ---------------------------------------------------------------------------
# Plain binary search tree

type Bst* = object
  key*, left*, right*: seq[int]   ## node arrays; -1 = none
  root*: int

proc insert*(t: var Bst, k: int) =
  t.key.add k
  t.left.add -1
  t.right.add -1
  let z = t.key.len - 1
  if z == 0: (t.root = 0; return)
  var x = t.root
  while true:
    if k < t.key[x]:
      if t.left[x] < 0: (t.left[x] = z; return)
      x = t.left[x]
    else:
      if t.right[x] < 0: (t.right[x] = z; return)
      x = t.right[x]

proc height*(t: Bst): int =
  proc h(x: int): int = (if x < 0: 0 else: 1 + max(h(t.left[x]), h(t.right[x])))
  if t.key.len == 0: 0 else: h(t.root)

# ---------------------------------------------------------------------------
# B-tree (CLRS 18.2: proactive splits on the way down)

type
  BNode* = object
    keys*: seq[int]
    kids*: seq[int]     ## child node indices (empty for leaves)
  BTree* = object
    t*: int             ## minimum degree: nodes hold t-1 .. 2t-1 keys
    nodes*: seq[BNode]
    root*: int
    split*: seq[int]    ## nodes created or split by the last insert

func initBTree*(t: int): BTree = BTree(t: t, nodes: @[BNode()], root: 0)

proc splitChild(b: var BTree, x, i: int) =
  let y = b.nodes[x].kids[i]
  let t = b.t
  var z = BNode(keys: b.nodes[y].keys[t .. ^1])
  if b.nodes[y].kids.len > 0: z.kids = b.nodes[y].kids[t .. ^1]
  let median = b.nodes[y].keys[t - 1]
  b.nodes[y].keys.setLen(t - 1)
  if b.nodes[y].kids.len > 0: b.nodes[y].kids.setLen(t)
  b.nodes.add z
  let zi = b.nodes.len - 1
  b.nodes[x].keys.insert(median, i)
  b.nodes[x].kids.insert(zi, i + 1)
  b.split.add [y, zi, x]

proc insert*(b: var BTree, k: int) =
  b.split.setLen(0)
  if b.nodes[b.root].keys.len == 2 * b.t - 1:
    b.nodes.add BNode(kids: @[b.root])
    b.root = b.nodes.len - 1
    b.splitChild(b.root, 0)
  var x = b.root
  while true:
    var i = b.nodes[x].keys.lowerBound(k)
    if b.nodes[x].kids.len == 0:
      b.nodes[x].keys.insert(k, i)
      return
    if b.nodes[b.nodes[x].kids[i]].keys.len == 2 * b.t - 1:
      b.splitChild(x, i)
      if k > b.nodes[x].keys[i]: inc i
    x = b.nodes[x].kids[i]

# ---------------------------------------------------------------------------
# Fibonacci heap (CLRS 19)

type
  FibNode* = object
    key*: int
    parent*: int
    kids*: seq[int]
    mark*: bool
    alive*: bool
  FibHeap* = object
    nodes*: seq[FibNode]
    roots*: seq[int]
    min*: int

func initFibHeap*(): FibHeap = FibHeap(min: -1)

proc insert*(h: var FibHeap, k: int): int {.discardable.} =
  h.nodes.add FibNode(key: k, parent: -1, alive: true)
  result = h.nodes.len - 1
  h.roots.add result
  if h.min < 0 or k < h.nodes[h.min].key: h.min = result

proc extractMin*(h: var FibHeap): int =
  ## Removes the minimum (its children join the root list), then consolidates:
  ## roots of equal degree are linked until all degrees differ.
  let z = h.min
  result = h.nodes[z].key
  h.nodes[z].alive = false
  h.roots.keepItIf(it != z)
  for c in h.nodes[z].kids:
    h.nodes[c].parent = -1
    h.nodes[c].mark = false
    h.roots.add c
  h.nodes[z].kids.setLen(0)
  var byDegree: seq[int]
  for w in h.roots:
    var x = w
    var d = h.nodes[x].kids.len
    while d < byDegree.len and byDegree[d] >= 0:
      var y = byDegree[d]
      if h.nodes[y].key < h.nodes[x].key: swap(x, y)
      h.nodes[x].kids.add y                    # link y under x
      h.nodes[y].parent = x
      h.nodes[y].mark = false
      byDegree[d] = -1
      inc d
    while byDegree.len <= d: byDegree.add -1
    byDegree[d] = x
  h.roots = byDegree.filterIt(it >= 0)
  h.min = -1
  for r in h.roots:
    if h.min < 0 or h.nodes[r].key < h.nodes[h.min].key: h.min = r

proc decreaseKey*(h: var FibHeap, x, k: int) =
  ## Lowers x's key; if that breaks heap order x is cut to the root list, and
  ## marked ancestors follow it (cascading cut).
  h.nodes[x].key = k
  var y = h.nodes[x].parent
  if y >= 0 and k < h.nodes[y].key:
    var x = x
    while true:
      h.nodes[y].kids.keepItIf(it != x)
      h.nodes[x].parent = -1
      h.nodes[x].mark = false
      h.roots.add x
      if h.nodes[y].parent < 0: break
      if not h.nodes[y].mark:
        h.nodes[y].mark = true
        break
      x = y
      y = h.nodes[y].parent
  if k < h.nodes[h.min].key: h.min = x

# ---------------------------------------------------------------------------
# Strassen

type Mat* = seq[seq[int]]

func quad*(m: Mat, r, c: int): Mat =
  ## Quadrant (r, c) of a square matrix of even size.
  let h = m.len div 2
  for i in 0 ..< h: result.add m[r * h + i][c * h ..< c * h + h]

func `+`*(a, b: Mat): Mat =
  result = a
  for i in 0 ..< a.len:
    for j in 0 ..< a.len: result[i][j] += b[i][j]

func `-`*(a, b: Mat): Mat =
  result = a
  for i in 0 ..< a.len:
    for j in 0 ..< a.len: result[i][j] -= b[i][j]

proc multiply*(a, b: Mat, mults: var int): Mat =
  ## Strassen down to 1x1 blocks, counting scalar multiplications (7^log2 n).
  let n = a.len
  if n == 1:
    inc mults
    return @[@[a[0][0] * b[0][0]]]
  let (a11, a12, a21, a22) = (a.quad(0, 0), a.quad(0, 1), a.quad(1, 0), a.quad(1, 1))
  let (b11, b12, b21, b22) = (b.quad(0, 0), b.quad(0, 1), b.quad(1, 0), b.quad(1, 1))
  let p1 = multiply(a11, b12 - b22, mults)
  let p2 = multiply(a11 + a12, b22, mults)
  let p3 = multiply(a21 + a22, b11, mults)
  let p4 = multiply(a22, b21 - b11, mults)
  let p5 = multiply(a11 + a22, b11 + b22, mults)
  let p6 = multiply(a12 - a22, b21 + b22, mults)
  let p7 = multiply(a11 - a21, b11 + b12, mults)
  let c11 = p5 + p4 - p2 + p6
  let c12 = p1 + p2
  let c21 = p3 + p4
  let c22 = p5 + p1 - p3 - p7
  result = newSeqWith(n, newSeq[int](n))
  let h = n div 2
  for i in 0 ..< h:
    for j in 0 ..< h:
      result[i][j] = c11[i][j]
      result[i][j + h] = c12[i][j]
      result[i + h][j] = c21[i][j]
      result[i + h][j + h] = c22[i][j]

when isMainModule:
  import std/[unittest, random]
  proc replay(xs: seq[int], ops: seq[Op]): seq[int] =
    result = xs
    for o in ops:
      case o.kind
      of opSwap: swap(result[o.i], result[o.j])
      of opWrite: result[o.i] = o.v
      else: discard
  test "sorting traces replay to sorted":
    var r = initRand(2)
    var xs = newSeq[int](57)
    for x in xs.mitems: x = r.rand(100)
    let s = xs.sorted
    for ops in [insertionSort(xs), mergeSort(xs), parallelMergeSort(xs), heapSort(xs), quickSort(xs)]:
      check replay(xs, ops) == s
    check radixPasses(xs, 3)[^1] == s
    check replay(xs, quickSelect(xs, 28))[28] == s[28]
  test "structures":
    var b = initBTree(2)
    for k in [10, 20, 5, 6, 12, 30, 7, 17, 3, 1, 25, 40, 2]: b.insert(k)
    var keys: seq[int]
    proc walk(x: int) =
      let nd = b.nodes[x]
      for i, k in nd.keys:
        if nd.kids.len > 0: walk(nd.kids[i])
        keys.add k
      if nd.kids.len > 0: walk(nd.kids[^1])
    walk(b.root)
    check keys == keys.sorted and keys.len == 13
    var h = initFibHeap()
    var ids: seq[int]
    for k in [23, 7, 21, 3, 18, 52, 38, 39, 41, 17, 30, 24, 26, 46, 35]: ids.add h.insert(k)
    check h.extractMin == 3 and h.extractMin == 7
    h.decreaseKey(ids[13], 15)   # 46 -> 15
    h.decreaseKey(ids[14], 5)    # 35 -> 5
    check h.extractMin == 5 and h.extractMin == 15 and h.extractMin == 17
    var m = 0
    let c = multiply(@[@[1, 2], @[3, 4]], @[@[5, 6], @[7, 8]], m)
    check c == @[@[19, 22], @[43, 50]] and m == 7
    var bst: Bst
    for k in [5, 3, 8, 1, 4]: bst.insert(k)
    check bst.height == 3
