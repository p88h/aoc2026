## MML (Music Macro Language) background music on top of the synth.
##
##   v.audio.music(
##     "t124 @wave(saw) @lpf(300, 1800) o2 l8 [c c >c< c f f >f< f]4",   # bass, filter sweep per note
##     "t124 @wave(tri) @delay(0.3, 0.4) o4 l16 [c e g b >c< b g e]8",   # arpeggio, ping-pong echo
##     "t124 l8 [k h s h k k s h]4")                                      # drums
##
## or one channel at a time: `let id = v.audio.addChannel("...", loop = true, vol = 0.8)`.
## Channels added in the same frame start together and loop independently.
## Music plays through the same frame-locked mixer as everything else, so it's
## in recordings and pauses with the visualisation; `v.audio.musicVolume = 0.5` sets
## its volume, `stopMusic` / `stopTrack(id)` end it.
##
## Syntax (case-insensitive; whitespace ignored; `;` comments to the end of the line):
##
## ==============  =============================================================
## `c d e f g a b` notes; `+` or `#` sharp, `-` flat; optional length and dots:
##                 `c4 e8. g16 f+2`
## `r`             rest, same length syntax
## `n60`           note by MIDI number (60 = middle C), default length
## `k s h x`       drums: kick, snare, closed hat, open hat (length as for notes)
## `&` / `^8`      tie: `c4&c8` (or `c4^8`) is one note of 4 + 8
## `o4 > <`        octave (4: middle C is `o4 c`), one up, one down
## `l8`            default length (1 whole, 4 quarter, 16 sixteenth; dots allowed)
## `t120`          tempo in quarter notes per minute
## `v12`           volume 0-15
## `q7`            gate: notes sound for 7/8 of their length (1-8)
## `[ ... ]3`      repeat 3 times (default 2); loops nest
## `@wave(saw)`    sine, square, tri(angle), saw, noise, pluck
## `@env(a,d,s,r)` envelope: attack/decay/release in seconds, sustain level 0-1
## `@lpf(400)`     resonant low-pass at 400 Hz; `@lpf(300, 2000)` sweeps over each
##                 note; `@lpf(300, 2000, 4)` adds resonance (Q); `@lpf(0)` off
## `@delay(t,fb)`  ping-pong echo for the whole channel: delay in seconds,
##                 feedback 0-0.95, optional third argument: wet level (0.35)
## `@duty(25)`     pulse width of `square` in percent (chips use 12.5/25/50/75)
## `@pan(-0.5)`    stereo position -1..1
## `@vol(0.8)`     volume multiplier (on top of `v`)
## ==============  =============================================================

import std/[strutils, math]
import audio

type
  MmlError* = object of ValueError
  MmlTrack* = object
    ## A parsed channel: events in samples from its start, total length, effects.
    events*: seq[TrackEvent]
    length*: int
    delay*, feedback*, wet*: float32

  Parser = object
    src: string
    i: int
    tempo: float
    octave, length, lengthDots, vol, gate: int
    gain: float32
    patch: Patch
    t: float                 ## seconds since the start
    track: MmlTrack

const maxEvents = 500_000

proc fail(p: Parser, msg: string) {.noreturn.} =
  let a = max(0, p.i - 12)
  let b = min(p.src.len, p.i + 12)
  raise newException(MmlError, "MML: " & msg & " at column " & $(p.i + 1) & ": …" &
    p.src[a ..< b] & "…")

proc skipSpace(p: var Parser) =
  while p.i < p.src.len:
    if p.src[p.i] in Whitespace: inc p.i
    elif p.src[p.i] == ';':
      while p.i < p.src.len and p.src[p.i] != '\n': inc p.i
    else: break

proc peek(p: var Parser): char =
  p.skipSpace()
  if p.i < p.src.len: p.src[p.i] else: '\0'

proc number(p: var Parser): int =
  ## An unsigned integer, or -1 if there is none here.
  p.skipSpace()
  if p.i >= p.src.len or p.src[p.i] notin Digits: return -1
  result = 0
  while p.i < p.src.len and p.src[p.i] in Digits:
    result = result * 10 + ord(p.src[p.i]) - ord('0')
    inc p.i

