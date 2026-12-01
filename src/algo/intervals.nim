## Integer intervals as Nim's inclusive slices (`3 .. 7`): merging, total
## length, intersection, subtraction, and piecewise remapping of whole ranges
## (the "seeds through almanac maps" pattern) – work on ranges, never expand
## them into elements. An empty slice has b < a.

import std/algorithm

func isEmpty*(s: Slice[int]): bool {.inline.} =
  ## Whether the slice covers nothing (b < a).
  s.b < s.a

func size*(s: Slice[int]): int {.inline.} = max(0, s.b - s.a + 1)
  ## Number of integers in `s` (0 if empty).

func overlaps*(a, b: Slice[int]): bool {.inline.} =
  ## Whether the slices share an integer.
  a.a <= b.b and b.a <= a.b

func `*`*(a, b: Slice[int]): Slice[int] {.inline.} =
  ## Intersection (possibly empty).
  max(a.a, b.a) .. min(a.b, b.b)

func merge*(xs: openArray[Slice[int]], touching = true): seq[Slice[int]] =
  ## Sorted, disjoint union of the slices. With `touching`, adjacent ones
  ## (1..3, 4..6) are joined too.
  var s = @xs
  s.sort(proc(x, y: Slice[int]): int = cmp(x.a, y.a))
  let gap = if touching: 1 else: 0
  for x in s:
    if x.isEmpty: continue
    if result.len > 0 and x.a <= result[^1].b + gap: result[^1].b = max(result[^1].b, x.b)
    else: result.add x

func total*(xs: openArray[Slice[int]]): int =
  ## Integers covered by the union of the slices.
  for x in merge(xs): result += x.size

func `-`*(a, b: Slice[int]): seq[Slice[int]] =
  ## a without b: zero, one or two slices.
  if not a.overlaps(b): return @[a]
  if a.a < b.a: result.add a.a .. b.a - 1
  if b.b < a.b: result.add b.b + 1 .. a.b

func `-`*(xs: openArray[Slice[int]], b: Slice[int]): seq[Slice[int]] =
  ## Every slice without `b`.
  for a in xs: result.add a - b

func covers*(xs: openArray[Slice[int]], v: int): bool =
  ## Whether `v` lies in any of the slices (sorted & merged: use binary search
  ## instead for many queries – see `indexOf`).
  for x in xs:
    if v in x: return true
  false

func indexOf*(merged: openArray[Slice[int]], v: int): int =
  ## Index of the slice containing `v` in a sorted, disjoint list, or -1.
  var (lo, hi) = (0, merged.len - 1)
  while lo <= hi:
    let m = (lo + hi) div 2
    if v < merged[m].a: hi = m - 1
    elif v > merged[m].b: lo = m + 1
    else: return m
  -1

type Shift* = tuple[src: Slice[int], delta: int]
  ## A piecewise map rule: integers in `src` move by `delta`.

func remap*(xs: openArray[Slice[int]], rules: openArray[Shift]): seq[Slice[int]] =
  ## Sends every range through a piecewise-linear map: parts covered by a rule
  ## are shifted, the rest pass unchanged. Rules must not overlap.
  var todo = @xs
  while todo.len > 0:
    let x = todo.pop
    var hit = false
    for (src, delta) in rules:
      let i = x * src
      if not i.isEmpty:
        result.add i.a + delta .. i.b + delta
        todo.add x - src
        hit = true
        break
    if not hit: result.add x

when isMainModule:
  import std/unittest
  test "intervals":
    check merge([5 .. 8, 1 .. 3, 2 .. 4, 10 .. 12, 9 .. 9]) == @[1 .. 12]
    check merge([5 .. 8, 1 .. 3, 10 .. 12], touching = false) == @[1 .. 3, 5 .. 8, 10 .. 12]
    check total([3 .. 5, 10 .. 14, 16 .. 20, 12 .. 18]) == 3 + 11
    check (1 .. 10) - (4 .. 6) == @[1 .. 3, 7 .. 10]
    check (1 .. 10) - (0 .. 20) == newSeq[Slice[int]]()
    check ((3 .. 9) * (5 .. 20)) == 5 .. 9 and ((1 .. 2) * (5 .. 6)).isEmpty
    check indexOf([1 .. 3, 5 .. 8, 10 .. 12], 7) == 1 and indexOf([1 .. 3, 5 .. 8], 4) == -1
  test "remap":
    # 2023 day 5 sample, seed-to-soil: 98..99 -> 50, 50..97 -> 52
    let rules: seq[Shift] = @[(98 .. 99, -48), (50 .. 97, 2)]
    check merge(remap([79 .. 92, 55 .. 67], rules)) == @[57 .. 69, 81 .. 94]
    check merge(remap([96 .. 100], rules)) == @[50 .. 51, 98 .. 100]
