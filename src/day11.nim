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

## Append `r` to sorted, disjoint ranges, joining it to the last one if they touch.
proc join(rs: var seq[Slice[int]], r: Slice[int]) =
  if r.a > r.b: return
  if rs.len > 0 and rs[^1].b + 1 == r.a: rs[^1].b = r.b
  else: rs.add(r)

## The ranges `rs` clipped to `lo..hi`, appended to `into`.
proc keep(rs: seq[Slice[int]], lo, hi: int, into: var seq[Slice[int]]) =
  for r in rs: into.join(max(r.a, lo) .. min(r.b, hi))

## The inputs that `op` (run unconditionally) sends into `rs`, clipped to
## `lo..hi`, appended to `into`. Translating keeps the order, reflecting reverses it.
proc undo(op: Op, rs: seq[Slice[int]], lo, hi: int, into: var seq[Slice[int]]) =
  if op.sign == 1:
    for r in rs: into.join(max(r.a - op.c, lo) .. min(r.b - op.c, hi))
  else:
    for i in countdown(rs.high, 0):
      into.join(max(op.c - rs[i].b, lo) .. min(op.c - rs[i].a, hi))

## All inputs that the program sends to `target`, as sorted disjoint ranges.
## Undoing a conditional op splits at the guard: 
## inputs where it ran are on one side of Y, the rest on the other,
## so the next set is just the two parts in order.
proc preimages*(d: Data, target: int): seq[Slice[int]] =
  result = @[target .. target]
  var next: seq[Slice[int]]
  for i in countdown(d.ops.high, 0):
    let op = d.ops[i]
    next.setLen(0)
    case op.cmp
    of '<':
      op.undo(result, low(int), op.y - 1, next)
      result.keep(op.y, high(int), next)
    of '>':
      result.keep(low(int), op.y, next)
      op.undo(result, op.y + 1, high(int), next)
    else:
      op.undo(result, low(int), high(int), next)
    swap(result, next)

proc part2*(d: Data): int =
  for r in d.preimages(2026): result += r.b - r.a + 1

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
