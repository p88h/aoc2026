## scene3d demo: ~25k lit voxels of a noise terrain, a translucent lake, a
## shortest-path trail with a walker, height bars, and the three camera rigs
## (orbit, keyframed path, follow). Mouse: drag to orbit, wheel to zoom.

import vislib

const window* = when defined(v93small): WindowCfg(title: "scene3d demo", hold: 1, width: 1280, height: 720)
                else: WindowCfg(title: "scene3d demo", hold: 1)

const
  N = 140          # terrain is N x N columns
  Sea = 9          # water level
  OrbitEnd = 300
  PathEnd = 480
  Total = 720

type State = ref object
  height, hist: Grid[int]
  trail: seq[Pos]
  land, water, marks: Voxels
  light: Lighting
  beaconMesh: Mesh            # the model below doesn't own its mesh
  beacon: ModelFromMesh
  orbit, fly, follow: CameraRig
  lo, hi: Vector3

func lattice(x, y, seed: int): float32 =
  var h = cast[uint32](int32(x)) * 0x27d4eb2d'u32 xor cast[uint32](int32(y)) * 0x165667b1'u32 xor
          cast[uint32](int32(seed)) * 0x9e3779b9'u32
  h = (h xor (h shr 15)) * 0x85ebca6b'u32
  h = h xor (h shr 13)
  float32(h and 0xffff) / 65535

func noise(x, y: float32, seed: int): float32 =
  let (ix, iy) = (int(floor(x)), int(floor(y)))
  let (fx, fy) = (x - ix.float32, y - iy.float32)
  let (sx, sy) = (fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy))
  let a = lattice(ix, iy, seed) + (lattice(ix + 1, iy, seed) - lattice(ix, iy, seed)) * sx
  let b = lattice(ix, iy + 1, seed) + (lattice(ix + 1, iy + 1, seed) - lattice(ix, iy + 1, seed)) * sx
  a + (b - a) * sy

