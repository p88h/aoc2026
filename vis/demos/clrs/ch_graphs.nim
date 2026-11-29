## Graph chapters: union-find clustering (21), topological sort (22), minimum
## spanning trees (23), shortest paths (24), maximum flow (26).

import std/[math, random, sequtils, tables]
import vislib, ui

# ---------------------------------------------------------------------------
# 21: single-linkage clustering with union-find

proc clustering*(v: Vis): Chapter =
  const k = 6
  type S = ref object
    pts: seq[Vector2]
    steps: Stepper[tuple[edge: Edge, joined: bool]]
    pace: Pacer
    sets: DSU
    tree: seq[Edge]
    centres: seq[Vector2]
  let s = S()
  let area = Rectangle(x: 120, y: 210, width: v.width - 640, height: v.height - 280)
  var centres: seq[Vector2]
  while centres.len < k:   # blobs well apart, so the clusters are the blobs
    let c = Vector2(x: area.x + 120 + v.rng.rand(area.width - 240), y: area.y + 100 + v.rng.rand(area.height - 200))
    if centres.allIt(distance(it, c) > 280): centres.add c
  for c in centres:
    let (cx, cy) = (c.x, c.y)
    for _ in 0 ..< 55:
      let r = 95 * sqrt(v.rng.rand(1.0))
      let a = v.rng.rand(2 * PI)
      s.pts.add Vector2(x: cx + r * cos(a), y: cy + r * sin(a))
  var edges: seq[Edge]
  for i in 0 ..< s.pts.len:   # each point's 6 nearest neighbours are enough for single linkage
    var near: seq[(float32, int)]
    for j in 0 ..< s.pts.len:
      if j != i: near.add (distance(s.pts[i], s.pts[j]), j)
    near.sort()
    for (d, j) in near[0 ..< 6]: edges.add (i, j, int(d * 10))
  # Kruskal until k clusters remain
  var dsu = initDSU(s.pts.len)
  var steps = 0
  for (e, joined) in kruskal(s.pts.len, edges):
    if joined: discard dsu.union(e.a, e.b)
    inc steps
    if dsu.sets == k: break
  s.steps = stepper(kruskal(s.pts.len, edges))
  s.pace = forDuration(steps, v.seconds(5.5))
  s.sets = initDSU(s.pts.len)
  Chapter(clrs: "Chapter 21", title: "Disjoint sets: clustering",
          note: "Kruskal's edges, shortest first, joined with union-find – stop at k components and those are the clusters.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            if s.sets.sets > k:
              for (e, joined) in s.steps.take(s.pace, v.frame):
                if joined and s.sets.sets > k:
                  discard s.sets.union(e.a, e.b)
                  s.tree.add e
                  if s.tree.len mod 6 == 0: v.audio.thock(0.18)
              if s.sets.sets == k:
                v.audio.thock(0.3, pitch = 0.65)
                var sums = initTable[int, (Vector2, int)]()
                for i, p in s.pts:
                  let r = s.sets.find(i)
                  let (acc, n) = sums.getOrDefault(r, (Vector2(), 0))
                  sums[r] = (acc + p, n + 1)
                for _, (acc, n) in sums: s.centres.add acc / n.float32
            for e in s.tree: drawLine(s.pts[e.a], s.pts[e.b], 2, withAlpha(idColor(s.sets.find(e.a)), 0.7))
            for i, p in s.pts:
              drawCircle(p, 5, if s.sets.setSize(i) > 1: idColor(s.sets.find(i)) else: theme.dim)
            for c in s.centres:
              drawLine(c - Vector2(x: 12, y: 12), c + Vector2(x: 12, y: 12), 4, White)
              drawLine(c - Vector2(x: 12, y: -12), c + Vector2(x: 12, y: -12), 4, White)
            v.hud(TopRight, 320):
              h.title = "single linkage"
              h.stat("points", s.pts.len)
              h.stat("clusters", s.sets.sets)
              h.stat("joins", s.tree.len))

