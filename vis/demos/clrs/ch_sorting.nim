## Sorting and order statistics: the race (2 + 27), permutations (5),
## heapsort (6), quicksort (7), radix sort and selection (8–9).

import std/[math, sequtils, strutils]
import vislib, traces, ui

proc randomValues(v: Vis, n, hi: int): seq[int] =
  for _ in 0 ..< n: result.add v.rng.rand(1 .. hi)

proc sortRace*(v: Vis): Chapter =
  let xs = randomValues(v, 96, 100)
  type S = ref object
    views: array[3, SortView]
  let s = S(views: [initSortView(xs, insertionSort(xs)), initSortView(xs, mergeSort(xs)),
                    initSortView(xs, parallelMergeSort(xs), lanes = true)])
  const names = ["insertion sort", "merge sort", "parallel merge sort · 4 workers"]
  const costs = ["O(n²)", "O(n lg n)", "O(n lg n / p) – CLRS 27"]
  Chapter(clrs: "Chapter 2 (+ 27)", title: "Getting started: sorting",
          note: "Same 96 numbers, same steps per frame – one step is a compare or a write (all four workers write at once).",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            for i in 0 ..< 3:
              let r = Rectangle(x: 420, y: 190 + i.float32 * 285, width: v.width - 460, height: 240)
              if f > 20 and not s.views[i].done:
                let ops = s.views[i].advance(4, v.frame)
                for o in ops:
                  if o.kind == opWrite and f mod 6 == 2 * i:
                    v.audio.thock(0.15, pan = (i - 1).float32 * 0.6)
                    break
                if s.views[i].done: v.audio.thock(0.3, pan = (i - 1).float32 * 0.6, pitch = 0.65)
              s.views[i].draw(r, v.frame)
              text(names[i], Vector2(x: 40, y: r.y + 20), 28, theme.gold)
              text(costs[i], Vector2(x: 40, y: r.y + 62), 22, theme.dim)
              let status = if s.views[i].done: "sorted in " & $s.views[i].ticks & " steps ✓"
                           else: $int(s.views[i].progress * 100) & "% after " & $s.views[i].ticks & " steps"
              text(status, Vector2(x: 40, y: r.y + 100), 22, if s.views[i].done: theme.ok else: theme.text))