func terrain(x, y: int): int =
  var (amp, freq, sum) = (1'f32, 1 / 28'f32, 0'f32)
  for o in 0 ..< 4:
    sum += amp * noise(x.float32 * freq, y.float32 * freq, o)
    amp *= 0.5
    freq *= 2
  int(2 + pow(sum / 1.875, 1.6) * 30)

func heatColor(t: float32): Color =
  ## black-red-orange-yellow-white
  const stops = [(0'f32, (20, 10, 40)), (0.3'f32, (150, 20, 30)), (0.55'f32, (235, 90, 20)),
                 (0.8'f32, (250, 210, 60)), (1'f32, (255, 255, 235))]
  let t = clamp(t, 0, 1)
  for i in 0 ..< stops.high:
    let (t0, c0) = stops[i]
    let (t1, c1) = stops[i + 1]
    if t <= t1:
      let k = (t - t0) / (t1 - t0)
      return Color(r: uint8(c0[0].float32 + (c1[0] - c0[0]).float32 * k),
                   g: uint8(c0[1].float32 + (c1[1] - c0[1]).float32 * k),
                   b: uint8(c0[2].float32 + (c1[2] - c0[2]).float32 * k), a: 255)
  White

proc shortestTrail(g: Grid[int], src, dst: Pos): seq[Pos] =
  ## Dijkstra where climbing is expensive and wading more so.
  var dist = newGrid[int](g.w, g.h, high(int))
  var prev = newGrid[Pos](g.w, g.h, (-1, -1))
  var q = initHeapQueue[(int, Pos)]()
  dist[src] = 0
  q.push((0, src))
  while q.len > 0:
    let (d, p) = q.pop()
    if p == dst: break
    if d > dist[p]: continue
    for n in g.neighbors(p):
      let c = d + 1 + 4 * abs(g[n] - g[p]) + (if g[n] < Sea: 8 else: 0)
      if c < dist[n]:
        dist[n] = c
        prev[n] = p
        q.push((c, n))
  var p = dst
  while p != (-1, -1):
    result.add p
    p = prev[p]
  result.reverse()

proc trailPoints(s: State, upto: int): seq[Vector3] =
  ## Stair-stepped polyline over the column tops (axis-aligned segments).
  for i in 0 .. min(upto, s.trail.high):
    let p = s.trail[i]
    let top = max(s.height[p], Sea).float32 + 0.25
    if i > 0:
      let q = s.trail[i - 1]
      let mid = Vector3(x: (p.x + q.x) / 2, y: max(s.height[q], Sea).float32 + 0.25, z: (p.y + q.y) / 2)
      result.add mid
      result.add Vector3(x: mid.x, y: top, z: mid.z)
    result.add gridToRl(p, top)

proc init*(v: Vis): State =
  result = State(height: newGrid[int](N, N), land: newVoxels(32768), water: newVoxels(8192),
                 marks: newVoxels(4096), light: initLighting(Color(r: 70, g: 72, b: 88, a: 255)))
  let s = result
  var top = 0
  for p in s.height.positions:
    s.height[p] = terrain(p.x, p.y)
    top = max(top, s.height[p])
  # Only the visible shell: each column down to its lowest 4-neighbour.
  for p, h in s.height:
    var low = h - 1
    for d in Dirs4: low = min(low, s.height.get(p + d, 0))
    for k in max(low, 0) ..< h:
      s.land.add(gridToRl(p, k.float32 + 0.5), heatColor(k / top))
    if h < Sea:
      s.water.addBox(gridToRl(p.x.float32 - 0.5, p.y.float32 - 0.5, h), gridToRl(p.x.float32 + 0.5, p.y.float32 + 0.5, Sea.float32 - 0.1),
                     Color(r: 40, g: 130, b: 230, a: 110))
  s.trail = shortestTrail(s.height, (4, 4), (N - 5, N - 5))
  s.beaconMesh = genMeshCylinder(0.7, 8, 24)
  s.beacon = loadModelFromMesh(s.beaconMesh)
  s.light.apply(s.beacon)
  # A 12x12 histogram of terrain heights, shown as bars next to the map.
  s.hist = newGrid[int](12, 12)
  var cnt = newGrid[int](12, 12)
  for p, h in s.height:
    s.hist[p.x * 12 div N, p.y * 12 div N] += h
    inc cnt[p.x * 12 div N, p.y * 12 div N]
  for p, n in cnt: s.hist[p] = s.hist[p] div n

  s.lo = Vector3(x: -0.5, y: 0, z: -0.5)
  s.hi = Vector3(x: N - 0.5, y: top.float32, z: N - 0.5)
  s.light.studio(s.lo, s.hi)
  s.light.fogColor = v.cfg.background
  s.light.fogDensity = 0.002
  s.orbit = orbitRig(Vector3(), 1, 0.8, period = 1200, fovy = 40, phase = 0.6)
  s.orbit.fitBounds(s.lo, s.hi, 0.7)
  let c = (s.lo + s.hi) * 0.5
  s.follow = followRig(Vector3(x: -20, y: 24, z: -26), smoothing = 0.06, fovy = 50)
  s.follow.fitBounds(s.lo, s.hi)
  s.follow.offset = normalize(s.follow.offset) * 45   # closer than fitted; planes follow
  let goal = s.trail[^1]
  let head = gridToRl(goal, max(s.height[goal], Sea).float32 + 0.9)  # walker at PathEnd
  s.fly = pathRig([
    CamKey(frame: OrbitEnd, position: s.orbit.update(OrbitEnd).position, target: c, fovy: 40),
    CamKey(frame: OrbitEnd + 90, position: c + Vector3(x: -40, y: 60, z: 110), target: c + Vector3(z: 30), fovy: 50),
    # ends where the follow rig starts, for a seamless handover
    CamKey(frame: PathEnd, position: head + s.follow.offset, target: head, fovy: 50)])
  s.fly.fitBounds(s.lo, s.hi)

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  let shown = min(s.trail.high, f * s.trail.len div (PathEnd - 60))
  let head = gridToRl(s.trail[shown], max(s.height[s.trail[shown]], Sea).float32 + 0.9)
  var rig = if f < OrbitEnd: s.orbit.addr elif f < PathEnd: s.fly.addr else: s.follow.addr
  rig[].interact(v)
  let cam = rig[].update(f, if f < OrbitEnd: (s.lo + s.hi) * 0.5 else: head)
  s.light.update(cam)

  s.marks.clear()
  s.marks.heightBars(s.hist, proc(n: int): Color = heatColor(n / 20), hScale = 1.5,
                     origin = Vector3(x: N + 8, y: 0, z: N / 2 - 6), gap = 0.15)
  s.marks.addPath(s.trailPoints(shown), Color(r: 80, g: 255, b: 200, a: 255), 0.45)
  s.water.sortBackToFront(cam.position)

  view3D(rig[]):
    s.land.draw(s.light)
    s.marks.draw(s.light)
    s.light.lit:
      drawSphere(head, 0.9, 16, 24, Color(r: 255, g: 60, b: 200, a: 255))
      let start = s.trail[0]
      drawCube(gridToRl(start, max(s.height[start], Sea).float32 + 0.8), 1.6, 1.6, 1.6, Color(r: 80, g: 255, b: 200, a: 255))
    let goal = s.trail[^1]
    drawModel(Model(s.beacon), gridToRl(goal, max(s.height[goal], Sea).float32 + 2), 1, Gold)
    drawPath(s.trailPoints(s.trail.high)[shown * 3 .. ^1], Color(r: 80, g: 255, b: 200, a: 90))
    drawBounds(s.lo, s.hi, Color(r: 120, g: 120, b: 160, a: 120))
    drawAxes(s.lo, 12, 0.25, grid = true)
    transparentPass:
      s.water.draw(s.light)

  let mode = if f < OrbitEnd: "orbit" elif f < PathEnd: "path" else: "follow"
  v.term.writeln("scene3d  " & $(s.land.len + s.water.len + s.marks.len) & " voxels  camera: " & mode, White)
  v.term.writeln("trail " & $(shown + 1) & "/" & $s.trail.len, Color(r: 80, g: 255, b: 200, a: 255))
  f >= Total
