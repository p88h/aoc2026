## The demo's soundtrack: a lo-fi synth loop at 120 (half-time grooves feel
## like 60), arranged by the timeline. Every chapter is a whole number of bars
## and every day gets its own variation – chord progression, groove, bass and
## which layers play – switching on the downbeat where the day starts, with a
## drum fill into it. Vinyl crackle throughout. Built as track events rather
## than MML since the arrangement is computed.

import std/[algorithm, random]
import vislib

const
  barSeconds* = 2.0             # 4 beats at 120
  beatSeconds = barSeconds / 4

type
  Groove = enum gNone, gHats, gHalf, gBoomBap, gFour
  Bass = enum bNone, bSub, bLofi, bSynth
  Day = object
    prog, transpose, arp: int   # arp: 0 none, 1 eighths, 2 sixteenths
    pad, keys, lead: bool
    bass: Bass
    groove: Groove
  Chord = tuple[root: int, voicing: array[4, int]]
  Note = tuple[bar: int, beat, len: float, midi: int]

const
  progs: array[3, array[4, Chord]] = [
    [(45, [55, 57, 60, 64]), (41, [53, 57, 60, 64]), (48, [55, 59, 60, 64]), (43, [55, 59, 62, 64])],  # Am7 Fmaj7 Cmaj7 G6
    [(38, [53, 57, 60, 64]), (43, [53, 57, 59, 64]), (36, [52, 55, 59, 62]), (45, [55, 59, 60, 64])],  # Dm9 G13 Cmaj9 Am9
    [(41, [53, 57, 60, 64]), (43, [55, 59, 62, 64]), (45, [55, 57, 60, 64]), (40, [55, 59, 62, 64])]]  # Fmaj7 G6 Am7 Em7
  melodies: array[3, seq[Note]] = [
    @[(0, 0.0, 1.5, 76), (0, 1.5, 0.5, 74), (0, 2.0, 1.0, 72), (0, 3.0, 1.0, 69), (1, 0.0, 2.0, 72), (1, 2.5, 0.5, 69),
      (1, 3.0, 1.0, 72), (2, 0.0, 1.5, 79), (2, 1.5, 0.5, 76), (2, 2.0, 1.0, 74), (2, 3.0, 1.0, 76), (3, 0.0, 3.0, 74)],
    @[(0, 0.5, 0.5, 81), (0, 1.0, 0.5, 79), (0, 1.5, 1.5, 76), (1, 0.0, 1.0, 74), (1, 1.0, 1.0, 76), (1, 2.0, 2.0, 79),
      (2, 0.5, 2.5, 76), (2, 3.0, 0.5, 74), (2, 3.5, 0.5, 72), (3, 0.0, 3.0, 69)],
    @[(0, 0.0, 1.0, 81), (0, 1.0, 1.0, 79), (0, 2.0, 2.0, 76), (1, 0.0, 1.0, 74), (1, 1.0, 1.0, 71), (1, 2.0, 2.0, 74),
      (2, 0.0, 1.0, 72), (2, 1.0, 1.0, 76), (2, 2.0, 2.0, 81), (3, 0.0, 1.5, 79), (3, 1.5, 0.5, 76), (3, 2.0, 0.5, 74),
      (3, 2.5, 1.5, 76)]]

  # one variation per day: each week builds from a sparse start to a full
  # synthwave peak, then breathes out
  days: array[24, Day] = [
    Day(prog: 0, pad: true, bass: bSub),
    Day(prog: 0, pad: true, bass: bSub, groove: gHats),
    Day(prog: 0, pad: true, keys: true, bass: bLofi, groove: gHalf),
    Day(prog: 0, keys: true, lead: true, bass: bLofi, groove: gHalf),
    Day(prog: 1, keys: true, bass: bLofi, groove: gBoomBap),
    Day(prog: 1, keys: true, lead: true, arp: 1, bass: bLofi, groove: gBoomBap),
    Day(prog: 1, pad: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 0, pad: true, lead: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 2, pad: true, bass: bSub, groove: gHats),
    Day(prog: 2, keys: true, lead: true, bass: bLofi, groove: gHalf),
    Day(prog: 2, pad: true, arp: 1, bass: bLofi, groove: gBoomBap),
    Day(prog: 2, pad: true, lead: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 0, transpose: 3, pad: true, arp: 1, bass: bSub, groove: gHalf),
    Day(prog: 0, transpose: 3, keys: true, lead: true, bass: bLofi, groove: gBoomBap),
    Day(prog: 1, transpose: 3, pad: true, arp: 1, bass: bSub, groove: gHats),
    Day(prog: 1, transpose: 3, keys: true, lead: true, bass: bLofi, groove: gBoomBap),
    Day(prog: 1, transpose: 3, pad: true, lead: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 2, transpose: 3, pad: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 2, keys: true),
    Day(prog: 2, keys: true, lead: true, bass: bLofi, groove: gHalf),
    Day(prog: 0, pad: true, arp: 1, bass: bLofi, groove: gBoomBap),
    Day(prog: 0, pad: true, lead: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 1, pad: true, keys: true, lead: true, arp: 2, bass: bSynth, groove: gFour),
    Day(prog: 0, pad: true, keys: true, lead: true, bass: bSub, groove: gHalf)]

  padPatch = Patch(wave: Saw, env: Env(attack: 0.25, decay: 0.6, sustain: 0.75, release: 0.6), vol: 0.05,
                   cutoff: 650, cutoffEnd: 1100, res: 1.0)
  keysPatch = Patch(wave: Triangle, env: Env(attack: 0.003, decay: 0.5, sustain: 0.25, release: 0.45), vol: 0.06,
                    cutoff: 2400)
  subPatch = Patch(wave: Triangle, env: Env(attack: 0.01, decay: 0.3, sustain: 0.8, release: 0.2), vol: 0.14,
                   cutoff: 420)
  lofiBassPatch = Patch(wave: Triangle, env: Env(attack: 0.005, decay: 0.25, sustain: 0.5, release: 0.1), vol: 0.16,
                        cutoff: 650)
  synthBassPatch = Patch(wave: Saw, env: Env(attack: 0.002, decay: 0.12, sustain: 0.35, release: 0.05), vol: 0.10,
                         cutoff: 350, cutoffEnd: 950, res: 2.0)
  arp8Patch = Patch(wave: Triangle, env: Env(attack: 0.002, decay: 0.15, sustain: 0.3, release: 0.1), vol: 0.06,
                    cutoff: 3000)
  arp16Patch = Patch(wave: Square, env: Env(attack: 0.002, decay: 0.1, sustain: 0.25, release: 0.08), vol: 0.035,
                     duty: 0.25, cutoff: 2600)
  leadPatch = Patch(wave: Triangle, env: Env(attack: 0.01, decay: 0.35, sustain: 0.55, release: 0.35), vol: 0.09,
                    cutoff: 3200)
  crackle = Env(attack: 0.0003, decay: 0.004, sustain: 0, release: 0.004)