# ---------------------------------------------------------------------------
# 22: topological sort

proc topological*(v: Vis): Chapter =
  type S = ref object
    dag: Graph
    layers: seq[seq[int]]
    gv: GraphView
    paths: int
  let s = S()
  var layerOf: seq[seq[int]]
  var n = 0
  for l in 0 ..< 7:
    var layer: seq[int]
    for _ in 0 ..< v.rng.rand(2 .. 5): (layer.add n; inc n)
    layerOf.add layer
  var ids = toSeq(0 ..< n)
  v.rng.shuffle(ids)
  var edges: seq[Edge]
  for l in 1 ..< layerOf.len:
    for u in layerOf[l]:
      for _ in 0 ..< v.rng.rand(1 .. 2): edges.add (ids[v.rng.sample(layerOf[l - 1])], ids[u], 1)
      if l >= 2 and v.rng.rand(1.0) < 0.3: edges.add (ids[v.rng.sample(layerOf[v.rng.rand(l - 2)])], ids[u], 1)
  edges = edges.deduplicate
  s.dag = initGraph(n, edges)
  for layer in topoLayers(s.dag): s.layers.add layer
  s.paths = countPaths(s.dag, s.layers[0][0], s.layers[^1][^1])
  s.gv = initGraphView(seed = 7, labelSize = 18)
  let area = Rectangle(x: 120, y: 220, width: v.width - 700, height: v.height - 320)
  for i in 0 ..< n:
    s.gv.addNode(i, Vector2(x: area.x + v.rng.rand(area.width), y: area.y + v.rng.rand(area.height)),
                 color = theme.dim, radius = 16)
  for e in edges: s.gv.addEdge(e.a, e.b, color = withAlpha(theme.dim, 0.5), width = 2, directed = true)
  Chapter(clrs: "Chapter 22", title: "Topological sort",
          note: "topoLayers(dag): Kahn's algorithm – a node's turn comes once every arrow into it is done.",
          seconds: 7.5,
          draw: proc(v: Vis, f: int) =
            let shown = clamp((f - v.seconds(0.8)) div v.seconds(0.75) + 1, 0, s.layers.len)
            for li in 0 ..< shown:
              for k, u in s.layers[li]:
                s.gv[u].target = Vector2(x: area.x + (li.float32 + 0.5) / s.layers.len.float32 * area.width,
                                         y: area.y + (k.float32 + 0.5) / s.layers[li].len.float32 * area.height)
                s.gv[u].color = idColor(li)
            if shown > 0 and f == v.seconds(0.8) + (shown - 1) * v.seconds(0.75):
              v.audio.thock(0.25, pitch = 0.8)
            for e in s.gv.edges.mitems:
              let lit = s.gv[e.a].color != theme.dim and s.gv[e.b].color != theme.dim
              e.color = if lit: withAlpha(theme.text, 0.55) else: withAlpha(theme.dim, 0.3)
            s.gv.tween(0.1)
            s.gv.draw()
            v.hud(TopRight, 360):
              h.title = "Kahn"
              h.stat("nodes", s.dag.len)
              h.stat("layers placed", $shown & " / " & $s.layers.len)
              h.stat("ordered", s.layers[0 ..< shown].mapIt(it.len).foldl(a + b, 0))
              if shown == s.layers.len: h.stat("paths first → last", s.paths))

# ---------------------------------------------------------------------------
# 23: minimum spanning tree

