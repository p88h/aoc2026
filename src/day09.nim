import common, par, std/bitops

const
  Shapes* = "|-F7LJ"          ## bit i of a candidate set: Shapes[i]
  Any* = 0b111111'u8          ## a damaged trace: could be anything
  Wall* = 0'u8                ## an obstruction
  Cost = [2, 3, 5, 7, 11, 13]

## The directions a shape connects to as bits (up, right, down, left).
func ends*(shape: int): int =
  [0b0101, 0b1010, 0b0110, 0b1100, 0b0011, 0b1001][shape]

type Data* = object
  board*: Grid[uint8]         ## the candidate shapes of every tile
  given*: Grid[bool]          ## tiles that weren't damaged
  deduced*: bool              ## `board` is already as far as `deduce` gets (part 1 leaves it so)

proc parse*(input: string): Data =
  let g = parseGrid(input)
  result.board = newGrid[uint8](g.w, g.h)
  result.given = newGrid[bool](g.w, g.h)
  for p, c in g:
    result.board[p] = if c == '.': Any elif c == '#': Wall else: 1'u8 shl Shapes.find(c)
    result.given[p] = c != '.'

## The shape, if exactly one is possible; -1 otherwise.
func single*(m: uint8): int =
  if m != 0 and (m and (m - 1)) == 0: countTrailingZeroBits(m) else: -1