type Score = object
  dry, arp, lead: seq[TrackEvent]
  bar: int          # the bar being written
  swing: bool

proc sample(s: Score, beat: float): int =
  ## Beat inside the current bar → samples since the start. Swing delays the
  ## off-beat sixteenths to the last third of each eighth.
  var b = beat
  if s.swing:
    let e = float(int(b / 0.5)) * 0.5
    let fr = b - e
    b = e + (if fr <= 0.25: fr * 4 / 3 else: 1 / 3 + (fr - 0.25) * 2 / 3)
  int((s.bar.float * 4 + b) * beatSeconds * SampleRate)

proc add(s: var Score, to: var seq[TrackEvent], beat, len: float, midi: int, p: Patch, vol = 1.0, pan = 0.0) =
  var patch = p
  patch.vol *= vol
  patch.pan = pan
  let at = s.sample(beat)
  to.add TrackEvent(at: at, freq: midiFreq(midi.float), patch: patch,
                    dur: float32((s.sample(beat + len) - at) / SampleRate))

proc hit(s: var Score, step: int, d: Drum, vol: float, pan = 0.0) =
  s.dry.add TrackEvent(at: s.sample(step.float / 4), hit: true, drum: d, patch: Patch(vol: vol, pan: pan))

proc drums(s: var Score, g: Groove, bar: int, first, fill, final: bool) =
  if g == gNone: return
  if final:
    s.hit(0, Drum.Kick, 0.3)
    s.hit(0, Drum.OpenHat, 0.2)
    return
  let last = if fill and g >= gHalf: 12 else: 16
  for i in 0 ..< last:
    let accent = if i mod 4 == 0: 1.0 else: 0.6
    case g
    of gHats:
      if i mod 2 == 0: s.hit(i, Drum.Hat, 0.2 * accent)
      if i == 14 and bar mod 2 == 1: s.hit(i, Drum.OpenHat, 0.1)
    of gHalf:
      if i in [0, 6]: s.hit(i, Drum.Kick, 0.3)
      if i == 8: s.hit(i, Drum.Snare, 0.2)
      if i == 15: s.hit(i, Drum.Snare, 0.05)
      if i mod 2 == 0: s.hit(i, Drum.Hat, 0.18 * accent)
    of gBoomBap:
      if i in [0, 7, 10]: s.hit(i, Drum.Kick, 0.3)
      if i in [4, 12]: s.hit(i, Drum.Snare, 0.2)
      if i mod 2 == 0 or i == 15: s.hit(i, Drum.Hat, 0.18 * accent)
    of gFour:
      if i mod 4 == 0: s.hit(i, Drum.Kick, 0.32)
      if i in [4, 12]: s.hit(i, Drum.Snare, 0.2)
      if i mod 4 == 2: s.hit(i, Drum.OpenHat, 0.1)
      elif i mod 2 == 1: s.hit(i, Drum.Hat, 0.1)
    of gNone: discard
  if first and g >= gHalf: s.hit(0, Drum.OpenHat, 0.16)
  if last == 12:   # a snare roll into the next day
    for i in 12 .. 15: s.hit(i, Drum.Snare, 0.07 + 0.035 * (i - 12).float)

