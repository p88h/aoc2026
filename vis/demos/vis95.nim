## Chip jukebox: the same MML song once through each chip mode, with an
## oscilloscope. Keys 1-7 (or C to cycle) pick a chip and stop the automatic tour.
##   nimble vis 95        nimble rec 95  (records the whole tour)

import vislib

const
  window* = WindowCfg(title: "chip jukebox", hold: 1)
  song = ["t124 @wave(saw) @lpf(300, 1800, 2) o2 l8 [c c >c< c f f >f< f]4",
          "t124 @wave(tri) @delay(0.3, 0.4) o4 l16 [c e g b >c< b g e]8",
          "t124 @wave(square) @duty(25) v9 o5 l4 r1 g2 e2 r1 a2. g8 f8",
          "t124 l8 [k h s h k k s h]4"]

type State = ref object
  loopLen: int        # samples per pass of the song
  manual: bool
  current: Chip

proc init*(v: Vis): State =
  result = State(loopLen: parseMml(song[0]).length)
  v.audio.music(song)

proc scope(v: Vis, area: Rectangle) =
  ## The last rendered audio frame (left channel), triggered on a rising zero crossing.
  let pcm = v.audio.pcm
  let n = pcm.len div 2
  if n < 4: return
  var start = 0
  for i in 1 ..< n div 2:
    if pcm[2 * i - 2] < 0 and pcm[2 * i] >= 0: (start = i; break)
  let span = n div 2
  panel(area, "output", theme.dim)
  let mid = area.y + area.height / 2
  drawLine(Vector2(x: area.x, y: mid), Vector2(x: area.x + area.width, y: mid), withAlpha(theme.dim, 0.5))
  var prev = Vector2()
  for k in 0 ..< span:
    let x = area.x + area.width * k.float32 / span.float32
    let y = mid - pcm[2 * (start + k)].float32 / 32767 * area.height * 0.9
    let p = Vector2(x: x, y: y)
    if k > 0: drawLine(prev, p, 2, theme.green)
    prev = p

proc step*(s: State, v: Vis): bool =
  if v.audio.chip != s.current:  # picked with the viewer's C key
    (s.manual = true; s.current = v.audio.chip)
  const keys = [One, Two, Three, Four, Five, Six, Seven]
  for i, k in keys:
    if isKeyPressed(k): (s.manual = true; s.current = Chip(i))
  let pass = int(v.frame.int64 * SampleRate div v.fps div s.loopLen)
  if not s.manual: s.current = Chip(min(pass, Chip.high.ord))
  if v.audio.chip != s.current: v.audio.chip = s.current

  text("chip jukebox", Vector2(x: 60, y: 40), 48, theme.green)
  for c in Chip:
    let y = 150 + c.ord.float32 * 56
    let active = c == s.current
    if active: drawRectangle(Rectangle(x: 50, y: y - 8, width: 560, height: 50), withAlpha(theme.green, 0.15))
    text($(c.ord + 1) & "  " & c.info.name, Vector2(x: 70, y: y), 30, if active: theme.gold else: theme.text)
  let ci = s.current.info
  v.hud(BottomLeft, 520):
    h.title = ci.name
    h.stat("volume", if ci.volSteps == 0: "continuous" elif ci.logVolume: $ci.volSteps & " log steps" else: $ci.volSteps & " steps")
    h.stat("envelope rate", if ci.envRate == 0: "per sample" else: $ci.envRate.int & " Hz")
    h.stat("A4 / C7", formatFloat(chipFreq(s.current, 440, false), ffDecimal, 1) & " / " &
                     formatFloat(chipFreq(s.current, 2093, false), ffDecimal, 1) & " Hz")
    h.stat("output filter", (if ci.highPass[0] > 0: "HP " & $ci.highPass[0].int & " " else: "") &
                            (if ci.highPass[1] > 0: "HP " & $ci.highPass[1].int & " " else: "") &
                            (if ci.lowPass > 0: "LP " & $ci.lowPass.int & " " else: "") &
                            (if ci.led > 0: "LED " & $ci.led.int else: ""))
  v.scope(Rectangle(x: 680, y: 140, width: 1180, height: 560))
  text(if s.manual: "keys 1-7: chip" else: "touring – keys 1-7 to pick", Vector2(x: 680, y: 730), 24, theme.dim)
  not s.manual and pass >= Chip.high.ord + 1
