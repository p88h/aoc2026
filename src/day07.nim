## Every line is a linear equation between 2D points – `X is at p`: X = p,
## `Y is d from X`: Y - X = d, `Z is between X and Y`: 2Z - X - Y = 0 – so
## the whole input is one sparse, under-determined system (shared by x and y),
## solved incrementally as equations are added.

import common

type
  Coefs* = object
    ## The (variable, coefficient) terms of a line: one to three.
    n: int
    a: array[3, (int, int)]
  Equation* = tuple[coef: Coefs, rhs: Pos]
  Names* = object
    ## Location names, kept in one buffer: `names[i]` makes the string.
    text: string
    ends: seq[int]
  IntMap[V] = object
    ## Open addressing for non-negative int keys (stored + 1; 0 = empty).
    keys: seq[int]
    vals: seq[V]
    count: int
  Data* = object
    names*: Names
    ids: IntMap[int]          # name code -> index
    eqs*: seq[Equation]
    userStart, userList: seq[int]   # equations by variable, flat

func coefs(terms: varargs[(int, int)]): Coefs =
  result.n = terms.len
  for i, t in terms: result.a[i] = t
func len*(c: Coefs): int = c.n
func `[]`*(c: Coefs, i: int): (int, int) = c.a[i]
iterator items*(c: Coefs): (int, int) =
  for i in 0 ..< c.n: yield c.a[i]
template terms(c: Coefs): untyped = c.a.toOpenArray(0, c.n - 1)

func len*(n: Names): int = n.ends.len
func `[]`*(n: Names, i: int): string = n.text[(if i == 0: 0 else: n.ends[i - 1]) ..< n.ends[i]]

func initIntMap[V](n: int): IntMap[V] =
  ## Room for `n` keys without growing.
  let size = nextPowerOfTwo(2 * n + 2)
  IntMap[V](keys: newSeq[int](size), vals: newSeqUninit[V](size))   # keys say what's set

