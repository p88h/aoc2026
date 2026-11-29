## Example for core/graph and core/effects: a force-directed random graph with
## a shortest path lighting up node by node (particle bursts and pulses on a
## timeline, ember trails accumulating on a Canvas), and a layered DAG
## tweening into place.
import std/random
import vislib

const window* = WindowCfg(title: "graph + effects demo", hold: 0)
const total = 720

proc areas(v: Vis): (Rectangle, Rectangle) =
  let (w, h) = (v.width, v.height)
  (Rectangle(x: 0.02 * w, y: 0.075 * h, width: 0.585 * w, height: 0.89 * h),
   Rectangle(x: 0.635 * w, y: 0.11 * h, width: 0.345 * w, height: 0.815 * h))

type State = ref object
  g, dag: GraphView
  fx: Effects
  embers: ParticleSystem   ## additive squares, drawn into `trails`
  trails: Canvas
  path: seq[int]
  shown: int          ## path nodes highlighted so far

proc bfs(g: GraphView, src, dst: int): seq[int] =
  var prev = newSeq[int](g.len)
  for p in prev.mitems: p = -2
  prev[src] = -1
  var q = @[src]
  var i = 0
  while i < q.len:
    let u = q[i]
    inc i
    for e in g.edges:
      for (a, b) in [(e.a, e.b), (e.b, e.a)]:
        if a == u and prev[b] == -2:
          prev[b] = u
          q.add b
  var u = dst
  while u >= 0:
    result.insert(u, 0)
    u = prev[u]

proc init*(v: Vis): State =
  result = State(g: initGraphView(seed = 7, labelSize = 14), dag: initGraphView(seed = 3, labelSize = 18),
                 fx: initEffects(gravity = Vector2(y: 0.08), additive = true),
                 embers: initParticles(2000, v.areas[0], Vector2(y: -0.02), 0.01, Quad, additive = true),
                 trails: newCanvas(v))
  # random tree with sparse int keys (100, 107, 114, ...) + a few chords by index
  template key(i: int): int = 100 + 7 * i
  for i in 0 ..< 60:
    result.g.addNode(key(i), color = (if i == 0: Lime else: DefaultNode), radius = 11)
  for i in 1 ..< 60: result.g.addEdge(key(i), key(v.rng.rand(i - 1)))
  for _ in 0 ..< 14:
    let a = v.rng.rand(59)
    let b = v.rng.rand(59)
    if a != b: result.g.link(a, b, color = fade(SkyBlue, 0.5), curved = true)
  doAssert result.g.node(key(59)) == 59 and result.g[59].key == $key(59)
  var far = 59
  for i in 1 ..< 60:
    if bfs(result.g, 0, i).len > bfs(result.g, 0, far).len: far = i
  result.g[far].color = Red
  result.path = bfs(result.g, 0, far)
  # DAG with string keys, edges only to later layers
  const names = "abcdefghijklmnopqrstuvwx"
  let area = v.areas[1]
  for c in names: result.dag.addNode($c, Vector2(x: area.x, y: area.y + area.height / 2), color = Orange, radius = 16)
  for i in 0 ..< names.len - 1:
    for _ in 0 .. v.rng.rand(1):
      let j = min(names.high, i + 1 + v.rng.rand(5))
      result.dag.addEdge($names[i], $names[j], directed = true, curved = j - i > 3, width = 2)

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  let (left, right) = v.areas
  # timeline
  if f == 30: s.dag.layeredLayout(s.dag.dagLayers, right)
  if f == 420: s.dag.layeredLayout(s.dag.dagLayers, right, vertical = true)
  if f >= 150 and (f - 150) mod 12 == 0 and s.shown < s.path.len:
    inc s.shown
    s.g.highlight(s.path[0 ..< s.shown])
    let p = s.g[s.path[s.shown - 1]].pos
    s.fx.particles.burst(v.rng, p, 30, 5, Gold, life = 40, size = 3)
    s.fx.pulse(p, 60, 36, Gold)
    if s.shown == s.path.len:
      s.fx.particles.burst(v.rng, p, 300, 14, Red, life = 90, size = 5, colorEnd = fade(Orange, 0))
      s.fx.pulse(p, 220, 70, Red, Diamond, 6)
      s.fx.shake(18, 45)
      s.fx.shake(8, 20)    # ignored: weaker than the running shake
      for i in s.path:
        s.embers.burst(v.rng, s.g[i].pos, 10, 2.5, fade(Orange, 0.25), life = 120, size = 2, sizeEnd = 1)
  if f > 0 and f mod 90 == 0:
    let i = v.rng.rand(s.dag.len - 1)
    s.fx.pulse(s.dag[i].pos, 50, 40, SkyBlue, Box, 3)
    s.fx.particles.burst(v.rng, s.dag[i].pos, 40, 6, SkyBlue, spread = 1.0, angle = -PI / 2)

  s.g.forceStep(left, iterations = 2, length = 90 * v.height / 1080, repel = 5000 * v.height / 1080)
  s.dag.tween(0.06)
  s.fx.update()
  s.embers.update()
  if s.embers.len > 0:
    s.trails.draw:
      s.embers.draw(restore = CustomSeparate)
      drawCircleLines(s.g[s.path[^1]].pos, 30, fade(Red, 0.05))   # premultiplied again

  beginMode2D(s.fx.camera)
  drawRectangleLines(left, 1, fade(Gray, 0.3))
  drawRectangleLines(right, 1, fade(Gray, 0.3))
  s.trails.blit()
  s.g.draw()
  s.dag.draw()
  s.fx.draw()
  endMode2D()

  text("force layout · BFS path " & $s.shown & "/" & $s.path.len, Vector2(x: left.x, y: 12), 28, Gold)
  text("layered DAG", Vector2(x: right.x, y: 12), 28, Orange)
  let hit = s.g.pick(s.g[s.path[^1]].pos + Vector2(x: 5))
  let hov = s.dag.pick(v.mouse)
  text("pick(target) = " & $hit & "  hover = " & (if hov >= 0: s.dag[hov].key else: "-") &
       "  particles " & $s.fx.particles.len & " + " & $s.embers.len, Vector2(x: left.x, y: v.height - 6), 20, LightGray, BottomLeft)
  fadeInOut(v.area, f, total, 30)  # ends faded: the window config skips the hold
  f >= total - 1
