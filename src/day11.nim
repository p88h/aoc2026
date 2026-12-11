import common, std/strutils

type
  Op* = object
    ## acc = sign * acc + c, run only when `acc cmp y` holds (cmp ' ' = always):
    ## `acc = acc + c` translates (sign 1), `acc = c - acc` reflects (sign -1).
    sign*, c*: int
    cmp*: char
    y*: int
  Data* = object
    ops*: seq[Op]

proc parse*(input: string): Data =
  for line in common.lines(input):
    let t = line.splitWhitespace()    # acc = acc + c | acc = c - acc, [if acc cmp y]
    var op =
      if t[2] == "acc": Op(sign: 1, c: parseInt(t[4]), cmp: ' ')
      else: Op(sign: -1, c: parseInt(t[2]), cmp: ' ')
    if t.len > 5:
      op.cmp = t[7][0]
      op.y = parseInt(t[8])
    result.ops.add(op)

func apply*(op: Op, x: int): int =
  let runs =
    case op.cmp
    of '<': x < op.y
    of '>': x > op.y
    else: true
  if runs: op.sign * x + op.c else: x

proc part1*(d: Data): int =
  result = 2026
  for op in d.ops: result = op.apply(result)

type Piece* = tuple[r: Slice[int], n: int]  ## n inputs land on each value of r

## Append a piece to sorted, disjoint pieces, joining it to the last one if
## they touch and have the same count.
proc emit(ps: var seq[Piece], r: Slice[int], n: int) =
  if r.a > r.b or n == 0: return
  if ps.len > 0 and ps[^1].n == n and ps[^1].r.b + 1 == r.a: ps[^1].r.b = r.b
  else: ps.add((r, n))

## Sum two sorted lists of disjoint pieces into `into`, one pass.
proc merge(f, g: seq[Piece], into: var seq[Piece]) =
  var i, j = 0
  var x = low(int)
  while i < f.len or j < g.len:
    # skip to the next covered value if neither list covers x
    let inF = i < f.len and f[i].r.a <= x
    let inG = j < g.len and g[j].r.a <= x
    if not inF and not inG:
      x = min((if i < f.len: f[i].r.a else: high(int)), (if j < g.len: g[j].r.a else: high(int)))
      continue
    # x .. e has constant counts: stop before the next start or after the next end
    var e = high(int)
    if i < f.len: e = min(e, (if inF: f[i].r.b else: f[i].r.a - 1))
    if j < g.len: e = min(e, (if inG: g[j].r.b else: g[j].r.a - 1))
    into.emit(x .. e, (if inF: f[i].n else: 0) + (if inG: g[j].n else: 0))
    x = e + 1
    if inF and f[i].r.b == e: inc(i)
    if inG and g[j].r.b == e: inc(j)

## How many inputs land on each value, op by op. Inputs further than
## Σ|c| + 2026 from zero can't reach 2026 (each op moves a value by at most |c|,
## up to sign), so it starts from that range, each value counted once. Each op
## splits the pieces at its guard: the part it runs on gets translated (same
## order) or reflected (reversed order) and summed into the part it skips.
type Folding* = object
  pieces*: seq[Piece]                 ## the counts so far
  skip*, run*: seq[Piece]             ## the last op: the part it skipped, the part it moved (where it landed)
  next: seq[Piece]

proc initFolding*(d: Data): Folding =
  var bound = 2026
  for op in d.ops: bound += abs(op.c)
  Folding(pieces: @[(-bound .. bound, 1)])

proc step*(f: var Folding, op: Op) =
  f.skip.setLen(0)
  f.run.setLen(0)
  f.next.setLen(0)
  for (r, n) in f.pieces:
    var t = r                               # the part of r the op runs on
    case op.cmp
    of '<':
      f.skip.emit(max(r.a, op.y) .. r.b, n)
      t.b = min(r.b, op.y - 1)
    of '>':
      f.skip.emit(r.a .. min(r.b, op.y), n)
      t.a = max(r.a, op.y + 1)
    else: discard
    if t.a <= t.b: f.run.add(((op.sign * t.a + op.c) .. (op.sign * t.b + op.c), n))
  if op.sign < 0:
    f.run.reverse()
    for p in f.run.mitems: swap(p.r.a, p.r.b)
  merge(f.skip, f.run, f.next)
  swap(f.pieces, f.next)

## The number of inputs that end up at item 2026.
proc part2*(d: Data): int =
  var f = initFolding(d)
  for op in d.ops: f.step(op)
  for p in f.pieces:
    if 2026 in p.r: return p.n

when isMainModule:
  import std/unittest

  const sample1 = """
acc = acc + 48 if acc < 460
acc = 1538 - acc
acc = 2109 - acc if acc > 1055
acc = acc + 513
acc = acc + -8 if acc > 1554
acc = 3937 - acc
acc = 4773 - acc if acc > 2385
acc = acc + 1 if acc > 2380
acc = 4765 - acc if acc < 2382
acc = acc + -1 if acc < 2384
acc = 4769 - acc if acc < 2385
acc = acc + -359
"""

  test "part 1":
    check $part1(parse(sample1)) == "3545"

  test "part 2":
    check $part2(parse(sample1)) == "40"
