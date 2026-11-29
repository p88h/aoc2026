## Look gallery: one composition through every retro look (core/look.nim) –
## pixelation, palettes and dithering on shapes and gradients, the console (box
## drawing, an ASCII map) and a hud in the pixel font. The console part is laid
## out from `v.term.cols/rows`, so it adapts to each look's bigger cells.
## Keys 0-9 (or V) pick a look and stop the tour; T switches the screen.
##   nimble vis 96        nimble vis 96 screen=crt

import std/math
import vislib

const
  window* = WindowCfg(title: "look gallery", hold: 0.5)
  perLook = 4.0  # seconds per look on the tour
  maze = ["###############",
          "#S....#.....#.#",
          "#.###.#.###.#.#",
          "#...#...#.#...#",
          "###.#####.###.#",
          "#...#.....#...#",
          "#.###.#####.#.#",
          "#.....#....O.E#",
          "###############"]

type State = ref object
  manual: bool
  current: Look

proc init*(v: Vis): State = State(current: v.look)

proc art(v: Vis, area: Rectangle) =
  ## Shapes and gradients – what the palettes and dithering are about.
  let t = v.time.float32
  let c = Vector2(x: area.x + area.width * 0.4, y: area.y + area.height * 0.4)
  let r = area.height * 0.3
  for i in countdown(24, 1):  # a sun of concentric rings
    drawCircle(c, r * i.float32 / 24, heat(1 - i.float32 / 24))
  for k in 0 ..< 4:           # orbiting squares
    let a = t * 0.7 + k.float32 * PI / 2
    let p = Vector2(x: c.x + cos(a) * r * 1.5, y: c.y + sin(a) * r * 0.6)
    drawRectangle(Rectangle(x: p.x, y: p.y, width: 80, height: 80), Vector2(x: 40, y: 40), t * 50 + k.float32 * 30,
                  idColor(k))
  let ramps = [viridis, magma, proc(x: float32): Color = gray(x)]
  let h = area.height * 0.07
  for j, f in ramps:          # smooth ramps
    let y = area.y + area.height * 0.78 + j.float32 * h * 1.2
    for i in 0 ..< 160:
      let w = area.width / 160
      drawRectangle(Rectangle(x: area.x + i.float32 * w, y: y, width: w + 1, height: h), f(i.float32 / 159))

proc console(v: Vis): float32 =
  ## Box drawing and an ASCII map through the console, bottom right; returns
  ## its left edge.
  let t = v.term
  let w = maze[0].len + 4
  let h = maze.len + 4
  let col = t.cols - w - 1
  let row = t.rows - h - 1
  t.box(col, row, w, h, theme.green, "ascii", Rounded)
  t.map(col + 2, row + 1, maze, mazePalette)
  t.put(col + 2, row + maze.len + 1, "░▒▓█ ←→ ✓ ●", theme.gold)
  t.cellPos(col, row).x

proc step*(s: State, v: Vis): bool =
  if v.look != s.current: (s.manual = true; s.current = v.look)  # V key
  const keys = [Zero, One, Two, Three, Four, Five, Six, Seven, Eight, Nine]
  for i, k in keys:
    if isKeyPressed(k) and i <= Look.high.ord: (s.manual = true; s.current = Look(i))
  let pass = int(v.time / perLook)
  if not s.manual: s.current = Look(min(pass, Look.high.ord))
  v.look = s.current          # takes effect from the next frame

  # layout from measured text and console cells: they grow under pixel looks
  let li = looks[s.current]
  let consoleX = v.console()
  let top = 40 + lineSize(64) + 40
  let hintY = v.height - lineSize(24) - 30
  v.art(Rectangle(x: 40, y: top, width: min(v.width * 0.6, consoleX - 80), height: hintY - 30 - top))
  text(li.name, Vector2(x: 60, y: 40), 64, theme.green)
  v.hud(TopRight):
    h.title = "look gallery"
    h.stat("look", $s.current)
    h.stat("block", if li.pixel > 1: $li.pixel.int & " px" else: "–")
    h.stat("colours", if li.palette.len > 0: $li.palette.len elif li.colorBits > 0: $(1 shl (3 * li.colorBits))
                      else: "all")
    h.stat("screen", $v.screen)
  text(if s.manual: "0-9 / V: look   T: screen" else: "touring – 0-9 to pick", Vector2(x: 60, y: hintY),
       24, theme.dim)
  not s.manual and pass > Look.high.ord
