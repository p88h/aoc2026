## Dynamic programming: the `{.memo.}` pragma (a recursive function with its
## results cached by argument), plus classic tables – LCS, edit distance (the
## full table too, for showing it), longest increasing subsequence, 0/1
## knapsack, and Held–Karp for travelling-salesman over up to ~20 places.

import std/[macros, tables, algorithm]
import ../grids

export tables

macro memo*(fn: untyped): untyped =
  ## Caches a proc's results by its arguments (which must be hashable):
  ##
  ##   proc ways(s: string, groups: seq[int]): int {.memo.} =
  ##     ... ways(s[1..^1], groups) ...      # recursive calls hit the cache
  ##
  ## The cache is a global `Table` named `<proc>Memo` (`waysMemo.clear()` to
  ## reset). `return` inside the body is fine. Not for generic procs or
  ## `var`/`openArray` parameters; not thread-safe.
  fn.expectKind nnkProcDef
  let name = fn.name
  let exported = fn[0].kind == nnkPostfix
  let impl = genSym(nskProc, $name & "Impl")
  let memoName = ident($name & "Memo")
  let ret = fn.params[0]
  var argNames, argTypes: seq[NimNode]
  for p in fn.params[1 .. ^1]:
    for n in p[0 ..< ^2]:
      argNames.add n
      argTypes.add p[^2]
  let keyType = if argTypes.len == 1: argTypes[0] else: (var t = nnkTupleConstr.newTree(argTypes); t)
  let key = if argNames.len == 1: argNames[0] else: (var t = nnkTupleConstr.newTree(argNames); t)
  let memoDecl = if exported: postfix(memoName, "*") else: memoName
  # forward declaration, so the body's recursive calls go through the cache
  var fwd = fn.copyNimTree
  fwd.body = newEmptyNode()
  fwd.addPragma(ident"used")
  var inner = fn.copyNimTree
  inner.name = impl
  var outer = fn.copyNimTree
  let call = newCall(impl, argNames)
  outer.body = quote do:
    let k = `key`
    `memoName`.withValue(k, v):
      return v[]
    result = `call`
    `memoName`[k] = result
  result = quote do:
    var `memoDecl` = initTable[`keyType`, `ret`]()
  result = newStmtList(fwd, result, inner, outer)

func lcsTable*[T](a, b: openArray[T]): Grid[int] =
  ## t[i, j] = LCS length of a[0 ..< i] and b[0 ..< j]; size (a.len+1) x (b.len+1).
  result = newGrid[int](a.len + 1, b.len + 1)
  for j in 1 .. b.len:
    for i in 1 .. a.len:
      result[i, j] = if a[i - 1] == b[j - 1]: result[i - 1, j - 1] + 1
                     else: max(result[i - 1, j], result[i, j - 1])

func lcs*[T](a, b: openArray[T]): seq[T] =
  ## A longest common subsequence.
  let t = lcsTable(a, b)
  var (i, j) = (a.len, b.len)
  while i > 0 and j > 0:
    if a[i - 1] == b[j - 1]: (result.add a[i - 1]; dec i; dec j)
    elif t[i - 1, j] >= t[i, j - 1]: dec i
    else: dec j
  result.reverse

func editTable*[T](a, b: openArray[T]): Grid[int] =
  ## Levenshtein table: t[i, j] = edits turning a[0 ..< i] into b[0 ..< j].
  result = newGrid[int](a.len + 1, b.len + 1)
  for i in 0 .. a.len: result[i, 0] = i
  for j in 0 .. b.len: result[0, j] = j
  for j in 1 .. b.len:
    for i in 1 .. a.len:
      result[i, j] = min([result[i - 1, j] + 1, result[i, j - 1] + 1,
                          result[i - 1, j - 1] + ord(a[i - 1] != b[j - 1])])

func editDistance*[T](a, b: openArray[T]): int =
  ## Levenshtein distance (insertions, deletions, substitutions).
  editTable(a, b)[a.len, b.len]

func editPath*[T](a, b: openArray[T], t: Grid[int]): seq[Pos] =
  ## The cells (i, j) of one optimal alignment, from (0, 0) to (a.len, b.len).
  var (i, j) = (a.len, b.len)
  result.add (i, j)
  while i > 0 or j > 0:
    if i > 0 and j > 0 and t[i, j] == t[i - 1, j - 1] + ord(a[i - 1] != b[j - 1]): (dec i; dec j)
    elif i > 0 and t[i, j] == t[i - 1, j] + 1: dec i
    else: dec j
    result.add (i, j)
  result.reverse

