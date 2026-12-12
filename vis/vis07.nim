## Day 7 visualisation: `nimble vis 7` (add `sample` for the example input)
##
## The puzzle solved by hand on a worksheet, replaying `worksheet`. Every
## instruction is a linear equation (`X is at p`, `Y is d from X`: Y - X = d,
## `Z is between X and Y`: 2·Z = X + Y). Whenever a line has a single unknown
## left it is worked out – forwards or backwards – with the known points filled
## in before the result is written (green). When no line has, part 2 gets
## stuck: a small group of lines is taken together, each with what is known
## moved to the right, multiplied so that everything but one unknown cancels
## (struck out in red), and added up – that point then unblocks the next lines.
## The right is a map of the points determined so far, both groups side by side
## at one scale: given points as crosses, "from" as arrows, "between" as the
## line through the midpoint, points from a group ringed in green.

import std/unicode, vislib, day07

const window* = WindowCfg(fps: 60, fontSize: 16, hold: 3)

const
  Pitch = 30'f32
  RowsPerPage = 30
  FirstRow = 4                # paper row of the first worksheet line
  TextSize = 20'f32
  colNo = 82'f32              # right edge of the line numbers
  colIn = 94'f32
  colWork = 404'f32
  colTerms = colWork + 50     # a group line's terms, after its multiplier
  sheetRight = 1010'f32
  margin = 1030'f32           # red rule between worksheet and map
  mapArea = Rectangle(x: 1066, y: 160, width: 824, height: 880)
  inPen = pencil.tinted(rgb(0x4a4a56, 215))
  numPen = pencil.tinted(rgb(0x6a6a76, 170)).sized(1.1)
  eqPen = ballpoint
  solvedPen = greenPen
  notePen = redPen
  strikePen = redPen.sized(2.0)
  relPen = pencil.tinted(rgb(0x50505c, 110)).sized(1.0)
  dotPens = [ballpoint, fineliner]
  glow = highlighter.sized(20)
  # pacing (frames per worksheet line)
  slowFrames = 75'f32         # the first line of part 1
  decay = 0.72'f32            # each next line a bit faster...
  fastFrames = 1.0'f32        # ...down to this
  groupFrames = 90'f32        # the lines of the first group
  groupDecay = 0.55'f32       # each next group faster
  keyFrames = 120'f32         # the line that pins a target
  headingFrames = 60'f32

# --- the solution, worked by hand ---------------------------------------------

type
  StepKind = enum Solve, Combine
  Reduced = tuple[eq: int, factor: Rat, coef: seq[(int, Rat)], rhs: seq[Rat]]
    ## A line with the known locations moved to the right-hand side, times `factor`.
  Step = object
    v: int                   ## the location worked out
    value: seq[Rat]
    case kind: StepKind
    of Solve: eq: int         ## the line with `v` as its only unknown
    of Combine: group: seq[Reduced]  ## lines whose multiples add up to `v = value`

