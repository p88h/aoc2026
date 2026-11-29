## Selected topics: linear programming (29), the FFT (30), number theory
## (31), string matching (32), computational geometry (33), approximation
## algorithms (35).

import std/[math, sequtils, strutils, random, bitops]
import vislib, ui

# ---------------------------------------------------------------------------
# 29: the simplex method walking the feasible polygon

proc clipHalfPlane(poly: seq[Vector2], a, b, c: float32): seq[Vector2] =
  ## Sutherland–Hodgman: the part of poly with a·x + b·y <= c.
  for i in 0 ..< poly.len:
    let p = poly[i]
    let q = poly[(i + 1) mod poly.len]
    let fp = a * p.x + b * p.y - c
    let fq = a * q.x + b * q.y - c
    if fp <= 0: result.add p
    if (fp < 0 and fq > 0) or (fp > 0 and fq < 0):
      let t = fp / (fp - fq)
      result.add p + (q - p) * t

proc simplexChapter*(v: Vis): Chapter =
  const cons = [(1.0, 1.0, 7.0), (1.0, 3.0, 15.0), (2.0, -1.0, 8.0), (-1.0, 2.0, 8.0)]
  type S = ref object
    poly: seq[Vector2]
    path: seq[seq[float]]
    value: float
  let s = S()
  var poly = @[Vector2(x: 0, y: 0), Vector2(x: 8, y: 0), Vector2(x: 8, y: 6), Vector2(x: 0, y: 6)]
  for (a, b, c) in cons: poly = clipHalfPlane(poly, a.float32, b.float32, c.float32)
  s.poly = poly
  let r = simplex(cons.mapIt(@[it[0], it[1]]), cons.mapIt(it[2]), @[3.0, 2.0])
  s.path = r.path
  s.value = r.value
  let area = Rectangle(x: 120, y: 220, width: 900, height: 760)
  proc sc(x, y: float): Vector2 = Vector2(x: area.x + x.float32 / 8 * area.width, y: area.y + area.height - y.float32 / 6 * area.height)
  const seg = 70
  Chapter(clrs: "Chapter 29", title: "Linear programming: simplex",
          note: "simplex(A, b, c): start at a corner of the feasible region and pivot to a better neighbouring corner until none is better.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            for x in 0 .. 8: drawLine(sc(x.float, 0), sc(x.float, 6), 1, withAlpha(theme.dim, 0.2))
            for y in 0 .. 6: drawLine(sc(0, y.float), sc(8, y.float), 1, withAlpha(theme.dim, 0.2))
            for i in 1 ..< s.poly.len - 1:
              let (a, b, c) = (sc(s.poly[0].x, s.poly[0].y), sc(s.poly[i].x, s.poly[i].y), sc(s.poly[i + 1].x, s.poly[i + 1].y))
              drawTriangle(a, b, c, withAlpha(theme.ok, 0.18))
              drawTriangle(a, c, b, withAlpha(theme.ok, 0.18))
            for i in 0 ..< s.poly.len:
              let (p, q) = (s.poly[i], s.poly[(i + 1) mod s.poly.len])
              drawLine(sc(p.x, p.y), sc(q.x, q.y), 3, theme.ok)
            for (a, b, c) in cons:   # constraint lines across the view
              var pts: seq[Vector2]
              for (x, y) in [(0.0, c / b), (8.0, (c - 8 * a) / b), (c / a, 0.0), ((c - 6 * b) / a, 6.0)]:
                if x.classify notin {fcNan, fcInf, fcNegInf} and y.classify notin {fcNan, fcInf, fcNegInf} and
                   x in -0.001 .. 8.001 and y in -0.001 .. 6.001: pts.add sc(x, y)
              if pts.len >= 2: drawLine(pts[0], pts[1], 1.5, withAlpha(theme.dim, 0.7))
            # walk the path, objective line through the current point
            let steps = s.path.len - 1
            let k = clamp((f - 30) div seg, 0, steps)
            let t = if k < steps: window((f - 30) mod seg, 10, 45, easeInOutCubic) else: 1'f32
            let a = s.path[min(k, steps)]
            let b = s.path[min(k + 1, steps)]
            let px = lerp(a[0].float32, b[0].float32, if f < 30: 0'f32 else: t)
            let py = lerp(a[1].float32, b[1].float32, if f < 30: 0'f32 else: t)
            if f >= 30 and (f - 30) mod seg == 10 and k < steps: v.audio.thock(0.25, pitch = 0.8)
            let z = 3 * px + 2 * py
            var iso: seq[Vector2]
            for (x, y) in [(0'f32, z / 2), (8'f32, (z - 24) / 2), (z / 3, 0'f32), ((z - 12) / 3, 6'f32)]:
              if x in -0.001'f32 .. 8.001 and y in -0.001'f32 .. 6.001: iso.add sc(x, y)
            if iso.len >= 2: drawLine(iso[0], iso[1], 2, withAlpha(theme.gold, 0.6))
            for i in 0 ..< min(k + 1, s.path.len):
              drawCircle(sc(s.path[i][0], s.path[i][1]), 9, theme.gold)
              if i > 0: drawLine(sc(s.path[i - 1][0], s.path[i - 1][1]), sc(s.path[i][0], s.path[i][1]), 4, theme.gold)
            drawCircle(sc(px, py), 14, White)
            # the problem and the pivots
            let tx = 1120'f32
            text("maximise  3x + 2y", Vector2(x: tx, y: 220), 30, theme.gold)
            for i, (a, b, c) in cons:
              text("constraint " & $(i + 1) & ":  " & $int(a) & "x " & (if b < 0: "− " else: "+ ") & $int(abs(b)) & "y ≤ " & $int(c),
                   Vector2(x: tx, y: 280 + i.float32 * 40), 24, theme.text)
            text("x, y ≥ 0", Vector2(x: tx, y: 440), 24, theme.text)
            for i in 0 .. min(k, steps):
              let p = s.path[i]
              text((if i == 0: "start " else: "pivot " & $i & " → ") & "(" & $round(p[0]).int & ", " &
                   $round(p[1]).int & ")   z = " & $round(3 * p[0] + 2 * p[1]).int,
                   Vector2(x: tx, y: 520 + i.float32 * 44), 26, if i == k: theme.gold else: theme.dim)
            if k == steps and t >= 1:
              text("optimal: no neighbour is better, z = " & $round(s.value).int, Vector2(x: tx, y: 720), 26, theme.ok))

# ---------------------------------------------------------------------------
# 30: the FFT – a butterfly network, and the music's own spectrum

proc fftChapter*(v: Vis): Chapter =
  const n = 8
  type S = ref object
    stages: seq[seq[Complex64]]
  var xs: seq[float]
  for i in 0 ..< n: xs.add 0.5 + cos(2 * PI * i.float / n)
  let s = S(stages: fftStages(xs))
  const rev = [0, 4, 2, 6, 1, 5, 3, 7]
  Chapter(clrs: "Chapter 30", title: "Polynomials and the FFT",
          note: "Butterflies: each stage combines pairs twice as far apart – n log n work for the whole transform; convolve() multiplies polynomials with it.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            let lit = clamp((f - 20) div 60 + 1, 0, 3)
            if f >= 20 and (f - 20) mod 60 == 0 and lit <= 3: v.audio.thock(0.28, pitch = 0.7)
            let col = proc(c: int): float32 = 200 + c.float32 * 250
            let row = proc(r: int): float32 = 250 + r.float32 * 86
            for st in 1 .. 3:
              let half = 1 shl (st - 1)
              for i in 0 ..< n:
                let block0 = i div (2 * half) * (2 * half)
                let j = block0 + (i - block0 + half) mod (2 * half)
                let c = if st <= lit: withAlpha(idColor(i div (2 * half) + st * 3), 0.85) else: withAlpha(theme.dim, 0.25)
                drawLine(Vector2(x: col(st - 1), y: row(i)), Vector2(x: col(st), y: row(i)), 2, c)
                drawLine(Vector2(x: col(st - 1), y: row(j)), Vector2(x: col(st), y: row(i)), 2, c)
            for st in 0 .. 3:
              for i in 0 ..< n:
                let m = abs(s.stages[st][i])
                let on = st <= lit
                node(Vector2(x: col(st), y: row(i)), 22, if on: theme.accent else: theme.panel,
                     if on: formatFloat(m, ffDecimal, 1) else: "", 16)
            for i in 0 ..< n:
              text("x" & $rev[i], Vector2(x: col(0) - 40, y: row(i)), 20, theme.dim, Right)
              text("X" & $i, Vector2(x: col(3) + 40, y: row(i)), 20, if lit == 3: theme.gold else: theme.dim, Left)
            text("x[k] = 0.5 + cos(2·pi·k/8)  →  |X| = 4, 4, 0 … 0, 4", Vector2(x: 160, y: 960), 22, theme.text)
            # the spectrum of what's playing right now
            let area = Rectangle(x: 1160, y: 250, width: 700, height: 420)
            text("spectrum(this frame of the music)", Vector2(x: area.x, y: 200), 24, theme.gold)
            var mono: seq[float]
            for i in countup(0, v.audio.pcm.len - 2, 2): mono.add v.audio.pcm[i].float / 32768
            if mono.len > 0:
              let sp = spectrum(mono)
              let bins = min(120, sp.len)
              let w = area.width / bins.float32
              for i in 1 ..< bins:
                let h = clamp01(log10(1 + sp[i] * 4) / 2.2) * area.height
                drawRectangle(Rectangle(x: area.x + i.float32 * w, y: area.y + area.height - h, width: max(1, w - 1), height: h),
                              viridis(i / bins))
            drawRectangleLines(area, 1, theme.dim)
            text("0 Hz", Vector2(x: area.x, y: area.y + area.height + 8), 18, theme.dim)
            text("~5 kHz", Vector2(x: area.x + area.width, y: area.y + area.height + 8), 18, theme.dim, TopRight)
            let prod = convolve([1, 2, 3], [4, 5])
            text("convolve([1, 2, 3], [4, 5]) = [" & prod.join(", ") & "]", Vector2(x: area.x, y: 760), 24, theme.text)
            text("(1 + 2x + 3x²)(4 + 5x) = 4 + 13x + 22x² + 15x³", Vector2(x: area.x, y: 800), 24, theme.dim))

# ---------------------------------------------------------------------------
# 31: number theory – Euclid, modular exponentiation, the sieve

proc numberTheory*(v: Vis): Chapter =
  const sieveN = 900
  const sieveCols = 30
  type S = ref object
    primes: seq[int]
    cross: seq[(int, int)]
    pace: Pacer
    crossed: seq[int]
    done: int
    squares: seq[(int, int, int, int)]   # x, y, size, level
  let s = S(primes: sieve(sieveN), crossed: newSeqWith(sieveN + 1, -1), done: -1)
  for p in s.primes:
    if p * p > sieveN: break
    for m in countup(p * p, sieveN, p): s.cross.add (p, m)
  s.pace = forDuration(s.cross.len, v.seconds(5.5))
  # Euclid as squares cut off a 1071 x 462 rectangle
  var (x, y, w, h, level) = (0, 0, 1071, 462, 0)
  while w > 0 and h > 0:
    if w >= h:
      for _ in 0 ..< w div h:
        s.squares.add (x, y, h, level)
        x += h
      w = w mod h
    else:
      for _ in 0 ..< h div w:
        s.squares.add (x, y, w, level)
        y += w
      h = h mod w
    inc level
  const bits = "1000110000"   # 560
  Chapter(clrs: "Chapter 31", title: "Number-theoretic algorithms",
          note: "Euclid: gcd by repeated remainders · modular exponentiation: square, and multiply on 1 bits · sieve(n) crosses out p², p² + p, …",
          seconds: 9,
          draw: proc(v: Vis, f: int) =
            # sieve
            var cur = 0
            for _ in 0 ..< s.pace.take(v.frame):
              let (p, m) = s.cross[s.done + 1]
              inc s.done
              if s.crossed[m] < 0: s.crossed[m] = v.frame
              if m == p * p: v.audio.thock(0.2)
            if s.done >= 0: cur = s.cross[s.done][0]
            let finished = s.done == s.cross.len - 1
            for n in 1 .. sieveN:
              let (cx, cy) = ((n - 1) mod sieveCols, (n - 1) div sieveCols)
              let r = Rectangle(x: 60 + cx.float32 * 26, y: 210 + cy.float32 * 26, width: 24, height: 24)
              var c = theme.floor
              if n == 1: c = theme.wall
              elif s.crossed[n] >= 0: c = lerpColor(theme.bad, theme.wall, clamp01((v.frame - s.crossed[n]).float32 / 20))
              elif n == cur and not finished: c = theme.gold
              elif finished or n < cur * cur: c = lerpColor(theme.floor, theme.gold, if finished: 0.8 else: 0.45)
              drawRectangle(r, c)
            text(if finished: $s.primes.len & " primes ≤ " & $sieveN else: "crossing out multiples of " & $cur,
                 Vector2(x: 60, y: 1000), 24, if finished: theme.ok else: theme.text)
            # Euclid
            let sc = 860 / 1071
            let ox = 960'f32
            let oy = 210'f32
            drawRectangleLines(Rectangle(x: ox, y: oy, width: 1071 * sc, height: 462 * sc), 2, theme.dim)
            let shown = clamp((f - 20) div 10, 0, s.squares.len)
            if f >= 20 and (f - 20) mod 10 == 0 and shown <= s.squares.len and shown > 0:
              v.audio.thock(0.18)
            for i in 0 ..< shown:
              let (x, y, size, level) = s.squares[i]
              drawRectangle(Rectangle(x: ox + x.float32 * sc + 1, y: oy + y.float32 * sc + 1, width: size.float32 * sc - 2,
                                      height: size.float32 * sc - 2), withAlpha(idColor(level + 2), 0.8))
            const lines = ["1071 = 2 · 462 + 147", "462 = 3 · 147 + 21", "147 = 7 · 21 + 0"]
            for i, l in lines:
              if shown > [0, 2, 5][i]: text(l, Vector2(x: ox + 20 + i.float32 * 290, y: oy + 462 * sc + 16), 22, theme.text)
            if shown == s.squares.len:
              let (g, a, b) = egcd(1071, 462)
              text("gcd = " & $g & " = 1071·(" & $a & ") + 462·" & $b, Vector2(x: ox + 20, y: oy + 462 * sc + 52), 22, theme.ok)
            # 7^560 mod 561, column by column (CLRS figure 31.4)
            let ty = 680'f32
            text("7^560 mod 561, bit by bit", Vector2(x: ox, y: ty), 24, theme.gold)
            let cols = clamp((f - 200) div 16 + 1, 0, 10)
            if f >= 200 and (f - 200) mod 16 == 0 and cols <= 10: v.audio.thock(0.12, pitch = 1.3)
            var c = 0
            var d = 1
            for name, row in ["i", "b", "c", "d"].pairs:
              text(row, Vector2(x: ox, y: ty + 50 + name.float32 * 40), 22, theme.dim)
            for i in 0 ..< 10:
              let bit = bits[i]
              c = 2 * c
              d = d * d mod 561
              if bit == '1':
                inc c
                d = d * 7 mod 561
              if i >= cols: continue
              let x = ox + 50 + i.float32 * 78
              text($(9 - i), Vector2(x: x, y: ty + 50), 22, theme.dim)
              text($bit, Vector2(x: x, y: ty + 90), 22, if bit == '1': theme.gold else: theme.text)
              text($c, Vector2(x: x, y: ty + 130), 22, theme.text)
              text($d, Vector2(x: x, y: ty + 170), 22, if i == 9: theme.ok else: theme.text)
            if cols == 10:
              text("= " & $powMod(7, 560, 561) & ", although 561 = 3·11·17 – Fermat is fooled, isPrime(561) = " & $isPrime(561),
                   Vector2(x: ox, y: ty + 220), 22, theme.ok))

# ---------------------------------------------------------------------------
# 32: string matching with an automaton

proc stringMatching*(v: Vis): Chapter =
  const pat = "ababaca"
  const txt = "abababacabacababacababacababaca"
  type S = ref object
    delta: seq[array[char, int32]]
    states: seq[int]
  let s = S(delta: automaton(pat))
  var q = 0'i32
  for c in txt:
    q = s.delta[q][c]
    s.states.add q.int
  let pi = prefixFunction(pat)
  const per = 9
  Chapter(clrs: "Chapter 32", title: "String matching: finite automata",
          note: "automaton(\"" & pat & "\"): the state is how much of the pattern the text currently ends with; state 7 means a match.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            let i = clamp((f - 30) div per, -1, txt.len - 1)
            let cur = if i >= 0: s.states[i] else: 0
            if f >= 30 and (f - 30) mod per == 0 and i < txt.len:
              if cur == pat.len: v.audio.thock(0.32, pitch = 0.65) else: v.audio.thock(0.2)
            let sx = proc(q: int): float32 = 160 + q.float32 * 230
            let sy = 420'f32
            # transitions: forward along the pattern, back edges as arcs above
            for q in 0 ..< pat.len:
              drawLine(Vector2(x: sx(q) + 30, y: sy), Vector2(x: sx(q + 1) - 30, y: sy), 3, theme.ok)
              text($pat[q], Vector2(x: (sx(q) + sx(q + 1)) / 2, y: sy + 12), 24, theme.ok, Top)
            for q in 1 .. pat.len:
              for c in "abc":
                let d = s.delta[q][c].int
                if d == 0 or d == q + 1: continue
                let (a, b) = (Vector2(x: sx(q), y: sy - 30), Vector2(x: sx(d), y: sy - 30))
                let ctrl = Vector2(x: (a.x + b.x) / 2, y: sy - 80 - 30 * abs(q - d).float32)
                var prev = a
                for k in 1 .. 24:
                  let t = k / 24
                  let p = a * (1 - t) * (1 - t) + ctrl * (2 * t * (1 - t)) + b * (t * t)
                  drawLine(prev, p, 2, withAlpha(theme.accent, 0.7))
                  prev = p
                drawCircle(b, 5, theme.accent)
                text($c, a * 0.25 + ctrl * 0.5 + b * 0.25 - Vector2(y: 16), 18, theme.accent, Center)
            for q in 0 .. pat.len:
              node(Vector2(x: sx(q), y: sy), 30, if q == cur: theme.gold elif q == pat.len: theme.ok else: theme.panel, $q, 24,
                   if q == cur or q == pat.len: theme.bg else: theme.text, outline = theme.dim)
            text("other characters lead back to 0", Vector2(x: 160, y: 500), 20, theme.dim)
            # the text, with matches lit
            let cw = 58'f32
            let ty = 640'f32
            for j, c in txt:
              let r = Rectangle(x: 60 + j.float32 * cw, y: ty, width: cw - 6, height: 70)
              var fill = theme.panel
              for e in 0 .. i:
                if s.states[e] == pat.len and j in e - pat.len + 1 .. e: fill = withAlpha(theme.ok, 0.6)
              if j == i: fill = theme.gold
              drawRectangleRounded(r, 0.2, 4, fill)
              text($c, Vector2(x: r.x + r.width / 2, y: r.y + 35), 32, if j <= i: White else: theme.dim, Center)
            if i >= 0: text("state " & $cur, Vector2(x: 60 + i.float32 * cw + cw / 2, y: ty + 84), 20, theme.gold, Top)
            text("prefix function pi = " & pi.join(" ") & "  (the automaton's back edges come from it)",
                 Vector2(x: 60, y: 860), 22, theme.text)
            let matches = (0 .. i).toSeq.filterIt(s.states[it] == pat.len).len
            text("matches so far: " & $matches & "  –  findAll(text, pattern) gives the same with KMP",
                 Vector2(x: 60, y: 900), 22, theme.dim))

# ---------------------------------------------------------------------------
# 33: convex hull

proc convexHullChapter*(v: Vis): Chapter =
  type S = ref object
    cloud: seq[Pos]
    hull: Stepper[HullStep]
    pace: Pacer
    stack: seq[Pos]
    popped: seq[(Pos, int)]
    final: seq[Pos]
  let s = S()
  let c = Vector2(x: v.width * 0.4, y: v.height * 0.55)
  for _ in 0 ..< 260:
    let r = 330 * sqrt(v.rng.rand(1.0)) * (0.75 + 0.25 * v.rng.rand(1.0))
    let a = v.rng.rand(2 * PI)
    s.cloud.add (int(c.x + r * cos(a) * 1.35), int(c.y + r * sin(a)))
  var n = 0
  for _ in hullSteps(s.cloud): inc n
  s.hull = stepper(hullSteps(s.cloud))
  s.pace = forDuration(n, v.seconds(4.5))
  s.final = convexHull(s.cloud)
  proc vp(p: Pos): Vector2 = Vector2(x: p.x.float32, y: p.y.float32)
  Chapter(clrs: "Chapter 33", title: "Computational geometry: convex hull",
          note: "hullSteps(points): Andrew's monotone chain – sweep left to right, pop every point that turns the wrong way.",
          seconds: 7,
          draw: proc(v: Vis, f: int) =
            var sounded = false
            for (p, push) in s.hull.take(s.pace, v.frame):
              if push:
                s.stack.add p
                if not sounded: v.audio.thock(0.15, pitch = 1.2)
              else:
                discard s.stack.pop
                s.popped.add (p, v.frame)
                if not sounded: v.audio.thock(0.18, pitch = 0.8)
              sounded = true
            let done = s.hull.finished
            if done:
              for i in 0 ..< s.final.len:
                let (a, b) = (vp(s.final[i]), vp(s.final[(i + 1) mod s.final.len]))
                drawTriangle(c, a, b, withAlpha(theme.green, 0.12))
                drawTriangle(c, b, a, withAlpha(theme.green, 0.12))
            for p in s.cloud: drawCircle(vp(p), 4, theme.dim)
            for (p, at) in s.popped:
              let t = (v.frame - at).float32 / 20
              if t < 1: drawCircle(vp(p), 10 * (1 - t) + 4, withAlpha(theme.bad, 1 - t))
            let poly = if done: s.final & s.final[0] else: s.stack
            for i in 1 ..< poly.len: drawLine(vp(poly[i - 1]), vp(poly[i]), 4, if done: theme.green else: theme.gold)
            for p in poly: drawCircle(vp(p), 6, White)
            v.hud(TopRight, 360):
              h.title = "monotone chain"
              h.stat("points", s.cloud.len)
              h.stat("on the stack", s.stack.len)
              if done:
                h.stat("hull vertices", s.final.len)
                h.stat("area (shoelace)", abs(shoelace2(s.final)) div 2)
                h.stat("lattice points (Pick)", latticePoints(s.final)))

# ---------------------------------------------------------------------------
# 35: approximation algorithms

proc approximation*(v: Vis): Chapter =
  type S = ref object
    vcPts: seq[Vector2]
    vcEdges: seq[(int, int)]
    vcSteps: seq[(int, int)]
    vcOpt: int
    tspPts: seq[Vector2]
    mstEdges: seq[Edge]
    tour: seq[int]
    tourLen, optLen, mstLen: int
    cells: seq[Pos]
    sets: seq[seq[int]]
    scSteps: seq[tuple[set: int, newly: seq[int]]]
  let s = S()
  let pw = (v.width - 160) / 3
  proc panel(i: int): Rectangle = Rectangle(x: 40 + i.float32 * (pw + 40), y: 260, width: pw, height: 600)
  # vertex cover
  let p0 = panel(0)
  for _ in 0 ..< 12: s.vcPts.add Vector2(x: p0.x + 30 + v.rng.rand(p0.width - 60), y: p0.y + 30 + v.rng.rand(p0.height - 60))
  while s.vcEdges.len < 18:
    let (a, b) = (v.rng.rand(11), v.rng.rand(11))
    if a != b and (min(a, b), max(a, b)) notin s.vcEdges: s.vcEdges.add (min(a, b), max(a, b))
  for e in vertexCoverSteps(s.vcEdges): s.vcSteps.add e
  s.vcOpt = 12
  for mask in 0 ..< (1 shl 12):
    if s.vcEdges.allIt(((mask shr it[0]) and 1) == 1 or ((mask shr it[1]) and 1) == 1):
      s.vcOpt = min(s.vcOpt, popCount(mask))
  # travelling salesman
  let p1 = panel(1)
  for _ in 0 ..< 13: s.tspPts.add Vector2(x: p1.x + 30 + v.rng.rand(p1.width - 60), y: p1.y + 30 + v.rng.rand(p1.height - 60))
  var dist = newSeqWith(13, newSeq[int](13))
  var all: seq[Edge]
  for i in 0 ..< 13:
    for j in 0 ..< 13:
      dist[i][j] = int(distance(s.tspPts[i], s.tspPts[j]))
      if i < j: all.add (i, j, dist[i][j])
  s.mstEdges = mst(13, all)
  s.mstLen = s.mstEdges.mapIt(it.w).foldl(a + b, 0)
  s.tour = tspApprox(dist)
  for i in 0 ..< s.tour.len: s.tourLen += dist[s.tour[i]][s.tour[(i + 1) mod s.tour.len]]
  s.optLen = heldKarp(dist, cycle = true)
  # set cover on an 8 x 6 grid
  for y in 0 ..< 6:
    for x in 0 ..< 8: s.cells.add (x, y)
  var covered = newSeq[bool](48)
  for _ in 0 ..< 16:
    let (w, h) = (v.rng.rand(2 .. 4), v.rng.rand(2 .. 3))
    let (x0, y0) = (v.rng.rand(8 - w), v.rng.rand(6 - h))
    var st: seq[int]
    for y in y0 ..< y0 + h:
      for x in x0 ..< x0 + w:
        st.add y * 8 + x
        covered[y * 8 + x] = true
    s.sets.add st
  for i in 0 ..< 48:
    if not covered[i]: s.sets[v.rng.rand(s.sets.len - 1)].add i
  for st in setCoverSteps(48, s.sets): s.scSteps.add st
  Chapter(clrs: "Chapter 35", title: "Approximation algorithms",
          note: "Fast answers with guarantees: vertex cover ≤ 2 × optimum, MST-walk tour ≤ 2 × optimum, greedy set cover ≤ ln n × optimum.",
          seconds: 9,
          draw: proc(v: Vis, f: int) =
            for i in 0 ..< 3: drawRectangleRoundedLines(panel(i), 0.03, 6, 2, withAlpha(theme.dim, 0.5))
            # vertex cover: take any uncovered edge, both ends
            let k = clamp((f - 20) div 40 + 1, 0, s.vcSteps.len)
            if f >= 20 and (f - 20) mod 40 == 0 and k <= s.vcSteps.len and k > 0: v.audio.thock(0.2, pan = -0.6)
            var inCover = newSeq[bool](12)
            for j in 0 ..< k: (inCover[s.vcSteps[j][0]] = true; inCover[s.vcSteps[j][1]] = true)
            for (a, b) in s.vcEdges:
              let picked = (a, b) in s.vcSteps[0 ..< k]
              let col = if picked: theme.gold elif inCover[a] or inCover[b]: withAlpha(theme.ok, 0.5) else: theme.dim
              drawLine(s.vcPts[a], s.vcPts[b], if picked: 5 else: 2, col)
            for i, p in s.vcPts: node(p, 13, if inCover[i]: theme.bad else: theme.accent, "", 12)
            text("vertex cover", Vector2(x: panel(0).x, y: 210), 26, theme.gold)
            text("cover " & $(2 * k) & (if k == s.vcSteps.len: "  ·  optimum " & $s.vcOpt else: ""),
                 Vector2(x: panel(0).x, y: 880), 22, if k == s.vcSteps.len: theme.ok else: theme.text)
            # TSP: the MST, then the tour that walks it
            let mstShown = clamp((f - 20) div 12, 0, s.mstEdges.len)
            let tourShown = clamp((f - 20 - s.mstEdges.len * 12 - 20) div 14, 0, s.tour.len)
            if tourShown > 0 and (f - 20 - s.mstEdges.len * 12 - 20) mod 14 == 0: v.audio.thock(0.18)
            for e in s.mstEdges[0 ..< mstShown]: drawLine(s.tspPts[e.a], s.tspPts[e.b], 6, withAlpha(theme.accent, 0.45))
            for j in 1 ..< tourShown: drawLine(s.tspPts[s.tour[j - 1]], s.tspPts[s.tour[j]], 3, theme.gold)
            if tourShown == s.tour.len: drawLine(s.tspPts[s.tour[^1]], s.tspPts[s.tour[0]], 3, theme.gold)
            for i, p in s.tspPts: node(p, 10, if i == 0: theme.start else: White, "", 10)
            text("travelling salesman", Vector2(x: panel(1).x, y: 210), 26, theme.gold)
            text("MST " & $s.mstLen & (if tourShown == s.tour.len: "  ·  tour " & $s.tourLen & "  ·  optimum " & $s.optLen else: ""),
                 Vector2(x: panel(1).x, y: 880), 22, if tourShown == s.tour.len: theme.ok else: theme.text)
            # greedy set cover
            let p2 = panel(2)
            let cs = min(p2.width / 8, p2.height / 6) - 4
            let picks = clamp((f - 20) div 45 + 1, 0, s.scSteps.len)
            if f >= 20 and (f - 20) mod 45 == 0 and picks <= s.scSteps.len and picks > 0: v.audio.thock(0.2, pan = 0.6)
            var owner = newSeqWith(48, -1)
            for j in 0 ..< picks:
              for e in s.scSteps[j].newly: owner[e] = s.scSteps[j].set
            for i, c in s.cells:
              let r = Rectangle(x: p2.x + 10 + c.x.float32 * (cs + 4), y: p2.y + 20 + c.y.float32 * (cs + 4), width: cs, height: cs)
              drawRectangleRounded(r, 0.15, 4, if owner[i] >= 0: idColor(owner[i]) else: theme.panel)
            if picks > 0 and picks <= s.scSteps.len:
              for e in s.sets[s.scSteps[picks - 1].set]:
                let c = s.cells[e]
                drawRectangleLines(Rectangle(x: p2.x + 8 + c.x.float32 * (cs + 4), y: p2.y + 18 + c.y.float32 * (cs + 4),
                                             width: cs + 4, height: cs + 4), 3, White)
            text("greedy set cover", Vector2(x: p2.x, y: 210), 26, theme.gold)
            text($picks & " of " & $s.sets.len & " sets" & (if picks == s.scSteps.len: " cover all 48" else: ""),
                 Vector2(x: p2.x, y: 880), 22, if picks == s.scSteps.len: theme.ok else: theme.text))
