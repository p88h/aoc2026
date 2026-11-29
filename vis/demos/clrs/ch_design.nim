## Design techniques: divide and conquer (Strassen, 4), dynamic programming
## (15), greedy algorithms (activity selection and Huffman codes, 16).

import std/[sequtils, strutils, tables, algorithm, math]
import vislib, traces, ui

# ---------------------------------------------------------------------------
# 4: Strassen's seven products

proc strassen*(v: Vis): Chapter =
  type S = ref object
    a, b, c: Mat
    p: array[7, Mat]
    mults: array[7, int]
  let s = S()
  for i in 0 ..< 4:
    s.a.add newSeq[int](4)
    s.b.add newSeq[int](4)
    for j in 0 ..< 4:
      s.a[i][j] = v.rng.rand(0 .. 9)
      s.b[i][j] = v.rng.rand(0 .. 9)
  let (a11, a12, a21, a22) = (s.a.quad(0, 0), s.a.quad(0, 1), s.a.quad(1, 0), s.a.quad(1, 1))
  let (b11, b12, b21, b22) = (s.b.quad(0, 0), s.b.quad(0, 1), s.b.quad(1, 0), s.b.quad(1, 1))
  let operands = [(a11, b12 - b22), (a11 + a12, b22), (a21 + a22, b11), (a22, b21 - b11),
                  (a11 + a22, b11 + b22), (a12 - a22, b21 + b22), (a11 - a21, b11 + b12)]
  for i, (x, y) in operands: s.p[i] = multiply(x, y, s.mults[i])
  var total = 0
  s.c = multiply(s.a, s.b, total)
  const formulas = ["P1 = A11 · (B12 − B22)", "P2 = (A11 + A12) · B22", "P3 = (A21 + A22) · B11",
                    "P4 = A22 · (B21 − B11)", "P5 = (A11 + A22) · (B11 + B22)", "P6 = (A12 − A22) · (B21 + B22)",
                    "P7 = (A11 − A21) · (B11 + B12)"]
  const uses: array[7, (set[0..3], set[0..3])] = [({0}, {1, 3}), ({0, 1}, {3}), ({2, 3}, {0}), ({3}, {2, 0}),
                                                   ({0, 3}, {0, 3}), ({1, 3}, {2, 3}), ({0, 2}, {0, 1})]
  const cForm = ["C11 = P5 + P4 − P2 + P6", "C12 = P1 + P2", "C21 = P3 + P4", "C22 = P5 + P1 − P3 − P7"]
  const cUses: array[4, set[0..6]] = [{4, 3, 1, 5}, {0, 1}, {2, 3}, {4, 0, 2, 6}]
  Chapter(clrs: "Chapter 4", title: "Divide and conquer: Strassen",
          note: "Split each matrix into quadrants: 7 block products instead of 8, so T(n) = 7T(n/2) + O(n²) = O(n^2.81).",
          seconds: 9,
          draw: proc(v: Vis, f: int) =
            let k = clamp((f - 30) div 45, -1, 7)       # products done
            let cq = clamp((f - 30 - 7 * 45) div 35, -1, 4)
            if f >= 30 and (f - 30) mod 45 == 0 and k < 7: v.audio.thock(0.25)
            if k == 7 and (f - 30 - 7 * 45) mod 35 == 0 and cq < 4: v.audio.thock(0.3, pitch = 0.65)
            let tint = [rgb(0x4a78c8), rgb(0x3f9e6a), rgb(0xc8823c), rgb(0x9a5ac8)]
            proc grid(m: Mat, x0: float32, name: string, lit: set[0..3], shown: set[0..3]) =
              text(name, Vector2(x: x0, y: 200), 30, theme.gold)
              for i in 0 ..< 4:
                for j in 0 ..< 4:
                  let q = (i div 2) * 2 + j div 2
                  let r = Rectangle(x: x0 + j.float32 * 74, y: 250 + i.float32 * 74, width: 70, height: 70)
                  drawRectangleRounded(r, 0.15, 4, withAlpha(tint[q], if q in lit: 0.95 else: 0.35))
                  if q in shown: text($m[i][j], Vector2(x: r.x + 35, y: r.y + 35), 26, White, Center)
              for q in lit:
                let r = Rectangle(x: x0 + (q mod 2).float32 * 148 - 3, y: 247 + (q div 2).float32 * 148, width: 148, height: 148)
                drawRectangleLines(r, 4, theme.gold)
            var la, lb, cLit, cShown: set[0..3]
            if k in 0 .. 6: (la, lb) = uses[k]
            if cq in 0 .. 3: cLit.incl cq
            for q in 0 ..< cq: cShown.incl q
            grid(s.a, 80, "A", la, {0, 1, 2, 3})
            text("×", Vector2(x: 420, y: 395), 48, theme.dim, Center)
            grid(s.b, 480, "B", lb, {0, 1, 2, 3})
            text("=", Vector2(x: 820, y: 395), 48, theme.dim, Center)
            grid(s.c, 880, "C", cLit, cShown)
            for i in 0 ..< 7:
              let y = 210 + i.float32 * 78
              let lit = i == k or (cq in 0 .. 3 and i in cUses[cq])
              text(formulas[i], Vector2(x: 1240, y: y + 12), 24, if lit: theme.gold elif i < k: theme.text else: theme.dim)
              if i < k:
                for r in 0 .. 1:
                  text($s.p[i][r][0] & "  " & $s.p[i][r][1], Vector2(x: 1880, y: y + r.float32 * 26), 20,
                       if lit: theme.gold else: theme.dim, TopRight)
            for q in 0 ..< 4:
              text(cForm[q], Vector2(x: 80, y: 600 + q.float32 * 44), 26,
                   if q == cq: theme.gold elif q < cq: theme.text else: theme.dim)
            let done = min(max(k, 0), 7)
            text("scalar multiplications: " & $s.mults[0 ..< done].foldl(a + b, 0) & (if done == 7: " = 7 × 7 = 49" else: "") &
                 "   (naive 4³ = 64; for n = 1024: " & $(7 ^ 10) & " vs " & $(1024 ^ 3) & ")",
                 Vector2(x: 80, y: 820), 24, theme.text)
            if cq >= 4: text("C = A·B ✓", Vector2(x: 80, y: 870), 28, theme.ok))

