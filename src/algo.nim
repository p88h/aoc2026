## The algorithm toolbelt (everything also comes with `import common`):
##
## | module | what's in it |
## |---|---|
## | graph | search protocol (`adj`/`edges` iterators), `NodeMap`, `Maze`, `CostGrid`, CSR `Graph` + `GraphBuilder`/`Ids`; `bfs`, `dijkstra` (bucket queue), `dijkstraHeap`, `astar`, trees, paths, `pairwiseDistances`, `components` |
## | structure | `topoLayers`/`topoSort`, `countPaths`, `scc`, `bridges`, `eulerPath`, `kruskal`/`mst`, `floydWarshall`, `bellmanFord`, `maximalCliques`/`maxClique`, `longestPath`, `compressMaze` |
## | flow | `FlowNet` + `augmentingPaths`/`maxFlow`, `minCutSide`/`cutEdges`, `bipartiteMatching`, `minVertexCover` |
## | queues | `BucketQueue` (Dial), `PrioQueue` (heap), `Stamps` (O(1)-clear visited set) |
## | dsu | union-find `DSU` |
## | bits | `Bits` dense bit sets |
## | trees | `Fenwick`, `SegTree` |
## | search | `firstTrueIt`/`firstTrue`/`lastTrue`/`firstTrueFrom`, `bisect`, `ternaryMin` |
## | sorting | `radixSort`, `radixSortBy`, `select`/`nthSmallest`/`median` (quickselect), `compress` |
## | intervals | slice `merge`/`total`/`*`/`-`/`indexOf`, `remap` through `Shift` rules |
## | geometry | `cross`, `shoelace2`, `interiorPoints`/`latticePoints` (Pick), `insidePolygon`, `segmentsIntersect`, `hullSteps`/`convexHull`, `Pos3`, grid `rotatedRight`/`transposed`/`orientations` |
## | gridtools | `regions` (+ `areas`, `perimeters`, `sides`), `prefixSums`, `bordered` |
## | cycles | `stateAt` (jump ahead after a repeat), `findCycle` (Brent) |
## | dp | `{.memo.}`, `lcs`, `editDistance`/`editTable`/`editPath`, `lis`, `knapsack`, `heldKarp` |
## | numbers | `egcd`, `mulMod`/`powMod`/`invMod`, `crt`, `Affine` maps, `sieve`/`isPrime`/`factorize`/`divisors`, `isqrt`, `concat`, `binomial`, `extrapolate` |
## | linalg | `solve` (float), `rref`/`solveExact` (rational), `solve2` (Cramer), `minIntSolution` |
## | strings | `prefixFunction`/`findAll` (KMP), `automaton` (matching DFA), `zFunction`, `period`, `isRepeated`/`isRepetition` |
## | rbtree | `RBTree` sorted map: `insert`/`delete`/`find`, `kth`/`rank`, `lowerBound`, in-order `keys`; keyed by slices an interval tree (`overlapping`) |
## | greedy | `activitySelection`, `huffman`/`codes`, approximations `vertexCoverApprox`, `tspApprox`, `setCover` (step iterators for each) |
## | combinat | `permutations` (Heap), `combinations`, `subsets`, `fisherYates` |
## | fft | `fft`, `convolve` (integer polynomial products), `spectrum`, `fftStages` |
## | lp | `simplex` (maximise c·x, A·x <= b, x >= 0) with the vertices it visited |

import algo/[graph, structure, flow, queues, dsu, bits, trees, search, sorting, intervals, geometry, gridtools,
             cycles, dp, numbers, linalg, strings, rbtree, greedy, combinat, fft, lp]

export graph, structure, flow, queues, dsu, bits, trees, search, sorting, intervals, geometry, gridtools,
       cycles, dp, numbers, linalg, strings, rbtree, greedy, combinat, fft, lp
