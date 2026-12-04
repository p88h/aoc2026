import common

type Data* = object
  lines*: seq[string]

proc parse*(input: string): Data =
  Data(lines: input.lines)

func minInstructions*(s: string): int =
  for p in 1 .. s.len:
    block tryPeriod:
      for r in 0 ..< p:
        var color = '?'
        for i in countup(r, s.len - 1, p):
          if s[i] == '?': continue
          if color == '?': color = s[i]
          elif color != s[i]: break tryPeriod
      return p

proc part1*(d: Data): int =
  for line in d.lines: result += minInstructions(line)

proc part2*(d: Data): int =
  minInstructions(d.lines.join)

when isMainModule:
  import std/unittest

  const sample1 = """
rgbrgbrgbr
?rv
o??v???y
??bg?v??
??b?????
???
"""

  test "part 1":
    check $part1(parse(sample1)) == "16"

  const sample2 = """
rro??
?g
?g???
??r?????
??g?
??
yy?v?o
???v
b?g??
?y??v?or
????r?o
??
?????
?r??v?r
"""

  test "part 2":
    check $part2(parse(sample2)) == "16"
