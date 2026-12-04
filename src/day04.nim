import common

const colorMask = block:
  ## Colors each character allows, one bit per color; '?' allows all six.
  var m: array[char, uint8]
  for i, c in "roygbv": m[c] = 1'u8 shl i
  m['?'] = 0b111111
  m

type Data* = object
  masks*: seq[uint8]    ## every line's color masks back to back, plus 8 bytes of slack
  ends*: seq[int]       ## where each line ends in `masks`

proc parse*(input: string): Data =
  result.masks = newSeq[uint8](input.len + 8)
  var n = 0
  for c in input:
    if c == '\n': result.ends.add n
    elif c != '\r': (result.masks[n] = colorMask[c]; inc n)
  if result.ends.len == 0 or result.ends[^1] < n: result.ends.add n
  result.masks.setLen n + 8

type Masks = ptr UncheckedArray[uint8]

template hasZeroByte(v: uint64): bool =
  ((v - 0x0101010101010101'u64) and not v and 0x8080808080808080'u64) != 0

## Masks of positions i ..< i+8 as 8 byte lanes; positions past `n` read as '?'.
proc load(m: Masks, i, n: int): uint64 {.inline.} =
  copyMem(result.addr, m[i].addr, 8)
  if i + 8 > n: result = result or (not 0'u64 shl (8 * (n - i)))

type Load* = tuple[p, i: int, fits: uint64]

## Find smallest period that fits the color constraints
iterator stepPeriod*(d: Data, a, b: int): Load =
  let m = cast[Masks](d.masks[a].unsafeAddr)
  let n = b - a
  block search:
    for p in 1 .. n:
      block tryPeriod:
        for r in countup(0, p - 1, 8):
          ## Check 8 bytes at a time. 
          ## Initial mask is equivalent to all colors allowed.
          var fits = not 0'u64
          for i in countup(r, n - 1, p):
            fits = fits and m.load(i, n)
            yield (p, i, fits)
            if fits.hasZeroByte: break tryPeriod
        break search

## helper to check if a load rejects the period, only used in vis
func rejects*(l: Load): bool = l.fits.hasZeroByte

proc lastGoodPeriod(d: Data, a, b: int): int =
  for l in d.stepPeriod(a, b): result = l.p

proc part1*(d: Data): int =
  var start = 0
  for e in d.ends:
    result += d.lastGoodPeriod(start, e)
    start = e

proc part2*(d: Data): int =
  d.lastGoodPeriod(0, d.ends[^1])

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
