import common

const pattern = "roygbv"

## pre-computed color-color distance table
const dist = block:
  var t: array['a'..'z', array['a'..'z', int8]]
  for i, a in pattern:
    for d in countdown(pattern.len, 1):
      t[a][pattern[(i + d) mod pattern.len]] = int8(d)
  t

type Data* = object
  program: string

proc parse*(input: string): Data =
  Data(program: input.strip)

proc travel(program: string): int =
  var prev = pattern[0]
  for c in program:
    result += dist[prev][c]
    prev = c

proc part1*(d: Data): int = d.program.travel

proc part2*(d: Data): int =
  var changes = ""
  for i in countdown(pattern.len, 1):
    if pattern[i mod pattern.len] in d.program: changes.add pattern[i mod pattern.len]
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