proc permutations*(v: Vis): Chapter =
  type S = ref object
    swaps: seq[(int, int)]
    perms: seq[seq[char]]
    cands: seq[int]
    hires: seq[int]
  let s = S(swaps: fisherYates(20, v.rng))
  for p in permutations("ABCD"): s.perms.add p
  s.cands = toSeq(1 .. 50)
  v.rng.shuffle(s.cands)
  const swapFrames = 12
  Chapter(clrs: "Chapter 5", title: "Randomized algorithms",
          note: "fisherYates: swap each position with a random earlier one · the hiring problem · permutations(xs) by Heap's algorithm",
          seconds: 9,
          draw: proc(v: Vis, f: int) =
            # Fisher–Yates: cards trade places along arcs
            let k = max(0, f - 20) div swapFrames
            let t = (max(0, f - 20) mod swapFrames).float32 / swapFrames
            var order = toSeq(0 ..< 20)
            for i in 0 ..< min(k, s.swaps.len):
              let (a, b) = s.swaps[i]
              swap(order[a], order[b])
            let active = k < s.swaps.len and f >= 20
            if active and t == 0: v.audio.thock(0.22)
            let cw = 84'f32
            let x0 = (v.width - 20 * cw) / 2
            for slot, card in order:
              var p = Vector2(x: x0 + slot.float32 * cw, y: 240)
              if active:
                let (a, b) = s.swaps[k]
                let e = easeInOutCubic(t)
                if slot == a: p = Vector2(x: lerp(x0 + a.float32 * cw, x0 + b.float32 * cw, e), y: 240 - hop(e, 70))
                elif slot == b: p = Vector2(x: lerp(x0 + b.float32 * cw, x0 + a.float32 * cw, e), y: 240 + hop(e, 70))
              let rc = Rectangle(x: p.x + 4, y: p.y, width: cw - 8, height: 120)
              drawRectangleRounded(rc, 0.2, 6, hsv(card.float32 * 18, 0.65, 0.9))
              text($(card + 1), Vector2(x: rc.x + rc.width / 2, y: rc.y + 60), 30, theme.bg, Center)
            if active:
              let (a, b) = s.swaps[k]
              text("swap " & $(a + 1) & " ↔ " & $(b + 1), Vector2(x: v.width / 2, y: 400), 24, theme.gold, Top)
            # the hiring problem: hire whenever a candidate beats everyone so far
            let seen = clamp((f - 30) div 5, 0, s.cands.len)
            var best = 0
            var hired = 0
            let r = Rectangle(x: 60, y: 520, width: 1000, height: 430)
            let bw = r.width / s.cands.len.float32
            for i in 0 ..< s.cands.len:
              let q = s.cands[i]
              let isHire = i < seen and q > best
              if isHire: (best = q; inc hired)
              let c = if i >= seen: withAlpha(theme.dim, 0.35) elif isHire: theme.gold else: theme.dim
              let h = r.height * q.float32 / 50
              drawRectangle(Rectangle(x: r.x + i.float32 * bw + 1, y: r.y + r.height - h, width: bw - 2, height: h), c)
            if seen > 0 and seen <= s.cands.len and (f - 30) mod 5 == 0 and best == s.cands[seen - 1]:
              v.audio.thock(0.28, pitch = 0.75)
            text("hiring problem: " & $hired & " hires so far (expected H_n ≈ ln n ≈ " &
                 formatFloat(ln(50.0) + 0.5772, ffDecimal, 2) & ")", Vector2(x: r.x, y: r.y + r.height + 20), 24, theme.text)
            # Heap's algorithm: each permutation one swap from the last
            let shown = clamp((f - 10) div 9, 0, s.perms.len)
            for i in 0 ..< shown:
              let (col, row) = (i div 8, i mod 8)
              let p = Vector2(x: 1200 + col.float32 * 230, y: 540 + row.float32 * 52)
              for j, ch in s.perms[i]:
                let changed = i > 0 and s.perms[i - 1][j] != ch
                let rc = Rectangle(x: p.x + j.float32 * 44, y: p.y, width: 38, height: 40)
                drawRectangleRounded(rc, 0.25, 4, hsv((ord(ch) - ord('A')).float32 * 80, 0.6, if changed: 1.0 else: 0.7))
                text($ch, Vector2(x: rc.x + 19, y: rc.y + 20), 24, theme.bg, Center)
            text($shown & " / 24 permutations of ABCD", Vector2(x: 1200, y: 970), 24, theme.text))

proc heapsort*(v: Vis): Chapter =
  let xs = randomValues(v, 31, 99)
  type S = ref object
    view: SortView
  let s = S(view: initSortView(xs, heapSort(xs)))
  Chapter(clrs: "Chapter 6", title: "Heapsort",
          note: "Build a max-heap in the array (index i has children 2i+1, 2i+2), then swap the root to the end and sift down.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            if f > 20:
              for o in s.view.advance(1, v.frame):
                if o.kind == opSwap and f mod 4 == 0: v.audio.thock(0.15)
            let area = Rectangle(x: 80, y: 200, width: v.width - 160, height: 360)
            var pos = newSeq[Vector2](31)
            for i in 0 ..< 31:
              let level = int(log2(float(i + 1)))
              let k = i + 1 - (1 shl level)
              pos[i] = Vector2(x: area.x + (k.float32 + 0.5) / float32(1 shl level) * area.width,
                               y: area.y + level.float32 * area.height / 4)
            let heapSize = s.view.hi + 1
            for i in 1 ..< min(heapSize, 31): edge(pos[(i - 1) div 2], pos[i])
            for i in 0 ..< 31:
              if i < heapSize: node(pos[i], 22, s.view.colorAt(i, v.frame, false), $s.view.vals[i], 18)
              else: node(pos[i], 22, withAlpha(theme.dim, 0.25), $s.view.vals[i], 18, theme.dim)
            s.view.draw(Rectangle(x: 80, y: 640, width: v.width - 160, height: 360), v.frame, shade = false)
            let r = Rectangle(x: 80, y: 640, width: v.width - 160, height: 360)
            if heapSize < 31:
              let w = r.width / 31
              drawRectangleLines(Rectangle(x: r.x + heapSize.float32 * w, y: r.y - 6, width: (31 - heapSize).float32 * w,
                                           height: r.height + 12), 2, theme.ok)
            text("heap: " & $heapSize & " · sorted: " & $(31 - heapSize) & (if s.view.done: "  ✓" else: ""),
                 Vector2(x: 80, y: 1015), 22, theme.text))

