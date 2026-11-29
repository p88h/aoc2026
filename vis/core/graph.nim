## Node-link diagrams: nodes with keys and labels, straight / curved /
## directed edges, a highlighted path, layered (DAG) and force-directed
## layouts, picking and position tweening.
##
## Nodes have a key (string, or int stored as its decimal string) and an
## index (what `addNode` / `node` return, 0 ..< len). `addNode`, `node` and
## `addEdge` take keys; everything else (`link`, `highlight`, `place`, `g[i]`,
## layouts, `pick`) uses indices. Unplaced nodes (created by `addEdge`
## without a position) are not drawn or picked until a layout places them.
## Layouts write `target`; `tween` moves `pos` towards it, `snap` jumps.
##
##   var g = initGraphView()
##   for (a, b) in pairs: g.addEdge(a, b, directed = true)   # creates nodes
##   g.layeredLayout(g.dagLayers, v.area)
##   ... each frame: g.tween(); g.draw()

import std/[tables, sets, random, math, algorithm]
import raylib, raymath, asciiray

type
  GraphNode* = object
    key*, label*: string
    pos*, target*: Vector2
    color*: Color
    radius*: float32
    fixed*: bool                 ## force layout leaves it alone
    placed: bool                 ## has a position (else layouts/scatter place it)

  GraphEdge* = object
    a*, b*: int                  ## node indices
    color*: Color
    width*: float32
    directed*, curved*: bool

  GraphView* = object
    nodes*: seq[GraphNode]
    edges*: seq[GraphEdge]       ## add via addEdge / link; style fields may be edited
    path*: seq[int]              ## highlighted node indices, in order
    pathColor*: Color
    labelSize*: int32            ## px, 0 hides labels
    labelColor*: Color
    rng*: Rand                   ## initial placement
    index: Table[string, int]
    edgeSet: HashSet[(int, int)] ## both directions, for path segments without an edge
    pathEdges: HashSet[(int, int)]
    onPath: HashSet[int]
    vel, force: seq[Vector2]     ## force layout state / scratch

const
  DefaultNode* = Color(r: 0x5f, g: 0x9e, b: 0xd8, a: 255)
  DefaultEdge* = Color(r: 0x70, g: 0x74, b: 0x8c, a: 200)

