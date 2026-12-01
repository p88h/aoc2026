## Number theory and integer helpers: extended Euclid, modular arithmetic
## (64-bit safe via 128-bit products), CRT for non-coprime moduli, primes,
## factorisation, divisors, integer roots, digit tricks and polynomial
## extrapolation from samples. (`gcd`, `lcm`, `floorMod`, `^` are in std/math.)

import std/[math, algorithm]

func egcd*(a, b: int): tuple[g, x, y: int] =
  ## g = gcd(a, b) = a*x + b*y.
  var (r0, r1, s0, s1, t0, t1) = (a, b, 1, 0, 0, 1)
  while r1 != 0:
    let q = r0 div r1
    (r0, r1) = (r1, r0 - q * r1)
    (s0, s1) = (s1, s0 - q * s1)
    (t0, t1) = (t1, t0 - q * t1)
  if r0 < 0: (-r0, -s0, -t0) else: (r0, s0, t0)

proc mulMod*(a, b, m: int): int =
  ## a * b mod m without overflow (a, b may be negative; result in 0 ..< m).
  {.emit: ["__int128 r = ((__int128)", a, " * (__int128)", b, ") % (__int128)", m, ";\n",
           result, " = (NI)(r < 0 ? r + ", m, " : r);"].}

proc powMod*(b, e, m: int): int =
  ## b^e mod m (e >= 0).
  result = 1 mod m
  var (b, e) = (floorMod(b, m), e)
  while e > 0:
    if (e and 1) == 1: result = mulMod(result, b, m)
    b = mulMod(b, b, m)
    e = e shr 1

func invMod*(a, m: int): int =
  ## x with a*x ≡ 1 (mod m); raises ValueError if gcd(a, m) != 1.
  let (g, x, _) = egcd(floorMod(a, m), m)
  if g != 1: raise newException(ValueError, $a & " has no inverse mod " & $m)
  floorMod(x, m)

proc crt*(rs, ms: openArray[int]): tuple[r, m: int] =
  ## x ≡ rs[i] (mod ms[i]) for all i, moduli need not be coprime: the solution
  ## x ≡ r (mod m) with m = lcm(ms), or (-1, 0) if the system is inconsistent.
  result = (0, 1)
  for i in 0 ..< rs.len:
    let (r2, m2) = (floorMod(rs[i], ms[i]), ms[i])
    let (g, p, _) = egcd(result.m, m2)
    if (r2 - result.r) mod g != 0: return (-1, 0)
    let l = result.m div g * m2
    # r + m * ((r2 - r) / g * p mod (m2 / g))
    let k = mulMod((r2 - result.r) div g, p, m2 div g)
    result = (floorMod(result.r + mulMod(result.m, k, l), l), l)

type Affine* = tuple[a, b: int]
  ## x ↦ a·x + b (mod m) – e.g. a card shuffle step; compose and power them
  ## instead of applying them a trillion times.

proc apply*(f: Affine, x, m: int): int =
  ## a·x + b mod m.
  floorMod(mulMod(f.a, x, m) + f.b, m)

proc then*(f, g: Affine, m: int): Affine =
  ## f followed by g: x ↦ g(f(x)).
  (mulMod(g.a, f.a, m), floorMod(mulMod(g.a, f.b, m) + g.b, m))

proc power*(f: Affine, k, m: int): Affine =
  ## f applied k times, by repeated squaring.
  result = (1, 0)
  var (f, k) = (f, k)
  while k > 0:
    if (k and 1) == 1: result = result.then(f, m)
    f = f.then(f, m)
    k = k shr 1

proc inverse*(f: Affine, m: int): Affine =
  ## x ↦ (x - b) / a, needs gcd(a, m) = 1.
  let ai = invMod(f.a, m)
  (ai, floorMod(-mulMod(ai, f.b, m), m))

func isqrt*(n: int): int =
  ## floor(sqrt(n)), exact for all non-negative ints.
  if n < 2: return n
  result = int(sqrt(n.float))
  while result > n div result: dec result  # (compared by division: no overflow)
  while result + 1 <= n div (result + 1): inc result

func sieve*(n: int): seq[int] =
  ## All primes <= n (sieve of Eratosthenes over odd numbers).
  if n < 2: return
  result.add 2
  var composite = newSeq[bool](n div 2 + 1)  # index i ~ 2i+1
  var i = 1
  while 2 * i + 1 <= n:
    if not composite[i]:
      let p = 2 * i + 1
      result.add p
      var j = p * p div 2
      while j <= n div 2:
        composite[j] = true
        j += p
    inc i

