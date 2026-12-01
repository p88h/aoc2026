## Integer geometry: cross products, polygon area (shoelace) and lattice point
## counts (Pick's theorem – "how big is the dug-out loop"), point in polygon,
## segment intersection, convex hull (with a step iterator for visualising),
## 3D points, and grid transforms (rotate, transpose, flip) for tile puzzles.

import std/[algorithm, math]
import ../grids

func cross*(o, a, b: Pos): int {.inline.} =
  ## z of (a - o) × (b - o): > 0 if o→a→b turns counter-clockwise in a y-up
  ## frame (clockwise on screen, where y points down), 0 if collinear.
  (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)

func shoelace2*(poly: openArray[Pos]): int =
  ## Twice the signed area of the polygon (vertices in order, not repeated).
  for i in 0 ..< poly.len:
    let (a, b) = (poly[i], poly[(i + 1) mod poly.len])
    result += a.x * b.y - b.x * a.y

func boundaryPoints*(poly: openArray[Pos]): int =
  ## Lattice points on the polygon's edges (gcd per edge; for axis-aligned
  ## edges just their lengths).
  for i in 0 ..< poly.len:
    let (a, b) = (poly[i], poly[(i + 1) mod poly.len])
    result += gcd(abs(b.x - a.x), abs(b.y - a.y))

func interiorPoints*(poly: openArray[Pos]): int =
  ## Lattice points strictly inside (Pick: A = I + B/2 - 1).
  (abs(shoelace2(poly)) - boundaryPoints(poly)) div 2 + 1

func latticePoints*(poly: openArray[Pos]): int =
  ## Lattice points inside or on the polygon – e.g. the cells of a dug trench
  ## loop including the trench itself, when vertices are cell centres.
  interiorPoints(poly) + boundaryPoints(poly)

func onSegment*(p, a, b: Pos): bool =
  ## Whether `p` lies on the segment a-b (ends included).
  cross(a, b, p) == 0 and p.x in min(a.x, b.x) .. max(a.x, b.x) and p.y in min(a.y, b.y) .. max(a.y, b.y)

func segmentsIntersect*(a1, a2, b1, b2: Pos): bool =
  ## Closed segments a1a2 and b1b2 share a point (touching counts).
  let d1 = cross(b1, b2, a1)
  let d2 = cross(b1, b2, a2)
  let d3 = cross(a1, a2, b1)
  let d4 = cross(a1, a2, b2)
  if ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0)): return true
  onSegment(a1, b1, b2) or onSegment(a2, b1, b2) or onSegment(b1, a1, a2) or onSegment(b2, a1, a2)

func insidePolygon*(p: Pos, poly: openArray[Pos], boundary = true): bool =
  ## Even-odd test; points on an edge count as inside if `boundary`.
  for i in 0 ..< poly.len:
    if onSegment(p, poly[i], poly[(i + 1) mod poly.len]): return boundary
  var inside = false
  for i in 0 ..< poly.len:
    let (a, b) = (poly[i], poly[(i + 1) mod poly.len])
    if (a.y > p.y) != (b.y > p.y):
      # x of the edge at height p.y, compared without division
      let lhs = (p.x - a.x) * (b.y - a.y)
      let rhs = (b.x - a.x) * (p.y - a.y)
      if (b.y > a.y and lhs < rhs) or (b.y < a.y and lhs > rhs): inside = not inside
  inside

type HullStep* = tuple[p: Pos, push: bool]
  ## Monotone chain trace: `p` pushed onto the hull, or popped off it.

iterator hullSteps*(points: openArray[Pos]): HullStep =
  ## Andrew's monotone chain, step by step (lower hull, then upper). Collinear
  ## points are dropped. Replaying the pushes and pops yields `convexHull`.
  var ps = @points
  ps.sort(proc(a, b: Pos): int = (if a.x != b.x: cmp(a.x, b.x) else: cmp(a.y, b.y)))
  var hull: seq[Pos]
  if ps.len > 0:
    for pass in 0 .. 1:
      let base = hull.len
      for i in 0 ..< ps.len:
        let p = if pass == 0: ps[i] else: ps[ps.len - 1 - i]
        while hull.len >= base + 2 and cross(hull[^2], hull[^1], p) <= 0:
          yield (hull.pop, false)
        hull.add p
        yield (p, true)
      yield (hull.pop, false)  # the turning point is repeated by the next pass