## shapes allowed by a neighbour in a given direction, used to precompute `Allow`
func allows(k: int, m: uint8): uint8 =
  var towards, away = false
  for s in 0 ..< 6:
    if (m and (1'u8 shl s)) != 0:
      if (ends(s) and (1 shl ((k + 2) mod 4))) != 0: towards = true
      else: away = true
  if m == Wall: away = true
  for s in 0 ..< 6:
    if (if (ends(s) and (1 shl k)) != 0: towards else: away): result = result or (1'u8 shl s)

const Allow = block:
  var t: array[4, array[64, uint8]]
  for k in 0 ..< 4:
    for m in 0 ..< 64: t[k][m] = allows(k, m.uint8)
  t

proc narrowed(b: Grid[uint8], p: Pos): uint8 =
  result = b[p]
  for k, dir in Dirs4: result = result and Allow[k][b.get(p + dir, Wall)]

## The main deduction loop: repeatedly narrows tiles and propagates changes to neighbours.
iterator deduce*(d: var Data, seed = 0 .. int.high, bound = 0 .. int.high): tuple[p: Pos, was, now: uint8] =
  var queue: Deque[Pos]
  var queued = newGrid[bool](d.board.w, d.board.h)
  for y in max(seed.a, 0) .. min(seed.b, d.board.h - 1):
    for x in 0 ..< d.board.w:
      let p = (x, y)
      if not d.given[p]: (queue.addLast p; queued[p] = true)
  while queue.len > 0:
    let p = queue.popFirst
    queued[p] = false
    let was = d.board[p]
    let now = d.board.narrowed(p)
    if now == was: continue
    d.board[p] = now
    yield (p, was, now)
    for dir in Dirs4:
      let q = p + dir
      if q in d.board and q.y in bound and not d.given[q] and not queued[q]: (queue.addLast q; queued[q] = true)

const
  Strips {.intdefine.} = 5    # threads
  Padding {.intdefine.} = 2   # rows between strips

type
  Change* = tuple[p: Pos, was, now: uint8]
  Lanes* = seq[seq[Change]]   ## changes made side by side, each lane in order
  Split = object
    d: ptr Data
    strips: seq[Slice[int]]
    log: ptr Lanes

## Split the board into strips with padding between them.
func split*(h: int): tuple[strips, bands: seq[Slice[int]]] =
  if h < 10 * Strips: return
  let inner = h - (Strips - 1) * Padding
  var y = 0
  for i in 0 ..< Strips:
    let len = inner * (i + 1) div Strips - inner * i div Strips
    result.strips.add y ..< y + len
    y += len
    if i < Strips - 1: (result.bands.add y ..< y + Padding; y += Padding)

## `deduce` on the strips in parallel, with padding between them.
proc stabilize*(d: var Data, log: ptr seq[Lanes] = nil) =
  template record(lane: var seq[Change], changes: untyped) =
    for c in changes:
      if log != nil: lane.add c
  let (strips, bands) = split(d.board.h)
  if strips.len == 0:
    if log != nil: log[] = @[@[newSeq[Change]()]]
    record(log[][0][0], d.deduce)
    return
  var w = Split(d: d.addr, strips: strips)
  if log != nil:
    log[] = @[newSeq[seq[Change]](bands.len), newSeq[seq[Change]](Strips), @[newSeq[Change]()]]
    w.log = log[][1].addr
  for i, b in bands: record(log[][0][i], d.deduce(b, b))
  shards(Strips, w.addr) do (i: int, w: ptr Split):
    for c in w.d[].deduce(w.strips[i], w.strips[i]):
      if w.log != nil: w.log[][i].add c
  for b in bands: record(log[][2][0], d.deduce(b))

proc printTime*(d: Data): int =
  ## Every trace whose shape is known: its cost times 1 + row + 1000·column.
  for p, m in d.board:
    let s = m.single
    if s >= 0: result += Cost[s] * (1 + p.y + 1000 * p.x)

type
  Undo = tuple[kind, i, old: int32]  # 0: a tile's shapes, 1: its certain links, 2: a path end's other end, 3: the same, of a join's second
  SearchKind* = enum
    Guess     ## a shape tried at tile `p`, `depth` guesses deep
    Narrow    ## tile `p` narrowed from `was` to `now` (by the guess or `deduce`)
    Conflict  ## a contradiction at tile `p`: no shape left, or a loop too short
    Restore   ## tile `p` put back from `was` to `now`, taking a guess back
    Area      ## `solveByAreas` searches area number `depth` (of `areas`), in pass `was`
    Fixed     ## ... found it a single solution: tile `p` is `now` for good
    Choice    ## ... found more than one: it waits for the next pass
    Global    ## ... and searches what's left as a whole
  SearchEvent* = tuple[kind: SearchKind, p: Pos, was, now: uint8, depth: int32]
  Solver* = object
    d*: Data
    links: seq[uint8]         # certain connections (bit 0: to the right, 1: down)
    other: seq[int32]         # for a path's end: the other end
    pieces: int               # paths, counting lone tiles: 1 when the loop is whole
    traces: int               # tiles that aren't obstructions: the loop's length
    open: seq[Pos]            # tiles left undecided by `deduce`
    trail: seq[Undo]
    queue: seq[Pos]
    queued: Grid[bool]
    log*: ptr seq[SearchEvent]  ## if set, everything `solve` and `solveByAreas` do

template note(s: Solver, e: SearchEvent) =
  if s.log != nil: s.log[].add e

const AllEnds = block:
  var t: array[64, uint8]
  for m in 0 ..< 64:
    var e = 0b1111
    for s in 0 ..< 6:
      if (m and (1 shl s)) != 0: e = e and ends(s)
    t[m] = e.uint8
  t

## The directions every one of the shapes connects to.
func allEnds*(m: uint8): int {.inline.} =
  AllEnds[m and 63].int

## The tile left of / above the edge in direction `k` from `p`, and its bit in `links`.
func edge(p: Pos, k: int): tuple[q: Pos, bit: int] {.inline.} =
  case k
  of 0: (p + Up, 1)
  of 1: (p, 0)
  of 2: (p, 1)
  else: (p + Left, 0)

## Connects path ends `i` and `j`; fails if short loop would be formed.
proc join(s: var Solver, i, j: int): bool =
  if s.other[i] == j: return s.pieces == 1
  let (a, b) = (s.other[i], s.other[j])
  s.trail.add (2'i32, a, s.other[a])
  s.trail.add (3'i32, b, s.other[b])
  s.other[a] = b
  s.other[b] = a
  dec s.pieces
  true

## Records that tile `p` surely connects in direction `k`
proc link(s: var Solver, p: Pos, k: int): bool =
  let (q, bit) = edge(p, k)
  let w = s.d.board.w
  let i = q.y * w + q.x
  if (s.links[i] and (1'u8 shl bit)) != 0: return true
  s.trail.add (1'i32, i.int32, s.links[i].int32)
  s.links[i] = s.links[i] or (1'u8 shl bit)
  if s.join(i, i + (if bit == 0: 1 else: w)): return true
  s.note (Conflict, p, 0'u8, 0'u8, 0'i32)
  false

## Returns the subset of `m` that wouldn't close a loop at `p` before it holds every trace.
proc loopFree(s: Solver, p: Pos, m: uint8): uint8 =
  result = m
  let w = s.d.board.w
  let i = p.y * w + p.x
  for sh in 0 ..< 6:
    if (m and (1'u8 shl sh)) == 0: continue
    var new: array[2, int]          # the tiles the shape newly connects `p` to
    var n = 0
    for k in 0 ..< 4:
      if (ends(sh) and (1 shl k)) == 0: continue
      let (e, bit) = edge(p, k)
      if (s.links[e.y * w + e.x] and (1'u8 shl bit)) != 0: continue
      let q = p + Dirs4[k]
      new[n] = q.y * w + q.x
      inc n
    let closes = case n           # one new connection: from `p`, an end; two: `p` was alone
      of 1: s.other[i] == new[0] and s.pieces != 1
      of 2: s.other[new[0]] == new[1] and s.pieces != 2
      else: false
    if closes: result = result and not (1'u8 shl sh)

## Sets tile `p` to shape `m`; returns false on a contradiction.
proc set(s: var Solver, p: Pos, m: uint8): bool =
  let i = p.y * s.d.board.w + p.x
  s.trail.add (0'i32, i.int32, s.d.board[p].int32)
  s.note (Narrow, p, s.d.board[p], m, 0'i32)
  s.d.board[p] = m
  if m == 0:
    s.note (Conflict, p, 0'u8, 0'u8, 0'i32)
    return false
  let e = m.allEnds
  for k in 0 ..< 4:
    if (e and (1 shl k)) != 0 and not s.link(p, k): return false
  for dir in Dirs4:
    let q = p + dir
    if q in s.d.board and not s.d.given[q] and not s.queued[q]: (s.queue.add q; s.queued[q] = true)
  true

## Propagates the consequences of the current board state; false on a contradiction.
proc propagate(s: var Solver): bool =
  result = true
  while s.queue.len > 0:
    let p = s.queue.pop
    s.queued[p] = false
    if not result: continue   # drain the queue
    let now = s.d.board.narrowed(p)
    if now != s.d.board[p] and not s.set(p, now): result = false

proc undo(s: var Solver, mark: int) =
  while s.trail.len > mark:
    let (kind, i, old) = s.trail.pop
    case kind
    of 0:
      s.note (Restore, (i.int mod s.d.board.w, i.int div s.d.board.w), s.d.board.data[i], old.uint8, 0'i32)
      s.d.board.data[i] = old.uint8
    of 1: s.links[i] = old.uint8
    of 2: s.other[i] = old
    else: (s.other[i] = old; inc s.pieces)

## The board after `deduce`, with all its certain connections.
proc initSolver*(d: Data): Solver =
  result = Solver(d: d, queued: newGrid[bool](d.board.w, d.board.h))
  if not result.d.deduced:
    for _ in result.d.deduce: discard
  let w = d.board.w
  let n = w * d.board.h
  result.links = newSeq[uint8](n)
  for p, m in result.d.board:
    if m == Wall: continue
    inc result.traces
    if countSetBits(m) > 1: result.open.add p
    let e = m.allEnds             # after `deduce` both ends agree: right and down cover all
    result.links[p.y * w + p.x] = uint8((e shr 1) and 0b11)
  result.other = toSeq(0'i32 ..< n.int32)   # every tile on its own, then joined
  result.pieces = result.traces
  template other: untyped = result.other
  for i in 0 ..< n:               # (a connection always joins two ends: neither has both yet)
    for j in [i + 1, i + w]:
      if (result.links[i] and (if j == i + 1: 1'u8 else: 2'u8)) == 0: continue
      if other[i] == j:
        doAssert result.pieces == 1, "a loop that isn't everything"
        continue
      let (a, b) = (other[i], other[j])
      other[a] = b
      other[b] = a
      dec result.pieces

## Depth-first search for solutions, yielding the count so far with every open tile decided.
iterator solutions*(s: var Solver): int =
  type Frame = tuple[i: int, left: uint8, mark: int]   # i: index in `open`
  var stack: seq[Frame]
  var i, n = 0
  block search:
    while true:
      var ok = true                 # no contradiction among the moves without a choice
      while i < s.open.len:
        let p = s.open[i]
        let m = s.d.board[p]
        if countSetBits(m) < 2: (inc i; continue)
        let free = s.loopFree(p, m) # a shape that closes a loop too early is no choice
        if free == m: break
        if not (s.set(p, free) and s.propagate()): (s.queue.setLen 0; ok = false; break)
      if not ok: discard
      elif i == s.open.len:
        inc n
        yield n
      else:
        stack.add (i, s.d.board[s.open[i]], s.trail.len)
      while true:
        if stack.len == 0: break search
        s.undo(stack[^1].mark)
        let left = stack[^1].left
        if left == 0: (discard stack.pop; continue)
        let shape = left and (not left + 1)   # its lowest
        stack[^1].left = left xor shape
        i = stack[^1].i
        s.note (Guess, s.open[i], s.d.board[s.open[i]], shape, stack.len.int32)
        if s.set(s.open[i], shape) and s.propagate(): break
        s.queue.setLen 0

## The first solution, left on the board.
proc solve*(s: var Solver): bool =
  for _ in s.solutions: return true
  false

## Open tiles grouped by area, in order of discovery.
func areas*(s: Solver): seq[seq[Pos]] =
  var label = newGrid[int32](s.d.board.w, s.d.board.h, -1)
  var stack: seq[Pos]
  var n = 0'i32
  for p in s.open:
    if label[p] >= 0 or countSetBits(s.d.board[p]) < 2: continue
    label[p] = n
    stack.add p
    while stack.len > 0:
      let q = stack.pop
      for dir in Dirs4:
        let r = q + dir
        if r in s.d.board and label[r] < 0 and countSetBits(s.d.board[r]) > 1: (label[r] = n; stack.add r)
    inc n
  result.setLen n
  for p in s.open:
    if label[p] >= 0: result[label[p]].add p

## Fixes `tiles` for good, with their connections (nothing to take back).
proc settle(s: var Solver, tiles: seq[Pos], fill: seq[uint8]) =
  let mark = s.trail.len
  for j, p in tiles:
    s.note (Fixed, p, s.d.board[p], fill[j], 0'i32)
    s.d.board[p] = fill[j]
    let e = fill[j].allEnds
    for k in 0 ..< 4:
      if (e and (1 shl k)) != 0: doAssert s.link(p, k)
  s.trail.setLen mark

## Solves by area, fixing areas with a single solution and searching the rest.
proc solveByAreas*(s: var Solver): bool =
  let mark = s.trail.len
  let areas = s.areas
  var left = toSeq(0 ..< areas.len)
  var pass = 0'u8
  var settled = true
  while settled and left.len > 0:
    settled = false
    inc pass
    var keep: seq[int]
    for a in left:
      let area = areas[a]
      s.note (Area, area[0], pass, 0'u8, a.int32)
      s.open = area
      var fill: seq[uint8]
      var n = 0
      for k in s.solutions:
        n = k
        if k == 1: fill = area.mapIt(s.d.board[it])
        else: break
      s.undo(mark)
      if n == 1: (s.settle(area, fill); settled = true)
      elif n == 0: return false
      else: (s.note (Choice, area[0], pass, 0'u8, a.int32); keep.add a)
    left = keep
  s.open.setLen 0
  for a in left: s.open.add areas[a]
  if s.open.len == 0: return true
  s.note (Global, s.open[0], pass, 0'u8, 0'i32)
  s.open.sort(proc(a, b: Pos): int = cmp((a.y, a.x), (b.y, b.x)))
  s.solve()

## Part 2 by local solutions. After `deduce` every path ends at an undecided
## tile, and undecided tiles form areas walled in by decided ones. An area's
## solutions only connect its own tiles to each other (its links to the
## outside are certain already), so it can be solved against the board part 1
## left, read only, with nothing shared: a link inside one piece closes a loop,
## which at this point is always wrong. What a solution means for the rest is
## which path ends it pairs up; picking one pairing per area so that all of
## them make a single cycle is the rest, and needs no more search on the board.

const Workers {.intdefine.} = 4   # threads for the areas

type
  Option* = object
    pairs*: seq[(int32, int32)]   ## path ends (tile indices, in the area) joined through it
    shapes*: seq[uint8]           ## the area's tiles, in order
    count*: int                   ## local solutions with these pairs
  Areas* = object
    board*: Grid[uint8]           ## as part 1 left it
    areaOf, slot: Grid[int32]     ## per tile: its area (-1: decided), and its index there
    cells*: seq[int32]            ## the undecided tiles (flat indices), area by area
    first*: seq[int32]            ## area `a` is cells[first[a] ..< first[a + 1]]
    ends: seq[seq[(int32, int32)]]  # per area: its path ends, and the far end of each path
    options*: seq[seq[Option]]
  Local = object                  # one area's search, one per thread
    a: int32
    masks, linked: seq[uint8]     # linked: directions joined already, as in `ends`
    nb: seq[array[4, int32]]      # per tile and direction: the neighbour in the area, or -1
    parent, size: seq[int32]      # union-find over the tiles, with rollback
    pieces: int                   # its sets
    whole: bool                   # the only area: closing the loop is fine, as the last link
    far: seq[int32]               # per tile: the far end of its path if that's outside, else -1
    trail: seq[(int32, int32, int32)]  # (0: mask, 1: linked, 2: union) of tile, old value
    queue: seq[int32]
    queued: seq[bool]

const Turn = block:                # entering a decided tile going `k`: where the path goes on (4: undecided)
  var t: array[64, array[4, uint8]]
  for m in 0 ..< 64:
    for k in 0 ..< 4:
      let s = single(m.uint8)
      t[m][k] = if s < 0: 4'u8 else: countTrailingZeroBits(ends(s) and not (1 shl ((k + 2) mod 4))).uint8
  t

proc labelAreas*(board: Grid[uint8]): Areas =
  ## The undecided tiles, grouped by area (in reading order of their first tile).
  let (w, h) = (board.w, board.h)
  result.board = board
  result.areaOf = newGrid[int32](w, h, -1)
  result.slot = newGrid[int32](w, h)
  template open(j: int): bool = (let m = board.data[j]; (m and (m - 1)) != 0)
  var stack: seq[int32]
  for j0 in 0 ..< w * h:
    if not open(j0) or result.areaOf.data[j0] >= 0: continue
    let a = result.first.len.int32
    let start = result.cells.len
    result.first.add start.int32
    result.areaOf.data[j0] = a
    stack.add j0.int32
    while stack.len > 0:
      let j = stack.pop.int
      let (x, y) = (j mod w, j div w)
      result.slot.data[j] = (result.cells.len - start).int32
      result.cells.add j.int32
      template visit(q: int) =
        if open(q) and result.areaOf.data[q] < 0: (result.areaOf.data[q] = a; stack.add q.int32)
      if y > 0: visit(j - w)
      if x < w - 1: visit(j + 1)
      if y < h - 1: visit(j + w)
      if x > 0: visit(j - 1)
  let n = result.first.len
  result.first.add result.cells.len.int32
  result.ends.setLen n
  result.options.setLen n

func len*(w: Areas): int = w.first.len - 1

func tiles*(w: Areas, a: int): seq[Pos] =
  ## Area `a`'s tiles.
  for j in w.cells[w.first[a] ..< w.first[a + 1]]: result.add (j.int mod w.board.w, j.int div w.board.w)

proc find(l: Local, i: int32): int32 =
  result = i
  while l.parent[result] != result: result = l.parent[result]

proc unite(l: var Local, i, j: int32): bool =
  var (a, b) = (l.find(i), l.find(j))
  if a == b: return l.whole and l.pieces == 1
  if l.size[a] < l.size[b]: swap(a, b)
  l.trail.add (2'i32, b, a)
  l.parent[b] = a
  l.size[a] += l.size[b]
  dec l.pieces
  true

proc setMask(w: ptr Areas, l: var Local, i: int32, m: uint8): bool =
  l.trail.add (0'i32, i, l.masks[i].int32)
  l.masks[i] = m
  if m == 0: return false
  let e = m.allEnds and not l.linked[i].int
  for k in 0 ..< 4:
    let j = l.nb[i][k]              # outside: certain already
    if (e and (1 shl k)) == 0 or j < 0: continue
    l.trail.add (1'i32, i, l.linked[i].int32)
    l.trail.add (1'i32, j, l.linked[j].int32)
    l.linked[i] = l.linked[i] or (1'u8 shl k)
    l.linked[j] = l.linked[j] or (1'u8 shl ((k + 2) mod 4))
    if not l.unite(i, j): return false  # a loop
  for k in 0 ..< 4:
    let j = l.nb[i][k]
    if j >= 0 and not l.queued[j]: (l.queued[j] = true; l.queue.add j)
  true

proc propagate(w: ptr Areas, l: var Local): bool =
  result = true
  while l.queue.len > 0:
    let i = l.queue.pop
    l.queued[i] = false
    if not result: continue
    var now = l.masks[i]            # the decided neighbours had their say in part 1
    for k in 0 ..< 4:
      let j = l.nb[i][k]
      if j >= 0: now = now and Allow[k][l.masks[j]]
    if now != l.masks[i] and not w.setMask(l, i, now): result = false

proc undo(l: var Local, mark: int) =
  while l.trail.len > mark:
    let (kind, i, old) = l.trail.pop
    case kind
    of 0: l.masks[i] = old.uint8
    of 1: l.linked[i] = old.uint8
    else: (l.parent[i] = i; l.size[old] -= l.size[i]; inc l.pieces)

proc solveArea(w: ptr Areas, l: var Local, a: int) =
  ## Every solution of area `a` against the board part 1 left, by the path ends it pairs.
  let base = w.first[a].int
  let n = w.first[a + 1] - base
  template cell(i: int): int32 = w.cells[base + i]
  l.a = a.int32
  let bw = w.board.w
  let delta = [-bw, 1, bw, -1]
  l.masks.setLen n
  l.linked.setLen n
  l.parent.setLen n
  l.size.setLen n
  l.far.setLen n
  l.nb.setLen n
  l.queued.setLen n
  l.trail.setLen 0
  l.queue.setLen 0
  l.pieces = n
  l.whole = w[].len == 1
  for i in 0 ..< n:
    l.masks[i] = w.board.data[cell(i)]
    l.parent[i] = i.int32
    l.size[i] = 1
    l.far[i] = -1
    l.queued[i] = false
    let j = cell(i).int
    let (x, y) = (j mod bw, j div bw)
    let inside = [y > 0, x < bw - 1, y < w.board.h - 1, x > 0]
    for k in 0 ..< 4:
      l.nb[i][k] = if inside[k] and w.areaOf.data[j + delta[k]] == a: w.slot.data[j + delta[k]] else: -1
  for i in 0 ..< n:                 # the paths that are there: each ends in some area
    let e = l.masks[i].allEnds      # one certain end at most, or it'd be decided
    l.linked[i] = e.uint8
    if e == 0: continue
    var k = countTrailingZeroBits(e)
    var j = cell(i).int
    while true:                     # along the decided tiles
      j += delta[k]
      let next = Turn[w.board.data[j]][k]
      if next == 4: break
      k = next.int
    if w.areaOf.data[j] != a: l.far[i] = j.int32
    elif w.slot.data[j] > i: discard l.unite(i.int32, w.slot.data[j])
  l.trail.setLen 0
  for i in 0 ..< n:
    if l.far[i] >= 0: w.ends[a].add (cell(i), l.far[i])
  # depth first over the tiles in order
  type Frame = tuple[i: int, left: uint8, mark: int]
  var stack: seq[Frame]
  var ok = true                     # (part 1 left the board stable)
  var i = 0
  while true:
    if ok:
      while i < n and countSetBits(l.masks[i]) < 2: inc i
      if i == n:                    # a solution: which ends it pairs up
        var pairs: seq[(int32, int32)]
        var first = newSeq[int32](n)
        for j in 0 ..< n: first[j] = -1
        for j in 0 ..< n:
          if l.far[j] < 0: continue
          let r = l.find(j.int32)
          let t = cell(j)
          if first[r] < 0: first[r] = t
          else: pairs.add (min(first[r], t), max(first[r], t))
        pairs.sort
        var found = false
        for o in w.options[a].mitems:
          if o.pairs == pairs: (inc o.count; found = true; break)
        if not found: w.options[a].add Option(pairs: pairs, shapes: l.masks, count: 1)
      else:
        stack.add (i, l.masks[i], l.trail.len)
    while true:                     # the next guess
      if stack.len == 0: return
      l.undo(stack[^1].mark)
      let left = stack[^1].left
      if left == 0: (discard stack.pop; continue)
      let shape = left and (not left + 1)
      stack[^1].left = left xor shape
      i = stack[^1].i
      ok = w.setMask(l, i.int32, shape) and w.propagate(l)
      if not ok: l.queue.setLen 0
      break

proc solveAreas*(w: var Areas) =
  ## Every area on its own, `Workers` threads taking every `Workers`th.
  shards(Workers, w.addr) do (t: int, w: ptr Areas):
    var l: Local
    var a = t
    while a < w[].len:
      w.solveArea(l, a)
      a += Workers

type Pairing = object            # union-find over the path ends, with rollback
  parent, size: seq[int32]
  trail: seq[(int32, int32)]
  joins, needed: int             # all of them close the one loop, the last one

proc find(u: Pairing, i: int32): int32 =
  result = i
  while u.parent[result] != result: result = u.parent[result]

proc join(u: var Pairing, i, j: int32): bool =
  ## Joins two path ends; false if that closes a loop before the last join.
  inc u.joins
  var (a, b) = (u.find(i), u.find(j))
  if a == b: return u.joins == u.needed
  if u.size[a] < u.size[b]: swap(a, b)
  u.trail.add (b, a)
  u.parent[b] = a
  u.size[a] += u.size[b]
  true

proc undo(u: var Pairing, mark, joins: int) =
  while u.trail.len > mark:
    let (b, a) = u.trail.pop
    u.parent[b] = b
    u.size[a] -= u.size[b]
  u.joins = joins

proc fits(u: var Pairing, pairs: seq[(int32, int32)]): bool =
  ## Joins `pairs` if none closes a loop too early.
  let (mark, joins) = (u.trail.len, u.joins)
  for (i, j) in pairs:
    if not u.join(i, j): (u.undo(mark, joins); return false)
  true

proc pick(u: var Pairing, w: Areas, left: seq[int], chosen: var seq[int]): bool =
  ## Options for the areas `left` that close the one loop.
  var left = left
  var changed = true
  while changed:                 # areas with a single option that still fits take it
    changed = false
    var keep: seq[int]
    for a in left:
      var fit, n = 0
      for k, o in w.options[a]:
        let (mark, joins) = (u.trail.len, u.joins)
        if u.fits(o.pairs): (inc n; fit = k; u.undo(mark, joins))
        if n > 1: break
      if n == 0: return false
      if n == 1: (chosen[a] = fit; discard u.fits(w.options[a][fit].pairs); changed = true)
      else: keep.add a
    left = keep
  if left.len == 0: return true
  let a = left[0]                # guess, then the rest
  for k, o in w.options[a]:
    let (mark, joins) = (u.trail.len, u.joins)
    let saved = chosen
    if u.fits(o.pairs):
      chosen[a] = k
      if u.pick(w, left[1 .. ^1], chosen): return true
    u.undo(mark, joins)
    chosen = saved
  false

proc combine*(w: var Areas): bool =
  ## Picks one option per area so that all paths make a single loop, and puts it on the board.
  for a in 0 ..< w.len:
    if w.options[a].len == 0: return false
  var n = 0'i32                  # the path ends get numbers (in `slot`, done with)
  for a in 0 ..< w.len:
    for (t, f) in w.ends[a]: (w.slot.data[t] = n; inc n)
  var u = Pairing(parent: toSeq(0'i32 ..< n), size: newSeqWith(n, 1'i32), needed: n)
  for a in 0 ..< w.len:    # the paths there are
    for (t, f) in w.ends[a]:
      let (i, j) = (w.slot.data[t], w.slot.data[f])
      if i < j and not u.join(i, j): return false
    for o in w.options[a].mitems:
      for p in o.pairs.mitems: p = (w.slot.data[p[0]], w.slot.data[p[1]])
  var chosen = newSeq[int](w.len)
  if not u.pick(w, toSeq(0 ..< w.len), chosen): return false
  for a in 0 ..< w.len:
    for i, j in w.cells[w.first[a] ..< w.first[a + 1]]: w.board.data[j] = w.options[a][chosen[a]].shapes[i]
  true

proc part1*(d: var Data): int =
  d.stabilize
  d.deduced = true
  d.printTime

proc part2*(d: Data): int =
  var e = d
  if not e.deduced:
    for _ in e.deduce: discard
  var w = labelAreas(e.board)
  w.solveAreas()
  if w.combine(): return Data(board: w.board).printTime
  var s = initSolver(e)            # no area solves on its own (a single area, say): search it all
  doAssert s.solveByAreas(), "no single loop"
  s.d.printTime

when isMainModule:
  import std/unittest

  const sample1 = """
...#..
......
F...F.
L..7..
......
...#..
"""
  const sample2 = """
F-7
|#|
L-J
"""
  const sample3 = """
..........
.|.F..|...
..|....-..
...L.F-..J
L...#...-.
.....-...|
..7#L..|..
|.........
..||..-.-.
..........
"""

  proc p1(s: string): int = (var d = parse(s); d.part1)

  test "part 1":
    check $p1(sample1) == "290521"
    check $p1(sample2) == "50104"
    check $p1(sample3) == "1853455"

  test "part 2":
    check $part2(parse(sample1)) == "662985"
    check $part2(parse(sample3)) == "2663193"

  test "parallel deduce":
    let tall = parse(sample3.repeat(5))   # tall enough to be split
    check tall.board.h == 50
    var serial, split = tall
    for _ in serial.deduce: discard
    var log: seq[Lanes]
    split.stabilize(log.addr)
    check split.board == serial.board
    var replay = tall               # the log replays to the same board
    for phase in log:
      for lane in phase:
        for c in lane:
          check replay.board[c.p] == c.was
          replay.board[c.p] = c.now
    check replay.board == serial.board
    check log[1].len == Strips and log[1].allIt(it.len > 0)

  test "search log":
    let d = parse(sample3)
    var s = initSolver(d)
    var log: seq[SearchEvent]
    s.log = log.addr
    check s.solve()
    check log.countIt(it.kind == Guess) > 0
    var b = initSolver(d).d.board   # the log replays to the solution
    for e in log:
      if e.kind in {Narrow, Restore}:
        check b[e.p] == e.was
        b[e.p] = e.now
    check b == s.d.board

  test "by areas":
    for sample in [sample1, sample3]:
      let base = initSolver(parse(sample))
      var serial, split = base
      check serial.solve()
      check split.solveByAreas()
      check split.d.board == serial.d.board

  test "local solutions":
    for sample in [sample1, sample3]:
      var s = initSolver(parse(sample))
      check s.solveByAreas()
      var w = labelAreas(initSolver(parse(sample)).d.board)
      w.solveAreas()
      check w.combine()
      check w.board == s.d.board

  test "part 2 after part 1":
    for (sample, expected) in [(sample1, "662985"), (sample3, "2663193")]:
      var d = parse(sample)
      discard d.part1
      check $d.part2 == expected
