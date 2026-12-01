## 3D toolkit for voxel / cube / heightmap days.
##
## Coordinates. raylib is y-up and right-handed; puzzles usually are z-up
## (x, y on the ground, z height) or top-down grids (col, row). Convert at the
## edge and stay in raylib space for drawing:
##
## * `toRl(x, y, z)` = (x, z, -y): z-up puzzle space, handedness preserved
##   (2022 used (x, z, y), which mirrors the scene).
## * `gridToRl(col, row, h)` = (col, h, row): a top-down grid seen from above
##   looks like the ASCII map (row 0 at the far edge, columns to the right).
##
## What to use when:
##
## * `Voxels` – instanced cubes/boxes with per-instance colour, lit, one draw
##   call per batch. Use for anything above a few hundred cubes (100k is fine).
## * `drawCube`/`drawSphere` (raylib immediate mode) – fine below ~2k shapes.
##   Unlit by default; inside `lit(l): ...` cubes, spheres and planes get the
##   same lighting (other shapes don't emit normals, keep them outside).
## * `drawPath`, `drawAxes`, `drawBounds` – unlit lines/tubes for overlays.
##
## Per frame: `cam = rig.update(v.frame)`, `l.update(cam)`, then draw inside
## `view3D(rig): ...`, which also applies the rig's clip planes (after
## `fitBounds` they follow the scene size and camera distance, so big scenes
## need no scaling hacks and zooming out doesn't clip).
##
## Mouse control (`interact`) only acts while `step` runs, i.e. not while the
## viewer is paused or holding the last frame.

import std/[math, algorithm]
import raylib, raymath, rlgl
import viewer, common

export raymath except lerp, remap  # anim's pure-Nim versions instead

# ---------------------------------------------------------------------------
# Coordinates

func toRl*(x: SomeNumber, y, z: distinct SomeNumber): Vector3 {.inline.} =
  ## z-up puzzle coordinates to raylib's y-up: (x, z, -y).
  Vector3(x: x.float32, y: z.float32, z: -y.float32)

func gridToRl*(col: SomeNumber, row: distinct SomeNumber, h: distinct SomeNumber = 0): Vector3 {.inline.} =
  ## Top-down grid cell (col, row) at height h: (col, h, row).
  Vector3(x: col.float32, y: h.float32, z: row.float32)

func gridToRl*(p: Pos, h: SomeNumber = 0): Vector3 {.inline.} =
  ## As above, for a `Pos`.
  Vector3(x: p.x.float32, y: h.float32, z: p.y.float32)

# ---------------------------------------------------------------------------
# Camera rigs

type
  RigKind* {.pure.} = enum OrbitRig, FollowRig, PathRig

  CamKey* = object
    ## A keyframe of a path rig.
    frame*: int
    position*, target*: Vector3
    fovy*: float32 = 45

  CameraRig* = object
    ## Camera driven by the frame index only (deterministic). `update` returns
    ## the camera for a frame; `view3D(rig)` draws with it.
    kind*: RigKind
    center*: Vector3          ## orbit: centre (and default target)
    distance*, height*: float32  ## orbit: horizontal radius, height above centre
    period*: int              ## orbit: frames per revolution (0 = fixed)
    phase*: float32           ## orbit: start angle (radians)
    offset*: Vector3          ## follow: camera position relative to the target
    smoothing*: float32       ## follow: fraction of the way to the focus per frame (1 = locked)
    keys*: seq[CamKey]        ## path: keyframes sorted by frame
    ease*: proc(t: float32): float32 {.nimcall.}  ## path: easing per segment (any anim.nim Easing)
    fovy*: float32
    projection*: CameraProjection
    near*, far*: float32      ## clip planes (0 = raylib defaults 0.05 / 4000); kept fitted by `update` after `fitBounds`
    interactive*: bool        ## set by `interact`; mouse orbit/zoom on top of the rig
    yaw, pitch: float32
    zoom: float32
    smooth: Vector3
    fitCenter: Vector3        # bounds from fitBounds (fitRadius 0 = not fitted)
    fitRadius: float32
    lastFrame: int
    cam*: Camera3D            ## result of the last `update`

func easeSmooth(t: float32): float32 = t * t * (3 - 2 * t)