proc spanningTree*(v: Vis): Chapter =
  type S = ref object
    pts: seq[Vector2]
    cand: seq[Edge]
    kr: Stepper[tuple[edge: Edge, joined: bool]]
    pace: Pacer
    sets: DSU
    tree: seq[Edge]
    rejects: seq[(Edge, int)]
    weight: int
  let s = S()
  let area = Rectangle(x: 80, y: 200, width: v.width - 640, height: v.height - 260)
  while s.pts.len < 140:
    let p = Vector2(x: area.x + v.rng.rand(area.width), y: area.y + v.rng.rand(area.height))
    if s.pts.allIt(distance(it, p) > 45): s.pts.add p
  for i in 0 ..< s.pts.len:
    for j in i + 1 ..< s.pts.len:
      let d = distance(s.pts[i], s.pts[j])
      if d < 220: s.cand.add (i, j, int(d))
  var total = 0
  for _ in kruskal(s.pts.len, s.cand): inc total
  s.kr = stepper(kruskal(s.pts.len, s.cand))
  s.pace = forDuration(total, v.seconds(6))
  s.sets = initDSU(s.pts.len)
  Chapter(clrs: "Chapter 23 (+ 21)", title: "Minimum spanning tree",
          note: "kruskal(n, edges): cheapest edges first; union-find rejects any that would close a cycle.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            for (e, joined) in s.kr.take(s.pace, v.frame):
              if joined:
                discard s.sets.union(e.a, e.b)
                s.tree.add e
                s.weight += e.w
                v.audio.thock(0.2, pan = panX(s.pts[e.a].x, v.width))
              else:
                s.rejects.add (e, v.frame)
                v.audio.thock(0.12, pitch = 1.3)
            for e in s.cand: drawLine(s.pts[e.a], s.pts[e.b], 1, withAlpha(theme.dim, 0.12))
            for (e, at) in s.rejects:
              let t = (v.frame - at).float32 / 25
              if t < 1: drawLine(s.pts[e.a], s.pts[e.b], 3, withAlpha(theme.bad, 1 - t))
            for e in s.tree: drawLine(s.pts[e.a], s.pts[e.b], 4, idColor(s.sets.find(e.a)))
            for i, p in s.pts:
              drawCircle(p, 7, if s.sets.setSize(i) > 1: idColor(s.sets.find(i)) else: theme.dim)
            v.hud(TopRight, 300):
              h.title = "Kruskal"
              h.stat("components", s.sets.sets)
              h.stat("tree edges", $s.tree.len & " / " & $(s.pts.len - 1))
              h.stat("examined", $s.kr.count & " / " & $s.cand.len)
              h.stat("total length", s.weight))

# ---------------------------------------------------------------------------
# 24: shortest paths

const
  TW = 45                    # terrain size (each of the three panels)
  TH = 66

type Panel = object
  name, sub: string
  view: GridView
  fm: FlashMap
  settled: Grid[Color]
  parent: Grid[Pos]
  steps: Stepper[Settled[Pos]]
  pace: Pacer
  count, found: int
  scale: float32
  route: seq[Pos]

proc terrain(rng: var Rand): Grid[int] =
  ## Open ground (cost 1) with patches of mud (2..9) where a few sine waves
  ## add up, and straight wall segments; corners kept clear.
  var waves: seq[array[4, float]]
  for _ in 0 ..< 6: waves.add [rng.rand(-0.3 .. 0.3), rng.rand(-0.3 .. 0.3), rng.rand(0.0 .. 6.3), rng.rand(0.5 .. 1.0)]
  var total = 0.0
  for w in waves: total += w[3]
  result = newGrid[int](TW, TH)
  for p in result.positions:
    var m = 0.0
    for w in waves: m += w[3] * sin(w[0] * p.x.float + w[1] * p.y.float + w[2])
    m = 0.5 + 0.5 * m / total
    result[p] = if m > 0.58: 2 + int((m - 0.58) / 0.42 * 7.99) else: 1
  for _ in 0 ..< 14:
    let horizontal = rng.rand(1) == 0
    let len = rng.rand(8 .. 24)
    var p: Pos = (rng.rand(TW - 1), rng.rand(TH - 1))
    for _ in 0 ..< len:
      if p in result and manhattan(p, (1, 1)) > 5 and manhattan(p, (TW - 2, TH - 2)) > 5: result[p] = -1
      p = p + (if horizontal: (1, 0) else: (0, 1))

proc terrainColor(c: int): Color =
  if c < 0: theme.wall else: lerpColor(theme.floor, Color(r: 150, g: 110, b: 60, a: 255), (c - 1).float32 / 8)

