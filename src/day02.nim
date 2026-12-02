import common

const pattern* = "roygbv"

## pre-computed color-color distance table
const dist = block:
  var t: array['a'..'z', array['a'..'z', int8]]
  for i, a in pattern:
    for d in countdown(pattern.len, 1):
      t[a][pattern[(i + d) mod pattern.len]] = int8(d)
  t

type Data* = object
  program*: string

proc parse*(input: string): Data =
  Data(program: input.strip)

## execute the program, yield distances traveled
iterator hops*(program: string): int =
  var prev = pattern[0]
  for c in program:
    yield dist[prev][c]
    prev = c

proc travel(program: string): int =
  for h in hops(program): result += h

proc part1*(d: Data): int = d.program.travel

## The colours of the program, in reverse order to maximise distance
proc changes*(d: Data): string =
  for i in countdown(pattern.len, 1):
    if pattern[i mod pattern.len] in d.program: result.add pattern[i mod pattern.len]

proc part2*(d: Data): int =
  let changes = d.changes
  pattern.len * (d.program.len - changes.len) + changes.travel

when isMainModule:
  import std/unittest

  test "part 1":
    check part1(parse("obbvb")) == 16
    check part1(parse("roygbv")) == 11
    check part1(parse("vbgyor")) == 30
    check part1(parse("vvvvvv")) == 35

  test "part 2":
    check part2(parse("rybryb")) == 32
    check part2(parse("vrvbvg")) == 33
    check part2(parse("groovyyoyo")) == 55
    check part2(parse("roygbvroygbvroygbv")) == 103
