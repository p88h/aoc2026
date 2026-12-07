** Algorithms **

| area | modules and highlights |
|---|---|
| shortest paths | `graph`: `bfs`, `dijkstra` on a bucket queue (Dial; `dijkstraHeap` for huge costs), `astar`, search trees and paths, `pairwiseDistances`; `structure`: `floydWarshall`, `bellmanFord` (+ negative cycle) |
| graph structure | `structure`: `topoLayers`, `countPaths` (DAG), `scc`, `bridges`, `eulerPath`, `kruskal`/`mst`, `maxClique`, `longestPath`, `compressMaze` (junction graph) |
| flows | `flow`: Edmonds–Karp `augmentingPaths`/`maxFlow` (with a `limit`), `cutEdges`, `bipartiteMatching`, `minVertexCover` |
| structures | `dsu` union-find (`WeightedDSU`: with offsets between members), `queues` (`BucketQueue`, `PrioQueue`, O(1)-clear `Stamps`), `bits` bit sets, `trees` (`Fenwick`, `SegTree`), `rbtree` (ordered map with `kth`/`rank`/`lowerBound`; interval tree with `overlapping`) |
| ranges & order | `intervals` (merge, subtract, `remap` ranges through piecewise shifts), `search` (binary search on answers, galloping, ternary), `sorting` (`radixSort`, `compress`, `nthSmallest`/`median` selection) |
| repetition | `cycles` (`stateAt` jumps to step 10⁹ once a state repeats, Brent's `findCycle`), `numbers.extrapolate` (polynomial through samples) |
| DP & greedy | `dp`: `{.memo.}` pragma for recursive functions, `lcs`, `editDistance`, `lis`, `knapsack`, `heldKarp` (TSP); `greedy`: `activitySelection`, `huffman` codes, 2-approximate `vertexCoverApprox` and `tspApprox`, `setCover` |
| enumeration | `combinat`: `permutations` (Heap's), `combinations`, `subsets`, `fisherYates` |
| maths | `numbers` (`egcd`, `powMod`/`invMod`, `crt` for any moduli, `Affine` maps, primes, divisors), `linalg` (`solve`, exact `rref`, `SparseSystem` (incremental, sparse, under-determined), `solve2`, `minIntSolution` for press-the-buttons puzzles), `lp` (`simplex`), `fft` (`convolve`, `spectrum`) |
| geometry & grids | `geometry` (shoelace + Pick's theorem, point in polygon, segments, `convexHull`, `Pos3`, grid rotations), `gridtools` (`regions` with area/perimeter/sides, `prefixSums`, `bordered`), `strings` (KMP, Z, `period`, matching `automaton`) |

**Graph searches work on anything** that defines `iterator adj(g, s): S` (or `edges(g, s): (S, int)`
for costs) – the states can be ints, positions or any hashable value:

```nim
type Reindeer = object
  m: Maze
func len(r: Reindeer): int = r.m.w * r.m.h * 4           # int states → flat arrays, no hashing
iterator edges(r: Reindeer, s: int): (int, int) =         # s = cell * 4 + direction
  ...
for (s, d, parent) in dijkstra(r, start):                # settled nearest-first; `break` at the goal
  if s shr 2 == goalCell: return d
```

`Maze` (char grid with walls), `CostGrid` (enter-cost grid) and the CSR `Graph` (built from edge lists or
from names with `GraphBuilder`) implement the protocol already. Searches and step-wise algorithms
(`kruskal`, `hullSteps`, `topoLayers`, `augmentingPaths`) are iterators, so visualisations can replay them
exactly; `nimble vis 97` shows them off – *Introduction to Algorithms* as an advent calendar of 24 chapters
(sorting races, Strassen, red-black and B-trees, flows, simplex, FFT, KMP, approximations …), loaded from
tape on a Commodore 64, with a lo-fi synth soundtrack arranged per day (`vis/demos/clrs/soundtrack.nim`).