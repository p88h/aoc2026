## ASCIIRay: a "glorified text console" on top of raylib.
##
## * The font (Inconsolata SemiBold, OFL) is embedded in the binary – no
##   download, no dependency on the working directory.
## * Cell width comes from the font's real advance and every glyph is drawn at
##   its exact cell position, so text never drifts off the cell grid (earlier
##   years assumed fsize/2 while drawing with 1px spacing, and counted bytes,
##   not runes).
## * Box drawing (U+2500-257F) and block elements (U+2580-259F) are drawn as
##   shapes, like terminal emulators do, so maze walls and bars join seamlessly
##   (font glyphs for these are taller than a cell and broke raylib's atlas).
## * Immediate mode (`put`, `write`, `writeln`, `box`, `map`...) draws right
##   away; the cursor is reset every frame by the viewer. `TextBuffer` is the
##   retained, scrolling variant and `LogPanel` a ring of recent lines.
## * Under a pixel look (look.nim) all of it – and the hud widgets – switches to
##   the Unscii pixel font in look pixels and draws into the UI layer, so text
##   stays crisp instead of being pixelated and dithered. `measure` reports the
##   pixel font's size then, so layouts computed from it adapt.

import std/[tables, unicode, math]
import raylib, pixfont

export pixfont.Glyph, pixfont.unloadPixelFont

var
  pixelScale*: float32      ## > 1 under a pixel look (set by the viewer): text uses the
                            ## pixel font, in look pixels of this many scene px
  uiBegin*, uiEnd*: proc()  ## switch drawing into the UI layer and back (set by the viewer)
  uiDepth: int

proc pixelMode*(): bool {.inline.} =
  ## Whether a pixel look is active (text then uses the pixel font in the UI layer).
  pixelScale > 1

template overlay*(body: untyped) =
  ## Draws `body` into the UI layer when a pixel look is active – on top of the
  ## look, unpixelated, in palette colours without dithering – and straight
  ## into the scene otherwise. Text, the console and the hud widgets use it
  ## already; wrap custom UI (boxes, markers) in it. Not inside 3D mode.
  if uiBegin == nil: body
  else:
    if uiDepth == 0: uiBegin()
    inc uiDepth
    try: body
    finally:
      dec uiDepth
      if uiDepth == 0: uiEnd()

proc uiPx*(): float32 {.inline.} =
  ## The smallest visible step: a scene px, or a look pixel under a pixel look
  ## (use it for outline offsets and line widths in UI code).
  if pixelMode(): pixelScale else: 1

proc snapUi*(x: float32): float32 {.inline.} =
  ## `x` on the look's pixel grid (unchanged without a pixel look).
  if pixelMode(): round(x / pixelScale) * pixelScale else: x

