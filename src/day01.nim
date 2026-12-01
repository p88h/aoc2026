import common

type Data* = object
  nums*: seq[int]

proc parse*(input: string): Data =
  Data(nums: input.ints)

proc byFrequency*(d: Data): seq[(int, int)] =
  d.nums.toCountTable.pairs.toSeq.sortedByIt(-it[1])

proc part1*(d: Data): int =
  result = 1
  for (n, _) in d.byFrequency[0 ..< 3]: result *= n

proc part2*(d: Data): int =
  result = 1
  for (n, _) in d.byFrequency[^3 .. ^1]: result *= n

when isMainModule:
  import std/unittest

  const sample1 = """
57
57
55
57
76
78
57
45
43
78
43
76
43
78
57
45
57
76
43
43
76
"""

  test "part 1":
    check $part1(parse(sample1)) == "186276"

  # @part2 – `nimble part2 1` adds the part 2 test here
