## Day 10 visualisation: `nimble vis 10` (add `sample` for the example input)

import vislib, day10

const window* = WindowCfg(fps: 60, fontSize: 16)

type State = ref object
  data: Data

proc init*(v: Vis): State =
  State(data: parse(v.input))

proc step*(s: State, v: Vis): bool =
  # See vis/vis00.nim for a full example: pace the solution's exported steps
  # with a Pacer/Stepper, draw with grid2d/scene3d, check answers in a hud.
  v.term.writeln("Day 10", theme.gold)
  v.term.writeln($s.data.lines.len & " lines of input")
  v.hud(TopRight):
    h.stat("frame", v.frame)
  v.frame >= v.seconds(3)