proc shortestPaths*(v: Vis): Chapter =
  type S = ref object
    cost: Grid[int]
    panels: array[3, Panel]
    fx: Effects
  let s = S(fx: initEffects())
  let start: Pos = (1, 1)
  let goal: Pos = (TW - 2, TH - 2)
  while true:
    s.cost = terrain(v.rng)
    if distance(costGrid(s.cost), start, goal) > 0: break
  var walls = newGrid[char](TW, TH, '.')
  for p, c in s.cost:
    if c < 0: walls[p] = '#'
  let mz = maze(walls)
  let cg = costGrid(s.cost)
  let pw = (v.width - 160) / 3
  let rate = float(TW * TH) / v.seconds(7.5).float
  for i in 0 ..< 3:
    var p = Panel(found: -1, fm: initFlashMap(TW, TH), settled: newGrid[Color](TW, TH, Blank),
                  parent: newGrid[Pos](TW, TH), pace: constant(rate))
    p.view = fitGrid(TW, TH, Rectangle(x: 40 + i.float32 * (pw + 40), y: 190, width: pw, height: v.height - 270),
                     gap = 0, margin = 0)
    case i
    of 0:
      (p.name, p.sub) = ("BFS", "fewest steps – bfs(maze, start)")
      p.steps = stepper(bfs(mz, start))
      p.scale = distance(mz, start, goal).float32 * 1.1
    of 1:
      (p.name, p.sub) = ("Dijkstra", "cheapest – dijkstra(costGrid, start)")
      p.steps = stepper(dijkstra(cg, start))
      p.scale = distance(cg, start, goal).float32 * 1.1
    else:
      (p.name, p.sub) = ("A*", "cheapest, guided – astar(…, manhattan)")
      p.steps = stepper(astar(cg, start, proc(q: Pos): int = manhattan(q, goal)))
      p.scale = distance(cg, start, goal).float32 * 1.1
    s.panels[i] = p
  Chapter(clrs: "Chapter 24", title: "Single-source shortest paths",
          note: "Same terrain, three searches settling the same number of states per frame – darker cells cost more.",
          seconds: 10,
          draw: proc(v: Vis, f: int) =
            for i in 0 ..< 3:
              template p: untyped = s.panels[i]
              if p.found < 0:
                for e in p.steps.take(p.pace, v.frame):
                  inc p.count
                  p.parent[e.node] = e.parent
                  p.fm.flash(e.node, v.frame, 18, White, withAlpha(viridis(e.dist.float32 / p.scale), 0.7), keep = true)
                  if e.node == goal:
                    p.found = e.dist
                    var q = e.node
                    p.route = @[q]
                    while q != start:
                      q = p.parent[q]
                      p.route.add q
                    let c = p.view.center(e.node)
                    s.fx.pulse(c, 70, 45, theme.gold)
                    s.fx.particles.burst(v.rng, c, 80, 6, theme.gold)
                    v.audio.thock(0.3, pan = (i - 1).float32 * 0.7, pitch = 0.65)
                    break
                if p.found < 0 and f mod 8 == 4 * (i mod 2) and p.count > 0:
                  v.audio.thock(0.13, pan = (i - 1).float32 * 0.7)
              if i == 0: p.view.drawGrid(s.cost, proc(c: int): Color = (if c < 0: theme.wall else: theme.floor))
              else: p.view.drawGrid(s.cost, terrainColor)
              p.view.drawGrid(p.settled)
              p.view.draw(p.fm, v.frame, p.settled)
              if p.route.len > 0: p.view.drawPath(p.route, theme.gold)
              p.view.highlight(start, theme.start, v.frame)
              p.view.highlight(goal, theme.goal, v.frame)
              let b = p.view.bounds
              text(p.name, Vector2(x: b.x, y: b.y - 42), 30, theme.gold)
              text(p.sub, Vector2(x: b.x + b.width, y: b.y - 32), 18, theme.dim, TopRight)
              let stat = "settled " & $p.count & (if p.found >= 0: (if i == 0: "   steps " else: "   cost ") & $p.found else: "")
              text(stat, Vector2(x: b.x, y: b.y + b.height + 12), 22, if p.found >= 0: theme.ok else: theme.text)
            s.fx.update()
            s.fx.draw())

