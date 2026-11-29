## Linear systems: Gaussian elimination in floats (fine for small systems with
## large coefficients – round at the end), exact reduced row echelon form over
## rationals, 2x2 integer solutions by Cramer's rule, and the smallest
## non-negative integer solution of A·x = b by enumerating the free variables
## (button-press puzzles: few unknowns beyond the rank).

import std/[rationals, options]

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
