## Every line is a linear equation between 2D points – `X is at p`: X = p,
## `Y is d from X`: Y - X = d, `Z is between X and Y`: 2Z - X - Y = 0 – so
## the whole input is one sparse, under-determined system (shared by x and y),
## solved incrementally as equations are added.

import common

type
  Equation* = tuple[coef: seq[(int, int)], rhs: Pos]
  Data* = object
    names*: seq[string]
    ids: Table[int, int]      # name code -> index
    eqs*: seq[Equation]
    users*: seq[seq[int]]

func code(s: openArray[char]): int =
  ## A name of up to 12 capital letters as a number, 5 bits per letter.
  for c in s: result = result shl 5 or (ord(c) - ord('A') + 1)

proc index*(d: Data, name: string): int =
  ## The index of a location, -1 if there is none of that name.
  d.ids.getOrDefault(name.code, -1)

proc name(d: var Data, s: string, p: var int): int =
  ## The index of the name at `p` (added if new); moves `p` past it.
  let start = p
  while p < s.len and s[p] in {'A' .. 'Z'}: inc p
  let c = s.toOpenArray(start, p - 1).code
  d.ids.withValue(c, i): return i[]
  d.ids[c] = d.names.len
  d.names.add s[start ..< p]
  d.names.len - 1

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
      d.eqs.add (@[(a, 1), (b, -1)], (twice.x div 2, twice.y div 2))
  let given = d.eqs.len
  for i in 0 ..< given:
    let e = d.eqs[i]
    if e.coef.len == 2: discard d.link(e.coef[0][0], e.coef[1][0], e.rhs * 2, known = true)
  let n = d.names.len         # pairs of roots as one key: a·n + b
  var changed = true
  while changed:
    changed = false
    var ends = initTable[int, (int, Pos)](given)         # both ends -> a midpoint
    var midEnd = initTable[int, (int, Pos, Pos)](2 * given)  # midpoint, end -> the other end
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
      do: ends[min(ra, rb) * n + max(ra, rb)] = (m, oa + ob)
      for (rx, ox, y) in [(ra, oa, e.coef[2][0]), (rb, ob, e.coef[1][0])]:
        midEnd.withValue(rm * n + rx, other):
          changed = d.link(y, other[0], (om - other[1]) * 2 - (ox - other[2])) or changed
        do: midEnd[rm * n + rx] = (y, om, ox)

proc parse*(input: string, implied = true): Data =
  ## With `implied`, also the "from" lines that follow from the input's
  ## structure (see `imply`), after the input's own.
  var p = 0
  while p < input.len:
    if input[p] notin {'A' .. 'Z'}: (inc p; continue)
    let x = result.name(input, p)
    p += " is ".len
    case input[p]
    of 'a':
      p += "at ".len
      result.eqs.add (@[(x, 1)], input.vec(p))
    of 'b':
      p += "between ".len
      let a = result.name(input, p)
      p += " and ".len
      result.eqs.add (@[(x, 2), (a, -1), (result.name(input, p), -1)], (0, 0))
    else:
      let delta = input.vec(p)
      p += " from ".len
      result.eqs.add (@[(x, 1), (result.name(input, p), -1)], delta)
  if implied: result.imply()
  result.users = newSeq[seq[int]](result.names.len)
  for i, e in result.eqs:
    for (v, _) in e.coef: result.users[v].add i

## Plans the order in which equations should be added for a given target location.
## Without this, the solver is ~10x slower in part 2; and 50x slower in part 1.
proc plan*(d: Data, t: int): seq[int] =
  var seen = newSeq[bool](d.names.len)  # 1. the connected component
  var inComp = newSeq[bool](d.eqs.len)
  var queue = @[t]
  seen[t] = true
  var k = 0
  while k < queue.len:
    for i in d.users[queue[k]]:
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
      for j in d.users[v]:
        dec unknown[j]
        if unknown[j] <= 1 and not queued[j]: (queued[j] = true; stack.add j)
  for i, c in inComp:  # 3. the rest
    if c and not queued[i]: result.add i

## Builds the sparse system and resolves equations for a target location.
## A dense solver would also work, but much slower.
iterator resolve*(d: Data, eqs: seq[int], s: var SparseSystem): tuple[eq: int, fresh: seq[int]] =
  for i in eqs:
    let e = d.eqs[i]
    yield (i, s.add(e.coef, [e.rhs.x, e.rhs.y]))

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
