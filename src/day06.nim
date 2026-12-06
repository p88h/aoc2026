import common

const
  MaxDeg = 4
  MaxNodes = 2027

type Data* = object
  adj*: seq[array[MaxDeg, int32]]
  deg*: seq[int8]
  n*: int

proc link(d: var Data, a, b: int) =
  d.adj[a][d.deg[a]] = int32(b); inc d.deg[a]
  d.adj[b][d.deg[b]] = int32(a); inc d.deg[b]

proc parse*(input: string): Data =
  result.adj = newSeq[array[MaxDeg, int32]](MaxNodes)
  result.deg = newSeq[int8](MaxNodes)
  for xs in input.intLines(signed = false):
    for k in 1 ..< xs.len: result.link(xs[0], xs[k])
  for k in result.deg:
    if k > 0: inc result.n

iterator neighbors*(d: Data, u: int): int =
  for i in 0 ..< int(d.deg[u]): yield int(d.adj[u][i])

type
  Rule* = tuple[id, x, y: int]
  Layout* = object
    side*: int
    x*, y*: seq[int]

const rules*: seq[Rule] = @[(1, 47, 30), (2, 29, 59), (3, 56, 35)]

func side*(d: Data): int = int(sqrt(float(d.n)) + 0.5)

proc corners*(d: Data): seq[int] =
  for u, k in d.deg:
    if k == 2: result.add u

proc layout*(d: Data, c0, first: int, rows = high(int)): Layout =
  let n = d.deg.len
  result.side = d.side
  result.x = newSeqWith(n, -1)
  result.y = newSeqWith(n, -1)
  var queue = @[c0, first]
  # scan 'horizontally' c0-first to the next corner
  while d.deg[queue[^1]] != 2:
    let (prev, cur) = (queue[^2], queue[^1])
    for v in d.neighbors(cur):
      if v != prev and d.deg[v] <= 3:
        queue.add v
        break
  for i, u in queue:
    result.x[u] = i
    result.y[u] = 0
  var idx = 0
  # BFS which now executes row by row.
  while idx < queue.len:
    let u = queue[idx]
    inc idx
    if result.y[u] + 1 >= rows: continue
    for v in d.neighbors(u):
      if result.y[v] < 0:
        result.y[v] = result.y[u] + 1
        result.x[v] = result.x[u]
        queue.add v

# apply a symmetry transformation to coordinates
func transform(l: Layout, t, x, y: int): (int, int) =
  var (x, y) = (x, y)
  if (t and 1) != 0: x = l.side - 1 - x
  if (t and 2) != 0: y = l.side - 1 - y
  if (t and 4) != 0: swap(x, y)
  (x, y)

# check all symmetries of the layout against the rules
proc fits*(l: Layout, t: int, rules: openArray[Rule]): bool =
  let r0 = rules[0]
  let (x0, y0) = l.transform(t, l.x[r0.id], l.y[r0.id])
  for r in rules[1..^1]:
    let (x, y) = l.transform(t, l.x[r.id], l.y[r.id])
    if x - x0 != r.x - r0.x or y - y0 != r.y - r0.y:
      return false
  true

# lay out once, then find the symmetry that fits the rules
proc orient*(d: Data, rules: openArray[Rule]): Layout =
  let c0 = d.corners[0]
  result = d.layout(c0, int(d.adj[c0][0]))
  for t in 0 ..< 8:
    if result.fits(t, rules):
      for u in 0 ..< result.x.len:
        if result.x[u] >= 0:
          (result.x[u], result.y[u]) = result.transform(t, result.x[u], result.y[u])
      return
  raise newException(ValueError, "no orientation fits the rules")

proc part1*(d: Data): int =
  let c0 = d.corners[0]
  let mid = d.side div 2
  let l = d.layout(c0, int(d.adj[c0][0]), rows = mid + 1)
  # find the middle node in the middle row
  for u in 0 ..< d.deg.len:
    if l.y[u] == mid and l.x[u] == mid: return u

# place a light according to the rules' frame of reference
proc place*(d: Data, l: Layout, rules: openArray[Rule], id: int): (int, int) =
  let r0 = rules[0]
  let u0 = r0.id
  let u = id
  (r0.x - l.x[u0] + l.x[u], r0.y - l.y[u0] + l.y[u])

proc part2*(d: Data): string =
  let (r, c) = d.place(d.orient(rules), rules, 2026)
  $r & "," & $c

when isMainModule:
  import std/unittest

  const sample1 = """
7-8
6-9,8
1-4,6
5-7,6,2
9-2,4
3-1
8-3
"""

  test "part 1":
    check $part1(parse(sample1)) == "6"

  # @part2 – `nimble part2 6` adds the part 2 test here