proc quicksort*(v: Vis): Chapter =
  let xs = randomValues(v, 90, 100)
  type S = ref object
    view: SortView
  let s = S(view: initSortView(xs, quickSort(xs)))
  Chapter(clrs: "Chapter 7", title: "Quicksort",
          note: "Partition around a pivot (red): smaller to the left, larger to the right – then sort both sides the same way.",
          seconds: 8,
          draw: proc(v: Vis, f: int) =
            if f > 20:
              for o in s.view.advance(3, v.frame):
                if o.kind == opMark and o.j >= o.i: v.audio.thock(0.22, pitch = 0.8)
                elif o.kind == opSwap and f mod 5 == 0: v.audio.thock(0.12)
            s.view.draw(Rectangle(x: 60, y: 200, width: v.width - 120, height: 780), v.frame)
            text((if s.view.done: "sorted ✓  " else: "partitioning " & $s.view.lo & " .. " & $s.view.hi & "  ") &
                 $s.view.pos & " ops", Vector2(x: 60, y: 1000), 24, theme.text))

proc radixSelect*(v: Vis): Chapter =
  var nums: seq[int]
  for _ in 0 ..< 15: nums.add v.rng.rand(100 .. 999)
  let picks = randomValues(v, 63, 100)
  type S = ref object
    passes: seq[seq[int]]
    sel: SortView
  let s = S(passes: @[nums] & radixPasses(nums, 3), sel: initSortView(picks, quickSelect(picks, 31)))
  const passLen = 120
  Chapter(clrs: "Chapters 8–9", title: "Sorting in linear time · order statistics",
          note: "Radix sort: a stable counting sort per digit, least significant first. Quickselect: partition, then follow only k's side.",
          seconds: 9,
          draw: proc(v: Vis, f: int) =
            # radix: rows glide into their order after each pass; the pass's digit lights up
            let pass = clamp((f - 30) div passLen, 0, 3)
            let t = if pass < 3: window((f - 30) mod passLen, 40, 60, easeInOutCubic) else: 1'f32
            let before = s.passes[min(pass, 3)]
            let after = s.passes[min(pass + 1, 3)]
            if pass < 3 and (f - 30) mod passLen == 40 and f >= 30: v.audio.thock(0.25, pitch = 0.75)
            text("radix sort", Vector2(x: 80, y: 190), 28, theme.gold)
            for x in s.passes[0]:
              let ra = before.find(x)
              let rb = after.find(x)
              let y = 250 + lerp(ra.float32, rb.float32, if f < 30: 0'f32 else: t) * 50
              let digits = $x
              for d in 0 ..< 3:
                let lit = pass < 3 and f >= 30 and d == 2 - pass
                text($digits[d], Vector2(x: 120 + d.float32 * 30, y: y), 38, if lit: theme.gold else: theme.text)
            text(if pass < 3 and f >= 30: "pass " & $(pass + 1) & ": by the " & ["ones", "tens", "hundreds"][pass] else: "",
                 Vector2(x: 260, y: 250), 24, theme.dim)
            # quickselect for the median
            if f > 20:
              for o in s.sel.advance(1, v.frame):
                if o.kind == opMark: v.audio.thock(0.2)
            let r = Rectangle(x: 700, y: 230, width: v.width - 760, height: 720)
            text("quickselect: the median (k = 31 of 63)", Vector2(x: 700, y: 190), 28, theme.gold)
            s.sel.draw(r, v.frame)
            if s.sel.done:
              let w = r.width / 63
              drawRectangleLines(Rectangle(x: r.x + 31 * w - 2, y: r.y - 6, width: w + 4, height: r.height + 12), 3, theme.gold)
              text("median = " & $s.sel.vals[31] & " after " & $s.sel.pos & " ops – the rest is only partly ordered",
                   Vector2(x: 700, y: 980), 24, theme.ok)
            else:
              text("range " & $s.sel.lo & " .. " & $s.sel.hi, Vector2(x: 700, y: 980), 24, theme.text))
