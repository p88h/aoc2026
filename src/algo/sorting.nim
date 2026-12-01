## Sorting and ranking for big arrays of integers: LSD radix sort (8-bit
## passes, skipping bytes that never vary), radix sort of records by an
## integer key, and coordinate compression (sorted distinct values ↔ dense ranks).

import std/algorithm

proc radixSortImpl(keys: var seq[uint64], perm: var seq[int32], withPerm: bool) =
  let n = keys.len
  var tmpK = newSeq[uint64](n)
  var tmpP = if withPerm: newSeq[int32](n) else: @[]
  var any, all = 0'u64
  all = not 0'u64
  for k in keys: (any = any or k; all = all and k)
  let varying = any xor all  # bits that differ somewhere
  for shift in countup(0, 56, 8):
    if ((varying shr shift) and 0xff) == 0: continue
    var count: array[257, int]
    for k in keys: inc count[int((k shr shift) and 0xff) + 1]
    for i in 1 .. 256: count[i] += count[i - 1]
    for i in 0 ..< n:
      let b = int((keys[i] shr shift) and 0xff)
      tmpK[count[b]] = keys[i]
      if withPerm: tmpP[count[b]] = perm[i]
      inc count[b]
    swap(keys, tmpK)
    if withPerm: swap(perm, tmpP)

proc radixSort*(xs: var seq[int]) =
  ## Sorts ascending; negatives fine. Much faster than `sort` beyond ~1e4 elements.
  var keys = newSeq[uint64](xs.len)
  for i, x in xs: keys[i] = cast[uint64](x) xor (1'u64 shl 63)
  var none: seq[int32]
  radixSortImpl(keys, none, false)
  for i, k in keys: xs[i] = cast[int](k xor (1'u64 shl 63))

proc radixSortBy*[T](xs: var seq[T], key: proc(x: T): int) =
  ## Stable sort of records by an integer key (computed once per record).
  var keys = newSeq[uint64](xs.len)
  var perm = newSeq[int32](xs.len)
  for i, x in xs: (keys[i] = cast[uint64](key(x)) xor (1'u64 shl 63); perm[i] = i.int32)
  radixSortImpl(keys, perm, true)
  var sorted = newSeq[T](xs.len)
  for i, p in perm: sorted[i] = xs[p]
  xs = sorted

proc select*[T](xs: var openArray[T], k: int): T =
  ## Quickselect (CLRS 9.2, median-of-three pivots): the k-th smallest
  ## (0-based) in expected O(n); afterwards xs[k] holds it, smaller ones are
  ## before it and larger ones after.
  var (lo, hi) = (0, xs.len - 1)
  while lo < hi:
    let mid = (lo + hi) div 2
    if xs[mid] < xs[lo]: swap(xs[mid], xs[lo])
    if xs[hi] < xs[lo]: swap(xs[hi], xs[lo])
    if xs[mid] < xs[hi]: swap(xs[mid], xs[hi])   # median of three now at hi
    let pivot = xs[hi]
    var i = lo
    for j in lo ..< hi:
      if xs[j] < pivot:
        swap(xs[i], xs[j])
        inc i
    swap(xs[i], xs[hi])
    if k == i: return xs[i]
    elif k < i: hi = i - 1
    else: lo = i + 1
  xs[k]

proc nthSmallest*[T](xs: openArray[T], k: int): T =
  ## The k-th smallest without touching `xs`.
  var a = @xs
  a.select(k)

proc median*(xs: openArray[int]): int =
  ## Lower median.
  nthSmallest(xs, (xs.len - 1) div 2)

type Compressed* = object
  ## Distinct values in order: `vals[rank]` and `rank(value)`.
  vals*: seq[int]

func compress*(xs: openArray[int]): Compressed =
  ## Coordinate compression of `xs`.
  result.vals = @xs
  result.vals.sort
  var k = 0
  for i in 0 ..< result.vals.len:
    if i == 0 or result.vals[i] != result.vals[k - 1]: (result.vals[k] = result.vals[i]; inc k)
  result.vals.setLen(k)

func len*(c: Compressed): int = c.vals.len

func rank*(c: Compressed, v: int): int =
  ## Index of `v` among the distinct values (or where it would be inserted).
  c.vals.lowerBound(v)

func `[]`*(c: Compressed, i: int): int = c.vals[i]

when isMainModule:
  import std/[unittest, random]
  test "radix":
    var r = initRand(7)
    var xs = newSeq[int](10000)
    for x in xs.mitems: x = r.rand(-1_000_000_000 .. 1_000_000_000)
    var ys = xs
    ys.radixSort
    check ys == xs.sorted
    var rs = @[(3, "c"), (1, "a"), (3, "d"), (2, "b")]
    rs.radixSortBy(proc(x: (int, string)): int = x[0])
    check rs == @[(1, "a"), (2, "b"), (3, "c"), (3, "d")]
  test "select":
    var r = initRand(3)
    for n in [1, 2, 5, 100, 1001]:
      var xs = newSeq[int](n)
      for x in xs.mitems: x = r.rand(50)
      let sorted = xs.sorted
      for k in [0, n div 2, n - 1]:
        check nthSmallest(xs, k) == sorted[k]
    check median([5, 1, 4, 2, 3]) == 3
  test "compress":
    let c = compress([100, 5, 100, 42, -3])
    check c.vals == @[-3, 5, 42, 100] and c.rank(42) == 2 and c[3] == 100 and c.rank(6) == 2
