## Linear systems: Gaussian elimination in floats (fine for small systems with
## large coefficients – round at the end), exact reduced row echelon form over
## rationals, 2x2 integer solutions by Cramer's rule, and the smallest
## non-negative integer solution of A·x = b by enumerating the free variables
## (button-press puzzles: few unknowns beyond the rank). `SparseSystem` does
## exact elimination incrementally for big sparse, under-determined systems.

import std/[rationals, options, tables, sequtils, algorithm]

export rationals, options

type Rat* = Rational[int]

proc solve*(a: seq[seq[float]], b: seq[float]): seq[float] =
  ## x with a·x = b for square, non-singular a (partial pivoting).
  ## Raises ValueError if singular.
  let n = a.len
  var m = a
  var v = b
  for c in 0 ..< n:
    var p = c
    for r in c + 1 ..< n:
      if abs(m[r][c]) > abs(m[p][c]): p = r
    if abs(m[p][c]) < 1e-300: raise newException(ValueError, "singular system")
    swap(m[c], m[p])
    swap(v[c], v[p])
    for r in c + 1 ..< n:
      let f = m[r][c] / m[c][c]
      if f == 0: continue
      for k in c ..< n: m[r][k] -= f * m[c][k]
      v[r] -= f * v[c]
  result = newSeq[float](n)
  for r in countdown(n - 1, 0):
    var s = v[r]
    for k in r + 1 ..< n: s -= m[r][k] * result[k]
    result[r] = s / m[r][r]

proc rref*(m: var seq[seq[Rat]]): seq[int] =
  ## Reduces `m` (an augmented matrix, say) to reduced row echelon form in
  ## place; returns the pivot column of each non-zero row.
  var row = 0
  let cols = if m.len > 0: m[0].len else: 0
  for c in 0 ..< cols:
    if row >= m.len: break
    var p = -1
    for r in row ..< m.len:
      if m[r][c].num != 0: (p = r; break)
    if p < 0: continue
    swap(m[row], m[p])
    let inv = 1 // 1 / m[row][c]
    for k in 0 ..< cols: m[row][k] = m[row][k] * inv
    for r in 0 ..< m.len:
      if r != row and m[r][c].num != 0:
        let f = m[r][c]
        for k in 0 ..< cols: m[r][k] = m[r][k] - f * m[row][k]
    result.add c
    inc row

proc augmented(a: seq[seq[int]], b: seq[int]): seq[seq[Rat]] =
  for r in 0 ..< a.len:
    var row: seq[Rat]
    for x in a[r]: row.add x // 1
    row.add b[r] // 1
    result.add row

proc solveExact*(a: seq[seq[int]], b: seq[int]): Option[seq[Rat]] =
  ## The unique rational solution of a·x = b, or none (no or many solutions).
  let n = if a.len > 0: a[0].len else: 0
  var m = augmented(a, b)
  let piv = rref(m)
  if piv.len < n or (piv.len > 0 and piv[^1] == n): return none(seq[Rat])
  var x = newSeq[Rat](n)
  for r, c in piv: x[c] = m[r][n]
  some(x)

func solve2*(a1, b1, c1, a2, b2, c2: int): Option[(int, int)] =
  ## Integer (x, y) with a1·x + b1·y = c1 and a2·x + b2·y = c2 – Cramer's rule;
  ## none if the determinant is 0 or the solution isn't integral.
  let det = a1 * b2 - a2 * b1
  if det == 0: return none((int, int))
  let (nx, ny) = (c1 * b2 - c2 * b1, a1 * c2 - a2 * c1)
  if nx mod det != 0 or ny mod det != 0: return none((int, int))
  some((nx div det, ny div det))

