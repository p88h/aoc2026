## Data structures: hash tables (11), binary search vs red-black trees
## (12–13), interval trees (14), B-trees (18), Fibonacci heaps (19).

import std/[math, sequtils, strutils, tables]
import vislib, traces, ui

# ---------------------------------------------------------------------------
# 11: hashing – chaining and linear probing, same keys

proc hashTables*(v: Vis): Chapter =
  const m1 = 11
  const m2 = 29
  type S = ref object
    keys: seq[int]
    chains: array[m1, seq[int]]
    table: seq[int]
    probes: seq[seq[int]]
    placed: int
    probeTotal: int
  let s = S(table: newSeqWith(m2, -1))
  while s.keys.len < 20:
    let k = v.rng.rand(10 .. 999)
    if k notin s.keys: s.keys.add k
  # the probe sequences, computed as the keys go in
  var t = newSeqWith(m2, -1)
  for k in s.keys:
    let ps = linearProbes(t, k)
    t[ps[^1]] = k
    s.probes.add ps
  const per = 20
  Chapter(clrs: "Chapter 11", title: "Hash tables",
          note: "Chaining: h(k) = k mod 11 picks a list. Open addressing: h(k) = floor(29·frac(k·0.618…)), then the next free slot.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            let i = (f - 20) div per
            let local = (f - 20) mod per
            if f >= 20 and i < s.keys.len and local == 0:
              let k = s.keys[i]
              s.chains[divisionHash(k, m1)].insert(k, 0)
              v.audio.thock(0.2)
            # chaining
            text("chaining, m = 11", Vector2(x: 60, y: 185), 26, theme.gold)
            for b in 0 ..< m1:
              let x = 80 + b.float32 * 160
              drawRectangleRounded(Rectangle(x: x, y: 230, width: 140, height: 36), 0.2, 4, theme.panel)
              text($b, Vector2(x: x + 70, y: 248), 20, theme.dim, Center)
              for j, k in s.chains[b]:
                let fresh = j == 0 and f >= 20 and i < s.keys.len and s.keys[min(i, s.keys.high)] == k and local < 15
                let r = Rectangle(x: x + 10, y: 280 + j.float32 * 44, width: 120, height: 36)
                drawRectangleRounded(r, 0.3, 4, if fresh: theme.gold else: hsv(b.float32 * 33, 0.45, 0.75))
                text($k, Vector2(x: r.x + 60, y: r.y + 18), 20, theme.bg, Center)
                if j > 0: drawLine(Vector2(x: x + 70, y: r.y - 8), Vector2(x: x + 70, y: r.y), 2, theme.dim)
            # linear probing: probes step through the slots, then the key lands
            text("open addressing (linear probing), m = 29", Vector2(x: 60, y: 685), 26, theme.gold)
            let cw = 60'f32
            if f >= 20 and i < s.keys.len:
              let ps = s.probes[i]
              let shown = min(ps.len, local div 3 + 1)
              if local mod 3 == 0 and local div 3 < ps.len and local div 3 > 0: v.audio.thock(0.12, pitch = 1.3)
              if shown == ps.len and local div 3 == ps.len - 1 and local mod 3 == 0:
                s.table[ps[^1]] = s.keys[i]
                s.placed = i + 1
                s.probeTotal += ps.len
              for j in 0 ..< shown:
                let r = Rectangle(x: 60 + ps[j].float32 * cw, y: 730, width: cw - 4, height: 56)
                drawRectangleLines(r, 4, if j == ps.len - 1: theme.ok else: theme.bad)
              text("insert " & $s.keys[i] & ":  h = " & $ps[0] & (if ps.len > 1: ", " & $(ps.len - 1) & " collision" & (if ps.len > 2: "s" else: "") else: ""),
                   Vector2(x: 60, y: 820), 24, theme.text)
            for j in 0 ..< m2:
              let r = Rectangle(x: 62 + j.float32 * cw, y: 732, width: cw - 8, height: 52)
              let k = s.table[j]
              drawRectangleRounded(r, 0.15, 4, if k < 0: theme.panel else: hsv(j.float32 * 12, 0.45, 0.8))
              if k >= 0: text($k, Vector2(x: r.x + r.width / 2, y: r.y + 26), 18, theme.bg, Center)
            let alpha = s.placed / m2
            text("load factor " & formatFloat(alpha, ffDecimal, 2) & "   probes per insert so far " &
                 (if s.placed > 0: formatFloat(s.probeTotal / s.placed, ffDecimal, 2) else: "–") &
                 "   (expected ≤ 1/(1 - load) = " & formatFloat(1 / max(0.05, 1 - alpha), ffDecimal, 2) & ")",
                 Vector2(x: 60, y: 870), 24, theme.dim))

