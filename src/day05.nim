import common
import std/strutils

type
  OpKind* = enum opAppend, opMul, opDiv, opReplace, opOct, opBksp
  Op* = object
    case kind*: OpKind
    of opAppend, opMul, opDiv:
      arg*: int
    of opReplace:
      a*, b*: int
    of opOct, opBksp: discard
  Data* = object
    ops*: seq[Op]
    frontier*: seq[int]
    seen*: seq[bool]

const Limit = 10 ^ 4  

func digit(c: char): int = ord(c) - ord('0')

proc parseOp(s: string): Op =
  if s == "oct": Op(kind: opOct)
  elif s == "bksp": Op(kind: opBksp)
  elif s[0] == '*': Op(kind: opMul, arg: digit(s[1]))
  elif s[0] == '/': Op(kind: opDiv, arg: digit(s[1]))
  elif s.len == 4: Op(kind: opReplace, a: digit(s[0]), b: digit(s[3]))  # "A->B"
  else: Op(kind: opAppend, arg: digit(s[0]))

proc parse*(input: string): Data =
  var i = 0
  while true:
    let a = input.find('[', i)
    if a < 0: break
    let b = input.find(']', a)
    result.ops.add(parseOp(input[a + 1 ..< b]))
    i = b + 1
  result.frontier = @[0]
  result.seen = newSeq[bool](Limit)
  result.seen[0] = true

proc toOct(v: int): int =
  var v = v
  var m = 1
  while v > 0:
    result += (v and 7) * m
    v = v shr 3
    m *= 10

proc replaceDigit(v, a, b: int): int =
  if v == 0: return (if a == 0: b else: 0)
  var v = v
  var m = 1
  while v > 0:
    let d = v mod 10
    result += (if d == a: b else: d) * m
    v = v div 10
    m *= 10

proc apply*(op: Op, v: int): int =
  case op.kind
  of opAppend: v * 10 + op.arg  # 0 is replaced by the digit, which this does too
  of opMul: v * op.arg
  of opDiv: v div op.arg
  of opReplace: replaceDigit(v, op.a, op.b)
  of opOct: toOct(v)
  of opBksp: v div 10

proc sum(s: Data): int =
  for v, ok in s.seen:
    if ok: result += v

proc press*(s: var Data, op: Op, next: var seq[int]) =
  ## Presses one button on every number of the frontier; numbers not seen
  ## before are marked and added to `next`.
  for v in s.frontier:
    let w = op.apply(v)
    if w < Limit and not s.seen[w]:
      s.seen[w] = true
      next.add w

proc step*(s: var Data) =
  ## One more press of each button from the current frontier.
  var next: seq[int]
  for op in s.ops: s.press(op, next)
  s.frontier = next

proc part1*(s: var Data): int =
  for _ in 1 .. 3: s.step()
  s.sum

proc part2*(s: var Data): int =
  while s.frontier.len > 0: s.step()
  s.sum

when isMainModule:
  import std/unittest

  const sample = "[9] [*9] [/2] [1->9] [oct] [bksp]"

  test "parse":
    let d = parse(sample)
    check d.ops.len == 6
    check d.ops[0].apply(0) == 9 and d.ops[0].apply(12) == 129
    check d.ops[1].apply(123) == 1107
    check d.ops[2].apply(118) == 59
    check d.ops[3].apply(101) == 909
    check d.ops[4].apply(123) == 173 and d.ops[4].apply(173) == 255
    check d.ops[5].apply(26) == 2 and d.ops[5].apply(2) == 0

  test "part 1":
    var d = parse(sample)
    check $part1(d) == "4268"

  test "part 2":
    var d = parse(sample)
    check $part2(d) == "35332647"