proc textCell(size: int32): float32 =
  ## Pixel font cell (scene px) for a requested size: the nearest integer
  ## multiple of the 8x8 glyph, at least 1.
  Glyph.float32 * max(1'f32, round(size.float32 / (Glyph.float32 * pixelScale))) * pixelScale

const fontData = staticRead("../../resources/Inconsolata-SemiBold.ttf")

const codepoints = block:
  var cps: seq[int32]
  for r in [(0x20, 0x7E), (0xA0, 0xFF), (0x391, 0x3C9), (0x2010, 0x2027), (0x2070, 0x209F), (0x2190, 0x21FF), (0x2200, 0x22FF),
            (0x25A0, 0x25FF),
            (0x2600, 0x2606), (0x2660, 0x2667), (0x2713, 0x2717)]:
    for c in r[0] .. r[1]: cps.add int32(c)
  cps

var fontCache: Table[int32, ref Font]

proc font*(size: int32): lent Font =
  ## The embedded font rasterised at `size` px (cached).
  if size notin fontCache:
    let f = new Font
    setTraceLogLevel(Error)  # it would warn about every codepoint the font lacks
    f[] = loadFontFromMemory(".ttf", fontData.toOpenArrayByte(0, fontData.high), size, codepoints)
    setTraceLogLevel(Warning)
    setTextureFilter(f[].texture, Bilinear)
    fontCache[size] = f
  fontCache[size][]

const handData = staticRead("../../resources/PatrickHand-Regular.ttf")
var handCache: Table[int32, ref Font]

proc handFont*(size: int32): lent Font =
  ## Patrick Hand (OFL), a handwriting font, rasterised at `size` px (cached);
  ## Latin-1 only. Used by paper.nim's `write`.
  if size notin handCache:
    let f = new Font
    var cps: seq[int32]
    for c in 0x20 .. 0x7E: cps.add int32(c)
    for c in 0xA0 .. 0xFF: cps.add int32(c)
    setTraceLogLevel(Error)
    f[] = loadFontFromMemory(".ttf", handData.toOpenArrayByte(0, handData.high), size, cps)
    setTraceLogLevel(Warning)
    setTextureFilter(f[].texture, Bilinear)
    handCache[size] = f
  handCache[size][]

proc unloadFonts*() =
  ## Must run before closeWindow (the viewer does this).
  fontCache.clear()
  handCache.clear()

proc measure*(s: string, size: int32): Vector2 =
  ## Pixel size of `s` drawn with the embedded font at `size` (the pixel font
  ## under a pixel look).
  if pixelMode():
    let c = textCell(size)
    return Vector2(x: s.runeLen.float32 * c, y: c)
  measureText(font(size), s, size.float32, 0)

proc lineSize*(size: int32): float32 =
  ## Height of a line of text at `size`: `size`, or the pixel font's cell.
  if pixelMode(): textCell(size) else: size.float32


# ---------------------------------------------------------------------------
# Box drawing and block elements, drawn as shapes filling the cell exactly.

type Arms = array[4, uint8]  ## up, right, down, left: 0 none, 1 light, 2 heavy, 3 double

func arms(r: int): Arms =
  case r
  of 0x2500, 0x2504, 0x2508, 0x254C: [0'u8, 1, 0, 1]
  of 0x2501, 0x2505, 0x2509, 0x254D: [0'u8, 2, 0, 2]
  of 0x2502, 0x2506, 0x250A, 0x254E: [1'u8, 0, 1, 0]
  of 0x2503, 0x2507, 0x250B, 0x254F: [2'u8, 0, 2, 0]
  of 0x250C, 0x256D: [0'u8, 1, 1, 0]
  of 0x250F: [0'u8, 2, 2, 0]
  of 0x2510, 0x256E: [0'u8, 0, 1, 1]
  of 0x2513: [0'u8, 0, 2, 2]
  of 0x2514, 0x2570: [1'u8, 1, 0, 0]
  of 0x2517: [2'u8, 2, 0, 0]
  of 0x2518, 0x256F: [1'u8, 0, 0, 1]
  of 0x251B: [2'u8, 0, 0, 2]
  of 0x251C: [1'u8, 1, 1, 0]
  of 0x2523: [2'u8, 2, 2, 0]
  of 0x2524: [1'u8, 0, 1, 1]
  of 0x252B: [2'u8, 0, 2, 2]
  of 0x252C: [0'u8, 1, 1, 1]
  of 0x2533: [0'u8, 2, 2, 2]
  of 0x2534: [1'u8, 1, 0, 1]
  of 0x253B: [2'u8, 2, 0, 2]
  of 0x253C: [1'u8, 1, 1, 1]
  of 0x254B: [2'u8, 2, 2, 2]
  of 0x2550: [0'u8, 3, 0, 3]
  of 0x2551: [3'u8, 0, 3, 0]
  of 0x2554: [0'u8, 3, 3, 0]
  of 0x2557: [0'u8, 0, 3, 3]
  of 0x255A: [3'u8, 3, 0, 0]
  of 0x255D: [3'u8, 0, 0, 3]
  of 0x2560: [3'u8, 3, 3, 0]
  of 0x2563: [3'u8, 0, 3, 3]
  of 0x2566: [0'u8, 3, 3, 3]
  of 0x2569: [3'u8, 3, 0, 3]
  of 0x256C: [3'u8, 3, 3, 3]
  of 0x2574: [0'u8, 0, 0, 1]
  of 0x2575: [1'u8, 0, 0, 0]
  of 0x2576: [0'u8, 1, 0, 0]
  of 0x2577: [0'u8, 0, 1, 0]
  of 0x2578: [0'u8, 0, 0, 2]
  of 0x2579: [2'u8, 0, 0, 0]
  of 0x257A: [0'u8, 2, 0, 0]
  of 0x257B: [0'u8, 0, 2, 0]
  else: [0'u8, 0, 0, 0]

proc rect(x0, y0, x1, y1: float32, c: Color) {.inline.} =
  drawRectangle(Rectangle(x: x0, y: y0, width: x1 - x0, height: y1 - y0), c)

proc drawShape*(r: Rune, cell: Rectangle, c: Color): bool =
  ## Draws box-drawing / block-element runes as shapes. False if `r` isn't one.
  let cp = r.int
  if cp < 0x2500 or cp > 0x259F: return false
  let x0 = cell.x.round
  let y0 = cell.y.round
  let x1 = (cell.x + cell.width).round
  let y1 = (cell.y + cell.height).round
  if cp >= 0x2580:
    let w = x1 - x0
    let h = y1 - y0
    case cp
    of 0x2580: rect(x0, y0, x1, y0 + (h / 2).round, c)
    of 0x2581 .. 0x2588: rect(x0, y1 - (h * float32(cp - 0x2580) / 8).round, x1, y1, c)
    of 0x2589 .. 0x258F: rect(x0, y0, x0 + (w * float32(0x2590 - cp) / 8).round, y1, c)
    of 0x2590: rect(x0 + (w / 2).round, y0, x1, y1, c)
    of 0x2591 .. 0x2593:
      var shade = c
      shade.a = uint8(c.a.float32 * float32(cp - 0x2590) / 4)
      rect(x0, y0, x1, y1, shade)
    of 0x2594: rect(x0, y0, x1, y0 + (h / 8).round, c)
    of 0x2595: rect(x1 - (w / 8).round, y0, x1, y1, c)
    else:
      # quadrants: bits UL, UR, LL, LR
      const quads = [0b0010, 0b0001, 0b1000, 0b1011, 0b1001, 0b1110, 0b1101, 0b0100, 0b0110, 0b0111]
      let q = quads[cp - 0x2596]
      let mx = x0 + (w / 2).round
      let my = y0 + (h / 2).round
      if (q and 0b1000) != 0: rect(x0, y0, mx, my, c)
      if (q and 0b0100) != 0: rect(mx, y0, x1, my, c)
      if (q and 0b0010) != 0: rect(x0, my, mx, y1, c)
      if (q and 0b0001) != 0: rect(mx, my, x1, y1, c)
    return true
  let a = arms(cp)
  if a == [0'u8, 0, 0, 0]: return false
  let t = max(1'f32, (cell.height / 16).round)   # light stroke
  let cx = ((x0 + x1) / 2 - t / 2).floor           # left edge of a centred light stroke
  let cy = ((y0 + y1) / 2 - t / 2).floor
  # single and heavy strokes
  for d in 0 .. 3:
    if a[d] notin {1'u8, 2}: continue
    let w = if a[d] == 2: 2 * t else: t
    let ox = cx - (w - t) / 2
    let oy = cy - (w - t) / 2
    case d
    of 0: rect(ox, y0, ox + w, oy + w, c)
    of 1: rect(ox, oy, x1, oy + w, c)
    of 2: rect(ox, oy, ox + w, y1, c)
    else: rect(x0, oy, ox + w, oy + w, c)
  # double strokes: two lines `g` either side of the centre; the line on the side
  # of a perpendicular double arm stops short so corners and junctions stay open
  let g = t
  for d in 0 .. 3:
    if a[d] != 3: continue
    if d in {1, 3}:  # horizontal arm: lines above and below the centre
      for (side, yy) in [(0, cy - g), (2, cy + g)]:
        let start = if a[side] == 3: cx + (if d == 1: g else: -g) else: cx + (if d == 1: -g else: g)
        if d == 1: rect(start, yy, x1, yy + t, c) else: rect(x0, yy, start + t, yy + t, c)
    else:            # vertical arm: lines left and right of the centre
      for (side, xx) in [(3, cx - g), (1, cx + g)]:
        let start = if a[side] == 3: cy + (if d == 2: g else: -g) else: cy + (if d == 2: -g else: g)
        if d == 2: rect(xx, start, xx + t, y1, c) else: rect(xx, y0, xx + t, start + t, c)
  true

type
  Anchor* = enum TopLeft, Top, TopRight, Left, Center, Right, BottomLeft, Bottom, BottomRight
  BoxStyle* {.pure.} = enum Single, Double, Rounded, Heavy, Ascii

proc anchored*(pos, size: Vector2, anchor: Anchor): Vector2 =
  ## Top-left corner for something of `size` anchored at `pos`.
  let fx = case anchor
    of TopLeft, Left, BottomLeft: 0'f32
    of Top, Center, Bottom: 0.5
    else: 1
  let fy = case anchor
    of TopLeft, Top, TopRight: 0'f32
    of Left, Center, Right: 0.5
    else: 1
  Vector2(x: pos.x - size.x * fx, y: pos.y - size.y * fy)

proc text*(s: string, pos: Vector2, size: int32 = 20, color = RayWhite, anchor = TopLeft) =
  ## Free-positioned text (titles, labels) in any size.
  let p = anchored(pos, measure(s, size), anchor)
  if pixelMode():
    overlay: drawPixelText(s, Vector2(x: snapUi(p.x), y: snapUi(p.y)), textCell(size), color)
  else:
    drawText(font(size), s, p, size.float32, 0, color)

type AsciiRay* = ref object
  size*: int32         ## font size in px = cell height
  cw*, ch*: float32    ## cell size in px
  cols*, rows*: int    ## (all four follow the look: bigger cells, fewer of them, under a pixel look)
  origin*: Vector2     ## pixel position of cell (0, 0)
  fg*: Color           ## default foreground
  cx*, cy*: int        ## cursor, in cells
  area: Vector2
  fitFor: float32      ## pixelScale the grid was computed for

proc fit*(a: AsciiRay) =
  ## Recomputes the cell grid for the current look (automatic on drawing).
  a.fitFor = pixelScale
  if pixelMode():
    a.cw = textCell(a.size)
    a.ch = a.cw
  else:
    a.ch = a.size.float32
    a.cw = measureText(font(a.size), "M", a.size.float32, 0).x
  a.cols = int((a.area.x - a.origin.x) / a.cw)
  a.rows = int((a.area.y - a.origin.y) / a.ch)

proc newAsciiRay*(size: int32, width, height: float32, origin = Vector2()): AsciiRay =
  ## A console of `size` px cells covering width x height from `origin`.
  result = AsciiRay(size: size, origin: origin, fg: RayWhite, area: Vector2(x: width, y: height))
  result.fit()

template synced(a: AsciiRay) =
  if a.fitFor != pixelScale: a.fit()

proc cellPos*(a: AsciiRay, col, row: int): Vector2 {.inline.} =
  ## Top-left pixel of cell (col, row).
  a.synced
  Vector2(x: snapUi(a.origin.x) + col.float32 * a.cw, y: snapUi(a.origin.y) + row.float32 * a.ch)

proc cellRect*(a: AsciiRay, col, row: int, w = 1, h = 1): Rectangle =
  ## Pixel rectangle of w x h cells from (col, row).
  let p = a.cellPos(col, row)
  Rectangle(x: p.x, y: p.y, width: w.float32 * a.cw, height: h.float32 * a.ch)

proc cellAt*(a: AsciiRay, p: Vector2): (int, int) =
  ## The cell under pixel `p`.
  a.synced
  (int((p.x - snapUi(a.origin.x)) / a.cw), int((p.y - snapUi(a.origin.y)) / a.ch))

proc glyph(a: AsciiRay, r: Rune, col, row: int, fg: Color) =
  ## One non-space rune: shapes for box drawing (the pixel font has its own,
  ## made to join), then the font.
  if pixelMode():
    if hasGlyph(r) or not drawShape(r, a.cellRect(col, row), fg): drawGlyph(r, a.cellPos(col, row), a.cw, fg)
  elif not drawShape(r, a.cellRect(col, row), fg):
    drawTextCodepoint(font(a.size), r, a.cellPos(col, row), a.size.float32, fg)

proc put*(a: AsciiRay, col, row: int, r: Rune, fg: Color, bg = Blank) =
  ## One character at (col, row); box-drawing and block runes are drawn as shapes.
  a.synced
  if col < 0 or row < 0 or col >= a.cols or row >= a.rows: return
  overlay:
    if bg.a > 0: drawRectangle(a.cellRect(col, row), bg)
    if r != Rune(' '): a.glyph(r, col, row, fg)

proc put*(a: AsciiRay, col, row: int, s: string, fg: Color, bg = Blank) =
  ## Draws `s` (UTF-8) starting at cell (col, row), clipped to the console.
  a.synced
  if row < 0 or row >= a.rows: return
  var c = col
  overlay:
    if bg.a > 0:
      let n = min(s.runeLen, a.cols - col)
      if n > 0: drawRectangle(a.cellRect(max(col, 0), row, n - max(0, -col)), bg)
    for r in s.runes:
      if c >= a.cols: break
      if c >= 0 and r != Rune(' '): a.glyph(r, c, row, fg)
      inc c

proc put*(a: AsciiRay, col, row: int, s: string) = a.put(col, row, s, a.fg)

proc home*(a: AsciiRay) =
  ## Cursor to (0, 0).
  (a.cx, a.cy) = (0, 0)
proc moveTo*(a: AsciiRay, col, row: int) =
  ## Cursor to (col, row).
  (a.cx, a.cy) = (col, row)

proc write*(a: AsciiRay, s: string, fg: Color, bg = Blank) =
  ## Writes at the cursor and advances it, wrapping at the right edge.
  a.synced
  overlay:
    for r in s.runes:
      if r == Rune('\n'):
        a.cx = 0; inc a.cy; continue
      if a.cx >= a.cols:
        a.cx = 0; inc a.cy
      a.put(a.cx, a.cy, r, fg, bg)
      inc a.cx

proc write*(a: AsciiRay, s: string) = a.write(s, a.fg)

proc writeln*(a: AsciiRay, s: string, fg: Color, bg = Blank) =
  ## Writes `s` and moves the cursor to the next line.
  a.write(s, fg, bg)
  a.cx = 0
  inc a.cy

proc writeln*(a: AsciiRay, s = "") = a.writeln(s, a.fg)

proc fill*(a: AsciiRay, col, row, w, h: int, bg: Color) =
  overlay: drawRectangle(a.cellRect(col, row, w, h), bg)

const boxChars: array[BoxStyle, array[6, string]] = [
  ["┌", "┐", "└", "┘", "─", "│"], ["╔", "╗", "╚", "╝", "═", "║"], ["╭", "╮", "╰", "╯", "─", "│"],
  ["┏", "┓", "┗", "┛", "━", "┃"], ["+", "+", "+", "+", "-", "|"]]

proc boxImpl(a: AsciiRay, col, row, w, h: int, fg: Color, title: string, style: BoxStyle, bg: Color) =
  if bg.a > 0: a.fill(col, row, w, h, bg)
  let b = boxChars[style]
  var horiz = ""
  for _ in 0 ..< w - 2: horiz.add b[4]
  var top = b[0] & horiz & b[1]
  if title.len > 0 and w > 4:
    # leave a gap in the border for " title "
    let t = " " & title.runeSubStr(0, w - 6) & " "
    top = b[0] & b[4] & t
    for _ in 0 ..< w - 3 - t.runeLen: top.add b[4]
    top.add b[1]
  a.put(col, row, top, fg)
  a.put(col, row + h - 1, b[2] & horiz & b[3], fg)
  for y in row + 1 ..< row + h - 1:
    a.put(col, y, b[5], fg)
    a.put(col + w - 1, y, b[5], fg)

proc box*(a: AsciiRay, col, row, w, h: int, fg: Color, title = "", style = Single, bg = Blank) =
  ## Frame of w x h cells (including the border) with an optional title.
  if w < 2 or h < 2: return
  overlay:
    a.boxImpl(col, row, w, h, fg, title, style, bg)

proc map*(a: AsciiRay, col, row: int, lines: openArray[string], color: proc(c: char): Color) =
  ## ASCII-art block (e.g. a puzzle grid) with per-character colours.
  overlay:
    for y, line in lines:
      for x, c in line:
        if c != ' ': a.put(col + x, row + y, Rune(c), color(c))

proc map*(a: AsciiRay, col, row: int, lines: openArray[string], palette: Table[char, Color], default = Gray) =
  ## As above, colours from a palette table.
  overlay:
    for y, line in lines:
      for x, c in line:
        if c != ' ': a.put(col + x, row + y, Rune(c), palette.getOrDefault(c, default))

# ---------------------------------------------------------------------------
# Retained text buffer: write to it when things change, draw it every frame.

type
  TextCell* = object
    r*: Rune
    fg*, bg*: Color
  TextBuffer* = object
    cols*, rows*: int
    cells*: seq[TextCell]
    cx*, cy*: int
    fg*: Color

proc initTextBuffer*(cols, rows: int, fg = RayWhite): TextBuffer =
  ## An empty cols x rows buffer, cursor at (0, 0).
  TextBuffer(cols: cols, rows: rows, fg: fg, cells: newSeq[TextCell](cols * rows))

proc clear*(b: var TextBuffer) =
  for c in b.cells.mitems: c = TextCell(r: Rune(' '))
  (b.cx, b.cy) = (0, 0)

proc scroll*(b: var TextBuffer, n = 1) =
  ## Moves contents up by n lines.
  let k = min(n, b.rows) * b.cols
  for i in 0 ..< b.cells.len - k: b.cells[i] = b.cells[i + k]
  for i in b.cells.len - k ..< b.cells.len: b.cells[i] = TextCell(r: Rune(' '))
  b.cy = max(0, b.cy - n)

proc `[]`*(b: TextBuffer, col, row: int): TextCell = b.cells[row * b.cols + col]

proc put*(b: var TextBuffer, col, row: int, s: string, fg: Color, bg = Blank) =
  ## Text at (col, row), clipped; the cursor stays.
  var c = col
  if row < 0 or row >= b.rows: return
  for r in s.runes:
    if c >= b.cols: break
    if c >= 0: b.cells[row * b.cols + c] = TextCell(r: r, fg: fg, bg: bg)
    inc c

proc write*(b: var TextBuffer, s: string, fg: Color, bg = Blank) =
  ## Terminal-like write: wraps and scrolls.
  for r in s.runes:
    if r == Rune('\n') or b.cx >= b.cols:
      b.cx = 0; inc b.cy
      if r == Rune('\n'): continue
    if b.cy >= b.rows: b.scroll(b.cy - b.rows + 1)
    b.cells[b.cy * b.cols + b.cx] = TextCell(r: r, fg: fg, bg: bg)
    inc b.cx

proc write*(b: var TextBuffer, s: string) = b.write(s, b.fg)
proc writeln*(b: var TextBuffer, s: string, fg: Color) = b.write(s & "\n", fg)
proc writeln*(b: var TextBuffer, s = "") = b.write(s & "\n", b.fg)

proc draw*(a: AsciiRay, b: TextBuffer, col = 0, row = 0) =
  ## Draws the buffer with its top-left at console cell (col, row).
  a.synced
  overlay:
    for y in 0 ..< b.rows:
      for x in 0 ..< b.cols:
        let c = b.cells[y * b.cols + x]
        if c.bg.a > 0: drawRectangle(a.cellRect(col + x, row + y), c.bg)
        if c.r != Rune(' ') and c.r != Rune(0) and col + x < a.cols and row + y < a.rows:
          a.glyph(c.r, col + x, row + y, c.fg)

# ---------------------------------------------------------------------------
# Log panel: the last N lines of a stream of messages.

type LogPanel* = object
  lines*: seq[(string, Color)]
  capacity*: int

proc initLogPanel*(capacity: int): LogPanel =
  ## A log keeping the last `capacity` lines.
  LogPanel(capacity: capacity)

proc add*(p: var LogPanel, s: string, color = RayWhite) =
  ## Appends a line, dropping the oldest when full.
  p.lines.add (s, color)
  if p.lines.len > p.capacity: p.lines.delete(0)

proc draw*(a: AsciiRay, p: LogPanel, col, row: int, fade = true) =
  ## Draws the lines top to bottom; older lines fade out when `fade` is set.
  overlay:
    for i, (s, c) in p.lines:
      var color = c
      if fade and p.lines.len > 1:
        color.a = uint8(80 + 175 * i div (p.lines.len - 1))
      a.put(col, row + i, s, color)
