## Linear programming (CLRS 29): the simplex method on a dense tableau –
## maximise c·x subject to A·x <= b and x >= 0 (negative b fine: a first phase
## finds a feasible start). Bland's rule, so it never cycles. Floats: fine for
## LP relaxations and small exact-ish systems; round with care.

type
  LPStatus* = enum Optimal, Infeasible, Unbounded

  LPResult* = object
    status*: LPStatus
    value*: float
    x*: seq[float]
    path*: seq[seq[float]]   ## x at each vertex the second phase visited (for showing it)

const eps = 1e-9

proc simplex*(a: seq[seq[float]], b: seq[float], c: seq[float]): LPResult =
  ## Maximises c·x subject to A·x <= b, x >= 0; see LPResult.
  let m = b.len
  let n = c.len
  var d = newSeq[seq[float]](m + 2)
  for i in 0 ..< m + 2: d[i] = newSeq[float](n + 2)
  var bas = newSeq[int](m)     # basic variable of each row
  var non = newSeq[int](n + 1) # non-basic variables (columns)
  for i in 0 ..< m:
    for j in 0 ..< n: d[i][j] = a[i][j]
    bas[i] = n + i
    d[i][n] = -1
    d[i][n + 1] = b[i]
  for j in 0 ..< n:
    non[j] = j
    d[m][j] = -c[j]
  non[n] = -1
  d[m + 1][n] = 1

  proc pivot(r, s: int) =
    let inv = 1 / d[r][s]
    for i in 0 ..< m + 2:
      if i != r and abs(d[i][s]) > eps:
        let f = d[i][s] * inv
        for j in 0 ..< n + 2: d[i][j] -= d[r][j] * f
        d[i][s] = d[r][s] * f
    for j in 0 ..< n + 2:
      if j != s: d[r][j] *= inv
    for i in 0 ..< m + 2:
      if i != r: d[i][s] *= -inv
    d[r][s] = inv
    swap(bas[r], non[s])

  proc current(): seq[float] =
    result = newSeq[float](n)
    for i in 0 ..< m:
      if bas[i] >= 0 and bas[i] < n: result[bas[i]] = d[i][n + 1]

  proc run(phase: int, path: var seq[seq[float]]): bool =
    let row = m + phase - 1
    while true:
      var s = -1
      for j in 0 .. n:
        if non[j] == -phase: continue
        if s < 0 or d[row][j] < d[row][s] - eps or (abs(d[row][j] - d[row][s]) <= eps and non[j] < non[s]): s = j
      if d[row][s] >= -eps: return true
      var r = -1
      for i in 0 ..< m:
        if d[i][s] <= eps: continue
        if r < 0: (r = i; continue)
        let q1 = d[i][n + 1] / d[i][s]
        let q2 = d[r][n + 1] / d[r][s]
        if q1 < q2 - eps or (abs(q1 - q2) <= eps and bas[i] < bas[r]): r = i
      if r < 0: return false
      pivot(r, s)
      if phase == 1: path.add current()

  var r = 0
  for i in 1 ..< m:
    if d[i][n + 1] < d[r][n + 1]: r = i
  var scratch: seq[seq[float]]
  if m > 0 and d[r][n + 1] < -eps:
    pivot(r, n)
    if not run(2, scratch) or d[m + 1][n + 1] < -eps:
      return LPResult(status: Infeasible)
    for i in 0 ..< m:
      if bas[i] == -1:
        var s = 0
        for j in 1 .. n:
          if s < 0 or d[i][j] < d[i][s] - eps or (abs(d[i][j] - d[i][s]) <= eps and non[j] < non[s]): s = j
        pivot(i, s)
  result.path.add current()
  let ok = run(1, result.path)
  result.x = current()
  if ok: (result.status = Optimal; result.value = d[m][n + 1])
  else: result.status = Unbounded

when isMainModule:
  import std/unittest
  test "simplex":
    # CLRS 29.1: max 3x1 + x2 + 2x3 s.t. x1+x2+3x3 <= 30, 2x1+2x2+5x3 <= 24, 4x1+x2+2x3 <= 36
    let r = simplex(@[@[1.0, 1, 3], @[2.0, 2, 5], @[4.0, 1, 2]], @[30.0, 24, 36], @[3.0, 1, 2])
    check r.status == Optimal and abs(r.value - 28) < 1e-9
    check abs(r.x[0] - 8) < 1e-9 and abs(r.x[1] - 4) < 1e-9 and abs(r.x[2]) < 1e-9
    check r.path.len >= 2 and r.path[0] == @[0.0, 0, 0]
    # needs phase 1: x >= 1 (as -x <= -1), x <= 3, min x  (max -x)
    let p = simplex(@[@[-1.0], @[1.0]], @[-1.0, 3], @[-1.0])
    check p.status == Optimal and abs(p.x[0] - 1) < 1e-9
    check simplex(@[@[1.0], @[-1.0]], @[1.0, -2], @[1.0]).status == Infeasible
    check simplex(@[@[-1.0]], @[1.0], @[1.0]).status == Unbounded
