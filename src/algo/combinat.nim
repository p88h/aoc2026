## Enumerating arrangements (CLRS 5 / appendix C): permutations (Heap's
## algorithm – each one a single swap away from the last), k-combinations,
## all subsets, and Fisher–Yates as an explicit step list for showing it.

import std/random

iterator permutations*[T](xs: openArray[T]): seq[T] =
  ## All n! orderings (Heap's algorithm; not lexicographic – see
  ## std/algorithm.nextPermutation for that).
  var a = @xs
  var c = newSeq[int](a.len)
  yield a
  var i = 1
  while i < a.len:
    if c[i] < i:
      if (i and 1) == 0: swap(a[0], a[i]) else: swap(a[c[i]], a[i])
      yield a
      inc c[i]
      i = 1
    else:
      c[i] = 0
      inc i

iterator combinations*[T](xs: openArray[T], k: int): seq[T] =
  ## All k-element subsequences, in lexicographic order of positions.
  if k <= xs.len:
    var idx = newSeq[int](k)
    for i in 0 ..< k: idx[i] = i
    while true:
      var pick = newSeq[T](k)
      for i in 0 ..< k: pick[i] = xs[idx[i]]
      yield pick
      var i = k - 1
      while i >= 0 and idx[i] == xs.len - k + i: dec i
      if i < 0: break
      inc idx[i]
      for j in i + 1 ..< k: idx[j] = idx[j - 1] + 1

iterator subsets*[T](xs: openArray[T]): seq[T] =
  ## All 2^n subsets (by bit mask; n < 63).
  for mask in 0 ..< (1 shl xs.len):
    var s: seq[T]
    for i in 0 ..< xs.len:
      if (mask and (1 shl i)) != 0: s.add xs[i]
    yield s

proc fisherYates*(n: int, rng: var Rand): seq[(int, int)] =
  ## The swaps of a uniform random shuffle of 0 ..< n: (i, j) with j <= i,
  ## for i from n-1 down to 1 (RANDOMIZE-IN-PLACE).
  for i in countdown(n - 1, 1): result.add (i, rng.rand(i))

when isMainModule:
  import std/[unittest, sets, sequtils]
  test "enumeration":
    var seen = initHashSet[seq[int]]()
    for p in permutations([1, 2, 3, 4]): seen.incl p
    check seen.len == 24
    check toSeq(combinations([1, 2, 3, 4], 2)) == @[@[1, 2], @[1, 3], @[1, 4], @[2, 3], @[2, 4], @[3, 4]]
    check toSeq(subsets(['a', 'b', 'c'])).len == 8
    var r = initRand(1)
    let sw = fisherYates(10, r)
    check sw.len == 9 and sw.allIt(it[1] <= it[0])
