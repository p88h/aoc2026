## Searching over answers: binary search on a monotone predicate (bounded,
## unbounded by galloping), on floats, and ternary search for unimodal
## functions. The `*It` templates take an expression in `it` – no closure, so
## they inline into the caller's loop.

template firstTrueIt*(lo, hi: int, cond: untyped): int =
  ## Smallest `it` in lo ..< hi for which `cond` holds (cond false…false
  ## true…true over the range), or `hi` if none.
  ##   let x = firstTrueIt(0, 1_000_000, it * it >= n)
  var l = lo
  var h = hi
  while l < h:
    let it {.inject.} = l + (h - l) div 2
    if cond: h = it else: l = it + 1
  l

proc firstTrue*(lo, hi: int, pred: proc(x: int): bool): int =
  ## Smallest x in lo ..< hi with pred(x) (monotone), or hi.
  firstTrueIt(lo, hi, pred(it))

proc lastTrue*(lo, hi: int, pred: proc(x: int): bool): int =
  ## Largest x in lo ..< hi with pred(x) (true…true false…false), or lo - 1.
  firstTrueIt(lo, hi, not pred(it)) - 1

proc firstTrueFrom*(lo: int, pred: proc(x: int): bool): int =
  ## Smallest x >= lo with pred(x), with no upper bound known: gallop up in
  ## doubling steps, then bisect. O(log answer) calls.
  var step = 1
  var hi = lo
  while not pred(hi):
    hi = lo + step
    step *= 2
  firstTrueIt(max(lo, hi - step div 2), hi + 1, pred(it))

proc bisect*(lo, hi: float, pred: proc(x: float): bool, eps = 1e-12): float =
  ## Boundary of a monotone predicate on [lo, hi] (pred(lo) false, pred(hi) true).
  var (l, h) = (lo, hi)
  for _ in 0 ..< 200:
    if h - l <= eps * max(1.0, abs(l)): break
    let m = (l + h) / 2
    if pred(m): h = m else: l = m
  h

proc ternaryMin*(lo, hi: int, f: proc(x: int): int): int =
  ## Argmin of a function that decreases then increases on lo .. hi
  ## (strictly, except possibly a flat bottom).
  var (l, h) = (lo, hi)
  while h - l > 2:
    let m1 = l + (h - l) div 3
    let m2 = h - (h - l) div 3
    if f(m1) <= f(m2): h = m2 else: l = m1
  result = l
  for x in l + 1 .. h:
    if f(x) < f(result): result = x

when isMainModule:
  import std/unittest
  test "binary search":
    check firstTrueIt(0, 100, it * it >= 50) == 8
    check firstTrue(0, 10, proc(x: int): bool = x > 20) == 10
    check lastTrue(0, 100, proc(x: int): bool = x * x <= 50) == 7
    check firstTrueFrom(3, proc(x: int): bool = x >= 1_000_003) == 1_000_003
    check firstTrueFrom(3, proc(x: int): bool = true) == 3
    check abs(bisect(0, 2, proc(x: float): bool = x * x >= 2) - 1.41421356237) < 1e-9
    check ternaryMin(-100, 100, proc(x: int): int = (x - 17) * (x - 17)) == 17
