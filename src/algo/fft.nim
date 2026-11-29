## Fast Fourier transform (CLRS 30): iterative radix-2 FFT, convolution of
## integer sequences (polynomial products, counting sums of pairs) and the
## per-stage values of the butterfly network for showing it.

import std/[complex, math]

export complex

proc bitReverse[T](a: var seq[T]) =
  var j = 0
  for i in 1 ..< a.len:
    var bit = a.len shr 1
    while (j and bit) != 0:
      j = j xor bit
      bit = bit shr 1
    j = j xor bit
    if i < j: swap(a[i], a[j])

proc fft*(a: var seq[Complex64], invert = false) =
  ## In place; len must be a power of two. `invert` computes the inverse
  ## (including the 1/n).
  let n = a.len
  assert (n and (n - 1)) == 0, "fft length must be a power of two"
  a.bitReverse
  var len = 2
  while len <= n:
    let ang = 2 * PI / len.float * (if invert: -1.0 else: 1.0)
    let wl = complex64(cos(ang), sin(ang))
    for i in countup(0, n - 1, len):
      var w = complex64(1, 0)
      for j in 0 ..< len div 2:
        let u = a[i + j]
        let v = a[i + j + len div 2] * w
        a[i + j] = u + v
        a[i + j + len div 2] = u - v
        w = w * wl
    len = len shl 1
  if invert:
    for x in a.mitems: x = x / n.float

proc fftStages*(xs: openArray[float]): seq[seq[Complex64]] =
  ## The butterfly network's values: input in bit-reversed order, then after
  ## each of the log2(n) stages (the last is the transform).
  var a = newSeq[Complex64](xs.len)
  for i, x in xs: a[i] = complex64(x, 0)
  a.bitReverse
  result.add a
  var len = 2
  while len <= a.len:
    let ang = 2 * PI / len.float
    for i in countup(0, a.len - 1, len):
      for j in 0 ..< len div 2:
        let w = complex64(cos(ang * j.float), sin(ang * j.float))
        let u = a[i + j]
        let v = a[i + j + len div 2] * w
        a[i + j] = u + v
        a[i + j + len div 2] = u - v
    result.add a
    len = len shl 1

proc convolve*(a, b: openArray[int]): seq[int] =
  ## c[k] = Σ a[i]·b[k-i] in O(n log n); exact while results stay below ~1e14.
  if a.len == 0 or b.len == 0: return
  var n = 1
  while n < a.len + b.len: n = n shl 1
  var fa = newSeq[Complex64](n)
  var fb = newSeq[Complex64](n)
  for i, x in a: fa[i] = complex64(x.float, 0)
  for i, x in b: fb[i] = complex64(x.float, 0)
  fft(fa)
  fft(fb)
  for i in 0 ..< n: fa[i] = fa[i] * fb[i]
  fft(fa, invert = true)
  result = newSeq[int](a.len + b.len - 1)
  for i in 0 ..< result.len: result[i] = int(round(fa[i].re))

proc spectrum*(xs: openArray[float]): seq[float] =
  ## Magnitudes of the first half of the transform (xs padded to a power of two).
  var n = 1
  while n < xs.len: n = n shl 1
  var a = newSeq[Complex64](n)
  for i, x in xs: a[i] = complex64(x, 0)
  fft(a)
  for i in 0 ..< n div 2: result.add abs(a[i])

when isMainModule:
  import std/[unittest, sequtils]
  test "fft":
    check convolve([1, 2, 3], [4, 5]) == @[4, 13, 22, 15]
    check convolve([1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1]) == @[1, 2, 3, 4, 5, 6, 5, 4, 3, 2, 1]
    var a = @[complex64(1, 0), complex64(2, 0), complex64(3, 0), complex64(4, 0)]
    let orig = a
    fft(a)
    check abs(a[0].re - 10) < 1e-9
    fft(a, invert = true)
    for i in 0 ..< 4: check abs(a[i] - orig[i]) < 1e-9
    let st = fftStages([1.0, 0, 0, 0, 0, 0, 0, 0])
    check st.len == 4 and abs(st[^1][5].re - 1) < 1e-9
    var xs: seq[float]
    for i in 0 ..< 64: xs.add sin(2 * PI * 5 * i.float / 64)
    let sp = spectrum(xs)
    check sp.maxIndex == 5
