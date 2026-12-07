## Disjoint-set union (union-find) over 0 ..< n: union by size, path halving –
## effectively O(1) per operation. `sets` counts the components as you go.
## `WeightedDSU[T]` also keeps every element's offset from its set's root
## (`T` with `+`, `-`, zero as default): sets of things known relative to each
## other, e.g. points linked by fixed distances.

import std/[algorithm, options]

type DSU* = object
  parent: seq[int32]
  size: seq[int32]
  sets*: int            ## number of disjoint sets

func initDSU*(n: int): DSU =
  ## `n` singleton sets 0 ..< n.
  result = DSU(parent: newSeq[int32](n), size: newSeq[int32](n), sets: n)
  for i in 0 ..< n: (result.parent[i] = i.int32; result.size[i] = 1)

func len*(d: DSU): int = d.parent.len

proc find*(d: var DSU, x: int): int {.inline.} =
  ## Representative of `x`'s set (with path compression).
  var x = x
  while d.parent[x] != x:
    d.parent[x] = d.parent[d.parent[x]]  # path halving
    x = d.parent[x]
  x

proc union*(d: var DSU, a, b: int): bool {.discardable.} =
  ## Merges the sets of a and b; false if they were already one.
  var (a, b) = (d.find(a), d.find(b))
  if a == b: return false
  if d.size[a] < d.size[b]: swap(a, b)
  d.parent[b] = a.int32
  d.size[a] += d.size[b]
  dec d.sets
  true

proc same*(d: var DSU, a, b: int): bool {.inline.} =
  ## Whether `a` and `b` are in one set.
  d.find(a) == d.find(b)

proc setSize*(d: var DSU, x: int): int = d.size[d.find(x)].int
  ## Size of the set containing x.

proc groups*(d: var DSU): seq[seq[int]] =
  ## The sets, each in increasing order; sets ordered by their smallest member.
  var slot = newSeq[int](d.len)
  for i in 0 ..< d.len: slot[i] = -1
  for i in 0 ..< d.len:
    let r = d.find(i)
    if slot[r] < 0: (slot[r] = result.len; result.add @[])
    result[slot[r]].add i

proc sizes*(d: var DSU): seq[int] =
  ## Sizes of all sets, largest first.
  for i in 0 ..< d.len:
    if d.find(i) == i: result.add d.size[i].int
  result.sort(proc(a, b: int): int = b - a)


type WeightedDSU*[T] = object
  parent: seq[int32]
  size: seq[int32]
  off: seq[T]           # value(x) - value(parent[x])
  sets*: int

func initWeightedDSU*[T](n: int): WeightedDSU[T] =
  ## `n` singleton sets 0 ..< n.
  result = WeightedDSU[T](parent: newSeq[int32](n), size: newSeq[int32](n), off: newSeq[T](n), sets: n)
  for i in 0 ..< n: (result.parent[i] = i.int32; result.size[i] = 1)

proc find*[T](d: var WeightedDSU[T], x: int): (int, T) {.inline.} =
  ## Representative of `x`'s set, and value(x) - value(representative).
  var x = x
  while d.parent[x] != x:
    let p = d.parent[x]
    d.off[x] = d.off[x] + d.off[p]      # path halving: now relative to the grandparent
    d.parent[x] = d.parent[p]
    result[1] = result[1] + d.off[x]
    x = d.parent[x]
  result[0] = x

proc union*[T](d: var WeightedDSU[T], a, b: int, delta: T): bool {.discardable.} =
  ## Records value(a) - value(b) = delta, merging their sets; false if they
  ## were already one (then nothing changes).
  let (ra, oa) = d.find(a)
  let (rb, ob) = d.find(b)
  if ra == rb: return false
  if d.size[ra] < d.size[rb]:
    d.parent[ra] = rb.int32
    d.off[ra] = delta - oa + ob
    d.size[rb] += d.size[ra]
  else:
    d.parent[rb] = ra.int32
    d.off[rb] = oa - ob - delta
    d.size[ra] += d.size[rb]
  dec d.sets
  true

proc diff*[T](d: var WeightedDSU[T], a, b: int): Option[T] =
  ## value(a) - value(b), if they are in one set.
  let (ra, oa) = d.find(a)
  let (rb, ob) = d.find(b)
  if ra == rb: some(oa - ob) else: none(T)

when isMainModule:
  import std/unittest
  test "dsu":
    var d = initDSU(6)
    check d.union(0, 1) and d.union(1, 2) and not d.union(0, 2)
    check d.union(3, 4)
    check d.sets == 3 and d.same(0, 2) and not d.same(2, 3) and d.setSize(1) == 3
    check d.groups == @[@[0, 1, 2], @[3, 4], @[5]]
    check d.sizes == @[3, 2, 1]

  test "weighted dsu":
    var d = initWeightedDSU[int](5)
    check d.union(1, 0, 3) and d.union(2, 1, -5) and d.union(4, 3, 7)  # 1 = 0+3, 2 = 1-5, 4 = 3+7
    check not d.union(2, 0, 100)
    check d.diff(2, 0) == some(-2) and d.diff(0, 2) == some(2) and d.diff(4, 3) == some(7)
    check d.diff(0, 3).isNone and d.sets == 2
    check d.union(3, 2, 1) and d.diff(4, 0) == some(6)  # 3 = 2+1 = 0-1, 4 = 0+6
