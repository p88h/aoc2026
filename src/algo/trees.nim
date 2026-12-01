## Range-query trees: a Fenwick tree (prefix sums with point updates, plus
## "k-th" search) and an iterative segment tree over any associative operation
## (min, max, sum, gcd...) with point updates and range queries. Indices 0-based.

type
  Fenwick* = object
    t: seq[int]

  SegTree*[T] = object
    n: int
    t: seq[T]
    op: proc(a, b: T): T {.nimcall.}
    id: T

func initFenwick*(n: int): Fenwick =
  ## All-zero tree over 0 ..< n.
  Fenwick(t: newSeq[int](n + 1))

func initFenwick*(xs: openArray[int]): Fenwick =
  ## Built in O(n) from initial values.
  result.t = newSeq[int](xs.len + 1)
  for i, x in xs: result.t[i + 1] = x
  for i in 1 ..< result.t.len:
    let j = i + (i and -i)
    if j < result.t.len: result.t[j] += result.t[i]

func len*(f: Fenwick): int = f.t.len - 1

proc add*(f: var Fenwick, i, delta: int) =
  ## xs[i] += delta.
  var i = i + 1
  while i < f.t.len:
    f.t[i] += delta
    i += i and -i

func prefix*(f: Fenwick, n: int): int =
  ## xs[0] + ... + xs[n-1].
  var i = n
  while i > 0:
    result += f.t[i]
    i -= i and -i

func sum*(f: Fenwick, lo, hi: int): int =
  ## xs[lo] + ... + xs[hi] (inclusive).
  f.prefix(hi + 1) - f.prefix(lo)

func lowerBound*(f: Fenwick, target: int): int =
  ## Smallest i with xs[0] + ... + xs[i] >= target (all xs >= 0), or len.
  ## With 0/1 counts: the position of the target-th present element.
  var pos = 0
  var rest = target
  var step = 1
  while step * 2 < f.t.len: step *= 2
  while step > 0:
    if pos + step < f.t.len and f.t[pos + step] < rest:
      pos += step
      rest -= f.t[pos]
    step = step shr 1
  pos

proc initSegTree*[T](xs: openArray[T], op: proc(a, b: T): T {.nimcall.}, identity: T): SegTree[T] =
  ## e.g. `initSegTree(xs, proc(a, b: int): int = min(a, b), high(int))`.
  result = SegTree[T](n: xs.len, t: newSeq[T](2 * xs.len), op: op, id: identity)
  for i, x in xs: result.t[xs.len + i] = x
  for i in countdown(xs.len - 1, 1): result.t[i] = op(result.t[2 * i], result.t[2 * i + 1])

func `[]`*[T](s: SegTree[T], i: int): T = s.t[s.n + i]

proc `[]=`*[T](s: var SegTree[T], i: int, v: T) =
  ## Point update.
  var i = i + s.n
  s.t[i] = v
  while i > 1:
    i = i shr 1
    s.t[i] = s.op(s.t[2 * i], s.t[2 * i + 1])

proc query*[T](s: SegTree[T], lo, hi: int): T =
  ## op over xs[lo .. hi] (inclusive), left to right.
  var (l, r) = (lo + s.n, hi + s.n + 1)
  var left, right = s.id
  while l < r:
    if (l and 1) == 1: (left = s.op(left, s.t[l]); inc l)
    if (r and 1) == 1: (dec r; right = s.op(s.t[r], right))
    l = l shr 1
    r = r shr 1
  s.op(left, right)

when isMainModule:
  import std/unittest
  test "fenwick":
    var f = initFenwick([3, 1, 4, 1, 5, 9, 2, 6])
    check f.prefix(3) == 8 and f.sum(2, 5) == 19
    f.add(2, -4)
    check f.sum(0, 7) == 27
    var g = initFenwick([0, 1, 0, 1, 1, 0])
    check g.lowerBound(1) == 1 and g.lowerBound(3) == 4 and g.lowerBound(4) == 6
  test "segtree":
    var s = initSegTree([5, 2, 8, 1, 9, 3], proc(a, b: int): int = min(a, b), high(int))
    check s.query(0, 2) == 2 and s.query(2, 5) == 1 and s.query(4, 4) == 9
    s[3] = 10
    check s.query(2, 5) == 3 and s[3] == 10
    let c = initSegTree(["a", "b", "c", "d"], proc(a, b: string): string = a & b, "")
    check c.query(1, 3) == "bcd"  # order preserved for non-commutative ops
