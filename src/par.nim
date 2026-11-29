## Fork-join parallelism for solutions (port of 2025's `run_shards`).
##
##   var acc: array[64, int]
##   shards(64, acc.addr) do (i: int, acc: ptr array[64, int]):
##     acc[i] = expensive(i)
##
## Shards are handed out dynamically to a small persistent pool (the calling
## thread helps too), so a call costs a few microseconds, not thread creation.
## The callback must be gcsafe and `nimcall` (no closures crossing threads):
## pass everything through the data pointer and write results to per-shard
## slots. Compile with `-d:single` (or call `setThreads(1)`) to run inline.

import std/[locks, atomics, cpuinfo, typedthreads]

type ShardFn = proc(shard: int, data: pointer) {.nimcall, gcsafe.}

var
  lock: Lock
  cond: Cond
  workers: seq[Thread[void]]
  jobFn: ShardFn
  jobData: pointer
  jobCount: int
  jobGen: int
  nextShard, doneShards: Atomic[int]
  maxThreads = when defined(single): 1 else: min(16, countProcessors())

proc runShards() =
  while true:
    let i = nextShard.fetchAdd(1)
    if i >= jobCount: break
    jobFn(i, jobData)
    discard doneShards.fetchAdd(1)

proc worker() {.thread.} =
  var seen = 0
  while true:
    acquire lock
    while jobGen == seen: wait(cond, lock)
    seen = jobGen
    release lock
    {.gcsafe.}: runShards()

proc setThreads*(n: int) =
  ## Upper bound on threads used (including the caller). Call before the first
  ## `shards`; 1 disables threading.
  maxThreads = max(1, n)

proc ensurePool() =
  if workers.len > 0 or maxThreads <= 1: return
  initLock lock
  initCond cond
  workers.setLen(maxThreads - 1)
  for t in workers.mitems: createThread(t, worker)

proc shards*[T](n: int, data: ptr T, fn: proc(shard: int, data: ptr T) {.nimcall, gcsafe.}) =
  ## Runs fn(0..n-1, data) in parallel and returns when all shards are done.
  if n <= 1 or maxThreads <= 1:
    for i in 0 ..< n: fn(i, data)
    return
  ensurePool()
  acquire lock
  jobFn = cast[ShardFn](fn)
  jobData = data
  jobCount = n
  doneShards.store(0)
  nextShard.store(0)
  inc jobGen
  broadcast cond
  release lock
  runShards()
  while doneShards.load < n: cpuRelax()