# ---------------------------------------------------------------------------
# 12–13: the same keys into a plain BST and a red-black tree

proc drawRb[V](t: RBTree[int, V], area: Rectangle, fresh: int) =
  if t.len == 0: return
  let pos = layoutBinary(t.root, proc(x: int): int = (if t.nodes[x].left == 0: -1 else: t.nodes[x].left.int),
                         proc(x: int): int = (if t.nodes[x].right == 0: -1 else: t.nodes[x].right.int), area)
  for x, p in pos:
    for c in [t.nodes[x].left, t.nodes[x].right]:
      if c != 0: edge(p, pos[c.int])
  for x, p in pos:
    let k = t.nodes[x].key
    let fill = if k == fresh: theme.gold elif t.nodes[x].red: theme.bad else: Color(r: 40, g: 40, b: 48, a: 255)
    node(p, 15, fill, $k, 15, if t.nodes[x].red or k == fresh: theme.bg else: White, outline = theme.dim)

proc searchTrees*(v: Vis): Chapter =
  type S = ref object
    keys: seq[int]
    bst: Bst
    rb: RBTree[int, bool]
    n: int
  let s = S(rb: initRBTree[int, bool]())
  for b in 0 ..< 8:  # nearly sorted input: the bad case for a plain BST
    var blk = toSeq(b * 5 + 1 .. b * 5 + 5)
    v.rng.shuffle(blk)
    s.keys.add blk
  Chapter(clrs: "Chapters 12–13", title: "Binary search trees · red-black trees",
          note: "Nearly sorted keys: the plain tree grows a long spine; red-black recolouring and rotations keep the height ≤ 2 lg(n+1).",
          seconds: 8.5,
          draw: proc(v: Vis, f: int) =
            let want = clamp((f - 20) div 11 + 1, 0, s.keys.len)
            while s.n < want:
              let k = s.keys[s.n]
              s.bst.insert(k)
              s.rb.incl k
              inc s.n
              v.audio.thock(0.2)
            let fresh = if s.n > 0: s.keys[s.n - 1] else: -1
            let left = Rectangle(x: 60, y: 260, width: v.width / 2 - 120, height: 700)
            let right = Rectangle(x: v.width / 2 + 60, y: 260, width: v.width / 2 - 120, height: 330)
            text("binary search tree", Vector2(x: 60, y: 190), 28, theme.gold)
            text("red-black tree", Vector2(x: v.width / 2 + 60, y: 190), 28, theme.gold)
            if s.n > 0:
              let pos = layoutBinary(s.bst.root, proc(x: int): int = s.bst.left[x], proc(x: int): int = s.bst.right[x], left)
              for x, p in pos:
                for c in [s.bst.left[x], s.bst.right[x]]:
                  if c >= 0: edge(p, pos[c])
              for x, p in pos:
                let k = s.bst.key[x]
                node(p, 15, if k == fresh: theme.gold else: theme.accent, $k, 15)
              drawRb(s.rb, right, fresh)
            text("n = " & $s.n & "   height " & $s.bst.height, Vector2(x: 60, y: 1000), 26, theme.text)
            text("n = " & $s.n & "   height " & $s.rb.height & "   ≤ 2 lg(n+1) = " &
                 formatFloat(2 * log2(float(s.n + 1)), ffDecimal, 1), Vector2(x: v.width / 2 + 60, y: 1000), 26, theme.text))

# ---------------------------------------------------------------------------
# 14: interval tree