iterator worksheet(d: Data, t: int): Step =
  ## Solving it by hand, up to location `t`: whenever a line has a single
  ## unknown left, work it out (forwards or backwards), in `plan` order; when
  ## none has, find the smallest group of lines that pins an unknown down
  ## (elimination with `trace`, over the lines still open), add up the right
  ## multiples of them to get it, and carry on. Same answers as `locate`, much
  ## slower – it shows the work.
  let order = d.plan(t)
  var val = newSeq[seq[Rat]](d.names.len)  # empty: unknown
  var unknown = newSeq[int](d.eqs.len)
  var open = newSeq[bool](d.eqs.len)
  var stack: seq[int]
  for i in countdown(order.high, 0):
    let j = order[i]
    open[j] = true
    unknown[j] = d.eqs[j].coef.len
    if unknown[j] == 1: stack.add j
  proc reduced(j: int): (seq[(int, Rat)], seq[Rat]) =
    let e = d.eqs[j]
    var rhs = @[e.rhs.x // 1, e.rhs.y // 1]
    var coef: seq[(int, Rat)]
    for (v, c) in e.coef:
      if val[v].len == 0: coef.add (v, c // 1)
      else:
        for k in 0 .. 1: rhs[k] -= c * val[v][k]
    (coef, rhs)
  template learn(v: int, x: seq[Rat]) =
    val[v] = x
    for j in d.users(v):
      if open[j]:
        dec unknown[j]
        if unknown[j] == 1: stack.add j
  while val[t].len == 0:
    if stack.len > 0:
      let j = stack.pop
      if unknown[j] != 1: continue
      let (coef, rhs) = reduced(j)
      let (v, c) = coef[0]
      let x = @[rhs[0] / c, rhs[1] / c]
      open[j] = false
      yield Step(kind: Solve, v: v, value: x, eq: j)
      learn(v, x)
      continue
    var s = SparseSystem(trace: true)
    for j in order:
      if open[j] and unknown[j] >= 2:
        let (coef, rhs) = reduced(j)
        discard s.add(coef, rhs, id = j)
    var best = -1
    var group: seq[(int, Rat)]
    for v in s.determinedVars:
      let g = s.support(v)
      if best < 0 or g.len < group.len or (g.len == group.len and v < best): (best, group) = (v, g)
    if best < 0: break        # can't be located
    var st = Step(kind: Combine, v: best, value: s.value(best))
    for (j, f) in group:
      let (coef, rhs) = reduced(j)
      st.group.add (j, f, coef, rhs)
    yield st
    learn(best, st.value)

# --- the worksheet ---------------------------------------------------------------

type
  RowKind = enum Heading, Calc, GroupLine, GroupSum
  Piece = tuple[text: string, cancel: bool]
  Row = object
    kind: RowKind
    text: string              # heading / the instruction
    eq: int                   # input line
    v: int                    # Calc, GroupSum: the point worked out
    work, res: string         # Calc: the known values filled in, the result; GroupSum: the result
    factor: string            # GroupLine: its multiplier...
    pieces: seq[Piece]        # ...and its terms (those that cancel struck out in the sum)
    group: int
    target: bool
    frames: float32           # time to write it
    cost: float32             # its marks, in Sketch cost units
  Page = object
    sk: Sketch
    rows: seq[int]
    ends: seq[int]            # marks on the page once each row is written
    reported: int             # rows whose events have been handled
  Phase = enum Intro, Work, Answers, Done
  State = ref object
    d: Data
    paper: Paper
    intro, outro: Sketch
    rows: seq[Row]
    pages: seq[Page]
    page: int
    phase: Phase
    phaseStart: int
    targets: seq[string]
    pos: seq[Vector2]         # world position of every determined name
    group: seq[int]           # its group (part); -1: never determined
    lo, hi: array[2, Vector2] # bounds of each group
    origin: array[2, Vector2]
    scale: float32
    latest: int               # the point determined by the last finished row
    tip: Vector2
    got, expected: array[2, string]

func toF(q: Rat): float32 = float32(q.num) / float32(q.den)

func fmtQ(q: Rat): string =
  if q.den == 1: $q.num else: $q.toF

func fmtPoint(p: openArray[Rat]): string = "(" & fmtQ(p[0]) & ", " & fmtQ(p[1]) & ")"

func fmtMul(a: Rat): string =
  ## A positive multiplier.
  if a == 1 // 2: "½" elif a.den == 1: $a.num else: $a.num & "/" & $a.den

proc expand(d: Data, e: Equation, v: int, val: seq[seq[Rat]]): string =
  ## Line `e` solved for its last unknown `v`, the known points filled in.
  let p = proc(u: int): string = fmtPoint(val[u])
  let delta = "(" & $e.rhs.x & ", " & $e.rhs.y & ")"
  result = d.names[v] & " = "
  if e.coef.len == 1: result &= delta
  elif e.coef.len == 2:       # a - b = delta
    let (a, b) = (e.coef[0][0], e.coef[1][0])
    result &= (if v == a: p(b) & " + " & delta else: p(a) & " - " & delta)
  else:                       # 2·z = a + b
    let (z, a, b) = (e.coef[0][0], e.coef[1][0], e.coef[2][0])
    result &= (if v == z: "½·(" & p(a) & " + " & p(b) & ")"
               else: "2·" & p(z) & " - " & p(if v == a: b else: a))

proc pieces(d: Data, r: Reduced, v: int): seq[Piece] =
  ## A group line with the known points moved to the right.
  for k, (u, c) in r.coef:
    let a = abs(c)
    if k > 0: result.add ((if c.num < 0: " - " else: " + "), false)
    let sign = if k == 0 and c.num < 0: "-" else: ""
    let mul = if a == 1 // 1: "" else: fmtMul(a) & "·"
    result.add (sign & mul & d.names[u], u != v)
  result.add (" = " & fmtPoint(r.rhs), false)

proc toMap(s: State, v: int): Vector2 =
  let g = s.group[v]
  s.origin[g] + (s.pos[v] - s.lo[g]) * s.scale

func rowY(slot: int): float32 = (FirstRow + slot).float32 * Pitch + Pitch / 2

# --- marks, each a closure over its own parameters ----------------------------

template mark(sk: var Sketch, c: float32, body: untyped): float32 =
  ## Adds a mark of cost `c` drawing `body` (with `t` = progress); its cost
  ## including the pen lift.
  sk.add(c, proc(t {.inject.}: float32): Vector2 = body)
  c + sk.lift

proc write(sk: var Sketch, pen: Pen, s: string, pos: Vector2, size: float32, anchor = Anchor.Left,
           maxW = 0'f32): float32 {.discardable.} =
  var size = size
  if maxW > 0: size = min(size, size * maxW / max(1, textWidth(s, size)))
  sk.mark(size * 0.9 * s.runeLen.float32): pen.write(s, pos, size, anchor, t)

proc line(sk: var Sketch, pen: Pen, a, b: Vector2, arrow = false): float32 {.discardable.} =
  if arrow:
    result = sk.mark(distance(a, b) + 6):
      pen.arrow(a, b, 6, t)
  else:
    result = sk.mark(distance(a, b)):
      pen.line(a, b, t)

proc dot(sk: var Sketch, pen: Pen, c: Vector2, r: float32): float32 {.discardable.} =
  sk.mark(3): pen.dot(c, r)

proc cross(sk: var Sketch, pen: Pen, c: Vector2, r: float32): float32 {.discardable.} =
  sk.mark(4 * r): pen.cross(c, r, t)

proc ring(sk: var Sketch, pen: Pen, c: Vector2, r: float32): float32 {.discardable.} =
  sk.mark(7 * r): pen.circle(c, r, t)

proc tick(sk: var Sketch, pen: Pen, c: Vector2, r: float32): float32 {.discardable.} =
  sk.mark(3 * r): pen.tick(c, r, t)

# --- the worksheet -------------------------------------------------------------

proc replay(s: State, lines: seq[string]) =
  ## Runs the solution's own worksheet for each target, as worksheet rows.
  let d = s.d
  s.pos = newSeq[Vector2](d.names.len)
  s.group = newSeqWith(d.names.len, -1)
  var val = newSeq[seq[Rat]](d.names.len)
  for g, target in s.targets:
    let t = d.index(target)
    s.rows.add Row(kind: Heading, group: g, frames: headingFrames,
                   text: "part " & $(g + 1) & ": find " & target &
                         " - work out every line with one unknown left")
    var k = 0                 # lines before getting stuck
    var groups, fours = 0
    for st in d.worksheet(t):
      let first = s.rows.len
      let groupFr = max(fastFrames, groupFrames * pow(groupDecay, groups.float32))
      case st.kind
      of Solve:
        let fr = if groups == 0: (if g == 0: slowFrames else: 40) * pow(decay, k.float32)
                 else: 40 * pow(groupDecay, float32(groups - 1))
        var r = Row(kind: Calc, text: lines[st.eq], eq: st.eq, v: st.v, group: g,
                    work: d.expand(d.eqs[st.eq], st.v, val), frames: max(fastFrames, fr))
        if d.eqs[st.eq].coef.len > 1: r.res = "= " & fmtPoint(st.value)
        s.rows.add r
        inc k
      of Combine:
        if groups == 0:
          s.rows.add Row(kind: Heading, group: g, frames: headingFrames,
                         text: "stuck: no line has one unknown left - add lines up so the rest cancels")
        let fr = if st.group.len > 2 and fours == 0: max(groupFr, 50) else: groupFr
        for r in st.group:
          s.rows.add Row(kind: GroupLine, text: lines[r.eq], eq: r.eq, group: g, frames: fr,
                         factor: "×" & (if r.factor.num < 0: "-" else: "") & fmtMul(abs(r.factor)),
                         pieces: d.pieces(r, st.v))
        s.rows.add Row(kind: GroupSum, v: st.v, group: g, frames: fr * 1.5,
                       res: d.names[st.v] & " = " & fmtPoint(st.value))
        inc groups
        if st.group.len > 2: inc fours
      val[st.v] = st.value
      s.pos[st.v] = Vector2(x: st.value[0].toF, y: st.value[1].toF)
      s.group[st.v] = g
      if st.v == t:           # slow down for the answer
        s.got[g] = st.value.coords
        s.rows[^1].target = true
        s.rows[^1].frames = keyFrames
        for i in max(first - 1, 0) ..< s.rows.high:
          if s.rows[i].kind != Heading: s.rows[i].frames = max(s.rows[i].frames, 60)

proc layoutMap(s: State) =
  ## Both groups side by side at one scale, under their labels.
  for g in 0 .. 1:
    s.lo[g] = Vector2(x: Inf, y: Inf)
    s.hi[g] = Vector2(x: -Inf, y: -Inf)
  for v, g in s.group:
    if g < 0: continue
    s.lo[g] = Vector2(x: min(s.lo[g].x, s.pos[v].x), y: min(s.lo[g].y, s.pos[v].y))
    s.hi[g] = Vector2(x: max(s.hi[g].x, s.pos[v].x), y: max(s.hi[g].y, s.pos[v].y))
  let n = s.targets.len
  var w, h: array[2, float32]
  for g in 0 ..< n: (w[g], h[g]) = (s.hi[g].x - s.lo[g].x, s.hi[g].y - s.lo[g].y)
  const gap = 70'f32
  let top = 50'f32            # room for the labels
  s.scale = min((mapArea.width - gap * float32(n - 1)) / max(1, w[0] + w[1]), (mapArea.height - top) / max(1, max(h[0], h[1])))
  var x = mapArea.x + (mapArea.width - (w[0] + w[1]) * s.scale - gap * float32(n - 1)) / 2
  for g in 0 ..< n:
    s.origin[g] = Vector2(x: x, y: mapArea.y + top)
    x += w[g] * s.scale + gap

proc mapMarks(s: State, sk: var Sketch, r: Row): float32 =
  ## What a line adds to the map: its relation and the point it determined.
  let v = r.v
  if r.kind == GroupSum:
    result += sk.ring(solvedPen.sized(1.8), s.toMap(v), 7)
    result += sk.dot(solvedPen, s.toMap(v), 3)
  else:
    let e = s.d.eqs[r.eq]
    let n = proc(i: int): Vector2 = s.toMap(e.coef[i][0])
    case e.coef.len
    of 1: result += sk.cross(fineliner.sized(1.6), s.toMap(v), 5)
    of 2: result += sk.line(relPen, n(1), n(0), arrow = true)
    else: result += sk.line(relPen, n(1), n(2))
    if e.coef.len > 1: result += sk.dot(dotPens[r.group], s.toMap(v), 2.6)
  if r.target:
    let c = s.toMap(v)
    result += sk.ring(notePen.sized(2.6), c, 13)
    result += sk.write(notePen, s.targets[r.group], c + Vector2(x: 18, y: -16), 26)

proc blockLen(s: State, i: int): int =
  ## Rows that belong on one page from row `i`: a group's lines and its sum
  ## (with the heading before the first group).
  var j = i
  if s.rows[j].kind == Heading and j < s.rows.high and s.rows[j + 1].kind == GroupLine: inc j
  if s.rows[j].kind == GroupLine:
    while s.rows[j].kind != GroupSum: inc j
  j - i + 1

proc layoutPages(s: State) =
  var slot = RowsPerPage
  var need = 0
  for i, r in s.rows:
    if need == 0: need = s.blockLen(i)
    if slot + need > RowsPerPage or (r.kind == Heading and i > 0 and r.text.startsWith("part")):
      s.pages.add Page(sk: Sketch(lift: 4))
      slot = 0
    s.pages[^1].rows.add i
    inc slot
    dec need
  for pi, pg in s.pages.mpairs:
    let sk = pg.sk.addr
    sk[].write(numPen, "page " & $(pi + 1) & " of " & $s.pages.len,
               Vector2(x: sheetRight, y: rowY(RowsPerPage) + 6), 17, Anchor.Right)
    var strikes: seq[(Vector2, Vector2)]
    var groupTop = 0'f32
    for slot, ri in pg.rows:
      let r = s.rows[ri]
      let y = rowY(slot)
      var c = 0'f32
      if r.kind in {Calc, GroupLine}:
        c += sk[].write(numPen, $(r.eq + 1), Vector2(x: colNo, y: y + 1), 15, Anchor.Right)
        c += sk[].write(inPen, r.text, Vector2(x: colIn, y: y), TextSize, Anchor.Left, colWork - colIn - 16)
      case r.kind
      of Heading:
        c += sk[].write(notePen, r.text, Vector2(x: colIn - 30, y: y), 23, Anchor.Left, sheetRight - colIn)
      of Calc:
        let gap = if r.res.len > 0: 14'f32 else: 0
        let w = textWidth(r.work, TextSize) + gap + textWidth(r.res, TextSize)
        let size = min(TextSize, TextSize * (sheetRight - colWork) / w)
        c += sk[].write(eqPen, r.work, Vector2(x: colWork, y: y), size)
        let x = colWork + textWidth(r.work, size) + gap * size / TextSize
        if r.res.len > 0: c += sk[].write(solvedPen, r.res, Vector2(x: x, y: y), size)
        if r.target:
          let x0 = if r.res.len > 0: x else: colWork
          c += sk[].line(notePen.sized(2.4), Vector2(x: x0 - 4, y: y + 13),
                         Vector2(x: colWork + textWidth(r.work, size) + gap + textWidth(r.res, size) + 4, y: y + 12))
        c += s.mapMarks(sk[], r)
      of GroupLine:
        if strikes.len == 0: groupTop = y - Pitch / 2
        c += sk[].write(notePen, r.factor, Vector2(x: colTerms - 12, y: y), TextSize, Anchor.Right)
        var x = colTerms
        for (t, cancel) in r.pieces:
          let w = textWidth(t, TextSize)
          c += sk[].write(eqPen, t, Vector2(x: x, y: y), TextSize)
          if cancel: strikes.add (Vector2(x: x - 3, y: y + 2), Vector2(x: x + w + 3, y: y - 1))
          x += w
        strikes.add (Vector2(x: -1, y: y), Vector2(x: x, y: y))   # the line's extent
      of GroupSum:
        var right = colTerms
        for (a, b) in strikes:
          if a.x < 0: right = max(right, b.x)
          else: c += sk[].line(strikePen, a, b)
        strikes.setLen 0
        let top = y - Pitch / 2
        c += sk[].line(notePen.sized(1.6), Vector2(x: colWork - 8, y: groupTop + 4),
                       Vector2(x: colWork - 8, y: top - 2))
        c += sk[].line(notePen.sized(1.6), Vector2(x: colWork - 4, y: top + 1), Vector2(x: right + 8, y: top))
        c += sk[].write(notePen, "add them up:", Vector2(x: colTerms - 12, y: y), 19, Anchor.Right)
        c += sk[].write(solvedPen, r.res, Vector2(x: colTerms, y: y), TextSize)
        if r.target:
          c += sk[].line(notePen.sized(2.4), Vector2(x: colTerms - 4, y: y + 13),
                         Vector2(x: colTerms + textWidth(r.res, TextSize) + 4, y: y + 12))
        c += s.mapMarks(sk[], r)
      s.rows[ri].cost = c
      pg.ends.add sk[].len

proc init*(v: Vis): State =
  let d = parse(v.input, implied = false)  # the coupled lines as given
  result = State(d: d, latest: -1)
  let s = result
  for t in ["SHOVEL", "X"]:
    if d.index(t) >= 0:
      try:
        s.expected[s.targets.len] = d.locate(t)
        s.targets.add t
      except ValueError: discard
  s.replay(common.lines(v.input))
  s.layoutMap()
  s.layoutPages()
  s.paper = newPaper(v, Pitch)
  s.paper.ink:
    notePen.sized(1.6).line(Vector2(x: margin, y: 0), Vector2(x: margin, y: v.height.float32))
    notePen.sized(1.6).line(Vector2(x: margin + 5, y: 0), Vector2(x: margin + 5, y: v.height.float32))
  # the header, written first
  s.intro = Sketch(speed: 60, lift: 6)
  s.intro.write(fineliner.sized(2.4), "Day 7: Lava Flows", Vector2(x: 40, y: 38), 48)
  s.intro.write(inPen, "work out each line with one unknown left; when stuck, combine lines",
                Vector2(x: 44, y: 82), 22)
  let hy = rowY(-1) + 2
  s.intro.write(numPen, "line", Vector2(x: colNo, y: hy), 16, Anchor.Right)
  s.intro.write(inPen, "instruction", Vector2(x: colIn, y: hy), 19)
  s.intro.write(eqPen, "with the known points filled in", Vector2(x: colWork, y: hy), 19)
  s.intro.line(inPen, Vector2(x: 30, y: hy + 11), Vector2(x: sheetRight, y: hy + 10))
  s.intro.write(fineliner.sized(2.2), "map", Vector2(x: margin + 34, y: 38), 40)
  s.intro.write(inPen, "everything located so far, the two groups side by side", Vector2(x: margin + 36, y: 82), 20)
  block legend:
    var x = margin + 40
    let y = 120'f32
    template item(label: string, w: float32, sample: untyped) =
      block:
        let c {.inject.} = Vector2(x: x + w / 2, y: y)
        sample
        s.intro.write(inPen, label, Vector2(x: x + w + 8, y: y), 18)
        x += w + 8 + textWidth(label, 18) + 30
    item("given", 10): s.intro.cross(fineliner.sized(1.6), c, 5)
    item("worked out", 6): s.intro.dot(ballpoint, c, 3)
    item("from a group", 14):
      s.intro.ring(solvedPen.sized(1.8), c, 7)
      s.intro.dot(solvedPen, c, 3)
    item("from", 34): s.intro.line(relPen.sized(1.4), c - Vector2(x: 17), c + Vector2(x: 17), arrow = true)
    item("between", 34): s.intro.line(relPen.sized(1.4), c - Vector2(x: 17), c + Vector2(x: 17))
  for g, t in s.targets:
    s.intro.write(dotPens[g], "part " & $(g + 1) & ": " & t & "'s group",
                  s.origin[g] + Vector2(y: -26), 21)
  # homework music: Am F C G
  v.audio.musicVolume = 0.9
  v.audio.music(
    "t76 @wave(sine) v8 l2 [o2 a a f f o3 c c o2 g g]",
    "t76 @wave(pluck) @delay(0.395, 0.3) v5 l8 [o4 a o5 c e a e c o4 a o5 c  o4 f a o5 c f c o4 a f a" &
      "  o4 e g o5 c e c o4 g e g  o4 d g b o5 d o4 b g d g]")

proc finishPage(s: State, v: Vis) =
  if s.page < s.pages.high:
    inc s.page
    s.paper.erase(Rectangle(x: 0, y: FirstRow.float32 * Pitch + 1, width: margin - 8,
                            height: (RowsPerPage + 1).float32 * Pitch + 4))
    v.audio.click(420, 0.22, -0.3)
    v.audio.click(260, 0.16, -0.3, at = 0.06)
  else:
    s.phase = Answers
    s.phaseStart = v.frame
    # the answers, under the shorter group
    let g = if s.targets.len > 1 and s.hi[1].y - s.lo[1].y < s.hi[0].y - s.lo[0].y: 1 else: 0
    var y = s.origin[g].y + (s.hi[g].y - s.lo[g].y) * s.scale + 70
    let x = s.origin[g].x
    s.outro = Sketch(speed: 30, lift: 6)
    for k, t in s.targets:
      let line = "part " & $(k + 1) & ":  " & t & " = " & s.got[k]
      s.outro.write(eqPen.sized(2.2), line, Vector2(x: x, y: y), 28)
      let w = textWidth(line, 28)
      if s.got[k] == s.expected[k]: s.outro.tick(greenPen.sized(3), Vector2(x: x + w + 40, y: y), 13)
      else:
        s.outro.cross(redPen.sized(3), Vector2(x: x + w + 40, y: y), 12)
        s.outro.write(redPen, "expected " & s.expected[k], Vector2(x: x, y: y + 32), 22)
      y += 64

proc rowsEvents(s: State, v: Vis, pg: var Page) =
  ## Sound and the live marks for rows finished this frame.
  var sounded = false
  while pg.reported < pg.rows.len and pg.ends[pg.reported] <= pg.sk.done:
    let r = s.rows[pg.rows[pg.reported]]
    inc pg.reported
    case r.kind
    of Heading: v.audio.sweep(330, 660, 0.35, 0.1)
    of GroupLine: discard
    of Calc, GroupSum:
      s.latest = r.v
      if not sounded:
        sounded = true
        let g = r.group
        let note = mapNote(s.hi[g].y - s.pos[r.v].y, 0, s.hi[g].y - s.lo[g].y, 3)
        let pan = panX(s.toMap(r.v).x, v.width.float)
        let vol = if r.frames > 10: 0.3 else: 0.16
        if r.kind == GroupSum:
          v.audio.pluck(note - 12, vol, pan)
          v.audio.pluck(note, vol, pan, at = 0.08)
          v.audio.pluck(note + 7, vol * 0.8, pan, at = 0.16)
        else: v.audio.pluck(note, vol, pan)
    if r.target:
      v.audio.chord(if r.group == 0: @[60, 64, 67, 72] else: @[62, 66, 69, 74, 78], 1.0, 0.13)

proc step*(s: State, v: Vis): bool =
  let f = v.frame
  s.paper.draw()
  case s.phase
  of Intro:
    if s.intro.update(s.paper): (s.phase = Work; s.phaseStart = f)
    elif f mod 3 == 0: v.audio.click(2400 + 300 * float32(f mod 5), 0.1, panX(s.intro.tip.x, v.width.float))
    s.tip = s.intro.tip
  of Work:
    let pg = s.pages[s.page].addr
    let cur = min(pg.reported, pg.rows.high)
    let r = s.rows[pg.rows[cur]]
    # the line being written: highlighted; its cost spread over its frames
    let y = rowY(cur)
    glow.line(Vector2(x: colIn - 34, y: y), Vector2(x: sheetRight, y: y))
    pg.sk.update(s.paper, r.cost / r.frames)
    s.rowsEvents(v, pg[])
    if r.frames > 12 and f mod 4 == 0:
      v.audio.click(2400 + 300 * float32(f mod 5), 0.08, panX(pg.sk.tip.x, v.width.float))
    s.tip = pg.sk.tip
    if pg.sk.finished: s.finishPage(v)
  of Answers:
    if s.outro.update(s.paper):
      s.phase = Done
      s.phaseStart = f
      v.audio.stopMusic()
      v.audio.chord([57, 64, 69, 72, 76], 1.6, 0.13)
    elif f mod 4 == 0: v.audio.click(2000, 0.1, panX(s.outro.tip.x, v.width.float))
    s.tip = s.outro.tip
  of Done:
    s.tip = s.tip + (Vector2(x: v.width.float32 + 200, y: -200) - s.tip) * 0.06
  # the newest points on the map
  if s.phase == Work:
    if s.latest >= 0: redPen.sized(1.6).boiling(f, 8).circle(s.toMap(s.latest), 8)
  drawPencil(s.tip)
  s.phase == Done and f - s.phaseStart > v.seconds(1.5)