proc dots(p: var Parser): int =
  while p.peek == '.':
    inc p.i
    inc result

proc seconds(p: Parser, denom, dots: int): float =
  ## Duration of a note of length 1/denom with `dots`, at the current tempo.
  if denom <= 0: p.fail("note length must be positive")
  240.0 / p.tempo / denom.float * (2.0 - pow(0.5, dots.float))

proc duration(p: var Parser): float =
  ## Optional length + dots after a note, rest or drum, plus `^len` / `&` ties.
  let n = p.number
  let d = p.dots
  result = if n < 0: p.seconds(p.length, p.lengthDots + d) else: p.seconds(n, d)
  while true:
    case p.peek
    of '^':
      inc p.i
      let m = p.number
      result += (if m < 0: p.seconds(p.length, p.lengthDots + p.dots) else: p.seconds(m, p.dots))
    of '&':
      # `c4&c8`: the next note's length extends this one (its pitch is ignored)
      inc p.i
      if p.peek notin {'a' .. 'g'}: p.fail("`&` must be followed by a note")
      inc p.i
      while p.peek in {'+', '#', '-'}: inc p.i
      let m = p.number
      result += (if m < 0: p.seconds(p.length, p.lengthDots + p.dots) else: p.seconds(m, p.dots))
    else: break

proc args(p: var Parser): seq[float] =
  ## `(1, 2.5, -3)` after an @command.
  if p.peek != '(': p.fail("expected '('")
  inc p.i
  var cur = ""
  while true:
    if p.i >= p.src.len: p.fail("missing ')'")
    let c = p.src[p.i]
    inc p.i
    if c in {',', ')'}:
      if cur.strip.len > 0:
        try: result.add parseFloat(cur.strip)
        except ValueError: p.fail("bad number '" & cur.strip & "'")
      cur = ""
      if c == ')': break
    else: cur.add c

proc word(p: var Parser): string =
  ## `(name)` after @wave.
  if p.peek != '(': p.fail("expected '('")
  inc p.i
  while p.i < p.src.len and p.src[p.i] != ')':
    result.add p.src[p.i]
    inc p.i
  if p.i >= p.src.len: p.fail("missing ')'")
  inc p.i
  result = result.strip

proc emit(p: var Parser, freq: float32, dur: float, hit = false, drum = Drum.Kick) =
  if p.track.events.len >= maxEvents: p.fail("more than " & $maxEvents & " notes (runaway loop?)")
  var patch = p.patch
  patch.vol = 0.3 * p.vol.float32 / 15 * p.gain
  p.track.events.add TrackEvent(at: int(round(p.t * SampleRate)), freq: freq, dur: dur * p.gate.float / 8,
                                patch: patch, hit: hit, drum: drum)

proc command(p: var Parser) =
  ## `@name(...)` (the '@' is consumed).
  var name = ""
  while p.i < p.src.len and p.src[p.i] in Letters:
    name.add p.src[p.i]
    inc p.i
  case name
  of "wave":
    let w = p.word
    p.patch.wave = case w
      of "sine", "sin": Waveform.Sine
      of "square", "sq", "pulse": Waveform.Square
      of "tri", "triangle": Waveform.Triangle
      of "saw", "sawtooth": Waveform.Saw
      of "noise": Waveform.Noise
      of "pluck", "string": Waveform.Pluck
      else: p.fail("unknown wave '" & w & "'")
  of "env":
    let a = p.args
    if a.len != 4: p.fail("@env takes attack, decay, sustain, release")
    p.patch.env = Env(attack: a[0], decay: a[1], sustain: a[2], release: a[3])
  of "lpf":
    let a = p.args
    if a.len notin 1..3: p.fail("@lpf takes a cutoff, optionally a sweep target and a resonance")
    p.patch.cutoff = a[0]
    p.patch.cutoffEnd = if a.len > 1: a[1] else: 0
    p.patch.res = if a.len > 2: a[2] else: 0.707
  of "delay":
    let a = p.args
    if a.len notin 2..3: p.fail("@delay takes a time, a feedback and optionally a wet level")
    p.track.delay = a[0]
    p.track.feedback = a[1]
    p.track.wet = if a.len > 2: a[2] else: 0.35
  of "duty":
    let a = p.args
    if a.len != 1: p.fail("@duty takes a pulse width in percent")
    p.patch.duty = clamp(a[0] / 100, 0.01, 0.99)
  of "pan":
    let a = p.args
    if a.len != 1: p.fail("@pan takes one value")
    p.patch.pan = clamp(a[0], -1, 1)
  of "vol":
    let a = p.args
    if a.len != 1: p.fail("@vol takes one value")
    p.gain = a[0]
  else: p.fail("unknown command @" & name)

