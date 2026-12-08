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

## recursively step back to find the letter at position p
func letter*(seed: string, p: int): char =
  ## Before step n; b = |seed| + n(n-1)/2 letters, 
  ## step n appends letter 2n-2-k as letter b+k: 
  var p = p
  while p >= seed.len:
    let x = p - seed.len
    var n = int((1 + sqrt(1 + 8 * x.float)) / 2)
    # adjust n to find the exact step that wrote letter p
    while n * (n - 1) div 2 > x: dec n
    while n * (n + 1) div 2 <= x: inc n
    p = 2 * n - 2 - (x - n * (n - 1) div 2)
  seed[p]

proc password(d: Data, shift = 0): string =
  let start = d.start - 1 + shift
  for p in start ..< start + d.length: result.add d.seed.letter(p)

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
        break
    check $part2(parse(sample1)) == "edebcaac"