proc initGraphView*(seed = 1, labelSize = 16'i32, pathColor = Gold, labelColor = RayWhite): GraphView =
  ## An empty graph; `seed` drives the initial random placement.
  GraphView(rng: initRand(seed), labelSize: labelSize, pathColor: pathColor, labelColor: labelColor)

func len*(g: GraphView): int {.inline.} = g.nodes.len
proc `[]`*(g: GraphView, i: int): lent GraphNode {.inline.} = g.nodes[i]
proc `[]`*(g: var GraphView, i: int): var GraphNode {.inline.} = g.nodes[i]

func node*(g: GraphView, key: string): int =
  ## Index of the node with `key`, or -1.
  g.index.getOrDefault(key, -1)
func node*(g: GraphView, key: int): int = g.node($key)

proc addNode*(g: var GraphView, key: string, color = DefaultNode, label = key, radius = 10'f32): int {.discardable.} =
  ## Index of the node `key`, created (unplaced) if missing. Existing nodes are
  ## returned unchanged.
  result = g.index.getOrDefault(key, -1)
  if result >= 0: return
  result = g.nodes.len
  g.index[key] = result
  g.nodes.add GraphNode(key: key, label: label, color: color, radius: radius)
  g.vel.add Vector2()
  g.force.add Vector2()

proc addNode*(g: var GraphView, key: string, pos: Vector2, color = DefaultNode, label = key,
              radius = 10'f32): int {.discardable.} =
  ## As above, placing a new node at `pos`.
  let isNew = g.node(key) < 0
  result = g.addNode(key, color, label, radius)
  if isNew:
    g.nodes[result].pos = pos
    g.nodes[result].target = pos
    g.nodes[result].placed = true

proc addNode*(g: var GraphView, key: int, color = DefaultNode, label = $key, radius = 10'f32): int {.discardable.} =
  g.addNode($key, color, label, radius)
proc addNode*(g: var GraphView, key: int, pos: Vector2, color = DefaultNode, label = $key,
              radius = 10'f32): int {.discardable.} =
  g.addNode($key, pos, color, label, radius)

proc link*(g: var GraphView, ia, ib: int, color = DefaultEdge, width = 2'f32,
           directed = false, curved = false) =
  ## Edge between node *indices* `ia` and `ib` (must exist).
  doAssert ia in 0 ..< g.nodes.len and ib in 0 ..< g.nodes.len, "link: node index out of range"
  g.edges.add GraphEdge(a: ia, b: ib, color: color, width: width, directed: directed, curved: curved)
  g.edgeSet.incl (ia, ib)
  g.edgeSet.incl (ib, ia)

proc addEdge*[K: string | int](g: var GraphView, a, b: K, color = DefaultEdge, width = 2'f32,
                               directed = false, curved = false) =
  ## Edge between node *keys* `a` and `b`, creating missing (unplaced) nodes.
  g.link(g.addNode(a), g.addNode(b), color, width, directed, curved)

proc place*(g: var GraphView, i: int, pos: Vector2) =
  ## Moves node `i` to `pos` immediately (target too).
  g.nodes[i].pos = pos
  g.nodes[i].target = pos
  g.nodes[i].placed = true

proc highlight*(g: var GraphView, path: openArray[int]) =
  ## Highlights a path of node indices (edges between consecutive nodes are
  ## drawn in `pathColor`, a straight segment where no edge exists).
  g.path = @path
  g.pathEdges.clear()
  g.onPath.clear()
  for i in path: g.onPath.incl i
  for i in 1 ..< path.len:
    g.pathEdges.incl (path[i-1], path[i])
    g.pathEdges.incl (path[i], path[i-1])

proc pick*(g: GraphView, p: Vector2, slack = 4'f32): int =
  ## Index of the topmost placed node under `p` (within radius + `slack`), or -1.
  for i in countdown(g.nodes.high, 0):
    if g.nodes[i].placed and distance(g.nodes[i].pos, p) <= g.nodes[i].radius + slack: return i
  -1

# ---------------------------------------------------------------------------
# Layouts

proc scatter*(g: var GraphView, area: Rectangle, all = false) =
  ## Places unplaced nodes (all with `all`) uniformly at random inside `area`.
  for n in g.nodes.mitems:
    if n.placed and not all: continue
    n.pos = Vector2(x: area.x + n.radius + g.rng.rand(1.0).float32 * max(0, area.width - 2 * n.radius),
                    y: area.y + n.radius + g.rng.rand(1.0).float32 * max(0, area.height - 2 * n.radius))
    n.target = n.pos
    n.placed = true

proc snap*(g: var GraphView) =
  ## Moves every node to its target.
  for n in g.nodes.mitems: n.pos = n.target

proc tween*(g: var GraphView, rate = 0.12'f32, eps = 0.25'f32): bool {.discardable.} =
  ## Moves nodes a fraction `rate` towards their targets; true while any moves.
  for n in g.nodes.mitems:
    let d = n.target - n.pos
    if lengthSqr(d) > eps * eps:
      n.pos = n.pos + d * rate
      result = true
    else:
      n.pos = n.target

proc dagLayers*(g: GraphView, sweeps = 4): seq[seq[int]] =
  ## Layers by longest path from the sources (edges taken as a -> b), ordered
  ## within layers by a few barycentre sweeps to reduce crossings. Nodes on
  ## cycles end up in the last layer.
  let n = g.nodes.len
  var indeg = newSeq[int](n)
  var succ, pred = newSeq[seq[int]](n)
  for e in g.edges:
    succ[e.a].add e.b
    pred[e.b].add e.a
    inc indeg[e.b]
  var depth = newSeq[int](n)
  var queue: seq[int]
  for i in 0 ..< n:
    if indeg[i] == 0: queue.add i
  var seen = 0
  while seen < queue.len:
    let u = queue[seen]
    inc seen
    for w in succ[u]:
      depth[w] = max(depth[w], depth[u] + 1)
      dec indeg[w]
      if indeg[w] == 0: queue.add w
  if n == 0: return
  var maxDepth = 0
  for d in depth: maxDepth = max(maxDepth, d)
  for i in 0 ..< n:
    if indeg[i] > 0: depth[i] = maxDepth + 1
  result = newSeq[seq[int]](max(depth) + 1)
  for i in 0 ..< n: result[depth[i]].add i
  var order = newSeq[float](n)
  for layer in result:
    for k, i in layer: order[i] = k.float
  for s in 0 ..< sweeps:
    let down = s mod 2 == 0
    for k in 1 ..< result.len:
      let l = if down: k else: result.len - 1 - k
      var keyed: seq[(float, int)]
      for i in result[l]:
        var sum, cnt = 0.0
        for j in (if down: pred[i] else: succ[i]):
          sum += order[j]
          cnt += 1
        keyed.add ((if cnt > 0: sum / cnt else: order[i]), i)
      keyed.sort()
      for p, (_, i) in keyed:
        result[l][p] = i
        order[i] = p.float

proc layeredLayout*(g: var GraphView, layers: openArray[seq[int]], area: Rectangle, vertical = false) =
  ## Targets: layer i in column i of `area` (row i with `vertical`), nodes
  ## spread evenly along it. Unplaced nodes jump there.
  let nl = max(1, layers.len)
  for li, layer in layers:
    for k, i in layer:
      let u = (li.float32 + 0.5) / nl.float32
      let w = (k.float32 + 0.5) / layer.len.float32
      let t = if vertical: Vector2(x: area.x + w * area.width, y: area.y + u * area.height)
              else: Vector2(x: area.x + u * area.width, y: area.y + w * area.height)
      g.nodes[i].target = t
      if not g.nodes[i].placed: g.place(i, t)

proc forceStep*(g: var GraphView, bounds: Rectangle, iterations = 1, attract = 0.02'f32,
                repel = 3000'f32, length = 50'f32, gravity = 0.01'f32, damping = 0.85'f32,
                maxStep = 12'f32) =
  ## Force-directed layout: edges are springs of rest `length` (stiffness
  ## `attract`), all node pairs repel with `repel`/d², a weak `gravity` pulls
  ## to the centre of `bounds`. Unplaced nodes are scattered first (seeded).
  ## Moves `pos` (and `target`) directly and keeps nodes inside `bounds`
  ## (centred where a node is wider than them); deterministic.
  g.scatter(bounds)
  let n = g.nodes.len
  let c = Vector2(x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2)
  template force: untyped = g.force
  for _ in 0 ..< iterations:
    for i in 0 ..< n: force[i] = (c - g.nodes[i].pos) * gravity
    for i in 0 ..< n:
      for j in i + 1 ..< n:
        var d = g.nodes[i].pos - g.nodes[j].pos
        var d2 = lengthSqr(d)
        if d2 < 0.01:   # coincident: push apart along a fixed direction
          d = Vector2(x: cos(i.float32 * 2.4), y: sin(i.float32 * 2.4))
          d2 = 1
        let f = d * (repel / (d2 * sqrt(d2)))
        force[i] += f
        force[j] -= f
    for e in g.edges:
      if e.a == e.b: continue
      let d = g.nodes[e.b].pos - g.nodes[e.a].pos
      let len = max(0.01'f32, length(d))
      let f = d * (attract * (len - length) / len)
      force[e.a] += f
      force[e.b] -= f
    for i in 0 ..< n:
      template nd: untyped = g.nodes[i]
      if nd.fixed: continue
      g.vel[i] = (g.vel[i] + force[i]) * damping
      if length(g.vel[i]) > maxStep: g.vel[i] = normalize(g.vel[i]) * maxStep
      let r = nd.radius
      let lo = Vector2(x: min(bounds.x + r, c.x), y: min(bounds.y + r, c.y))
      let hi = Vector2(x: max(bounds.x + bounds.width - r, c.x), y: max(bounds.y + bounds.height - r, c.y))
      nd.pos = clamp(nd.pos + g.vel[i], lo, hi)
      nd.target = nd.pos

# ---------------------------------------------------------------------------
# Drawing

proc drawEdge(g: GraphView, e: GraphEdge, color: Color, width: float32) =
  if not (g.nodes[e.a].placed and g.nodes[e.b].placed): return
  let pa = g.nodes[e.a].pos
  let pb = g.nodes[e.b].pos
  let d = pb - pa
  let len = length(d)
  if len < 0.5: return
  var tip = pb - d * (g.nodes[e.b].radius / len)   # arrow tip on the target's rim
  var dir = d / len
  if e.curved:
    let ctrl = (pa + pb) * 0.5 + Vector2(x: -d.y, y: d.x) * 0.2   # bulges to the left of a -> b
    drawSplineSegmentBezierQuadratic(pa, ctrl, pb, width, color)
    dir = normalize(pb - ctrl)
    tip = pb - dir * g.nodes[e.b].radius
  else:
    drawLine(pa, pb, width, color)
  if e.directed:
    let s = 5 + 2.5 * width
    let back = tip - dir * s
    let side = Vector2(x: -dir.y, y: dir.x) * (s * 0.5)
    drawTriangle(tip, back - side, back + side, color)

proc draw*(g: GraphView) =
  ## Edges, then the highlighted path, then nodes, then labels (placed
  ## nodes only).
  for e in g.edges:
    if (e.a, e.b) notin g.pathEdges: g.drawEdge(e, e.color, e.width)
  for e in g.edges:
    if (e.a, e.b) in g.pathEdges: g.drawEdge(e, g.pathColor, e.width + 2)
  for k in 1 ..< g.path.len:
    let (a, b) = (g.path[k-1], g.path[k])
    if (a, b) notin g.edgeSet and g.nodes[a].placed and g.nodes[b].placed:
      drawLine(g.nodes[a].pos, g.nodes[b].pos, 4, g.pathColor)
  for i, n in g.nodes:
    if not n.placed: continue
    if i in g.onPath: drawCircle(n.pos, n.radius + 4, g.pathColor)
    drawCircle(n.pos, n.radius, n.color)
  if g.labelSize <= 0: return
  for n in g.nodes:
    if not n.placed or n.label.len == 0: continue
    let w = measure(n.label, g.labelSize).x
    if w <= 1.8 * n.radius:
      text(n.label, n.pos, g.labelSize, g.labelColor, Center)
    else:
      text(n.label, n.pos + Vector2(y: n.radius + 2), g.labelSize, g.labelColor, Top)
