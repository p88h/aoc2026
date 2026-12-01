## Cycle detection for simulations that eventually repeat ("after a billion
## spin cycles…"): run the step function, remember each state's first index,
## and once one repeats jump straight to step N. Also Brent's algorithm for
## when states are too big to keep.

import std/tables

type Cycle* = tuple[start, len: int]
  ## States repeat from index `start` with period `len`.

proc stateAt*[S, K](start: S, n: int, step: proc(s: S): S, key: proc(s: S): K): S =
  ## The state after `n` steps, skipping whole cycles once one shows up.
  ## `key` reduces a state to what identifies it (e.g. the grid as a string);
  ## states are kept until the cycle closes.
  var seen = initTable[K, int]()
  var history = @[start]
  var s = start
  seen[key(s)] = 0
  for i in 1 .. n:
    s = step(s)
    let k = key(s)
    if k in seen:
      let mu = seen[k]
      return history[mu + (n - mu) mod (i - mu)]
    seen[k] = i
    history.add s
  s

proc stateAt*[S](start: S, n: int, step: proc(s: S): S): S =
  ## As above, with states as their own keys.
  stateAt(start, n, step, proc(s: S): S = s)

proc findCycle*[S](start: S, step: proc(s: S): S): Cycle =
  ## Brent's algorithm: O(start + len) steps and O(1) memory (states compared
  ## with ==). Use when states are huge or many.
  var power, lam = 1
  var tortoise = start
  var hare = step(start)
  while tortoise != hare:
    if power == lam:
      tortoise = hare
      power *= 2
      lam = 0
    hare = step(hare)
    inc lam
  tortoise = start
  hare = start
  for _ in 0 ..< lam: hare = step(hare)
  var mu = 0
  while tortoise != hare:
    tortoise = step(tortoise)
    hare = step(hare)
    inc mu
  (mu, lam)

proc atStep*(c: Cycle, n: int): int =
  ## The earliest step showing the same state as step `n`.
  if n < c.start: n else: c.start + (n - c.start) mod c.len

when isMainModule:
  import std/unittest
  proc f(x: int): int = (x * x + 1) mod 255
  test "cycles":
    let c = findCycle(3, f)
    var xs = @[3]
    for i in 1 .. 100: xs.add f(xs[^1])
    check xs[c.start] == xs[c.start + c.len] and (c.start == 0 or xs[c.start - 1] != xs[c.start + c.len - 1])
    for n in [0, 5, 50, 99]: check xs[c.atStep(n)] == xs[n]
    check stateAt(3, 1_000_000_000, f) == xs[c.atStep(1_000_000_000)]
    check stateAt(@[1, 2], 7, proc(s: seq[int]): seq[int] = @[s[1], s[0]], proc(s: seq[int]): int = s[0]) == @[2, 1]
