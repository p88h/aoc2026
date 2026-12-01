import common

type Data* = object
  counts*: array[1000, int]  ## crates per ID
  maxCount*: int

proc parse*(input: string): Data =
  var n = -1
  for i in 0 .. input.len:
    if i < input.len and input[i] in Digits:
      n = max(n, 0) * 10 + ord(input[i]) - ord('0')
    elif n >= 0:
      inc result.counts[n]
      result.maxCount = max(result.maxCount, result.counts[n])
      n = -1

proc pick*(d: Data, start, step: int, k = 3): seq[int] =
  ## The first `k` IDs going through crate counts from `start` by `step`.
  var c = start
  while result.len < k and c in 1 .. d.maxCount:
    for id, n in d.counts:
      if n == c and result.len < k: result.add id
    c += step

proc part1*(d: Data): int = prod(d.pick(d.maxCount, -1))

proc part2*(d: Data): int = prod(d.pick(1, 1))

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

  test "part 2":
    check $part2(parse(sample1)) == "193050"