# ---------------------------------------------------------------------------
# 15: edit distance

const
  dpA = "ALGORITHMS"
  dpB = "LOGARITHMS"

proc dynamicProgramming*(v: Vis): Chapter =
  type S = ref object
    big: AsciiRay
    table: Grid[int]
    align: seq[Pos]
  let s = S(big: newAsciiRay(30, v.width, v.height, Vector2(x: 80, y: 200)), table: editTable(dpA, dpB))
  s.align = editPath(dpA, dpB, s.table)
  Chapter(clrs: "Chapter 15", title: "Dynamic programming",
          note: "editTable(a, b): each cell from its three neighbours; editPath walks back the cheapest way.",
          seconds: 7.5,
          draw: proc(v: Vis, f: int) =
            let t = s.big
            let (w, h) = (dpA.len + 1, dpB.len + 1)
            let diag = (f - v.seconds(0.4)) div 4
            let pathShown = max(0, (f - v.seconds(0.4) - (w + h) * 4) div 5)
            const cw = 4
            for i in 0 ..< dpA.len: t.put(4 + (i + 1) * cw + 2, 0, $dpA[i], theme.gold)
            for j in 0 ..< dpB.len: t.put(1, 2 + j, $dpB[j], theme.gold)
            var onPath = newGrid[bool](w, h)
            for k in 0 ..< min(pathShown, s.align.len): onPath[s.align[k]] = true
            let maxV = max(dpA.len, dpB.len).float32
            for j in 0 ..< h:
              for i in 0 ..< w:
                if i + j > diag: continue
                let val = s.table[i, j]
                let bg = if onPath[i, j]: withAlpha(theme.gold, 0.35) else: Blank
                t.put(4 + i * cw, 1 + j, align($val, 3), gradient(val.float32 / maxV, [theme.ok, theme.gold, theme.bad]), bg)
            if diag >= 0 and diag <= w + h and f mod 8 == 0 and f >= v.seconds(0.4):
              v.audio.thock(0.18)
            let col = 4 + w * cw + 6
            t.put(col, 2, "a = " & dpA, theme.text)
            t.put(col, 3, "b = " & dpB, theme.text)
            if pathShown >= s.align.len:
              t.put(col, 5, "editDistance = " & $editDistance(dpA, dpB), theme.ok)
              t.put(col, 6, "lcs = " & lcs(dpA, dpB).join, theme.ok)
              t.put(col, 8, "proc f(...) {.memo.} =", theme.dim)
              t.put(col, 9, "  caches any recursion", theme.dim))

# ---------------------------------------------------------------------------
# 16: activity selection and Huffman codes