proc chordBar(s: var Score, d: Day, k: int, fill, final: bool) =
  let (root0, voicing0) = progs[d.prog][if final: 0 else: k mod 4]
  let root = root0 + d.transpose
  var voicing = voicing0
  for x in voicing.mitems: x += d.transpose
  let barLen = if final: 6.0 else: 4.0
  if d.pad:
    for i, n in voicing: s.add(s.dry, 0, barLen, n, padPatch, pan = [-0.45, -0.15, 0.15, 0.45][i])
  if d.keys:
    for (b, len) in (if final: @[(0.0, 4.0)] else: @[(0.0, 1.25), (2.5, 1.0)]):
      for i, n in voicing: s.add(s.dry, b + 0.03 * i.float, len, n, keysPatch, pan = -0.2 + 0.13 * i.float)
  if final:
    s.add(s.dry, 0, 4, root, subPatch)
    return
  case d.bass
  of bNone: discard
  of bSub:
    s.add(s.dry, 0, 2.5, root, subPatch)
    s.add(s.dry, 3, 0.75, root, subPatch, 0.8)
  of bLofi:
    for (b, len, iv) in [(0.0, 1.25, 0), (1.75, 0.25, 0), (2.5, 0.75, 7), (3.5, 0.5, 12)]:
      s.add(s.dry, b, len, root + iv, lofiBassPatch)
  of bSynth:
    for i in 0 ..< 8: s.add(s.dry, i.float * 0.5, 0.4, root + (if i mod 2 == 1: 12 else: 0), synthBassPatch)
  case d.arp
  of 1:
    for i, j in [0, 1, 2, 3, 2, 1, 2, 3]:
      s.add(s.arp, i.float * 0.5, 0.3, voicing[j] + 12, arp8Patch, pan = (if i mod 2 == 0: -0.3 else: 0.3))
  of 2:
    for i, j in [0, 1, 2, 3, 1, 2, 3, 4, 2, 3, 4, 5, 3, 2, 1, 2]:
      let n = voicing[j mod 4] + 12 * (1 + j div 4)
      s.add(s.arp, i.float * 0.25, 0.2, n, arp16Patch, (if i mod 4 == 0: 1.0 else: 0.7), (if i mod 2 == 0: -0.35 else: 0.35))
  else: discard
  if d.lead and not fill:
    for n in melodies[d.prog]:
      if n.bar == k mod 4: s.add(s.lead, n.beat, n.len, n.midi + d.transpose, leadPatch)

proc vinyl(s: var Score, rng: var Rand) =
  for _ in 0 ..< rng.rand(2 .. 6):
    let at = int((s.bar.float * 4 + rng.rand(4.0)) * beatSeconds * SampleRate)
    let low = rng.rand(1.0) < 0.15
    s.dry.add TrackEvent(at: at, freq: (if low: 700'f32 else: rng.rand(2500.0 .. 8000.0).float32), dur: 0.001,
                         patch: Patch(wave: Noise, env: crackle, vol: rng.rand(0.03 .. 0.09).float32,
                                      pan: rng.rand(-0.6 .. 0.6).float32))

proc soundtrack*(v: Vis, bars: seq[int]) =
  ## Starts the soundtrack now: one bar of pickup, then `bars[d]` bars for day
  ## d + 1, ending on the tonic.
  assert bars.len == days.len
  var s: Score
  var rng = initRand(97)
  # pickup: the pad swells in, hats rise into day 1
  s.swing = false
  var swell = padPatch
  swell.env.attack = 1.2
  swell.cutoff = 250
  swell.cutoffEnd = 1600
  for i, n in progs[0][0].voicing: s.add(s.dry, 0, 4, n, swell, pan = [-0.45, -0.15, 0.15, 0.45][i])
  for i in 8 .. 15: s.hit(i, Drum.Hat, 0.04 + 0.02 * (i - 8).float)
  s.vinyl(rng)
  inc s.bar
  for d, n in bars:
    let day = days[d]
    s.swing = day.groove in {gHats, gHalf, gBoomBap}
    for k in 0 ..< n:
      let final = d == bars.high and k == n - 1
      let fill = k == n - 1 and not final and days[d + 1].groove != gNone
      s.drums(day.groove, k, first = k == 0, fill = fill, final = final)
      s.chordBar(day, k, fill, final)
      s.vinyl(rng)
      inc s.bar
  let length = s.sample(0)
  for t in [addr s.dry, addr s.arp, addr s.lead]: t[].sort(proc(a, b: TrackEvent): int = cmp(a.at, b.at))
  v.audio.musicVolume = 0.5
  discard v.audio.addTrack(s.dry, length, loop = false)
  discard v.audio.addTrack(s.arp, length, loop = false, bus = v.audio.addBus(0.375, 0.35, 0.3))
  discard v.audio.addTrack(s.lead, length, loop = false, vol = 1.0, bus = v.audio.addBus(0.5, 0.3, 0.3))
