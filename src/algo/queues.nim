## Priority queues and scratch structures tuned for searches:
## * `BucketQueue` – Dial's queue for small non-negative integer priorities
##   (distances): an array of buckets scanned upwards, O(1) push and amortised
##   O(1) pop. The default for Dijkstra/A* here – grid costs are small ints.
## * `PrioQueue` – a binary heap keyed by int, for huge or sparse priorities.
## * `Stamps` – a visited set over 0 ..< n cleared in O(1) by bumping a
##   generation counter, for searches repeated many times.

type
  BucketQueue*[T] = object
    buckets: seq[seq[T]]
    cur: int             ## lowest bucket that may be non-empty
    count: int

  PrioQueue*[T] = object
    prio: seq[int]
    items: seq[T]

  Stamps* = object
    stamp: seq[uint32]
    gen: uint32

func len*[T](q: BucketQueue[T]): int {.inline.} = q.count

proc push*[T](q: var BucketQueue[T], prio: int, x: T) {.inline.} =
  ## Adds `x` with priority `prio` (not below the last popped one).
  ## Priorities must not be below the last popped one (true for Dijkstra with
  ## non-negative weights and A* with a consistent heuristic).
  assert prio >= q.cur, "BucketQueue priorities must be monotone"
  if prio >= q.buckets.len: q.buckets.setLen(max(prio + 1, q.buckets.len * 2))
  q.buckets[prio].add x
  inc q.count

proc pop*[T](q: var BucketQueue[T]): tuple[prio: int, item: T] {.inline.} =
  ## Smallest priority first (LIFO among equals).
  while q.buckets[q.cur].len == 0: inc q.cur
  dec q.count
  (q.cur, q.buckets[q.cur].pop)

func len*[T](q: PrioQueue[T]): int {.inline.} = q.prio.len

proc push*[T](q: var PrioQueue[T], prio: int, x: T) =
  ## Adds `x` with priority `prio` (smallest pops first).
  var i = q.prio.len
  q.prio.add prio
  q.items.add x
  while i > 0:
    let p = (i - 1) shr 1
    if q.prio[p] <= prio: break
    q.prio[i] = q.prio[p]
    q.items[i] = move q.items[p]
    i = p
  q.prio[i] = prio
  q.items[i] = x

proc pop*[T](q: var PrioQueue[T]): tuple[prio: int, item: T] =
  ## Smallest priority first.
  result = (q.prio[0], move q.items[0])
  let lastP = q.prio.pop
  var lastX = q.items.pop
  let n = q.prio.len
  if n == 0: return
  var i = 0
  while true:
    var c = 2 * i + 1
    if c >= n: break
    if c + 1 < n and q.prio[c + 1] < q.prio[c]: inc c
    if q.prio[c] >= lastP: break
    q.prio[i] = q.prio[c]
    q.items[i] = move q.items[c]
    i = c
  q.prio[i] = lastP
  q.items[i] = move lastX

func initStamps*(n: int): Stamps =
  ## An empty set over 0 ..< n.
  Stamps(stamp: newSeq[uint32](n), gen: 1)

proc clear*(s: var Stamps) {.inline.} =
  ## Forgets everything in O(1).
  inc s.gen
  if s.gen == 0:  # wrapped around after 4 billion clears: really reset once
    for x in s.stamp.mitems: x = 0
    s.gen = 1

func contains*(s: Stamps, i: int): bool {.inline.} = s.stamp[i] == s.gen
proc incl*(s: var Stamps, i: int) {.inline.} = s.stamp[i] = s.gen

proc testAndIncl*(s: var Stamps, i: int): bool {.inline.} =
  ## True if `i` was already in; adds it either way.
  result = s.stamp[i] == s.gen
  s.stamp[i] = s.gen

when isMainModule:
  import std/[unittest, random, algorithm]
  test "bucket queue":
    var q: BucketQueue[string]
    q.push(3, "c"); q.push(1, "a"); q.push(7, "d"); q.push(1, "b")
    var got: seq[int]
    while q.len > 0: got.add q.pop.prio
    check got == @[1, 1, 3, 7]
  test "heap":
    var r = initRand(1)
    var q: PrioQueue[int]
    var xs: seq[int]
    for i in 0 ..< 1000:
      let p = r.rand(1_000_000_000)
      xs.add p
      q.push(p, -p)
    xs.sort
    for x in xs:
      let (p, item) = q.pop
      check p == x and item == -x
  test "stamps":
    var s = initStamps(10)
    check not s.testAndIncl(3) and s.testAndIncl(3) and 3 in s
    s.clear
    check 3 notin s