proc minIntSolution*(a: seq[seq[int]], b: seq[int], upper: seq[int]): int =
  ## Smallest sum(x) over integer vectors 0 <= x[j] <= upper[j] with a·x = b,
  ## or -1. Reduces to RREF, then enumerates the free variables within their
  ## bounds and solves for the pivots – fast when few columns are free.
  let n = upper.len
  var m = augmented(a, b)
  let piv = rref(m)
  var isPivot = newSeq[bool](n)
  for c in piv:
    if c == n: return -1  # inconsistent
    isPivot[c] = true
  var free: seq[int]
  for c in 0 ..< n:
    if not isPivot[c]: free.add c
  var x = newSeq[int](n)
  var best = -1
  proc check() =
    var total = 0
    for c in free: total += x[c]
    for r, c in piv:
      var v = m[r][n]
      for f in free: v -= m[r][f] * (x[f] // 1)
      if v.den != 1 or v.num < 0 or v.num > upper[c]: return
      total += v.num
    if best < 0 or total < best: best = total
  proc enumerate(i, partial: int) =
    if best >= 0 and partial >= best: return  # free presses alone already too many
    if i == free.len: (check(); return)
    for v in 0 .. upper[free[i]]:
      x[free[i]] = v
      enumerate(i + 1, partial + v)
  enumerate(0, 0)
  best

type
  SparseRow = object
    coef: Table[int, Rat]
    rhs: seq[Rat]
    src: Table[int, Rat]        # with `trace`: the input equations it combines, by id
  SparseSystem* = object
    ## Exact Gauss-Jordan elimination for large sparse systems that may well
    ## be under-determined: add equations one at a time and learn which
    ## unknowns each one pins down, even when the others stay free (2a = b + c
    ## and 2a = b + d give c = d with a and b unknown). Pivot rows are kept
    ## fully reduced, so an unknown is determined exactly when its pivot row
    ## mentions nothing else. Every equation may carry several right-hand
    ## sides – e.g. x and y for 2D points sharing the same relations.
    ## With `trace`, every row also remembers which input equations (by the
    ## `id` given to `add`) it is a combination of: `support` explains a value.
    trace*: bool
    pivots: Table[int, SparseRow]
    uses: Table[int, seq[int]]  # unknown -> pivots whose rows (may) mention it
    last: int                   # pivot of the last equation added, -1: it was redundant

proc subtract(r: var SparseRow, f: Rat, s: SparseRow, pivot: int) =
  ## r -= f·s, where s is the pivot row of `pivot` (dropped from r) – zeros removed.
  r.coef.del pivot
  for v, c in s.coef:
    if v == pivot: continue
    let x = r.coef.getOrDefault(v, 0 // 1) - f * c
    if x.num == 0: r.coef.del v else: r.coef[v] = x
  for k in 0 ..< r.rhs.len: r.rhs[k] -= f * s.rhs[k]
  for e, c in s.src:
    let x = r.src.getOrDefault(e, 0 // 1) - f * c
    if x.num == 0: r.src.del e else: r.src[e] = x

proc add*(s: var SparseSystem, coef: openArray[(int, Rat)], rhs: openArray[Rat], id = -1): seq[int] =
  ## Adds the equation sum(c·x[v] for (v, c) in coef) = rhs (repeated unknowns
  ## are summed). Returns the unknowns that became determined – none if the
  ## equation is redundant. Raises ValueError if it contradicts the system.
  ## `id` names the equation for `support` (with `trace`).
  var r = SparseRow(rhs: @rhs)
  for (v, c) in coef: r.coef.mgetOrPut(v, 0 // 1) += c
  for (v, c) in r.coef.pairs.toSeq:
    if c.num == 0: r.coef.del v
  if s.trace: r.src[id] = 1 // 1
  while true:  # reduce by the existing pivots
    var p = -1
    for v in r.coef.keys:
      if v in s.pivots: (p = v; break)
    if p < 0: break
    r.subtract(r.coef[p], s.pivots[p], p)
  if r.coef.len == 0:
    for x in r.rhs:
      if x.num != 0: raise newException(ValueError, "inconsistent equation")
    s.last = -1
    return
  var p = -1
  for v in r.coef.keys: (p = v; break)
  let inv = 1 // 1 / r.coef[p]
  for v in r.coef.keys.toSeq: r.coef[v] = r.coef[v] * inv
  for k in 0 ..< r.rhs.len: r.rhs[k] = r.rhs[k] * inv
  for e in r.src.keys.toSeq: r.src[e] = r.src[e] * inv
  if r.coef.len == 1: result.add p
  for v in s.uses.getOrDefault(p):  # back-substitute; rows left with one unknown are new
    s.pivots.withValue(v, pr):
      if p in pr.coef:  # entries may be stale
        pr[].subtract(pr.coef[p], r, p)
        for u in r.coef.keys:
          if u != p: s.uses.mgetOrPut(u, @[]).add v
        if pr.coef.len == 1: result.add v
  s.uses.del p  # eliminated from every other row now
  for u in r.coef.keys: s.uses.mgetOrPut(u, @[]).add p
  s.pivots[p] = r
  s.last = p

proc add*(s: var SparseSystem, coef: openArray[(int, int)], rhs: openArray[int], id = -1): seq[int] =
  ## `add` with integer coefficients.
  s.add(coef.mapIt((it[0], it[1] // 1)), rhs.mapIt(it // 1), id)

func lastPivot*(s: SparseSystem): int =
  ## The unknown the last equation was solved for (-1: it added nothing new).
  ## `row(lastPivot)` is that equation with everything known substituted.
  s.last

func row*(s: SparseSystem, v: int): tuple[coef: seq[(int, Rat)], rhs: seq[Rat]] =
  ## The current pivot row of `v`: v + sum(c·u) = rhs over unknowns u that
  ## are still free (ascending), i.e. v = rhs - sum(c·u).
  for u, c in s.pivots[v].coef:
    if u != v: result.coef.add (u, c)
  result.coef.sort
  result.rhs = s.pivots[v].rhs

func determined*(s: SparseSystem, v: int): bool =
  v in s.pivots and s.pivots[v].coef.len == 1

func value*(s: SparseSystem, v: int): seq[Rat] =
  ## The value of a determined unknown, one entry per right-hand side.
  assert s.determined(v)
  s.pivots[v].rhs

iterator determinedVars*(s: SparseSystem): int =
  for v, r in s.pivots:
    if r.coef.len == 1: yield v

func support*(s: SparseSystem, v: int): seq[(int, Rat)] =
  ## With `trace`: the input equations (ids, ascending) and the factors that
  ## add up to `v`'s current pivot row – for a determined `v`, how its value
  ## follows from them.
  for e, c in s.pivots[v].src: result.add (e, c)
  result.sort

when isMainModule:
  import std/unittest
  test "float elimination":
    let x = solve(@[@[2.0, 1, -1], @[-3.0, -1, 2], @[-2.0, 1, 2]], @[8.0, -11, -3])
    check abs(x[0] - 2) < 1e-9 and abs(x[1] - 3) < 1e-9 and abs(x[2] + 1) < 1e-9
  test "exact":
    let x = solveExact(@[@[1, 2], @[3, 4]], @[5, 6]).get
    check x == @[-4 // 1, 9 // 2]
    check solveExact(@[@[1, 2], @[2, 4]], @[3, 6]).isNone
    check solve2(94, 22, 8400, 34, 67, 5400) == some((80, 40))   # 2024 day 13 sample
    check solve2(26, 67, 12748, 66, 21, 12176).isNone
  test "sparse system":
    var s: SparseSystem
    check s.add([(0, 2), (1, -1), (2, -1)], [0, 0]).len == 0  # 2a = b + c
    check s.add([(0, 2), (1, -1), (3, -1)], [0, 0]).len == 0  # 2a = b + d, so c = d
    let (coef, rhs) = s.row(s.lastPivot)      # one unknown in terms of the free ones
    check s.lastPivot in 0 .. 3 and coef.len == 2 and rhs == @[0 // 1, 0 // 1]
    check s.add([(3, 1)], [7, 1]).len == 2                    # d = (7, 1) gives c too
    check s.determined(2) and s.value(2) == @[7 // 1, 1 // 1]
    check not s.determined(0) and not s.determined(1)
    check s.add([(2, 1), (3, -1)], [0, 0]).len == 0           # redundant
    expect ValueError: discard s.add([(2, 1)], [8, 1])
  test "sparse system: support":
    var s = SparseSystem(trace: true)
    discard s.add([(0, 2), (1, -1), (2, -1)], [0], id = 10)  # 2a = b + c
    discard s.add([(0, 2), (1, -1), (3, -1)], [0], id = 11)  # 2a = b + d
    discard s.add([(4, 1)], [5], id = 12)                    # unrelated
    discard s.add([(3, 1)], [7], id = 13)                    # d = 7
    check s.value(2) == @[7 // 1]
    check s.support(2) == @[(10, -1 // 1), (11, 1 // 1), (13, 1 // 1)]  # c = -(10) + (11) + (13)
  test "min integer solution":
    # 2025 day 10 sample 1: buttons (3) (1,3) (2) (2,3) (0,2) (0,1), joltage {3,5,4,7} -> 10 presses
    let buttons = @[@[3], @[1, 3], @[2], @[2, 3], @[0, 2], @[0, 1]]
    let target = @[3, 5, 4, 7]
    var a = newSeq[seq[int]](target.len)
    for r in 0 ..< target.len:
      for bt in buttons: a[r].add ord(r in bt)
    var upper: seq[int]
    for bt in buttons:
      var u = high(int)
      for r in bt: u = min(u, target[r])
      upper.add u
    check minIntSolution(a, target, upper) == 10
