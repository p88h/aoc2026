import common

type Data* = object
  seed*: string
  start*, length*: int        ## the password: `length` letters from the `start`th (1-based)

proc parse*(input: string): Data =
  let l = input.lines
  Data(seed: l[0].split(": ")[1], start: l[1].ints[0], length: l[2].ints[0])

## brute-force extension (not actually used, just for testing)
iterator extend*(seed: string): tuple[n: int, s: string] =
  var s = seed
  for n in 1 .. int.high:
    for i in countdown(2 * n - 2, n - 1): s.add s[i]
    yield (n, s)

func wrote*(seed: string, p: int): tuple[n, k: int] =
  ## Which step wrote letter `p` (past the seed), as its `k`th letter. Before
  ## step n the string has |seed| + n(n-1)/2 letters; step n then appends
  ## letter 2n-2-k as its kth.
  let x = p - seed.len
  var n = int((1 + sqrt(1 + 8 * x.float)) / 2)
  # adjust n to find the exact step that wrote letter p
  while n * (n - 1) div 2 > x: dec n
  while n * (n + 1) div 2 <= x: inc n
  (n, x - n * (n - 1) div 2)

## recursively step back to find the letter at position p
func letter*(seed: string, p: int): char =
  var p = p
  while p >= seed.len:
    let (n, k) = seed.wrote(p)
    p = 2 * n - 2 - k
  seed[p]

type Hop* = object
  n*, k*: int                 ## the password was written by step n, from its kth letter on...
  start*: int                 ## ...as a reversed copy of the letters from here on
  reversed*: bool             ## those, compared to the password

iterator hops*(seed: string, start, length: int): Hop =
  ## Follows the whole password back while one step wrote all of it: each hop
  ## lands about √(2p) in, reversed again – until it straddles two steps.
  var h = Hop(start: start)
  while h.start >= seed.len:
    let (n, k) = seed.wrote(h.start)
    if k + length > n: break
    h = Hop(n: n, k: k, start: 2 * n - 2 - (k + length - 1), reversed: not h.reversed)
    yield h

proc read*(seed: string, start, length: int): string =
  ## The `length` letters from `start` (0-based): hop back, build the string
  ## (just) that far and read them there.
  var h = Hop(start: start)
  for x in seed.hops(start, length): h = x
  for (_, s) in seed.extend:
    if s.len >= h.start + length:
      result = s[h.start ..< h.start + length]
      break
  if h.reversed: result.reverse

proc password(d: Data, shift = 0): string = d.seed.read(d.start - 1 + shift, d.length)

proc part1*(d: Data): string = d.password
proc part2*(d: Data): string = d.password(100000000000000)

when isMainModule:
  import std/unittest

  const sample1 = """
Seed: abcde
Password start: 60
Password length: 8
"""

  test "part 1":
    check $part1(parse(sample1)) == "dceacbed"

  test "part 2":
    for (n, s) in extend("abcde"):  # the shortcut agrees with the real thing
      if n == 100:
        check toSeq(0 ..< s.len).allIt("abcde".letter(it) == s[it])
        for n in [1, 8, 30]:
          check toSeq(0 .. s.len - n).allIt("abcde".read(it, n) == s[it ..< it + n])
        break
    check $part2(parse(sample1)) == "edebcaac"