proc parseRange(p: var Parser, stop: int) =
  ## Parses src[p.i ..< stop], emitting events.
  const semitones = [9, 11, 0, 2, 4, 5, 7]  # a b c d e f g
  while true:
    p.skipSpace()
    if p.i >= stop: break
    let c = p.src[p.i]
    inc p.i
    case c
    of 'a' .. 'g':
      var semi = semitones[ord(c) - ord('a')]
      while p.peek in {'+', '#', '-'}:
        semi += (if p.src[p.i] == '-': -1 else: 1)
        inc p.i
      let midi = 12 * (p.octave + 1) + semi
      let d = p.duration
      p.emit(midiFreq(midi.float), d)
      p.t += d
    of 'n':
      let m = p.number
      if m < 0: p.fail("`n` needs a MIDI note number")
      let d = p.seconds(p.length, p.lengthDots)
      p.emit(midiFreq(m.float), d)
      p.t += d
    of 'r': p.t += p.duration
    of 'k', 's', 'h', 'x':
      let d = p.duration
      p.emit(0, d, hit = true, drum = case c
        of 'k': Drum.Kick
        of 's': Drum.Snare
        of 'h': Drum.Hat
        else: Drum.OpenHat)
      p.t += d
    of 'o':
      p.octave = p.number
      if p.octave notin 0..9: p.fail("octave must be 0-9")
    of '>': inc p.octave
    of '<': dec p.octave
    of 'l':
      p.length = p.number
      if p.length <= 0: p.fail("`l` needs a positive length")
      p.lengthDots = p.dots
    of 't':
      let t = p.number
      if t <= 0: p.fail("`t` needs a positive tempo")
      p.tempo = t.float
    of 'v':
      p.vol = p.number
      if p.vol notin 0..15: p.fail("volume must be 0-15")
    of 'q':
      p.gate = p.number
      if p.gate notin 1..8: p.fail("gate must be 1-8")
    of '@': p.command()
    of '[':
      # find the matching ']', then parse the body `count` times
      var depth = 1
      var j = p.i
      while j < stop and depth > 0:
        if p.src[j] == '[': inc depth
        elif p.src[j] == ']': dec depth
        inc j
      if depth > 0: p.fail("unclosed '['")
      let body = p.i
      let bodyEnd = j - 1
      p.i = j
      var count = p.number
      if count < 0: count = 2
      let after = p.i
      for _ in 0 ..< count:
        p.i = body
        p.parseRange(bodyEnd)
      p.i = after
    of ']': p.fail("unmatched ']'")
    else:
      dec p.i
      p.fail("unexpected '" & $c & "'")

proc parseMml*(src: string): MmlTrack =
  ## Parses one channel (raises MmlError with the position on mistakes).
  var p = Parser(src: src.toLowerAscii, tempo: 120, octave: 4, length: 4, vol: 12, gate: 7, gain: 1)
  p.parseRange(p.src.len)
  result = p.track
  result.length = int(round(p.t * SampleRate))

proc addChannel*(s: Synth, mml: string, loop = true, vol = 1.0): int =
  ## Starts playing an MML channel with the next frame; returns its track id
  ## (for `stopTrack`).
  let t = parseMml(mml)
  let bus = if t.delay > 0: s.addBus(t.delay, t.feedback, t.wet) else: 0
  s.addTrack(t.events, t.length, loop, vol, bus)

proc music*(s: Synth, channels: varargs[string]) =
  ## Starts several looping MML channels together (use `addChannel` for
  ## one-shot or per-channel volume).
  for c in channels: discard s.addChannel(c)