func convexHull*(points: openArray[Pos]): seq[Pos] =
  ## Hull vertices counter-clockwise (y up), starting at the leftmost-lowest.
  for (p, push) in hullSteps(points):
    if push: result.add p
    else: discard result.pop

# ---------------------------------------------------------------------------
# 3D

type Pos3* = tuple[x, y, z: int]

func `+`*(a, b: Pos3): Pos3 {.inline.} = (a.x + b.x, a.y + b.y, a.z + b.z)
func `-`*(a, b: Pos3): Pos3 {.inline.} = (a.x - b.x, a.y - b.y, a.z - b.z)
func `*`*(a: Pos3, k: int): Pos3 {.inline.} = (a.x * k, a.y * k, a.z * k)
func manhattan*(a, b: Pos3): int {.inline.} = abs(a.x - b.x) + abs(a.y - b.y) + abs(a.z - b.z)
func dist2*(a, b: Pos3): int {.inline.} =
  ## Squared Euclidean distance.
  (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2
func dist2*(a, b: Pos): int {.inline.} =
  ## Squared Euclidean distance.
  (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2
func chebyshev*(a, b: Pos): int {.inline.} =
  ## King-move distance.
  max(abs(a.x - b.x), abs(a.y - b.y))

const Dirs6*: array[6, Pos3] = [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]

func parsePos3*(xs: openArray[int]): Pos3 =
  ## The first three numbers as a point, e.g. `parsePos3(line.ints)`.
  (xs[0], xs[1], xs[2])

# ---------------------------------------------------------------------------
# Grid transforms

func transposed*[T](g: Grid[T]): Grid[T] =
  ## Rows become columns.
  result = newGrid[T](g.h, g.w)
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: result[y, x] = g[x, y]

func rotatedRight*[T](g: Grid[T]): Grid[T] =
  ## 90° clockwise.
  result = newGrid[T](g.h, g.w)
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: result[g.h - 1 - y, x] = g[x, y]

func rotatedLeft*[T](g: Grid[T]): Grid[T] =
  ## 90° counter-clockwise.
  result = newGrid[T](g.h, g.w)
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: result[y, g.w - 1 - x] = g[x, y]

func flippedX*[T](g: Grid[T]): Grid[T] =
  ## Mirrored left-right.
  result = newGrid[T](g.w, g.h)
  for y in 0 ..< g.h:
    for x in 0 ..< g.w: result[g.w - 1 - x, y] = g[x, y]

iterator orientations*[T](g: Grid[T]): Grid[T] =
  ## All 8 rotations/reflections (the first is `g` itself).
  var r = g
  for i in 0 ..< 4:
    yield r
    yield r.flippedX
    r = r.rotatedRight

when isMainModule:
  import std/unittest
  test "polygons":
    let sq = @[(0, 0), (4, 0), (4, 3), (0, 3)]
    check shoelace2(sq) == 24 and boundaryPoints(sq) == 14
    check interiorPoints(sq) == 3 * 2 and latticePoints(sq) == 5 * 4
    check (2, 1).insidePolygon(sq) and (4, 2).insidePolygon(sq) and not (4, 2).insidePolygon(sq, false)
    check not (5, 1).insidePolygon(sq)
    let tri = @[(0, 0), (6, 0), (0, 6)]
    check (1, 1).insidePolygon(tri) and not (4, 4).insidePolygon(tri) and (3, 3).insidePolygon(tri)
  test "segments":
    check segmentsIntersect((0, 0), (4, 4), (0, 4), (4, 0))
    check segmentsIntersect((0, 0), (2, 0), (2, 0), (3, 5))      # touching end
    check not segmentsIntersect((0, 0), (1, 1), (2, 2), (3, 3))  # collinear apart
  test "hull":
    let pts = @[(0, 0), (2, 1), (4, 0), (3, 2), (4, 4), (1, 3), (0, 4), (2, 2), (2, 0)]
    check convexHull(pts) == @[(0, 0), (4, 0), (4, 4), (0, 4)]
  test "grid transforms":
    let g = parseGrid("ab\ncd\nef\n")
    check $g.rotatedRight == "eca\nfdb\n" and $g.rotatedLeft == "bdf\nace\n"
    check $g.transposed == "ace\nbdf\n" and $g.flippedX == "ba\ndc\nfe\n"
    var n = 0
    for o in g.orientations: inc n
    check n == 8