proc greedy*(v: Vis): Chapter =
  const phrase = "jingle bells jingle all the way"
  type S = ref object
    acts: seq[Slice[int]]
    steps: seq[ActivityStep]
    syms: seq[char]
    weights: seq[int]
    huff: Huffman
    codes: seq[string]
  let s = S()
  for (a, b) in [(1, 4), (3, 5), (0, 6), (5, 7), (3, 9), (5, 9), (6, 10), (8, 11), (8, 12), (2, 14), (12, 16)]:
    s.acts.add a .. b   # CLRS figure 16.1
  for st in activitySteps(s.acts): s.steps.add st
  var counts = initCountTable[char]()
  for c in phrase: counts.inc c
  for c, n in counts:
    s.syms.add c
    s.weights.add n
  s.huff = huffman(s.weights)
  s.codes = codes(s.huff)
  Chapter(clrs: "Chapter 16", title: "Greedy algorithms",
          note: "Take the activity that ends first, skip clashes · Huffman: merge the two rarest trees until one is left.",
          seconds: 9,
          draw: proc(v: Vis, f: int) =
            # activities, ordered by finishing time
            let k = clamp((f - 20) div 24 + 1, 0, s.steps.len)
            if f >= 20 and (f - 20) mod 24 == 0 and k <= s.steps.len and k > 0:
              if s.steps[k - 1].chosen: v.audio.thock(0.28, pitch = 0.8) else: v.audio.thock(0.12, pitch = 1.3)
            text("activity selection (CLRS 16.1)", Vector2(x: 60, y: 190), 26, theme.gold)
            let sx = proc(t: int): float32 = 120 + t.float32 * 50
            for row, (i, chosen) in s.steps:
              let a = s.acts[i]
              let y = 250 + row.float32 * 60
              let c = if row >= k: withAlpha(theme.dim, 0.5) elif chosen: theme.ok else: withAlpha(theme.bad, 0.6)
              drawRectangleRounded(Rectangle(x: sx(a.a), y: y, width: sx(a.b) - sx(a.a), height: 40), 0.3, 4, c)
              text("a" & $(i + 1), Vector2(x: 70, y: y + 8), 22, theme.dim)
              if row == k - 1: drawRectangleLines(Rectangle(x: sx(a.a) - 3, y: y - 3, width: sx(a.b) - sx(a.a) + 6, height: 46), 3, theme.gold)
            for t in countup(0, 16, 2): text($t, Vector2(x: sx(t), y: 920), 18, theme.dim, Top)
            if k == s.steps.len:
              let picked = s.steps.filterIt(it.chosen).mapIt("a" & $(it.index + 1))
              text($picked.len & " activities: " & picked.join(" "), Vector2(x: 60, y: 960), 24, theme.ok)
            # Huffman: leaves at their final places, merges appear in order
            let n = s.syms.len
            let merges = clamp((f - 40) div 20 + 1, 0, n - 1)
            if f >= 40 and (f - 40) mod 20 == 0 and merges <= n - 1 and merges > 0: v.audio.thock(0.22)
            text("Huffman code of \"" & phrase & "\"", Vector2(x: 1000, y: 190), 26, theme.gold)
            template hf: untyped = s.huff
            let pos = layoutTree(hf.root, proc(x: int): seq[int] = (if hf.nodes[x].left < 0: @[] else: @[hf.nodes[x].left, hf.nodes[x].right]),
                                 Rectangle(x: 1000, y: 260, width: 860, height: 470))
            for x in n ..< n + merges:
              let nd = hf.nodes[x]
              for (c, bit) in [(nd.left, "0"), (nd.right, "1")]:
                edge(pos[x], pos[c])
                let m = (pos[x] + pos[c]) / 2
                text(bit, m, 14, theme.dim, Center)
            for x in 0 ..< n + merges:
              let nd = hf.nodes[x]
              if nd.symbol >= 0:
                let ch = s.syms[nd.symbol]
                node(pos[x], 17, theme.accent, (if ch == ' ': "_" else: $ch), 18)
                text($nd.weight, Vector2(x: pos[x].x, y: pos[x].y + 22), 14, theme.dim, Top)
              else: node(pos[x], 13, theme.gold, $nd.weight, 13)
            if merges == n - 1:
              var bits = 0
              for i in 0 ..< n: bits += s.weights[i] * s.codes[i].len
              var order = toSeq(0 ..< n)
              order.sort(proc(a, b: int): int = cmp(s.codes[a].len, s.codes[b].len))
              for j, i in order:
                let ch = s.syms[i]
                text((if ch == ' ': "_" else: $ch) & " " & s.codes[i], Vector2(x: 1000 + (j mod 4).float32 * 215, y: 800 + (j div 4).float32 * 34),
                     20, theme.text)
              text($bits & " bits instead of " & $(phrase.len * 8), Vector2(x: 1000, y: 960), 24, theme.ok))
