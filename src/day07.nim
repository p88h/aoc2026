## Every line is a linear equation between 2D points – `X is at p`: X = p,
## `Y is d from X`: Y - X = d, `Z is between X and Y`: 2Z - X - Y = 0 – so
## the whole input is one sparse, under-determined system (shared by x and y),
## solved incrementally as equations are added.

import common

type
  Equation* = tuple[coef: seq[(int, int)], rhs: Pos]
  Data* = object
    names*: seq[string]
    ids*: Table[string, int]
    eqs*: seq[Equation]
    users*: seq[seq[int]]

proc id(d: var Data, name: string): int =
  d.ids.withValue(name, i): return i[]
  d.ids[name] = d.names.len
  d.names.add name
  d.names.len - 1

proc parse*(input: string): Data =
  for line in common.lines(input):
    let w = line.splitWhitespace
    let x = result.id(w[0])
    proc vec(s: string): Pos = (let v = s.ints; (v[0], v[1]))
    case w[2]
    of "at": result.eqs.add (@[(x, 1)], vec(w[3]))
    of "between": result.eqs.add (@[(x, 2), (result.id(w[3]), -1), (result.id(w[5]), -1)], (0, 0))
    else: result.eqs.add (@[(x, 1), (result.id(w[4]), -1)], vec(w[2]))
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
  ## Adds the given equations to `s` in order; yields each one with the
  ## locations it determined (often none: see `s.lastPivot` / `s.row`).
  for i in eqs:
    let e = d.eqs[i]
    yield (i, s.add(e.coef, [e.rhs.x, e.rhs.y]))

func coords*(p: seq[Rat]): string =
  p.mapIt(if it.den == 1: $it.num else: $it.toFloat).join(",")

proc locate*(d: Data, target: string): string =
  let t = d.ids[target]
  var s: SparseSystem
  for (_, fresh) in d.resolve(d.plan(t), s):
    if t in fresh: return s.value(t).coords
  raise newException(ValueError, target & " cannot be located")

type
  StepKind* = enum Calc, Collapse
  Reduced* = tuple[eq: int, factor: Rat, coef: seq[(int, Rat)], rhs: seq[Rat]]
    ## A line with the known locations moved to the right-hand side, times `factor`.
  Step* = object
    v*: int                   ## the location worked out
    value*: seq[Rat]
    case kind*: StepKind
    of Calc: eq*: int         ## the line with `v` as its only unknown
    of Collapse: group*: seq[Reduced]  ## lines whose multiples add up to `v = value`

iterator worksheet*(d: Data, t: int): Step =
  ## Solving it by hand, up to location `t`: whenever a line has a single
  ## unknown left, work it out (forwards or backwards), in `plan` order; when
  ## none has, find the smallest group of lines that pins an unknown down
  ## (elimination with `trace`, over the lines still open), add up the right
  ## multiples of them to get it, and carry on. Same answers as `locate`, much
  ## slower – it shows the work.
  let order = d.plan(t)
  var val = newSeq[seq[Rat]](d.names.len)  # empty: unknown
  var unknown = newSeq[int](d.eqs.len)
  var open = newSeq[bool](d.eqs.len)
  var stack: seq[int]
  for i in countdown(order.high, 0):
    let j = order[i]
    open[j] = true
    unknown[j] = d.eqs[j].coef.len
    if unknown[j] == 1: stack.add j
  proc reduced(j: int): (seq[(int, Rat)], seq[Rat]) =
    let e = d.eqs[j]
    var rhs = @[e.rhs.x // 1, e.rhs.y // 1]
    var coef: seq[(int, Rat)]
    for (v, c) in e.coef:
      if val[v].len == 0: coef.add (v, c // 1)
      else:
        for k in 0 .. 1: rhs[k] -= c * val[v][k]
    (coef, rhs)
  template learn(v: int, x: seq[Rat]) =
    val[v] = x
    for j in d.users[v]:
      if open[j]:
        dec unknown[j]
        if unknown[j] == 1: stack.add j
  while val[t].len == 0:
    if stack.len > 0:
      let j = stack.pop
      if unknown[j] != 1: continue
      let (coef, rhs) = reduced(j)
      let (v, c) = coef[0]
      let x = @[rhs[0] / c, rhs[1] / c]
      open[j] = false
      yield Step(kind: Calc, v: v, value: x, eq: j)
      learn(v, x)
      continue
    var s = SparseSystem(trace: true)
    for j in order:
      if open[j] and unknown[j] >= 2:
        let (coef, rhs) = reduced(j)
        discard s.add(coef, rhs, id = j)
    var best = -1
    var group: seq[(int, Rat)]
    for v in s.determinedVars:
      let g = s.support(v)
      if best < 0 or g.len < group.len or (g.len == group.len and v < best): (best, group) = (v, g)
    if best < 0: break        # can't be located
    var st = Step(kind: Collapse, v: best, value: s.value(best))
    for (j, f) in group:
      let (coef, rhs) = reduced(j)
      st.group.add (j, f, coef, rhs)
    yield st
    learn(best, st.value)

proc part1*(d: Data): string = d.locate("SHOVEL")

proc part2*(d: Data): string = d.locate("X")

when isMainModule:
  import std/[unittest, os]

  const sample1 = """
A is at 10606,13707
B is +17,-161 from A
C is -91,+60 from D
E is at 10379,13888
G is +0,-0 from H
SHOVEL is between F and C
F is at 9960,13817
D is between E and B
"""

  test "part 1":
    check $part1(parse(sample1)) == "10185,13797"

  test "worksheet":
    var last: Step
    let d = parse(sample1)
    for st in d.worksheet(d.ids["SHOVEL"]): last = st
    check last.value.coords == "10185,13797" and last.kind == Calc
    # two lines that only work together: subtracting them gives KG = JRK
    let d2 = parse("""
KDQ is between JRK and JNNTK
KDQ is between KG and JNNTK
JRK is at 4,6
""")
    var steps: seq[Step]
    for st in d2.worksheet(d2.ids["KG"]): steps.add st
    check steps.len == 2 and steps[^1].kind == Collapse and steps[^1].value.coords == "4,6"
    check steps[^1].group.len == 2 and d2.locate("KG") == "4,6"
    if fileExists(inputPath(7)):  # and the real thing agrees with the solver
      let d = parse(readInput(7))
      for t in ["SHOVEL", "X"]:
        for st in d.worksheet(d.ids[t]): last = st
        check d.names[last.v] == t and last.value.coords == d.locate(t)