func slot(m: IntMap, key: int): int {.inline.} =
  let mask = m.keys.len - 1
  result = int((uint(key) * 0x9E3779B97F4A7C15'u) shr 40) and mask
  while m.keys[result] != 0 and m.keys[result] != key + 1: result = (result + 1) and mask

proc put[V](m: var IntMap[V], key: int, v: V) =
  if 2 * (m.count + 1) > m.keys.len:
    var bigger = initIntMap[V](2 * m.count + 2)
    for i, k in m.keys:
      if k != 0: bigger.put(k - 1, m.vals[i])
    m = move(bigger)
  let i = m.slot(key)
  if m.keys[i] == 0: (m.keys[i] = key + 1; inc m.count)
  m.vals[i] = v

template withValue[V](m: IntMap[V], key: int, v, found, missing: untyped) =
  let i = m.slot(key)
  if m.keys[i] != 0:
    let v {.inject.} = m.vals[i]
    found
  else: missing

proc clear(m: var IntMap) =
  zeroMem(m.keys[0].addr, m.keys.len * sizeof(int))
  m.count = 0

func code(s: openArray[char]): int =
  ## A name of up to 12 capital letters as a number, 5 bits per letter.
  for c in s: result = result shl 5 or (ord(c) - ord('A') + 1)

proc index*(d: Data, name: string): int =
  ## The index of a location, -1 if there is none of that name.
  result = -1
  d.ids.withValue(name.code, i): result = i
  do: discard

iterator users*(d: Data, v: int): int =
  ## The equations with variable `v`.
  for k in d.userStart[v] ..< d.userStart[v + 1]: yield d.userList[k]

proc name(d: var Data, s: string, p: var int): int =
  ## The index of the name at `p` (added if new); moves `p` past it.
  let start = p
  while p < s.len and s[p] in {'A' .. 'Z'}: inc p
  let c = s.toOpenArray(start, p - 1).code
  d.ids.withValue(c, i): return i
  do: discard
  result = d.names.len
  d.ids.put(c, result)
  let at = d.names.text.len
  d.names.text.setLen(at + p - start)
  copyMem(d.names.text[at].addr, s[start].addr, p - start)
  d.names.ends.add d.names.text.len

proc vec(s: string, p: var int): Pos =
  ## A pair of signed numbers at `p`, like `+17,-161`; moves `p` past it.
  proc num(s: string, p: var int): int =
    let neg = s[p] == '-'
    if s[p] in {'+', '-'}: inc p
    while p < s.len and s[p] in Digits: (result = result * 10 + ord(s[p]) - ord('0'); inc p)
    if neg: result = -result
  result.x = num(s, p)
  inc p
  result.y = num(s, p)

proc imply(d: var Data) =
  ## The coupled lines in the input come from copied points and shifted
  ## segments. Two "between" lines whose ends are rigidly linked (by "from"
  ## lines) have midpoints the same offset apart; two whose midpoints and one
  ## end are linked have their other ends linked too. Adds those links as
  ## "from" lines, so that plain propagation reaches everything.
  var u = initWeightedDSU[Pos](d.names.len)   # offsets doubled, to stay integral
  proc link(d: var Data, a, b: int, twice: Pos, known = false): bool =  # pos(a) - pos(b) = twice / 2
    result = u.union(a, b, twice)
    if result and not known and twice.x mod 2 == 0 and twice.y mod 2 == 0:
      d.eqs.add (coefs((a, 1), (b, -1)), (twice.x div 2, twice.y div 2))
  let given = d.eqs.len
  for i in 0 ..< given:
    let e = d.eqs[i]
    if e.coef.len == 2: discard d.link(e.coef[0][0], e.coef[1][0], e.rhs * 2, known = true)
  let n = d.names.len         # pairs of roots as one key: a·n + b
  var mids = 0
  for i in 0 ..< given:
    if d.eqs[i].coef.len == 3: inc mids
  var ends = initIntMap[(int, Pos)](mids)                # both ends -> a midpoint
  var midEnd = initIntMap[(int, Pos, Pos)](2 * mids)     # midpoint, end -> the other end
  var changed = true
  while changed:
    changed = false
    ends.clear()
    midEnd.clear()
    for i in 0 ..< given:
      let e = d.eqs[i]
      if e.coef.len != 3: continue
      let m = e.coef[0][0]
      let (rm, om) = u.find(m)
      let (ra, oa) = u.find(e.coef[1][0])
      let (rb, ob) = u.find(e.coef[2][0])
      ends.withValue(min(ra, rb) * n + max(ra, rb), other):
        let sums = oa + ob - other[1]     # 2·((a + b) - (a' + b'))
        if sums.x mod 2 == 0 and sums.y mod 2 == 0:
          changed = d.link(m, other[0], (sums.x div 2, sums.y div 2)) or changed
      do: ends.put(min(ra, rb) * n + max(ra, rb), (m, oa + ob))
      for (rx, ox, y) in [(ra, oa, e.coef[2][0]), (rb, ob, e.coef[1][0])]:
        midEnd.withValue(rm * n + rx, other):
          changed = d.link(y, other[0], (om - other[1]) * 2 - (ox - other[2])) or changed
        do: midEnd.put(rm * n + rx, (y, om, ox))

proc parse*(input: string, implied = true): Data =
  ## With `implied`, also the "from" lines that follow from the input's
  ## structure (see `imply`), after the input's own.
  result.ids = initIntMap[int](input.len div 24)  # (estimates: lines are ~28 chars)
  result.eqs = newSeqOfCap[Equation](input.len div 16)
  result.names.text = newStringOfCap(input.len div 4)
  result.names.ends = newSeqOfCap[int](input.len div 16)
  var p = 0
  while p < input.len:
    if input[p] notin {'A' .. 'Z'}: (inc p; continue)
    let x = result.name(input, p)
    p += " is ".len
    case input[p]
    of 'a':
      p += "at ".len
      result.eqs.add (coefs((x, 1)), input.vec(p))
    of 'b':
      p += "between ".len
      let a = result.name(input, p)
      p += " and ".len
      result.eqs.add (coefs((x, 2), (a, -1), (result.name(input, p), -1)), (0, 0))
    else:
      let delta = input.vec(p)
      p += " from ".len
      result.eqs.add (coefs((x, 1), (result.name(input, p), -1)), delta)
  if implied: result.imply()
  result.userStart = newSeq[int](result.names.len + 1)
  for e in result.eqs:
    for (v, _) in e.coef: inc result.userStart[v + 1]
  for v in 1 .. result.names.len: result.userStart[v] += result.userStart[v - 1]
  result.userList = newSeq[int](result.userStart[^1])
  var fill = result.userStart
  for i, e in result.eqs:
    for (v, _) in e.coef: (result.userList[fill[v]] = i; inc fill[v])

## Plans the order in which equations should be added for a given target location.
## Without this, the solver is ~10x slower in part 2; and 50x slower in part 1.
proc plan*(d: Data, t: int): seq[int] =
  var seen = newSeq[bool](d.names.len)  # 1. the connected component
  var inComp = newSeq[bool](d.eqs.len)
  var queue = @[t]
  seen[t] = true
  var k = 0
  while k < queue.len:
    for i in d.users(queue[k]):
      if inComp[i]: continue
      inComp[i] = true
      for (v, _) in d.eqs[i].coef:
        if not seen[v]: (seen[v] = true; queue.add v)
    inc k
  var unknown = newSeq[int](d.eqs.len)  # 2. propagation order (depth-first)
  var known = newSeq[bool](d.names.len)
  var queued = newSeq[bool](d.eqs.len)
  var stack: seq[int]
  for i, e in d.eqs:
    unknown[i] = e.coef.len
    if inComp[i] and unknown[i] <= 1: (queued[i] = true; stack.add i)
  while stack.len > 0:
    let i = stack.pop
    result.add i
    for (v, _) in d.eqs[i].coef:
      if known[v]: continue
      known[v] = true
      for j in d.users(v):
        dec unknown[j]
        if unknown[j] <= 1 and not queued[j]: (queued[j] = true; stack.add j)
  for i, c in inComp:  # 3. the rest
    if c and not queued[i]: result.add i

## Builds the sparse system and resolves equations for a target location.
## A dense solver would also work, but much slower.
iterator resolve*(d: Data, eqs: seq[int], s: var SparseSystem): tuple[eq: int, fresh: seq[int]] =
  for i in eqs:
    let e = d.eqs[i]
    yield (i, s.add(e.coef.terms, [e.rhs.x, e.rhs.y]))

func coords*(p: seq[Rat]): string =
  p.mapIt(if it.den == 1: $it.num else: $it.toFloat).join(",")

proc propagate(d: Data, order: seq[int], t: int): seq[Rat] =
  ## Works out each line in turn from its one unknown, up to `t`; empty when
  ## a line has more than one.
  var val = newSeq[seq[Rat]](d.names.len)  # empty: unknown
  for i in order:
    let e = d.eqs[i]
    var rhs = [e.rhs.x // 1, e.rhs.y // 1]
    var (u, c) = (-1, 0)
    for (v, k) in e.coef:
      if val[v].len > 0:
        for j in 0 .. 1: rhs[j] -= k * val[v][j]
      elif u < 0: (u, c) = (v, k)
      else: return
    if u >= 0:
      val[u] = @[rhs[0] / c, rhs[1] / c]
      if u == t: return val[u]

proc locate*(d: Data, target: string): string =
  let t = d.index(target)
  if t < 0: raise newException(ValueError, target & " is nowhere")
  let order = d.plan(t)
  let p = d.propagate(order, t)
  if p.len > 0: return p.coords
  var s: SparseSystem         # coupled lines left: eliminate
  for (_, fresh) in d.resolve(order, s):
    if t in fresh: return s.value(t).coords
  raise newException(ValueError, target & " cannot be located")

proc part1*(d: Data): string = d.locate("SHOVEL")

proc part2*(d: Data): string = d.locate("X")

when isMainModule:
  import std/unittest

  test "part 1":
    check $part1(parse("""
A is at 10606,13707
B is +17,-161 from A
C is -91,+60 from D
E is at 10379,13888
G is +0,-0 from H
SHOVEL is between F and C
F is at 9960,13817
D is between E and B
""")) == "10185,13797"

  test "part 2":
    ## not an official example.
    const sample2 = """
A is at 10,20
A is +2,-4 from B
M is at 6,30
M is between B and D
P is between D and Q
P is between E and Q
U is between E and V
U is between W and Y
Z is between Y and K
Z is between V and K
W is +3,+3 from X
"""
    check $part2(parse(sample2)) == "1,33"
    check $part2(parse(sample2, implied = false)) == "1,33"  # by elimination