func orbitRig*(center: Vector3, distance, height: float32, period = 0, fovy = 45'f32, phase = 0'f32): CameraRig =
  ## Circles `center` at `distance` (horizontal) and `height`, one revolution
  ## every `period` frames.
  CameraRig(kind: OrbitRig, center: center, distance: distance, height: height, period: period,
            fovy: fovy, phase: phase, zoom: 1, lastFrame: -2)

func followRig*(offset: Vector3, smoothing = 0.08'f32, fovy = 45'f32): CameraRig =
  ## Chases the focus passed to `update`, keeping `offset` from it.
  CameraRig(kind: FollowRig, offset: offset, smoothing: smoothing, fovy: fovy, zoom: 1, lastFrame: -2)

func pathRig*(keys: openArray[CamKey], ease: proc(t: float32): float32 {.nimcall.} = easeSmooth): CameraRig =
  ## Flies through keyframes (Catmull-Rom through positions and targets).
  ## Without keys it looks at the focus from (0, 10, 10) away.
  ## The default ease stops at every key; pass `linear` for a continuous flight.
  var ks = @keys
  ks.sort(proc(a, b: CamKey): int = cmp(a.frame, b.frame))
  CameraRig(kind: PathRig, keys: ks, ease: ease, fovy: (if ks.len > 0: ks[0].fovy else: 45),
            zoom: 1, lastFrame: -2)

func catmull(p0, p1, p2, p3: Vector3, t: float32): Vector3 =
  let t2 = t * t
  let t3 = t2 * t
  (p1 * 2 + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 + (p1 * 3 - p0 - p2 * 3 + p3) * t3) * 0.5

proc fitPlanes(rig: var CameraRig, far: float32) =
  ## Clip planes for a camera `far` away from the far side of the fitted bounds.
  rig.far = far * 1.5
  rig.near = max(rig.far / 7500, min(max(far - 2 * rig.fitRadius, 0) * 0.5, 1))