proc intervalTree*(v: Vis): Chapter =
  type S = ref object
    ivs: seq[Slice[int]]
    tree: RBTree[Slice[int], int]
    n: int
    queries: seq[Slice[int]]
  let s = S(tree: initRBTree[Slice[int], int]())
  while s.ivs.len < 15:
    let a = v.rng.rand(0 .. 90)
    let iv = a .. min(100, a + v.rng.rand(4 .. 22))
    if iv notin s.ivs: s.ivs.add iv
  s.queries = @[30 .. 38, 70 .. 72, 12 .. 55]
  const per = 12
  Chapter(clrs: "Chapter 14", title: "Augmenting data structures: interval trees",
          note: "A red-black tree keyed by start, each node also keeping the largest end below it – whole subtrees are skipped when it's too small.",
          seconds: 8.5,
          draw: proc(v: Vis, f: int) =
            let want = clamp((f - 10) div per + 1, 0, s.ivs.len)
            while s.n < want:
              s.tree[s.ivs[s.n]] = s.n
              inc s.n
              v.audio.thock(0.2)
            let qStart = 10 + s.ivs.len * per + 20
            let qi = (f - qStart) div v.seconds(1.3)
            let q = if f >= qStart and qi < s.queries.len: s.queries[qi] else: 1 .. 0
            if f >= qStart and qi < s.queries.len and (f - qStart) mod v.seconds(1.3) == 0: v.audio.thock(0.22, pitch = 0.8)
            var hits: seq[Slice[int]]
            if q.b >= q.a:
              for x in s.tree.overlapping(q): hits.add s.tree.nodes[x].key
            # the tree
            if s.tree.len > 0:
              template t: untyped = s.tree
              let pos = layoutBinary(t.root, proc(x: int): int = (if t.nodes[x].left == 0: -1 else: t.nodes[x].left.int),
                                     proc(x: int): int = (if t.nodes[x].right == 0: -1 else: t.nodes[x].right.int),
                                     Rectangle(x: 100, y: 200, width: v.width - 200, height: 300))
              for x, p in pos:
                for c in [t.nodes[x].left, t.nodes[x].right]:
                  if c != 0: edge(p, pos[c.int])
              for x, p in pos:
                let nd = t.nodes[x]
                let hit = nd.key in hits
                let r = Rectangle(x: p.x - 52, y: p.y - 20, width: 104, height: 40)
                drawRectangleRounded(r, 0.3, 4, if hit: theme.gold elif nd.red: theme.bad else: Color(r: 40, g: 40, b: 48, a: 255))
                text($nd.key.a & "–" & $nd.key.b, Vector2(x: p.x, y: p.y), 18, if hit or nd.red: theme.bg else: White, Center)
                text("max " & $nd.hi, Vector2(x: p.x, y: p.y + 24), 14, theme.dim, Top)
            # the intervals on a number line, with the query as a band
            let line = Rectangle(x: 100, y: 600, width: v.width - 200, height: 400)
            proc sx(x: int): float32 = line.x + x.float32 / 100 * line.width
            if q.b >= q.a:
              drawRectangle(Rectangle(x: sx(q.a), y: line.y - 10, width: sx(q.b) - sx(q.a), height: line.height + 20),
                            withAlpha(theme.gold, 0.18))
              text("query " & $q.a & "–" & $q.b & ": " & $hits.len & " overlapping", Vector2(x: v.width - 100, y: 560), 26, theme.gold, TopRight)
            for i in 0 ..< s.n:
              let iv = s.ivs[i]
              let y = line.y + i.float32 * 26
              drawRectangleRounded(Rectangle(x: sx(iv.a), y: y, width: max(4, sx(iv.b) - sx(iv.a)), height: 18), 0.5, 4,
                                   if iv in hits: theme.gold else: theme.accent)
            for x in countup(0, 100, 10):
              text($x, Vector2(x: sx(x), y: line.y + line.height + 4), 16, theme.dim, Top))

# ---------------------------------------------------------------------------
# 18: B-tree

proc bTree*(v: Vis): Chapter =
  type S = ref object
    keys: seq[int]
    b: BTree
    n: int
    lastAt: int
  let s = S(b: initBTree(2))
  s.keys = toSeq(1 .. 99)
  v.rng.shuffle(s.keys)
  s.keys.setLen(30)
  const per = 11
  const kw = 40'f32
  Chapter(clrs: "Chapter 18", title: "B-trees",
          note: "Minimum degree t = 2 (2–3–4 tree): a full node met on the way down is split first, so the tree only ever grows at the root.",
          seconds: 7.5,
          draw: proc(v: Vis, f: int) =
            let want = clamp((f - 10) div per + 1, 0, s.keys.len)
            while s.n < want:
              s.b.insert(s.keys[s.n])
              inc s.n
              s.lastAt = v.frame
              if s.b.split.len > 0: v.audio.thock(0.28, pitch = 0.7) else: v.audio.thock(0.2)
            template b: untyped = s.b
            let pos = layoutTree(b.root, proc(x: int): seq[int] = b.nodes[x].kids,
                                 Rectangle(x: 80, y: 230, width: v.width - 160, height: 700),
                                 width = proc(x: int): float32 = b.nodes[x].keys.len.float32 + 0.6, levelGap = 190)
            let fresh = if s.n > 0: s.keys[s.n - 1] else: -1
            for x, p in pos:
              let nd = b.nodes[x]
              let w = nd.keys.len.float32 * kw
              for i, c in nd.kids:
                let cp = pos[c]
                edge(Vector2(x: p.x - w / 2 + i.float32 * kw, y: p.y + 20), Vector2(x: cp.x, y: cp.y - 20))
            for x, p in pos:
              let nd = b.nodes[x]
              let w = nd.keys.len.float32 * kw
              let flash = x in b.split and v.frame - s.lastAt < 20
              drawRectangleRounded(Rectangle(x: p.x - w / 2, y: p.y - 20, width: w, height: 40), 0.25, 4,
                                   if flash: theme.bad else: theme.panel)
              drawRectangleRoundedLines(Rectangle(x: p.x - w / 2, y: p.y - 20, width: w, height: 40), 0.25, 4, 2, theme.dim)
              for i, k in nd.keys:
                text($k, Vector2(x: p.x - w / 2 + (i.float32 + 0.5) * kw, y: p.y), 20, if k == fresh: theme.gold else: theme.text, Center)
            var depth = 0
            var x = b.root
            while b.nodes[x].kids.len > 0: (x = b.nodes[x].kids[0]; inc depth)
            text("keys " & $s.n & "   nodes " & $pos.len & "   height " & $depth & (if fresh >= 0: "   inserted " & $fresh else: ""),
                 Vector2(x: 60, y: 1000), 26, theme.text))