func lis*[T](xs: openArray[T], strict = true): seq[T] =
  ## A longest increasing subsequence (non-decreasing unless `strict`), O(n log n).
  var tails: seq[int]            # index of the smallest tail of each length
  var prev = newSeq[int](xs.len)
  for i, x in xs:
    var (lo, hi) = (0, tails.len)
    while lo < hi:
      let m = (lo + hi) div 2
      if (if strict: xs[tails[m]] < x else: xs[tails[m]] <= x): lo = m + 1 else: hi = m
    prev[i] = if lo > 0: tails[lo - 1] else: -1
    if lo == tails.len: tails.add i else: tails[lo] = i
  var k = if tails.len > 0: tails[^1] else: -1
  while k >= 0: (result.add xs[k]; k = prev[k])
  result.reverse

func knapsack*(weights, values: openArray[int], capacity: int): int =
  ## Best total value of items (each used at most once) within the capacity.
  var best = newSeq[int](capacity + 1)
  for i in 0 ..< weights.len:
    for c in countdown(capacity, weights[i]):
      best[c] = max(best[c], best[c - weights[i]] + values[i])
  best[capacity]

func heldKarp*(dist: seq[seq[int]], cycle = false, longest = false, start = 0): int =
  ## Shortest (or `longest`) route visiting every place once, by bitmask DP
  ## in O(2^n n²). From `start` (or from anywhere if start < 0); `cycle`
  ## returns to the start. Up to ~20 places.
  let n = dist.len
  let none = if longest: low(int) div 2 else: high(int) div 2
  var dp = newSeq[int]((1 shl n) * n)
  for i in 0 ..< dp.len: dp[i] = none
  for s in 0 ..< n:
    if start < 0 or s == start: dp[(1 shl s) * n + s] = 0
  for mask in 1 ..< (1 shl n):
    for last in 0 ..< n:
      let cur = dp[mask * n + last]
      if cur == none or (mask and (1 shl last)) == 0: continue
      for nxt in 0 ..< n:
        if (mask and (1 shl nxt)) != 0: continue
        let m2 = mask or (1 shl nxt)
        let c = cur + dist[last][nxt]
        if (if longest: c > dp[m2 * n + nxt] else: c < dp[m2 * n + nxt]): dp[m2 * n + nxt] = c
  result = none
  let full = (1 shl n) - 1
  for last in 0 ..< n:
    let cur = dp[full * n + last]
    if cur == none: continue
    let c = if cycle: cur + dist[last][max(start, 0)] else: cur
    if (if longest: c > result else: c < result): result = c

when isMainModule:
  import std/unittest
  var calls = 0
  proc fib(n: int): int {.memo.} =
    inc calls
    if n < 2: return n
    fib(n - 1) + fib(n - 2)
  proc paths(x, y: int): int {.memo.} =
    if x == 0 or y == 0: 1 else: paths(x - 1, y) + paths(x, y - 1)
  test "memo":
    check fib(90) == 2880067194370816120 and calls == 91
    check paths(16, 16) == 601080390 and pathsMemo.len > 200
  test "tables":
    check lcs("AGGTAB", "GXTXAYB") == @['G', 'T', 'A', 'B']
    check editDistance("kitten", "sitting") == 3
    let t = editTable("kitten", "sitting")
    let p = editPath("kitten", "sitting", t)
    check p[0] == (0, 0) and p[^1] == (6, 7) and t[p[^1]] == 3
    check lis([3, 1, 4, 1, 5, 9, 2, 6, 5, 3, 5, 8]) == @[1, 2, 3, 5, 8]
    check knapsack([1, 3, 4, 5], [1, 4, 5, 7], 7) == 9
  test "held-karp":
    let d = @[@[0, 464, 518], @[464, 0, 141], @[518, 141, 0]]  # 2015 day 9 sample
    check heldKarp(d, start = -1) == 605 and heldKarp(d, start = -1, longest = true) == 982
    check heldKarp(d, cycle = true) == 464 + 141 + 518