proc fitBounds*(rig: var CameraRig, lo, hi: Vector3, margin = 1.1'f32) =
  ## Frames the box lo..hi (raylib space): sets the orbit/follow distance
  ## (keeping the elevation angle) and near/far clip planes to suit its size.
  ## From then on `update` refits the planes to the camera's distance, so
  ## mouse zoom and later changes to distance/offset/keys don't clip.
  let c = (lo + hi) * 0.5
  let r = max(length(hi - lo) * 0.5, 0.01) * margin
  let d = if rig.projection == Orthographic: r * 3 else: r / sin(degToRad(rig.fovy) / 2)
  case rig.kind
  of OrbitRig:
    let elev = if rig.distance == 0 and rig.height == 0: degToRad(30'f32) else: arctan2(rig.height, rig.distance)
    rig.center = c
    rig.distance = d * cos(elev)
    rig.height = d * sin(elev)
    if rig.projection == Orthographic: rig.fovy = 2 * r
  of FollowRig:
    rig.offset = (if length(rig.offset) > 0: normalize(rig.offset) else: Vector3(y: 1, z: 1) / sqrt(2'f32)) * d
  of PathRig: discard
  (rig.fitCenter, rig.fitRadius) = (c, r)
  var far = d + r
  for k in rig.keys: far = max(far, length(k.position - c) + r)
  rig.fitPlanes(far)

proc interact*(rig: var CameraRig, v: Vis) =
  ## Opt-in mouse control on top of the rig (call every frame): left drag
  ## orbits, wheel zooms, right click resets. Ignored while recording.
  rig.interactive = true
  if v.recording: return
  if isMouseButtonDown(MouseButton.Left):
    let d = getMouseDelta()
    rig.yaw -= d.x * 0.005
    rig.pitch = clamp(rig.pitch + d.y * 0.005, -1.4, 1.4)
  let w = getMouseWheelMove()
  if w != 0: rig.zoom = clamp(rig.zoom * pow(0.9'f32, w), 0.05, 20)
  if isMouseButtonPressed(MouseButton.Right): (rig.yaw, rig.pitch, rig.zoom) = (0'f32, 0'f32, 1'f32)

proc update*(rig: var CameraRig, frame: int, focus: Vector3): Camera3D =
  ## The camera for `frame`. `focus` is the orbit target / followed point.
  var pos, target: Vector3
  var fovy = rig.fovy
  case rig.kind
  of OrbitRig:
    let a = rig.phase + (if rig.period > 0: 2 * PI.float32 * float32(frame mod rig.period) / rig.period.float32 else: 0)
    target = focus
    pos = focus + Vector3(x: cos(a) * rig.distance, y: rig.height, z: sin(a) * rig.distance)
  of FollowRig:
    if frame == rig.lastFrame: discard
    elif frame == rig.lastFrame + 1 and rig.smoothing < 1: rig.smooth = lerp(rig.smooth, focus, rig.smoothing)
    else: rig.smooth = focus
    target = rig.smooth
    pos = target + rig.offset
  of PathRig:
    template ks: untyped = rig.keys
    var i = 0
    while i + 1 < ks.len and ks[i + 1].frame <= frame: inc i
    if ks.len == 0:
      (pos, target) = (focus + Vector3(y: 10, z: 10), focus)
    elif i + 1 >= ks.len or frame <= ks[0].frame:
      let k = if frame <= ks[0].frame: ks[0] else: ks[^1]
      (pos, target, fovy) = (k.position, k.target, k.fovy)
    else:
      let span = max(ks[i + 1].frame - ks[i].frame, 1)
      let t = rig.ease(clamp(float32(frame - ks[i].frame) / span.float32, 0, 1))
      let (a, b) = (ks[max(i - 1, 0)], ks[min(i + 2, ks.high)])
      pos = catmull(a.position, ks[i].position, ks[i + 1].position, b.position, t)
      target = catmull(a.target, ks[i].target, ks[i + 1].target, b.target, t)
      fovy = ks[i].fovy + (ks[i + 1].fovy - ks[i].fovy) * t
  rig.lastFrame = frame
  if rig.interactive:
    var d = pos - target
    d = rotateByAxisAngle(d, Vector3(y: 1), rig.yaw)
    let side = crossProduct(d, Vector3(y: 1))
    if rig.pitch != 0 and length(side) > 1e-4:
      let elev = arctan2(d.y, sqrt(d.x * d.x + d.z * d.z))
      let p = clamp(rig.pitch, -1.5 - elev, 1.5 - elev)
      d = rotateByAxisAngle(d, normalize(side), p)
    pos = target + d * rig.zoom
    if rig.projection == Orthographic: fovy *= rig.zoom
  if rig.fitRadius > 0: rig.fitPlanes(length(pos - rig.fitCenter) + rig.fitRadius)
  rig.cam = Camera3D(position: pos, target: target, up: Vector3(y: 1), fovy: fovy, projection: rig.projection)
  rig.cam

proc update*(rig: var CameraRig, frame: int): Camera3D =
  ## As above, focusing the orbit centre (or the last follow target).
  rig.update(frame, if rig.kind == FollowRig: rig.smooth else: rig.center)

template view3D*(cam: Camera3D, nearPlane, farPlane: float, body: untyped) =
  ## beginMode3D/endMode3D with the given clip planes (0 = keep current).
  let saved = (getCullDistanceNear(), getCullDistanceFar())
  if nearPlane > 0 and farPlane > nearPlane: setClipPlanes(nearPlane, farPlane)
  beginMode3D(cam)
  body
  endMode3D()
  setClipPlanes(saved[0], saved[1])

template view3D*(rig: CameraRig, body: untyped) =
  ## 3D mode with the rig's last camera and clip planes.
  view3D(rig.cam, rig.near.float, rig.far.float, body)

# ---------------------------------------------------------------------------
# Lighting

const MaxLights* = 8  ## lights per Lighting (also baked into the shaders)

func glsl(src: string, defines = ""): string =
  "#version 330\n#define MAX_LIGHTS " & $MaxLights & "\n" & defines & src

const
  litVs = glsl(staticRead("../../resources/shaders/lit.vs"))
  litFs = glsl(staticRead("../../resources/shaders/lit.fs"))
  voxelVs = glsl(staticRead("../../resources/shaders/voxel.vs"))
  voxelFs = glsl(staticRead("../../resources/shaders/lit.fs"), "#define VOXELS\n")

type
  LightKind* {.pure.} = enum DirLight, PointLight

  Lamp* = object
    kind*: LightKind
    vec*: Vector3             ## direction the light travels (directional) or position (point)
    color*: Color = White
    intensity*: float32 = 1
    range*: float32           ## point lights: half intensity at this distance (0 = no falloff)
    on*: bool = true

  LitShader = object
    shader: Shader
    ambient, viewPos, count, types, vecs, colors, ranges, spec, fog, colDiffuse, viewProj, model: ShaderLocation

  Lighting* = ref object
    ## Lit shaders for models, the immediate-mode batch and voxels, plus the
    ## lights. Lives in the vis State (GPU resources).
    ambient*: Color           ## added as-is to every surface
    lights*: seq[Lamp]       ## at most MaxLights are used
    specular*: float32 = 0.15 ## Blinn-Phong strength (0 = matte)
    shininess*: float32 = 24
    fogColor*: Color
    fogDensity*: float32      ## exponential-squared fog per world unit (0 = off)
    model, voxel: LitShader

proc loadLit(vs, fs: string): LitShader =
  result.shader = loadShaderFromMemory(vs, fs)
  if result.shader.id == getShaderIdDefault():
    raise newException(ValueError, "scene3d: lighting shader failed to compile (see log)")
  template loc(name: string): ShaderLocation = getShaderLocation(result.shader, name)
  result.ambient = loc("ambient")
  result.viewPos = loc("viewPos")
  result.count = loc("lightCount")
  result.types = loc("lightType")
  result.vecs = loc("lightVec")
  result.colors = loc("lightColor")
  result.ranges = loc("lightRange")
  result.spec = loc("specular")
  result.fog = loc("fog")
  result.colDiffuse = loc("colDiffuse")
  result.viewProj = loc("viewProj")
  result.model = loc("matModel")

proc initLighting*(ambient = Color(r: 64, g: 64, b: 72, a: 255)): Lighting =
  ## Compiles the lit shaders (embedded); add lights with addDir/addPoint/studio.
  Lighting(ambient: ambient, model: loadLit(litVs, litFs), voxel: loadLit(voxelVs, voxelFs))

proc addDir*(l: Lighting, dir: Vector3, color = White, intensity = 1'f32): int {.discardable.} =
  ## Directional light travelling along `dir` (e.g. (0, -1, 0) shines down). Returns its index.
  l.lights.add Lamp(kind: DirLight, vec: dir, color: color, intensity: intensity)
  l.lights.high

proc addPoint*(l: Lighting, pos: Vector3, color = White, intensity = 1'f32, range = 0'f32): int {.discardable.} =
  ## Point light at `pos`; `range` > 0 adds falloff. Returns its index.
  l.lights.add Lamp(kind: PointLight, vec: pos, color: color, intensity: intensity, range: range)
  l.lights.high

proc studio*(l: Lighting, lo, hi: Vector3) =
  ## Replaces the lights with a three-point setup for the box lo..hi: warm key
  ## from above, cool fill from the other side, soft point rim light behind.
  let c = (lo + hi) * 0.5
  let r = max(length(hi - lo) * 0.5, 1)
  l.lights.setLen(0)
  l.addDir(Vector3(x: -0.5, y: -1.0, z: -0.35), Color(r: 255, g: 240, b: 220, a: 255), 0.7)
  l.addDir(Vector3(x: 0.7, y: -0.45, z: 0.55), Color(r: 190, g: 210, b: 255, a: 255), 0.3)
  l.addPoint(c + Vector3(x: 0.6 * r, y: 1.4 * r, z: -1.3 * r), Color(r: 255, g: 255, b: 255, a: 255), 0.45, 2.5 * r)

proc apply*(l: Lighting, model: var Model) =
  ## Makes all materials of `model` use the lit shader (the model doesn't own it).
  for i in 0 ..< model.materialCount: model.materials[i].shader = l.model.shader

proc apply*(l: Lighting, model: var ModelFromMesh) = l.apply(Model(model))

func rgb(c: Color, k = 1'f32): Vector3 =
  Vector3(x: c.r.float32 / 255 * k, y: c.g.float32 / 255 * k, z: c.b.float32 / 255 * k)

proc upload(s: LitShader, l: Lighting, eye: Vector3) =
  var types: array[MaxLights, int32]
  var vecs, cols: array[MaxLights, Vector3]
  var ranges: array[MaxLights, float32]
  var n = 0
  for li in l.lights:
    if not li.on or n == MaxLights: continue
    types[n] = li.kind.int32
    vecs[n] = li.vec
    cols[n] = li.color.rgb(li.intensity)
    ranges[n] = li.range
    inc n
  template sh: untyped = s.shader
  setShaderValue(sh, s.ambient, l.ambient.rgb)
  setShaderValue(sh, s.viewPos, eye)
  setShaderValue(sh, s.count, n.int32)
  setShaderValueV(sh, s.types, types)
  setShaderValueV(sh, s.vecs, vecs)
  setShaderValueV(sh, s.colors, cols)
  setShaderValueV(sh, s.ranges, ranges)
  setShaderValue(sh, s.spec, Vector2(x: l.specular, y: l.shininess))
  let f = l.fogColor.rgb
  setShaderValue(sh, s.fog, Vector4(x: f.x, y: f.y, z: f.z, w: l.fogDensity))

proc update*(l: Lighting, cam: Camera3D) =
  ## Uploads lights and the eye position; call every frame after moving the camera.
  l.model.upload(l, cam.position)
  l.voxel.upload(l, cam.position)

proc shader*(l: Lighting): lent Shader = l.model.shader
  ## The lit shader for models/meshes (see `apply`) and `beginShaderMode`.

proc beginLit(l: Lighting) =
  setShaderValue(l.model.shader, l.model.colDiffuse, Vector4(x: 1, y: 1, z: 1, w: 1))
  beginShaderMode(l.model.shader)

template lit*(l: Lighting, body: untyped) =
  ## Immediate-mode drawing with lighting (cubes, spheres and planes have normals).
  beginLit(l)
  body
  endShaderMode()

# ---------------------------------------------------------------------------
# Voxels: instanced boxes with per-instance colour

type
  Instance {.packed.} = object
    pos, size: Vector3
    color: Color

  VoxelsObj = object
    items: seq[Instance]
    order: seq[(float32, int32)]  # sortBackToFront scratch, reused
    sorted: seq[Instance]
    vao, cubeVbo, instVbo: uint32
    gpuCap: int
    dirty: bool               # items changed since the last upload

  Voxels* = ref VoxelsObj
    ## A batch of axis-aligned boxes drawn with one instanced draw call.
    ## Fill it each frame (`clear`, `add`) or once and keep it; buffers are reused.

const cubeVerts = block:
  # 6 faces x 2 triangles, CCW from outside; interleaved position, normal.
  var r: array[36 * 6, float32]
  const faces = [([1'f32, 0, 0], [0'f32, 1, 0], [0'f32, 0, 1]), ([-1'f32, 0, 0], [0'f32, 0, 1], [0'f32, 1, 0]),
                 ([0'f32, 1, 0], [0'f32, 0, 1], [1'f32, 0, 0]), ([0'f32, -1, 0], [1'f32, 0, 0], [0'f32, 0, 1]),
                 ([0'f32, 0, 1], [1'f32, 0, 0], [0'f32, 1, 0]), ([0'f32, 0, -1], [0'f32, 1, 0], [1'f32, 0, 0])]
  var i = 0
  for (n, u, v) in faces:
    for (su, sv) in [(-1'f32, -1'f32), (1'f32, -1'f32), (1'f32, 1'f32), (-1'f32, -1'f32), (1'f32, 1'f32), (-1'f32, 1'f32)]:
      for k in 0 .. 2: r[i + k] = (n[k] + su * u[k] + sv * v[k]) * 0.5
      for k in 0 .. 2: r[i + 3 + k] = n[k]
      i += 6
  r

const
  locPosition = 0'u32
  locNormal = 2'u32
  locColor = 3'u32
  locInstPos = 9'u32
  locInstSize = 10'u32

proc `=destroy`(x: VoxelsObj) =
  if x.vao != 0:
    unloadVertexArray(x.vao)
    unloadVertexBuffer(x.cubeVbo)
    unloadVertexBuffer(x.instVbo)
  `=destroy`(x.items)
  `=destroy`(x.order)
  `=destroy`(x.sorted)

proc `=copy`(dest: var VoxelsObj, src: VoxelsObj) {.error.}

proc allocInstances(vox: Voxels, cap: int) =
  ## (Re)creates the instance buffer and binds its attributes in the VAO.
  discard enableVertexArray(vox.vao)
  if vox.instVbo != 0: unloadVertexBuffer(vox.instVbo)
  vox.instVbo = loadVertexBuffer(nil, int32(cap * sizeof(Instance)), true)
  let stride = sizeof(Instance).int32
  for (loc, n, typ, norm, off) in [(locInstPos, 3'i32, GlType.Float, false, 0'i32), (locInstSize, 3'i32, GlType.Float, false, 12'i32),
                                   (locColor, 4'i32, GlType.UnsignedByte, true, 24'i32)]:
    setVertexAttribute(loc, n, typ, norm, stride, off)
    enableVertexAttribute(loc)
    setVertexAttributeDivisor(loc, 1)
  disableVertexBuffer()
  disableVertexArray()
  vox.gpuCap = cap

proc newVoxels*(capacity = 4096): Voxels =
  ## An empty batch; grows as needed. Needs the window (create it in `init`).
  result = Voxels(items: newSeqOfCap[Instance](capacity))
  result.vao = loadVertexArray()
  discard enableVertexArray(result.vao)
  var verts = cubeVerts
  result.cubeVbo = loadVertexBuffer(verts[0].addr, int32(sizeof(verts)), false)
  setVertexAttribute(locPosition, 3, GlType.Float, false, 24, 0)
  enableVertexAttribute(locPosition)
  setVertexAttribute(locNormal, 3, GlType.Float, false, 24, 12)
  enableVertexAttribute(locNormal)
  disableVertexBuffer()
  disableVertexArray()
  result.allocInstances(max(capacity, 64))

func len*(vox: Voxels): int {.inline.} = vox.items.len
proc clear*(vox: Voxels) {.inline.} =
  vox.items.setLen(0)
  vox.dirty = true

proc add*(vox: Voxels, pos: Vector3, color: Color, size = 1'f32) {.inline.} =
  ## A cube centred at `pos` with edge `size`.
  vox.items.add Instance(pos: pos, size: Vector3(x: size, y: size, z: size), color: color)
  vox.dirty = true

proc add*(vox: Voxels, pos, size: Vector3, color: Color) {.inline.} =
  ## A box centred at `pos` with per-axis `size`.
  vox.items.add Instance(pos: pos, size: size, color: color)
  vox.dirty = true

proc addBox*(vox: Voxels, lo, hi: Vector3, color: Color) =
  ## A box spanning the corners lo..hi.
  vox.add((lo + hi) * 0.5, Vector3(x: abs(hi.x - lo.x), y: abs(hi.y - lo.y), z: abs(hi.z - lo.z)), color)

proc addPath*(vox: Voxels, pts: openArray[Vector3], color: Color, thickness = 0.3'f32) =
  ## A lit tube of boxes through `pts`: one box per axis-aligned segment,
  ## diagonal segments are sampled with small cubes.
  let t = Vector3(x: thickness, y: thickness, z: thickness)
  for i in 0 ..< pts.len - 1:
    let (a, b) = (pts[i], pts[i + 1])
    let d = b - a
    let axes = ord(abs(d.x) > 1e-5) + ord(abs(d.y) > 1e-5) + ord(abs(d.z) > 1e-5)
    if axes <= 1:
      vox.add((a + b) * 0.5, Vector3(x: abs(d.x), y: abs(d.y), z: abs(d.z)) + t, color)
    else:
      let n = max(1, int(ceil(length(d) / (thickness * 0.5))))
      for k in 0 ..< n: vox.add(lerp(a, b, k.float32 / n.float32), color, thickness)
  if pts.len == 1: vox.add(pts[0], color, thickness)

proc sortBackToFront*(vox: Voxels, eye: Vector3) =
  ## Orders instances far to near from `eye`, for transparent batches.
  ## Sorts reused key buffers (only the merge sort's scratch is allocated).
  let n = vox.items.len
  vox.order.setLen(n)
  for i, it in vox.items: vox.order[i] = (-distanceSqr(it.pos, eye), i.int32)
  vox.order.sort()
  vox.sorted.setLen(n)
  for i, (_, j) in vox.order: vox.sorted[i] = vox.items[j]
  swap(vox.items, vox.sorted)
  vox.dirty = true

proc draw*(vox: Voxels, l: Lighting) =
  ## Draws all instances in one call, lit by `l` (call `l.update(cam)` first).
  ## Must be inside view3D/beginMode3D.
  let n = vox.items.len
  if n == 0: return
  drawRenderBatchActive()   # keep pending immediate-mode drawing in order
  if n > vox.gpuCap:
    vox.allocInstances(nextPowerOfTwo(n))
    vox.dirty = true
  if vox.dirty:             # unchanged batches are drawn without re-uploading
    updateVertexBuffer(vox.instVbo, vox.items[0].addr, int32(n * sizeof(Instance)), 0)
    vox.dirty = false
  template s: untyped = l.voxel
  enableShader(s.shader.id)
  setUniformMatrix(s.viewProj, multiply(getMatrixModelview(), getMatrixProjection()))
  setUniformMatrix(s.model, getMatrixTransform())
  discard enableVertexArray(vox.vao)
  drawVertexArrayInstanced(0, 36, n.int32)
  disableVertexArray()
  disableShader()

proc heightBars*[F](vox: Voxels, g: Grid[int], colorOf: F, hScale = 1'f32, origin = Vector3(),
                   gap = 0'f32, minH = 0.05'f32) =
  ## One box per cell standing on `origin + gridToRl(x, y)`, `h * hScale` tall
  ## (at least `minH`), coloured `colorOf(h)` (any proc/closure int -> Color).
  for p, h in g:
    let bh = max(h.float32 * hScale, minH)
    vox.add(origin + gridToRl(p, bh / 2), Vector3(x: 1 - gap, y: bh, z: 1 - gap), colorOf(h))

# ---------------------------------------------------------------------------
# Overlays (unlit)

proc drawPath*(pts: openArray[Vector3], color: Color, radius = 0'f32) =
  ## A polyline through `pts`; thin lines, or tubes when `radius` > 0.
  for i in 0 ..< pts.len - 1:
    if radius > 0: drawCylinder(pts[i], pts[i + 1], radius, radius, 8, color)
    else: drawLine3D(pts[i], pts[i + 1], color)
  if radius > 0:
    for p in pts: drawSphere(p, radius, 4, 8, color)

proc drawAxes*(origin = Vector3(), length = 1'f32, radius = 0'f32, grid = false) =
  ## Puzzle-space axes from `origin` (raylib space): x red, y green, z (up)
  ## blue, in the `toRl` convention, or with `grid` the `gridToRl` one
  ## (x = col, y = row, z = height).
  let conv = if grid: [gridToRl(1, 0, 0), gridToRl(0, 1, 0), gridToRl(0, 0, 1)]
             else: [toRl(1, 0, 0), toRl(0, 1, 0), toRl(0, 0, 1)]
  for (d, c) in [(conv[0], Red), (conv[1], Green), (conv[2], Blue)]:
    let e = origin + d * length
    if radius > 0: drawCylinder(origin, e, radius, radius, 8, c)
    else: drawLine3D(origin, e, c)

proc drawBounds*(lo, hi: Vector3, color: Color) =
  ## Wireframe box lo..hi.
  drawBoundingBox(BoundingBox(min: lo, max: hi), color)

proc beginTransparent() =
  drawRenderBatchActive()
  disableDepthMask()
  # Separate alpha factors keep the scene opaque (plain alpha blending would
  # leave alpha < 1 in the target, showing up in screenshots and the window).
  setBlendFactorsSeparate(BlendFactor.SrcAlpha, BlendFactor.OneMinusSrcAlpha, BlendFactor.One,
                          BlendFactor.OneMinusSrcAlpha, BlendFuncOrEq.FuncAdd, BlendFuncOrEq.FuncAdd)
  beginBlendMode(CustomSeparate)

proc endTransparent() =
  endBlendMode()
  enableDepthMask()

template transparentPass*(body: untyped) =
  ## Blended drawing that doesn't write depth: draw opaque things first, then
  ## transparent ones sorted back to front (`sortBackToFront`) inside this.
  beginTransparent()
  body
  endTransparent()
