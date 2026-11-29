## Visualisation runner: `vis [N] [rec [live]] [fast] [sample] [mute] [hidden]
##                            [frames=K] [shot=out/x.png] [out=out/x.mp4] [speed=K] [look=c64] [screen=crt]`
##
## * no day     – the latest day's visualisation (91-97 are component demos)
## * rec        – record to out/dayNN.mp4 (uncapped speed unless `live`)
## * live       – with rec: keep real-time pacing and live sound
## * fast       – don't cap the frame rate
## * sample     – run on inputs/dayNN.sample.txt instead of the real input
## * hidden     – no visible window (with frames=/shot=/rec for batch renders)
## * frames=K   – stop after K frames;  shot=PATH – save the last frame as PNG
## * look=NAME  – retro look: pixel, gameboy, c64, cga, ega, nes, pico8, atarist, amiga (modern = off)
## * screen=NAME – screen on top: crt (soft), tv (heavy), flat = off

import std/[os, strutils, sequtils, algorithm]
import core/viewer, visdays
from common import useRoot

proc main() =
  useRoot()
  var opts = Options()
  var day = -1
  var live = false
  for arg in commandLineParams():
    let (key, val) = if '=' in arg: (arg.split('=', 1)[0], arg.split('=', 1)[1]) else: (arg, "")
    case key
    of "rec": opts.record = true
    of "live": live = true
    of "fast": opts.fast = true
    of "sample": opts.sample = true
    of "mute": opts.mute = true
    of "hidden": opts.hidden = true
    of "frames": opts.frames = parseInt(val)
    of "shot": opts.shot = val
    of "out": opts.output = val
    of "speed": opts.speed = parseInt(val)
    of "look":
      try: discard parseLook(val)
      except ValueError as e: quit e.msg
      opts.look = val
    of "screen":
      try: discard parseScreen(val)
      except ValueError as e: quit e.msg
      opts.screen = val
    else:
      if arg.allCharsInSet(Digits): day = parseInt(arg)
      else: quit "unknown argument: " & arg
  if opts.record and not live: opts.fast = true
  if entries.len == 0: quit "no visualisations found in vis/"
  let days = entries.mapIt(it.day).sorted
  if day < 0:  # the latest puzzle day; demos (91+) only when there's nothing else
    let real = days.filterIt(it <= 25)
    day = if real.len > 0: real[^1] else: days[^1]
  let found = entries.filterIt(it.day == day)
  if found.len == 0: quit "no visualisation for day " & $day & " compiled in (have " & $days & ")"
  try:
    if not run(found[0], opts): quit 1
  except IOError as e:  # typically a missing input
    quit e.msg & (if opts.sample: "" else: " – or try `sample`")

when isMainModule:
  main()
