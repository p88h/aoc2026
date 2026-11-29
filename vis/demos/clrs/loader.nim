## The start: a Commodore 64 booting and loading the demo from tape – BASIC
## V2's banner, LOAD, PRESS PLAY ON TAPE, the blanked screen while it
## searches, FOUND, a turbo loader's raster bars around a loading picture,
## READY. and RUN – drawn through the C64 look on a soft CRT, after which the
## look goes back to what it was. `musicStart` is the frame of RUN – the
## loader then lasts one more bar, for the soundtrack's pickup.

import std/random
import vislib

type Loader* = ref object
  frames*: int
  musicStart*: int
  look: Look
  screen: Screen

const
  cell = 40'f32             # one C64 character: 8 look pixels of 5
  cols = 40
  rows = 25
  border = rgb(0x6c5eb5)    # light blue
  paper = rgb(0x352879)     # blue
  c64Colors = [0x000000, 0xffffff, 0x68372b, 0x70a4b2, 0x6f3d86, 0x588d43, 0x352879, 0xb8c76f,
               0x6f4f25, 0x433900, 0x9a6759, 0x444444, 0x6c6c6c, 0x9ad284, 0x6c5eb5, 0x959595]

  tOk = 150                 # frames of each event
  tSearch = 160
  tBlank1 = 175
  tFound = 260
  tLoading = 300
  tBars = 320
  tReady = 560
  tRunTyped = 600
  tRun = 615

proc initLoader*(v: Vis, pickup: int): Loader =
  ## `pickup`: frames between RUN and the end.
  result = Loader(frames: tRun + pickup, musicStart: tRun, look: v.look, screen: v.screen)
  v.look = Look.C64       # from the very first frame (init runs before it)
  v.screen = Screen.CRT

proc at(col, row: int): Vector2 = Vector2(x: 160 + col.float32 * cell, y: 40 + row.float32 * cell)

proc line(col, row: int, s: string, color = border) = text(s, at(col, row), 40, color)

proc typed(col, row: int, s: string, start, f: int, v: Vis) =
  ## `s` typed one key every 6 frames from `start`, with key clicks.
  let n = clamp((f - start) div 6 + 1, 0, s.len)
  if f >= start and (f - start) mod 6 == 0 and n <= s.len and n > 0: v.audio.thock(0.3)
  line(col, row, s[0 ..< n])

proc cursor(col, row, f: int) =
  if (f div 16) mod 2 == 0: overlay: drawRectangle(Rectangle(x: at(col, row).x, y: at(col, row).y, width: cell, height: cell), border)

proc draw*(l: Loader, v: Vis, f: int) =
  let inner = Rectangle(x: 160, y: 40, width: cols * cell, height: rows * cell)
  let blank = f in tBlank1 ..< tFound or f in tBars ..< tReady
  if f in tBars ..< tReady:
    # turbo loader: raster bars in the border, a new pattern every frame
    var y = 0'f32
    while y < v.height:
      let h = 5'f32 * v.rng.rand(1 .. 6).float32
      drawRectangle(Rectangle(x: 0, y: y, width: v.width, height: h), rgb(c64Colors[v.rng.rand(15)].uint32))
      y += h
    if f mod 3 == 0: v.audio.tone(800 + 1600 * v.rng.rand(1.0).float32, 0.03, 0.025, Square)
  else:
    drawRectangle(Rectangle(x: 0, y: 0, width: v.width, height: v.height), border)
  if f in tBlank1 ..< tFound: return            # searching: the screen is blanked
  drawRectangle(inner, paper)
  if f in tBars ..< tReady:
    # the loading picture comes in line by line
    let shown = (f - tBars) / (tReady - 40 - tBars)
    text("INTRODUCTION", Vector2(x: v.width / 2, y: 250), 80, rgb(0xb8c76f), Top)
    text("TO", Vector2(x: v.width / 2, y: 370), 80, rgb(0xb8c76f), Top)
    text("ALGORITHMS", Vector2(x: v.width / 2, y: 490), 80, rgb(0xb8c76f), Top)
    text("AN ADVENT CALENDAR IN 24 CHAPTERS", Vector2(x: v.width / 2, y: 680), 40, rgb(0x9ad284), Top)
    text("AOC 2026", Vector2(x: v.width / 2, y: 760), 40, rgb(0x70a4b2), Top)
    for i in 0 ..< 16:                           # stars
      let p = Vector2(x: inner.x + 60 + ((i * 397) mod 1480).float32, y: inner.y + 60 + ((i * 211) mod 880).float32)
      if p.y in 190'f32 .. 840'f32: continue    # keep clear of the lettering
      text("*", p, 40, rgb(c64Colors[[1, 7, 13, 3][i mod 4]].uint32))
    let cover = inner.y + inner.height * clamp01(shown)
    overlay: drawRectangle(Rectangle(x: inner.x, y: cover, width: inner.width, height: inner.y + inner.height - cover), paper)
    return
  line(4, 1, "**** COMMODORE 64 BASIC V2 ****")
  line(1, 3, "64K RAM SYSTEM  38911 BASIC BYTES FREE")
  line(0, 5, "READY.")
  if f < 40: cursor(0, 6, f)
  typed(0, 6, "LOAD", 40, f, v)
  if f >= 80:
    line(0, 8, "PRESS PLAY ON TAPE")
    if f < tOk: cursor(0, 9, f)
  if f >= tOk: line(0, 9, "OK")
  if f >= tSearch: line(0, 11, "SEARCHING")
  if f >= tFound: line(0, 12, "FOUND INTRO TO ALGORITHMS")
  if f >= tLoading: line(0, 13, "LOADING")
  if f >= tReady:
    line(0, 14, "READY.")
    typed(0, 15, "RUN", tReady + 10, f, v)
    if f < tRun: cursor(if f >= tReady + 10: 3 else: 0, 15, f)
  if f >= tRun + 20: overlay: drawRectangle(inner, paper)     # the program clears the screen
  if f == l.frames - 1:
    v.look = l.look
    v.screen = l.screen
