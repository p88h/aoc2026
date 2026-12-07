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
iterator resolve*(d: Data, eqs: seq[int]): tuple[eq: int, known: seq[(int, seq[Rat])]] =
  var s: SparseSystem
  for i in eqs:
    let e = d.eqs[i]
    let fresh = s.add(e.coef, [e.rhs.x, e.rhs.y])
    if fresh.len > 0: yield (i, fresh.mapIt((it, s.value(it))))

proc locate*(d: Data, target: string): string =
  let t = d.ids[target]
  for (_, known) in d.resolve(d.plan(t)):
    for (v, p) in known:
      if v == t: return p.mapIt(if it.den == 1: $it.num else: $it.toFloat).join(",")
  raise newException(ValueError, target & " cannot be located")

proc part1*(d: Data): string = d.locate("SHOVEL")

proc part2*(d: Data): string = d.locate("X")

when isMainModule:
  import std/unittest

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
