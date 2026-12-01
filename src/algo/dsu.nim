## Disjoint-set union (union-find) over 0 ..< n: union by size, path halving –
## effectively O(1) per operation. `sets` counts the components as you go.

import std/algorithm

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


when isMainModule:
  import std/unittest
  test "dsu":
    var d = initDSU(6)
    check d.union(0, 1) and d.union(1, 2) and not d.union(0, 2)
    check d.union(3, 4)
    check d.sets == 3 and d.same(0, 2) and not d.same(2, 3) and d.setSize(1) == 3
    check d.groups == @[@[0, 1, 2], @[3, 4], @[5]]
    check d.sizes == @[3, 2, 1]