proc isPrime*(n: int): bool =
  ## Deterministic Miller-Rabin for all 64-bit n.
  if n < 2: return false
  for p in [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37]:
    if n mod p == 0: return n == p
  var (d, s) = (n - 1, 0)
  while (d and 1) == 0: (d = d shr 1; inc s)
  for a in [2, 325, 9375, 28178, 450775, 9780504, 1795265022]:
    var x = powMod(a mod n, d, n)
    if x == 0 or x == 1 or x == n - 1: continue
    var composite = true
    for _ in 1 ..< s:
      x = mulMod(x, x, n)
      if x == n - 1: (composite = false; break)
    if composite: return false
  true

func factorize*(n: int): seq[tuple[p, k: int]] =
  ## Prime factors with multiplicities by trial division (fine up to ~1e12).
  var n = n
  var p = 2
  while p * p <= n:
    if n mod p == 0:
      var k = 0
      while n mod p == 0: (n = n div p; inc k)
      result.add (p, k)
    p += (if p == 2: 1 else: 2)
  if n > 1: result.add (n, 1)

func divisors*(n: int): seq[int] =
  ## All positive divisors, sorted.
  result = @[1]
  for (p, k) in factorize(n):
    let m = result.len
    var pk = 1
    for _ in 1 .. k:
      pk *= p
      for i in 0 ..< m: result.add result[i] * pk
  result.sort

func numDigits*(n: int): int =
  ## Decimal digits of |n| (1 for 0).
  var n = abs(n)
  result = 1
  while n >= 10: (n = n div 10; inc result)

func pow10*(k: int): int =
  ## 10^k.
  result = 1
  for _ in 1 .. k: result *= 10

func concat*(a, b: int): int =
  ## The digits of a followed by those of b: concat(12, 345) == 12345.
  a * pow10(numDigits(b)) + b

func binomial*(n, k: int): int =
  ## C(n, k), exact while the result fits (also for negative n).
  if k < 0: return 0
  result = 1
  for i in 1 .. k: result = result * (n - k + i) div i

func allZero(d: seq[int]): bool =
  for x in d:
    if x != 0: return false
  true

func extrapolate*(ys: openArray[int], x: int): int =
  ## Value at `x` of the lowest-degree polynomial through (0, ys[0]),
  ## (1, ys[1]), ...: Newton's forward differences, exact in integers. Also
  ## works backwards (x < 0). Typical use: a quantity that grows quadratically
  ## every N steps – sample it at steps r, r+N, r+2N and extrapolate.
  var d = @ys
  var k = 0
  while d.len > 0:
    result += d[0] * binomial(x, k)
    for i in 0 ..< d.len - 1: d[i] = d[i + 1] - d[i]
    d.setLen(d.len - 1)
    inc k
    if d.allZero: break
when isMainModule:
  import std/unittest
  test "egcd / inverse / powMod":
    let (g, x, y) = egcd(240, 46)
    check g == 2 and 240 * x + 46 * y == 2
    check invMod(3, 11) == 4
    check powMod(2, 62, 1_000_000_007) == 145586002  # 2^62 mod 1e9+7
    check mulMod(1 shl 62, 1 shl 62, 1_000_000_000_000_000_003) == powMod(2, 124, 1_000_000_000_000_000_003)
  test "crt":
    check crt([2, 3, 2], [3, 5, 7]) == (23, 105)
    check crt([1, 3], [4, 6]) == (9, 12)       # non-coprime moduli
    check crt([1, 2], [4, 6]).m == 0           # inconsistent
  test "primes":
    check sieve(30) == @[2, 3, 5, 7, 11, 13, 17, 19, 23, 29]
    check isPrime(1_000_000_007) and not isPrime(1_000_000_007 * 3) and isPrime(9_223_372_036_854_775_783)
    check factorize(360) == @[(2, 3), (3, 2), (5, 1)]
    check divisors(28) == @[1, 2, 4, 7, 14, 28]
    check isqrt(99) == 9 and isqrt(100) == 10 and isqrt(high(int)) == 3037000499
  test "digits":
    check concat(12, 345) == 12345 and numDigits(0) == 1 and numDigits(-1000) == 4
  test "affine":
    let m = 10007
    let f: Affine = (3, 7)
    var x = 1234
    for _ in 1 .. 1000: x = f.apply(x, m)
    check f.power(1000, m).apply(1234, m) == x
    check f.power(1000, m).inverse(m).apply(x, m) == 1234
  test "extrapolate":
    check extrapolate([0, 3, 6, 9, 12, 15], 6) == 18
    check extrapolate([1, 3, 6, 10, 15, 21], 6) == 28
    check extrapolate([10, 13, 16, 21, 30, 45], -1) == 5
    check extrapolate([3, 14, 35], 4) == 3 + 6 * 4 + 5 * 16  # 3 + 6x + 5x²
