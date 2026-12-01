## Grid helpers: labelling 4-connected regions of equal cells (garden plots,
## islands) with their area, perimeter and number of straight sides; 2D
## prefix sums for O(1) rectangle sums; and a sentinel border so neighbour
## loops need no bounds checks.

import std/sequtils
import ../grids

type Regions* = object
  label*: Grid[int]   ## region id of each cell
  count*: int

proc regions*[T](g: Grid[T]): Regions =
  ## Connected regions of equal values (4-neighbourhood), numbered in scan order.
  result.label = newGrid[int](g.w, g.h, -1)
  var stack: seq[Pos]
  for p in g.positions:
    if result.label[p] >= 0: continue
    result.label[p] = result.count
    stack.add p
    while stack.len > 0:
      let u = stack.pop
      for v in g.neighbors(u):
        if result.label[v] < 0 and g[v] == g[p]:
          result.label[v] = result.count
          stack.add v
    inc result.count

proc areas*(r: Regions): seq[int] =
  ## Cells per region.
  result = newSeq[int](r.count)
  for l in r.label.items: inc result[l]

proc perimeters*(r: Regions): seq[int] =
  ## Edge length of each region's border (fence units).
  result = newSeq[int](r.count)
  for p, l in r.label:
    for d in Dirs4:
      if r.label.get(p + d, -1) != l: inc result[l]

proc sides*(r: Regions): seq[int] =
  ## Number of straight sides of each region = number of corners.
  result = newSeq[int](r.count)
  for p, l in r.label:
    for i in 0 ..< 4:
      let (a, b) = (Dirs4[i], Dirs4[(i + 1) mod 4])
      let inA = r.label.get(p + a, -1) == l
      let inB = r.label.get(p + b, -1) == l
      let inDiag = r.label.get(p + a + b, -1) == l
      if (not inA and not inB) or (inA and inB and not inDiag): inc result[l]  # convex / concave corner

type PrefixSum2D* = object
  w, h: int
  s: seq[int]   # (w+1) x (h+1)

proc prefixSums*(g: Grid[int]): PrefixSum2D =
  ## 2D prefix sums of `g` for O(1) rectangle `sum`s.
  result = PrefixSum2D(w: g.w, h: g.h, s: newSeq[int]((g.w + 1) * (g.h + 1)))
  let w1 = g.w + 1
  for y in 0 ..< g.h:
    for x in 0 ..< g.w:
      result.s[(y + 1) * w1 + x + 1] = g[x, y] + result.s[y * w1 + x + 1] + result.s[(y + 1) * w1 + x] -
                                       result.s[y * w1 + x]

func sum*(p: PrefixSum2D, x0, y0, x1, y1: int): int =
  ## Sum over the rectangle x0..x1, y0..y1 (inclusive, clipped to the grid).
  let (x0, y0, x1, y1) = (max(x0, 0), max(y0, 0), min(x1, p.w - 1), min(y1, p.h - 1))
  if x1 < x0 or y1 < y0: return 0
  let w1 = p.w + 1
  p.s[(y1 + 1) * w1 + x1 + 1] - p.s[y0 * w1 + x1 + 1] - p.s[(y1 + 1) * w1 + x0] + p.s[y0 * w1 + x0]

func bordered*[T](g: Grid[T], fill: T, width = 1): Grid[T] =
  ## `g` inside a frame of `fill` cells (coordinates shift by `width`).
  result = newGrid[T](g.w + 2 * width, g.h + 2 * width, fill)
  for p, v in g: result[p.x + width, p.y + width] = v

when isMainModule:
  import std/unittest
  test "regions (2024 day 12 sample)":
    let g = parseGrid("AAAA\nBBCD\nBBCC\nEEEC\n")
    let r = regions(g)
    check r.count == 5
    var price, bulk = 0
    let (a, p, s) = (r.areas, r.perimeters, r.sides)
    for i in 0 ..< r.count: (price += a[i] * p[i]; bulk += a[i] * s[i])
    check price == 140 and bulk == 80
  test "prefix sums / border":
    let g = parseGrid("123\n456\n789\n", proc(c: char): int = ord(c) - ord('0'))
    let ps = prefixSums(g)
    check ps.sum(0, 0, 2, 2) == 45 and ps.sum(1, 1, 2, 2) == 28 and ps.sum(-5, -5, 0, 0) == 1
    let b = parseGrid("ab\n").bordered('#')
    check $b == "####\n#ab#\n####\n"