# ---------------------------------------------------------------------------
# 19: Fibonacci heap (CLRS figure 19.4's keys)

proc fibHeap*(v: Vis): Chapter =
  type Snap = tuple[label: string, h: FibHeap, frames: int]
  type S = ref object
    snaps: seq[Snap]
  let s = S()
  var h = initFibHeap()
  var ids: seq[int]
  for k in [23, 7, 21, 3, 18, 52, 38, 39, 41, 17, 30, 24, 26, 46, 35]:
    ids.add h.insert(k)
    s.snaps.add ("insert " & $k, h, 7)
  s.snaps[^1].frames = 40
  discard h.extractMin
  s.snaps.add ("extract-min → 3: consolidate equal degrees", h, 70)
  discard h.extractMin
  s.snaps.add ("extract-min → 7", h, 60)
  h.decreaseKey(ids[13], 15)
  s.snaps.add ("decrease-key 46 → 15: cut, parent marked", h, 60)
  h.decreaseKey(ids[14], 5)
  s.snaps.add ("decrease-key 35 → 5: cascading cut", h, 60)
  discard h.extractMin
  s.snaps.add ("extract-min → 5", h, 80)
  Chapter(clrs: "Chapter 19", title: "Fibonacci heaps",
          note: "A lazy root list: insert is O(1), extract-min links trees of equal degree, decrease-key cuts – amortised O(1) and O(lg n).",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            var k = 0
            var acc = 10
            while k < s.snaps.len - 1 and f >= acc + s.snaps[k].frames:
              acc += s.snaps[k].frames
              inc k
            if f == acc or f == 10: v.audio.thock(0.22)
            let (label, h, _) = s.snaps[k]
            text(label, Vector2(x: 60, y: 190), 30, theme.gold)
            # each root's tree in a column as wide as its leaves
            proc leaves(x: int): int =
              if h.nodes[x].kids.len == 0: 1 else: h.nodes[x].kids.mapIt(leaves(it)).foldl(a + b, 0)
            var total = 0
            for r in h.roots: total += leaves(r)
            var x0 = 80'f32
            let span = v.width - 160
            var layouts: seq[Table[int, Vector2]]
            for r in h.roots:
              let w = span * leaves(r).float32 / max(1, total).float32
              layouts.add layoutTree(r, proc(x: int): seq[int] = h.nodes[x].kids,
                                     Rectangle(x: x0, y: 320, width: w, height: 560), levelGap = 120)
              x0 += w
            for i in 1 ..< h.roots.len:   # the root list
              drawLine(layouts[i - 1][h.roots[i - 1]], layouts[i][h.roots[i]], 2, withAlpha(theme.accent, 0.6))
            for i, r in h.roots:
              let pos = layouts[i]
              for x, p in pos:
                for c in h.nodes[x].kids: edge(p, pos[c])
              for x, p in pos:
                let nd = h.nodes[x]
                let fill = if x == h.min: theme.gold elif nd.mark: Color(r: 30, g: 30, b: 36, a: 255) else: theme.accent
                node(p, 24, fill, $nd.key, 20, if nd.mark: White else: theme.bg, outline = if nd.mark: White else: Blank)
              if r == h.min: text("min", Vector2(x: pos[r].x, y: pos[r].y - 52), 20, theme.gold, Center)
            text("roots " & $h.roots.len & "   marked nodes are dark (they lost a child)", Vector2(x: 60, y: 1000), 24, theme.dim))