# ---------------------------------------------------------------------------
# 26: maximum flow

proc maxFlow*(v: Vis): Chapter =
  const k = 14
  type S = ref object
    fv: GraphView
    augment: seq[seq[int]]
    cut: seq[(int, int)]
    side: seq[bool]
    edgeOf: Table[(int, int), int]
  let s = S()
  var edges: seq[(int, int)]
  for c in 0 .. 1:
    for i in 0 ..< k:
      for _ in 0 ..< 3:
        let j = v.rng.rand(k - 1)
        if j != i: edges.add (c * k + min(i, j), c * k + max(i, j))
  for _ in 0 ..< 3: edges.add (v.rng.rand(k - 1), k + v.rng.rand(k - 1))
  edges = edges.deduplicate
  s.fv = initGraphView(seed = 3, labelSize = 0)
  for i in 0 ..< 2 * k: s.fv.addNode(i, radius = 12)
  var net = initFlowNet(2 * k)
  for i, (a, b) in edges:
    s.fv.addEdge(a, b, color = withAlpha(theme.dim, 0.6), width = 2)
    s.edgeOf[(a, b)] = i
    s.edgeOf[(b, a)] = i
    net.addEdge(a, b, 1, undirected = true)
  s.fv.forceStep(Rectangle(x: 140, y: 230, width: v.width - 760, height: v.height - 330), iterations = 800,
                 length = 140, repel = 40000, gravity = 0.004)
  s.fv.snap()
  for (path, _) in augmentingPaths(net, 0, 2 * k - 1): s.augment.add path
  s.cut = net.cutEdges(0)
  s.side = net.minCutSide(0)
  Chapter(clrs: "Chapter 26", title: "Maximum flow, minimum cut",
          note: "augmentingPaths(net, s, t): push along shortest residual paths; when none is left, the saturated edges are the cut.",
          seconds: 8.5,
          draw: proc(v: Vis, f: int) =
            let per = v.seconds(1.6)
            let n = clamp((f - v.seconds(0.6)) div per + 1, 0, s.augment.len)
            for i in 0 ..< n:
              let path = s.augment[i]
              for j in 1 ..< path.len:
                let e = s.edgeOf[(path[j - 1], path[j])]
                s.fv.edges[e].color = theme.gold
                s.fv.edges[e].width = 5
            if n > 0 and f == v.seconds(0.6) + (n - 1) * per:
              v.audio.thock(0.28, pitch = 0.75)
            let cutShown = f >= v.seconds(0.6) + s.augment.len * per
            if n > 0 and not cutShown: s.fv.highlight(s.augment[n - 1]) else: s.fv.highlight([])
            for i in 0 ..< s.fv.len:
              s.fv[i].color = if cutShown: (if s.side[i]: rgb(0x5f9ed8) else: rgb(0xe0a050)) else: DefaultNode
            s.fv[0].color = theme.start
            s.fv[s.fv.len - 1].color = theme.goal
            if cutShown:
              if f == v.seconds(0.6) + s.augment.len * per: v.audio.thock(0.32, pitch = 0.6)
              for (a, b) in s.cut:
                let e = s.edgeOf[(a, b)]
                s.fv.edges[e].color = theme.bad
                s.fv.edges[e].width = 8
            s.fv.draw()
            v.hud(TopRight, 360):
              h.title = "Edmonds–Karp"
              h.stat("flow", n)
              h.stat("augmenting paths", $n & " / " & $s.augment.len)
              if cutShown:
                h.stat("cut edges", s.cut.len)
                let a = s.side.countIt(it)
                h.stat("sides", $a & " × " & $(s.side.len - a)))
