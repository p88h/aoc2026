## Dense bit sets over 0 ..< n backed by 64-bit words: set algebra a word at a
## time and popcounts make them the fast choice for adjacency matrices, visited
## sets and clique search. (For ≤ 64 elements a plain `int`/`uint64` mask with
## `std/bitops` is faster still.)

import std/bitops

type Bits* = object
  words*: seq[uint64]

func initBits*(n: int): Bits =
  ## An empty set for 0 ..< n.
  Bits(words: newSeq[uint64]((n + 63) shr 6))

func cap*(b: Bits): int = b.words.len * 64
  ## How many elements fit.

func contains*(b: Bits, i: int): bool {.inline.} = ((b.words[i shr 6] shr (i and 63)) and 1) != 0
proc incl*(b: var Bits, i: int) {.inline.} = b.words[i shr 6] = b.words[i shr 6] or (1'u64 shl (i and 63))
proc excl*(b: var Bits, i: int) {.inline.} = b.words[i shr 6] = b.words[i shr 6] and not (1'u64 shl (i and 63))

proc testAndIncl*(b: var Bits, i: int): bool {.inline.} =
  ## True if `i` was already there; adds it either way (visited-set idiom).
  result = i in b
  b.incl i

func card*(b: Bits): int =
  ## Number of members.
  for w in b.words: result += popCount(w)

func isEmpty*(b: Bits): bool =
  for w in b.words:
    if w != 0: return false
  true

func `*`*(a, b: Bits): Bits =
  ## Intersection.
  result.words = newSeq[uint64](a.words.len)
  for i in 0 ..< a.words.len: result.words[i] = a.words[i] and b.words[i]

func `+`*(a, b: Bits): Bits =
  ## Union.
  result.words = newSeq[uint64](a.words.len)
  for i in 0 ..< a.words.len: result.words[i] = a.words[i] or b.words[i]

func `-`*(a, b: Bits): Bits =
  ## Difference.
  result.words = newSeq[uint64](a.words.len)
  for i in 0 ..< a.words.len: result.words[i] = a.words[i] and not b.words[i]

func intersects*(a, b: Bits): bool =
  ## Whether the sets share a member.
  for i in 0 ..< a.words.len:
    if (a.words[i] and b.words[i]) != 0: return true
  false

func cardAnd*(a, b: Bits): int =
  ## |a ∩ b| without building it.
  for i in 0 ..< a.words.len: result += popCount(a.words[i] and b.words[i])

func first*(b: Bits): int =
  ## Smallest element, or -1.
  for i, w in b.words:
    if w != 0: return i * 64 + countTrailingZeroBits(w)
  -1

iterator items*(b: Bits): int =
  ## Members in increasing order.
  for i, w in b.words:
    var w = w
    while w != 0:
      yield i * 64 + countTrailingZeroBits(w)
      w = w and (w - 1)

func `$`*(b: Bits): string =
  result = "{"
  for i in b:
    if result.len > 1: result.add ", "
    result.add $i
  result.add "}"

when isMainModule:
  import std/[unittest, sequtils]
  test "bits":
    var a = initBits(130)
    for i in [0, 5, 64, 129]: a.incl i
    var b = initBits(130)
    for i in [5, 64, 100]: b.incl i
    check a.card == 4 and 129 in a and 128 notin a
    check toSeq((a * b).items) == @[5, 64]
    check toSeq((a - b).items) == @[0, 129]
    check (a + b).card == 5 and a.cardAnd(b) == 2 and a.first == 0
    check not a.testAndIncl(7) and a.testAndIncl(7)
    a.excl 0
    check a.first == 5 and $b == "{5, 64, 100}"
