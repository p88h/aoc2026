## The pixel font of the retro looks: Unscii 8x8 (Viznut, public domain),
## embedded and drawn from a point-filtered atlas so that every font pixel is
## exactly one look pixel (or an integer multiple). Monospace, ~3k glyphs:
## ASCII, Latin-1, box drawing, blocks, arrows, shapes, symbols.

import std/[tables, strutils, unicode]
import raylib

const
  Glyph* = 8                ## glyph cell size in font pixels
  atlasCols = 64

const glyphs = block:
  # (codepoint, 8 rows of 8 bits) from the unifont-style .hex
  var gs: seq[(int32, uint64)]
  for line in staticRead("../../resources/unscii-8.hex").splitLines:
    let p = line.find(':')
    if p < 0 or line.len - p - 1 != 16: continue
    gs.add (int32(parseHexInt(line[0 ..< p])), uint64(parseHexInt(line[p + 1 .. ^1])))
  # missing from Unscii, used by Hud.check
  for cp in [0x2715'i32, 0x2717, 0x2718]: gs.add (cp, 0xC3663C183C66C300'u64)
  gs

type PixelFont = object
  atlas: Texture2D
  slots: Table[int32, int32]

var font: ref PixelFont

proc pixelFont(): ref PixelFont =
  if font == nil:
    font = new PixelFont
    let rows = (glyphs.len + atlasCols - 1) div atlasCols
    var img = genImageColor(int32(atlasCols * Glyph), int32(rows * Glyph), Blank)
    for i, (cp, bits) in glyphs:
      font.slots[cp] = int32(i)
      let x0 = int32(i mod atlasCols * Glyph)
      let y0 = int32(i div atlasCols * Glyph)
      for y in 0 ..< Glyph:
        for x in 0 ..< Glyph:
          if ((bits shr (63 - (y * Glyph + x))) and 1) == 1:
            imageDrawPixel(img, x0 + x.int32, y0 + y.int32, White)
    font.atlas = loadTextureFromImage(img)
    setTextureFilter(font.atlas, Point)
  font

proc unloadPixelFont*() =
  ## Must run before closeWindow (the viewer does this).
  font = nil

proc hasGlyph*(r: Rune): bool =
  ## Whether the pixel font has a glyph for `r`.
  r.int32 in pixelFont().slots

proc drawGlyph*(r: Rune, pos: Vector2, cell: float32, color: Color) =
  ## Draws `r` filling a `cell`-sized square at `pos` ('?' if missing).
  let f = pixelFont()
  let i = f.slots.getOrDefault(r.int32, f.slots[int32('?')])
  let src = Rectangle(x: float32(i mod atlasCols * Glyph), y: float32(i div atlasCols * Glyph),
                      width: Glyph, height: Glyph)
  drawTexture(f.atlas, src, Rectangle(x: pos.x, y: pos.y, width: cell, height: cell), Vector2(), 0, color)

proc drawPixelText*(s: string, pos: Vector2, cell: float32, color: Color) =
  ## `s` in the pixel font, `cell` px per character cell.
  var p = pos
  for r in s.runes:
    if r != Rune(' '): drawGlyph(r, p, cell, color)
    p.x += cell
