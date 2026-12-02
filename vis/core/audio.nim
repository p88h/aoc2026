## Frame-locked procedural audio.
##
## Day code triggers sounds at any time during a frame (`tone`, `note`, `pluck`,
## `click`, `thock`, `sweep`, sustained `start`/`setFreq`/`stop` voices...). Voices
## persist across frames until their envelope ends. `renderFrame` mixes exactly
## one video frame's worth of stereo samples – silence included – so a
## recording's audio can never drift from the video. Live playback renders on
## demand when the audio device needs data (from the main thread, no callback).
##
## Compared to 2025's sampler: any number of sounds per frame mix instead of
## overwriting each other, long sounds aren't cut at the frame boundary, sounds
## can be placed inside the frame (`at`), panned, deduplicated, and a limiter
## keeps hundreds of simultaneous events from clipping.
##
## Music: `addTrack` schedules timed notes (see mml.nim for writing them as
## MML strings), sample-accurately from inside `renderFrame`. Notes can be
## low-pass filtered (with a per-note sweep), drums are synthesized (`kick`,
## `snare`, `hat`, also usable as sound effects), and a track can play through
## a bus with a ping-pong delay.
##
## Chip modes (`s.chip = Chip.NES`, see chip.nim) make new notes sound like a
## classic sound chip: snapped pitches, chip waveforms, stepped volume and the
## chip's output filtering.

import std/[math, deques]
import raylib, chip

export chip

const SampleRate* = 48000

type
  Waveform* {.pure.} = enum
    Sine, Square, Triangle, Saw,
    Noise  ## white noise through a low-pass at `freq` (constant loudness)
    Pluck  ## Karplus-Strong plucked string
  Env* = object
    ## ADSR: times in seconds, `sustain` is a level 0..1. A note lasts its gate
    ## time (`dur`) and then releases (linearly).
    attack*, decay*, sustain*, release*: float32
  VoiceId* = distinct int    ## handle for sustained voices; -1 when a sound was dropped
  Patch* = object
    ## How a note sounds – everything but its pitch and length.
    wave*: Waveform = Waveform.Triangle
    env*: Env = Env(attack: 0.005, decay: 0.12, sustain: 0.7, release: 0.06)
    vol*: float32 = 0.25
    pan*: float32
    cutoff*: float32      ## low-pass cutoff in Hz, 0 = unfiltered
    cutoffEnd*: float32   ## when set, the cutoff slides here over the note's gate
    res*: float32 = 0.707 ## filter resonance (Q); 0.707 is flat, ~5 is a strong peak
    duty*: float32 = 0.5  ## pulse width of `Square` (chips snap it to what they have)
  Drum* {.pure.} = enum Kick, Snare, Hat, OpenHat
  TrackEvent* = object
    ## One note (or drum hit) of a track; times in samples from the track start.
    at*: int
    freq*: float32
    dur*: float32         ## gate in seconds
    patch*: Patch
    hit*: bool            ## a drum hit instead of a note
    drum*: Drum

const
  envBlip* = Env(attack: 0.002, decay: 0.06, sustain: 0.0, release: 0.02)    ## short percussive
  envSoft* = Env(attack: 0.01, decay: 0.1, sustain: 0.6, release: 0.12)     ## default, gentle
  envPad* = Env(attack: 0.25, decay: 0.3, sustain: 0.8, release: 0.6)       ## slow swell
  envOrgan* = Env(attack: 0.005, decay: 0.0, sustain: 1.0, release: 0.03)   ## flat while held

type
  Voice = object
    wave: Waveform
    f, f1, fmul: float32     ## current / target frequency, per-sample ratio while gliding
    glideLeft: int
    vol, volTarget: float32
    gl, gr, glTarget, grTarget: float32  ## pan gains
    delay: int               ## samples to wait before starting (sub-frame placement)
    pos: int                 ## samples since start
    hold: int                ## gate length in samples (high() for sustained voices)
    env: Env
    phase, lp, k, kFreq: float32
    rng: uint32
    ks: seq[float32]         ## pluck delay line
    ksPos: int
    rho, apC, apX, apY: float32
    cut, cutMul, res: float32  ## low-pass cutoff (0 = off), its per-sample sweep factor, Q
    cutLeft, fcount: int
    fa1, fa2, fa3, ic1, ic2: float32  ## state-variable filter coefficients and state
    bus: int                 ## 0 = straight to the mix, else a bus index + 1
    # chip modes (see chip.nim)
    chip: Chip
    cw: ChipWave
    duty, lfo, fq, fqSrc, nacc, held, lvlHeld: float32
    cwBase: Waveform
    cwBits, stepIdx, lvlNext, lvlStep: int
    lfsr: uint32
    gen: int
    alive: bool

  ChipWave = enum
    cwNative  ## the synth's own waveform
    cwPulse   ## band-limited pulse of `duty`
    cwPwm     ## SID pulse with slow pulse-width modulation
    cwTable   ## 32 steps of `cwBase` in `cwBits` (NES triangle, GB wave channel, Paula samples)
    cwBuzzSaw ## YM2149 envelope as a tone: 32 log-spaced steps
    cwBuzzTri
    cwPoly    ## POKEY distortion: a pulse train gated by a 5-bit polynomial counter
    cwNoise   ## LFSR noise
    cwSample  ## 8-bit random samples held at the noise rate (Paula)

  Bus = object
    buf: seq[float32]        ## this frame's input, stereo
    dl, dr: seq[float32]     ## ping-pong delay lines
    pos: int
    feedback, wet: float32

  Track = object
    events: seq[TrackEvent]
    length, idx, start, bus: int
    loop, active: bool
    vol: float32

  LiveOut = object
    stream: ref AudioStream
    fifo: Deque[int16]
    buf: seq[int16]
    ok: bool

  Synth* = ref object
    fps: int
    seed: uint32
    voices: seq[Voice]
    gen, frameNo: int
    maxVoices*: int          ## cap; beyond it the quietest voice fades out (or the new sound is dropped)
    master*: float32         ## output gain before the limiter
    used*: bool              ## any sound was ever triggered (recordings skip silent audio)
    mix: seq[float32]
    pcm*: seq[int16]         ## last rendered frame, interleaved stereo
    startedThisFrame: seq[int]
    peak, gain: float32      ## limiter state
    peakHold: int
    delayLine: array[96, float32]  ## 1ms stereo look-ahead for the limiter
    delayPos: int
    tracks: seq[Track]
    buses: seq[Bus]
    chipMode: Chip
    hp: array[2, array[2, OnePole]]  ## output filters of the chip mode, per stage and channel
    lpk: float32
    lpy: array[2, float32]
    led: array[2, Biquad]
    clock: int               ## samples rendered so far
    musicVolume*: float32    ## volume of tracks (applies to notes starting after a change)
    thockFrame, thocks: int  ## key sounds started in the current frame
    live: LiveOut

proc updateAudioStreamRaw(stream: AudioStream, data: pointer, frameCount: int32) {.importc: "UpdateAudioStream",
  header: "raylib.h".}  # naylib's wrapper passes data.len as the frame count, wrong for stereo

# ---------------------------------------------------------------------------
# Music helpers

const
  Chromatic* = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
  Major* = [0, 2, 4, 5, 7, 9, 11]
  Minor* = [0, 2, 3, 5, 7, 8, 10]
  Pentatonic* = [0, 2, 4, 7, 9]
  MinorPentatonic* = [0, 3, 5, 7, 10]
  Blues* = [0, 3, 5, 6, 7, 10]

func midiFreq*(midi: float): float32 = float32(440.0 * pow(2.0, (midi - 69.0) / 12.0))
  ## MIDI note number to Hz (69 = A4 = 440 Hz, 60 = middle C).

func pianoKey*(key: int): float32 = midiFreq(float(key + 20))
  ## 88-key piano numbering (49 = A4), as in 2025's sampler.

func scaleNote*(i: int, scale: openArray[int] = Pentatonic, root = 60): int =
  ## The i-th note of `scale` starting at MIDI `root`, wrapping into octaves
  ## (negative i goes down). Maps any counter to something that sounds musical.
  let n = scale.len
  root + 12 * floorDiv(i, n) + scale[floorMod(i, n)]

func mapNote*(v, lo, hi: float, octaves = 2, scale: openArray[int] = Pentatonic, root = 60): int =
  ## Maps a value in [lo, hi] onto `octaves` octaves of `scale`.
  let t = if hi > lo: clamp((v - lo) / (hi - lo), 0.0, 1.0) else: 0.0
  scaleNote(int(round(t * float(octaves * scale.len))), scale, root)

func panX*(x, width: float): float32 = float32(clamp(x / width * 2 - 1, -1.0, 1.0))
  ## Screen x coordinate to stereo pan (-1 left .. 1 right).

# ---------------------------------------------------------------------------
# Voices

proc newSynth*(fps: int, seed = 2026'u32): Synth =
  ## A silent synth rendering `fps` frames per second (the viewer makes `v.audio`).
  Synth(fps: fps, maxVoices: 64, master: 0.8, seed: seed or 1, gain: 1, musicVolume: 1)

proc chip*(s: Synth): Chip =
  ## The chip being emulated (Modern = none).
  s.chipMode

proc `chip=`*(s: Synth, c: Chip) =
  ## Sound like a classic chip from now on (notes already playing keep their sound).
  s.chipMode = c
  let ci = c.info
  for stage in 0 .. 1:
    for ch in 0 .. 1: s.hp[stage][ch] = if ci.highPass[stage] > 0: highPass(ci.highPass[stage]) else: OnePole()
  s.lpk = if ci.lowPass > 0: 1 - exp(-2 * PI * ci.lowPass / SampleRate) else: 0
  s.lpy = [0'f32, 0]
  for ch in 0 .. 1: s.led[ch] = if ci.led > 0: lowPass2(ci.led) else: Biquad()

proc reset*(s: Synth) =
  ## Back to the initial state (voices, randomness, limiter); keeps live output.
  s.voices.setLen(0)
  s.startedThisFrame.setLen(0)
  s.gen = 0
  s.frameNo = 0
  s.used = false
  s.peak = 0
  s.peakHold = 0
  s.gain = 1
  for x in s.delayLine.mitems: x = 0
  s.tracks.setLen(0)
  s.buses.setLen(0)
  s.clock = 0
  s.live.fifo.clear()

proc nextRand(s: var uint32): float32 {.inline.} =
  s = s xor (s shl 13); s = s xor (s shr 17); s = s xor (s shl 5)
  float32(s) / float32(high(uint32)) * 2 - 1

proc gate(e: Env, t: float32): float32 {.inline.} =
  ## Attack/decay/sustain part of the envelope, t in samples.
  let a = e.attack * SampleRate
  let d = e.decay * SampleRate
  if t < a: t / a
  elif t < a + d: 1 - (1 - e.sustain) * (t - a) / d
  else: e.sustain

proc level(v: Voice, t: int): float32 {.inline.} =
  ## Envelope value at sample t (relative to voice start).
  if t < v.hold: return gate(v.env, float32(t))
  let r = v.env.release * SampleRate
  if r <= 0: return 0
  max(0'f32, gate(v.env, float32(v.hold)) * (1 - float32(t - v.hold) / r))

proc finished(v: Voice): bool =
  v.hold != high(int) and v.pos > v.hold + int(v.env.release * SampleRate) + 1

proc loudness(v: Voice): float32 =
  ## How loud a voice is and will be – for picking which one to steal.
  if v.delay > 0 or v.pos < v.hold:
    v.vol * max(v.level(v.pos), max(v.env.sustain, (if v.pos.float32 < v.env.attack * SampleRate: 1'f32 else: 0)))
  else:
    v.vol * v.level(v.pos) * 0.5  # already releasing: cheapest to steal

proc filtered(v: var Voice, x: float32): float32 {.inline.} =
  ## The voice's low-pass, if any: 2-pole state-variable filter (TPT form),
  ## coefficients refreshed every 16 samples while the cutoff sweeps.
  if v.cut <= 0: return x
  if v.cutLeft > 0:
    v.cut *= v.cutMul
    dec v.cutLeft
  if (v.fcount and 15) == 0:
    let g = tan(PI * min(v.cut, 0.45 * SampleRate) / SampleRate)
    v.fa1 = 1 / (1 + g * (g + 1 / v.res))
    v.fa2 = g * v.fa1
    v.fa3 = g * v.fa2
  inc v.fcount
  let v3 = x - v.ic2
  let v1 = v.fa1 * v.ic1 + v.fa2 * v3
  let v2 = v.ic2 + v.fa2 * v.ic1 + v.fa3 * v3
  v.ic1 = 2 * v1 - v.ic1
  v.ic2 = 2 * v2 - v.ic2
  v2

proc polyBlep(t, dt: float32): float32 {.inline.} =
  ## Band-limiting correction for the discontinuities of saw/square waves.
  if t < dt:
    let x = t / dt
    x + x - x * x - 1
  elif t > 1 - dt:
    let x = (t - 1) / dt
    x * x + x + x + 1
  else: 0

proc pulse(phase, duty, dt: float32): float32 {.inline.} =
  (if phase < duty: 1'f32 else: -1'f32) + polyBlep(phase, dt) - polyBlep((phase + 1 - duty) mod 1, dt)

proc shape(w: Waveform, t, duty: float32): float32 =
  case w
  of Sine: sin(t * 2 * PI)
  of Triangle: 4 * abs(t - 0.5) - 1
  of Saw: 2 * t - 1
  else: (if t < duty: 1'f32 else: -1'f32)

proc chipSample(v: var Voice, dt: float32): float32 =
  ## One sample of a chip-mode voice (phase is advanced by the caller).
  case v.cw
  of cwNative: 0
  of cwPulse: pulse(v.phase, v.duty, dt)
  of cwPwm:
    v.lfo += 1.3 / SampleRate
    if v.lfo >= 1: v.lfo -= 1
    pulse(v.phase, clamp(v.duty + 0.3 * sin(v.lfo * 2 * PI), 0.05, 0.95), dt)
  of cwTable:
    let steps = if v.chip == Chip.Paula: paulaSteps(v.fq) else: 32
    quantize(shape(v.cwBase, stepStart(v.phase, steps), v.duty), v.cwBits)
  of cwBuzzSaw: float32(pow(10.0, (float(int(v.phase * 32)) - 31) * 1.5 / 20)) * 2 - 1
  of cwBuzzTri:
    let i = int(v.phase * 64)
    float32(pow(10.0, (float(if i < 32: i else: 63 - i) - 31) * 1.5 / 20)) * 2 - 1
  of cwPoly:
    let h = int(v.phase * 2)
    if h != v.stepIdx:
      v.stepIdx = h
      lfsrNext(v.lfsr, 5)
      v.held = if (v.lfsr and 1) == 1: 1 else: -1
    v.held
  of cwNoise, cwSample:
    # our noise "frequency" is a brightness: clock the generator at twice it
    v.nacc += 2 * v.f / SampleRate
    var steps = 0
    while v.nacc >= 1:
      v.nacc -= 1
      if steps < 32:
        if v.cw == cwNoise: lfsrNext(v.lfsr, v.cwBits)
        else: v.held = quantize(nextRand(v.rng), 8)
        inc steps
    if v.cw == cwNoise: (if (v.lfsr and 1) == 0: 0.5'f32 else: -0.5'f32) else: v.held * 0.5

proc sample(v: var Voice): float32 {.inline.} =
  if v.glideLeft > 0:
    v.f *= v.fmul
    dec v.glideLeft
    if v.glideLeft == 0: v.f = v.f1
  if v.chip != Chip.Modern and v.cw != cwNative:
    if v.f != v.fqSrc:
      v.fq = chipFreq(v.chip, v.f, v.cw in {cwTable, cwBuzzSaw, cwBuzzTri})
      v.fqSrc = v.f
    let dt = v.fq / SampleRate
    result = v.chipSample(dt)
    v.phase += dt
    if v.phase >= 1: v.phase -= floor(v.phase)
    if v.chip == Chip.SID: result = tanh(1.6 * result) / tanh(1.6'f32)  # the 6581's warm grit
    return v.filtered(result)
  let dt = v.f / SampleRate
  case v.wave
  of Sine: result = sin(v.phase * 2 * PI)
  of Triangle: result = 4 * abs(v.phase - 0.5) - 1
  of Saw: result = 2 * v.phase - 1 - polyBlep(v.phase, dt)
  of Square:
    result = (if v.phase < 0.5: 1'f32 else: -1'f32) + polyBlep(v.phase, dt) - polyBlep((v.phase + 0.5) mod 1, dt)
  of Noise:
    if v.f != v.kFreq:
      v.k = 1 - exp(-2 * PI * min(v.f, SampleRate / 2) / SampleRate)
      v.kFreq = v.f
    v.lp += v.k * (nextRand(v.rng) - v.lp)
    # one-pole on uniform noise has variance k/(2-k)/3: normalise to rms ~0.35
    result = v.lp * sqrt(3 * (2 - v.k) / v.k) * 0.35
  of Pluck:
    let n = v.ks.len
    let a = v.ks[v.ksPos]
    let avg = v.rho * 0.5 * (a + v.ks[(v.ksPos + 1) mod n])
    let y = v.apC * avg + v.apX - v.apC * v.apY  # all-pass: fractional part of the loop delay
    v.apX = avg
    v.apY = y
    v.ks[v.ksPos] = y
    v.ksPos = (v.ksPos + 1) mod n
    result = a
  v.phase += dt
  if v.phase >= 1: v.phase -= 1
  if v.chip == Chip.Paula and v.wave == Pluck: result = quantize(result, 8)
  result = v.filtered(result)

proc slot(s: Synth): int =
  ## Index for a new voice: a free slot, a new one below the cap, or the
  ## quietest stealable voice (faded out over 4ms). -1 if nothing can go.
  for i, v in s.voices:
    if not v.alive: return i
  let alive = s.voices.len
  if alive < s.maxVoices:
    s.voices.add Voice()
    return s.voices.high
  var best = -1
  var bestLevel = float32.high
  for i, v in s.voices:
    if v.hold == high(int) or i in s.startedThisFrame: continue
    let l = v.loudness
    if l < bestLevel: (best, bestLevel) = (i, l)
  if best >= 0:
    var dying = s.voices[best]  # keep it sounding briefly beyond the cap instead of cutting it
    dying.hold = min(dying.hold, dying.pos)
    dying.env.release = 0.004
    s.voices.add dying
  best

proc pan(p: float): (float32, float32) =
  let q = clamp(p, -1.0, 1.0)
  (float32(cos((q + 1) * PI / 4)), float32(sin((q + 1) * PI / 4)))

proc delayOf(s: Synth, at: float): int = int(clamp(at, 0.0, 0.999) * SampleRate / s.fps.float)

proc chipVoice(s: Synth, v: var Voice, w: Waveform) =
  ## Picks the chip's equivalent of waveform `w`.
  let duties = [0.125'f32, 0.25, 0.5, 0.75]
  proc snapDuty(d: float32): float32 =
    result = duties[0]
    for x in duties:
      if abs(x - d) < abs(result - d): result = x
  v.lfsr = (v.rng and 0x7FFFFF) or 1
  v.stepIdx = -1
  let ci = v.chip.info
  v.lvlStep = if ci.envRate > 0: int(SampleRate / ci.envRate) else: 1
  v.cwBits = ci.noiseBits
  template table(base: Waveform, bits: int) = (v.cw = cwTable; v.cwBase = base; v.cwBits = bits)
  case v.chip
  of Chip.Modern: v.cw = cwNative
  of Chip.NES:
    case w
    of Square: (v.cw = cwPulse; v.duty = snapDuty(v.duty))
    of Saw: (v.cw = cwPulse; v.duty = 0.25)
    of Pluck: (v.cw = cwPulse; v.duty = 0.125)
    of Triangle, Sine: table(Triangle, 4)
    of Noise: v.cw = cwNoise
  of Chip.GameBoy:
    case w
    of Square: (v.cw = cwPulse; v.duty = snapDuty(v.duty))
    of Pluck: (v.cw = cwPulse; v.duty = 0.125)
    of Saw, Triangle, Sine: table(w, 4)
    of Noise: v.cw = cwNoise
  of Chip.SID:
    case w
    of Square: v.cw = cwPwm
    of Saw: v.cw = cwNative
    of Pluck: (v.cw = cwPulse; v.duty = 0.25)  # no strings on a C64: a narrow pulse
    of Triangle, Sine: table(Triangle, 8)      # the SID's triangle is a fine staircase
    of Noise: v.cw = cwNoise
  of Chip.YM2149:
    case w
    of Square, Sine, Pluck: (v.cw = cwPulse; v.duty = 0.5)
    of Saw: v.cw = cwBuzzSaw
    of Triangle: v.cw = cwBuzzTri
    of Noise: v.cw = cwNoise
  of Chip.Pokey:
    case w
    of Square, Sine, Triangle, Pluck: (v.cw = cwPulse; v.duty = 0.5)
    of Saw: v.cw = cwPoly
    of Noise: v.cw = cwNoise
  of Chip.Paula:
    case w
    of Sine, Triangle, Saw, Square: table(w, 8)
    of Pluck: v.cw = cwNative   # the string, quantized to 8 bits
    of Noise: v.cw = cwSample

proc chipLevel(v: var Voice): float32 {.inline.} =
  ## The envelope in the chip's volume steps, updated at its envelope rate.
  if v.pos >= v.lvlNext:
    v.lvlHeld = quantizeLevel(v.chip, v.level(v.pos))
    v.lvlNext = v.pos + v.lvlStep
  v.lvlHeld

proc spawn(s: Synth, freq, dur: float32, p: Patch, delay: int, glideTo: float32, merge: bool, bus = 0): VoiceId =
  s.used = true
  let target = if glideTo > 0: glideTo else: freq
  if merge:
    for i in s.startedThisFrame:
      let v = addr s.voices[i]
      if v.alive and v.hold != high(int) and v.wave == p.wave and abs(v.f1 - target) < 0.5 and
          abs(v.delay - delay) < 64 and v.bus == bus:
        v.vol = min(v.vol + p.vol * 0.25, p.vol * 2)  # louder, not another voice
        v.volTarget = v.vol
        return VoiceId(v.gen shl 16 or i)
  let i = s.slot()
  if i < 0: return VoiceId(-1)
  inc s.gen
  var panning = p.pan
  let ci = s.chipMode.info
  if ci.width < 1:  # Paula: channels are hard left or right
    let left = panning < 0 or (panning == 0 and i mod 4 in {0, 3})
    panning = if left: -ci.width else: ci.width
  let (gl, gr) = pan(panning)
  var v = Voice(wave: p.wave, f: freq, f1: target, vol: p.vol, volTarget: p.vol, gl: gl, gr: gr, glTarget: gl,
                grTarget: gr, delay: delay, hold: max(1, int(dur * SampleRate)), env: p.env, gen: s.gen,
                alive: true, bus: bus, rng: (s.seed xor (uint32(s.gen) * 2654435761'u32)) or 1)
  if glideTo > 0 and glideTo != freq:
    v.glideLeft = v.hold
    v.fmul = pow(glideTo / freq, 1 / float32(v.hold))  # exponential: even in pitch
  if p.cutoff > 0:
    v.cut = p.cutoff
    v.res = max(p.res, 0.1)
    if p.cutoffEnd > 0 and p.cutoffEnd != p.cutoff:
      v.cutLeft = v.hold
      v.cutMul = pow(p.cutoffEnd / p.cutoff, 1 / float32(v.hold))
  v.chip = s.chipMode
  v.duty = p.duty
  if v.chip != Chip.Modern:
    s.chipVoice(v, p.wave)
    if p.wave == Pluck and v.cw != cwNative:
      # a chip waveform standing in for the string doesn't die away by itself:
      # fade it out like the string (most of a pluck's energy is in its first third)
      v.env = Env(attack: 0, decay: max(0.05'f32, dur / 3), sustain: 0, release: 0.02)
  if p.wave == Pluck and v.cw == cwNative:
    # the loop period is n - 0.5 (averaging the next sample) + d (all-pass)
    let per = SampleRate / max(freq, 20)
    let n = max(2, int(per + 0.4))
    let d = per + 0.5 - float32(n)               # in (0.1, 1.1]: keeps the all-pass well-behaved
    v.apC = (1 - d) / (1 + d)
    v.rho = pow(0.001'f32, 1 / (max(dur, 0.05) * freq))  # -60dB after `dur` seconds at any pitch
    v.ks = newSeq[float32](n)
    for x in v.ks.mitems: x = nextRand(v.rng)
  s.voices[i] = v
  s.startedThisFrame.add i
  VoiceId(s.gen shl 16 or i)

proc tone*(s: Synth, freq: float32, dur = 0.12, vol = 0.25, wave = Sine, pan = 0.0, env = envSoft,
           at = 0.0, glideTo = 0'f32): VoiceId {.discardable.} =
  ## Plays `freq` Hz for `dur` seconds (+ release). `at` in [0, 1) places the
  ## start inside the current frame – spread many events of one frame with
  ## `at = i / n` to get a rhythm instead of a chord. `glideTo` slides the pitch
  ## over the note. Identical tones started in the same frame are merged.
  s.spawn(freq, dur, Patch(wave: wave, env: env, vol: vol, pan: pan), s.delayOf(at), glideTo, merge = true)

proc note*(s: Synth, midi: int, dur = 0.12, vol = 0.25, wave = Sine, pan = 0.0, env = envSoft, at = 0.0,
           glideTo = 0): VoiceId {.discardable.} =
  ## `tone` by MIDI note number (60 = middle C); `glideTo` is a note number too.
  s.tone(midiFreq(midi.float), dur, vol, wave, pan, env, at, if glideTo > 0: midiFreq(glideTo.float) else: 0)

proc pluck*(s: Synth, midi: int, vol = 0.3, pan = 0.0, at = 0.0, decay = 0.8) =
  ## Plucked-string note fading out over `decay` seconds; nice for discrete
  ## events (cells visited, items found).
  discard s.spawn(midiFreq(midi.float), decay,
                  Patch(wave: Pluck, env: Env(attack: 0, decay: 0, sustain: 1, release: 0.02), vol: vol, pan: pan),
                  s.delayOf(at), 0, true)

proc click*(s: Synth, freq = 3000'f32, vol = 0.15, pan = 0.0, at = 0.0) =
  ## Very short percussive tick (`freq` colours it).
  s.tone(freq, 0.004, vol, Noise, pan, Env(attack: 0.0005, decay: 0.004, sustain: 0, release: 0.003), at)

proc sweep*(s: Synth, f0, f1: float32, dur = 0.3, vol = 0.2, wave = Triangle, pan = 0.0) =
  ## Pitch slide from f0 to f1 (rising = success, falling = failure...).
  s.tone(f0, dur, vol, wave, pan, envSoft, 0, f1)

proc chord*(s: Synth, notes: openArray[int], dur = 0.4, vol = 0.15, wave = Triangle, env = envSoft) =
  ## Several notes at once.
  for n in notes: s.note(n, dur, vol, wave, 0, env)

proc start*(s: Synth, freq: float32, vol = 0.15, wave = Sine, pan = 0.0, env = envPad): VoiceId =
  ## Sustained voice that sounds until `stop`; retune it with `setFreq`, move
  ## it with `setVolume`/`setPan` (all smoothed). Never stolen.
  result = s.spawn(freq, 1, Patch(wave: wave, env: env, vol: vol, pan: pan), 0, 0, merge = false)
  if result.int >= 0: s.voices[result.int and 0xFFFF].hold = high(int)

proc voiceOf(s: Synth, id: VoiceId): ptr Voice =
  if id.int < 0: return nil
  let i = id.int and 0xFFFF
  if i < s.voices.len and s.voices[i].alive and s.voices[i].gen == id.int shr 16: addr s.voices[i] else: nil

proc setFreq*(s: Synth, id: VoiceId, freq: float32, glideFrames = 1) =
  ## Retunes a sustained voice, sliding over `glideFrames` frames (no effect on Pluck).
  let v = s.voiceOf(id)
  if v == nil or freq <= 0: return
  v.f1 = freq
  v.glideLeft = max(1, glideFrames * SampleRate div s.fps)
  v.fmul = pow(freq / v.f, 1 / float32(v.glideLeft))

proc setVolume*(s: Synth, id: VoiceId, vol: float32) =
  ## Changes a sustained voice's volume.
  let v = s.voiceOf(id)
  if v != nil: v.volTarget = vol

proc setPan*(s: Synth, id: VoiceId, pan: float) =
  ## Moves a sustained voice in the stereo field.
  let v = s.voiceOf(id)
  if v != nil: (v.glTarget, v.grTarget) = pan(pan)

proc stop*(s: Synth, id: VoiceId) =
  ## Releases a sustained voice.
  let v = s.voiceOf(id)
  if v != nil and v.hold == high(int): v.hold = v.pos

proc silence*(s: Synth, fade = 0.01) =
  ## Releases every voice over `fade` seconds.
  for v in s.voices.mitems:
    if v.alive:
      v.hold = min(v.hold, v.pos)
      v.env.release = min(v.env.release, fade)

proc busy*(s: Synth): bool =
  ## Whether anything is still sounding.
  for v in s.voices:
    if v.alive: return true

# ---------------------------------------------------------------------------
# Drums (synthesized), usable as sound effects too

proc drum(s: Synth, kind: Drum, vol: float32, pan: float32, delay: int, bus = 0) =
  template hit(f, d: float32, w: Waveform, e: Env, amp: float32, glide = 0'f32) =
    discard s.spawn(f, d, Patch(wave: w, env: e, vol: amp, pan: pan), delay, glide, false, bus)
  case kind
  of Kick:   # a sine dropping from 160 to 50 Hz, plus a click for the attack
    hit(160, 0.07, Sine, Env(attack: 0.001, decay: 0.3, sustain: 0, release: 0.22), vol * 1.6, 50)
    hit(5000, 0.004, Noise, Env(attack: 0.0005, decay: 0.004, sustain: 0, release: 0.003), vol * 0.5)
  of Snare:  # noise burst over a short falling tone
    hit(6500, 0.03, Noise, Env(attack: 0.0005, decay: 0.16, sustain: 0, release: 0.12), vol * 0.9)
    hit(200, 0.05, Triangle, Env(attack: 0.001, decay: 0.08, sustain: 0, release: 0.05), vol * 0.7, 150)
  of Hat:
    hit(16000, 0.01, Noise, Env(attack: 0.0005, decay: 0.04, sustain: 0, release: 0.02), vol * 0.45)
  of OpenHat:
    hit(14000, 0.1, Noise, Env(attack: 0.001, decay: 0.3, sustain: 0, release: 0.12), vol * 0.35)

proc kick*(s: Synth, vol = 0.5, pan = 0.0, at = 0.0) =
  ## Kick drum.
  s.drum(Drum.Kick, vol, pan, s.delayOf(at))
proc snare*(s: Synth, vol = 0.5, pan = 0.0, at = 0.0) =
  ## Snare drum.
  s.drum(Drum.Snare, vol, pan, s.delayOf(at))
proc hat*(s: Synth, vol = 0.5, pan = 0.0, at = 0.0, open = false) =
  ## Hi-hat, closed or `open`.
  s.drum(if open: Drum.OpenHat else: Drum.Hat, vol, pan, s.delayOf(at))

proc thock*(s: Synth, vol = 0.25, pan = 0.0, at = 0.0, pitch = 1.0) =
  ## A mechanical keyboard key bottoming out: a short low thump from the case,
  ## a muffled knock and a faint tick of the cap. Unpitched, so any number of
  ## steps can use it under music. `pitch` < 1 for big keys (0.65: space bar –
  ## a step that finishes something), > 1 for small ones; successive presses
  ## vary a little, like real keys. At most two per frame sound – a burst of
  ## steps reads as fast typing instead of piling up.
  if s.thockFrame != s.frameNo: (s.thockFrame = s.frameNo; s.thocks = 0)
  if s.thocks >= 2: return
  inc s.thocks
  let d = s.delayOf(at)
  let jitter = float32((uint32(s.gen + 1) * 2654435761'u32) shr 24) / 255 - 0.5
  let p = pitch.float32 * (1 + 0.08 * jitter)
  let pn = pan.float32
  template hit(f, dur: float32, w: Waveform, e: Env, amp: float32, glide = 0'f32) =
    discard s.spawn(f, dur, Patch(wave: w, env: e, vol: amp, pan: pn), d, glide, false)
  hit(210 * p, 0.012, Sine, Env(attack: 0.001, decay: 0.045 / p, sustain: 0, release: 0.035), vol * 1.2, 120 * p)
  hit(520 * p, 0.006, Triangle, Env(attack: 0.0005, decay: 0.018, sustain: 0, release: 0.012), vol * 0.35)
  hit(1400 * p, 0.006, Noise, Env(attack: 0.0005, decay: 0.022, sustain: 0, release: 0.015), vol * 0.8)
  hit(6000, 0.002, Noise, Env(attack: 0.0003, decay: 0.005, sustain: 0, release: 0.003), vol * 0.18)

# ---------------------------------------------------------------------------
# Music: tracks of timed notes, buses with a ping-pong delay

proc addBus*(s: Synth, delay: float, feedback: float32, wet = 0.35'f32): int =
  ## A bus with a ping-pong delay of `delay` seconds per side; returns its id
  ## for `addTrack`.
  let n = max(1, int(delay * SampleRate))
  s.buses.add Bus(dl: newSeq[float32](n), dr: newSeq[float32](n), feedback: clamp(feedback, 0, 0.95), wet: wet)
  s.buses.len

proc addTrack*(s: Synth, events: seq[TrackEvent], length: int, loop = true, vol = 1.0, bus = 0): int =
  ## Schedules `events` (sorted by `at`) to start with the next rendered frame,
  ## repeating every `length` samples when `loop` is set. Returns the track id.
  ## Tracks added in the same frame stay in sync.
  s.tracks.add Track(events: events, length: length, loop: loop and length > 0, vol: vol, bus: bus,
                     start: s.clock, active: events.len > 0)
  s.tracks.high

proc stopTrack*(s: Synth, id: int) =
  ## Stops scheduling a track (notes already playing ring out).
  if id in 0 ..< s.tracks.len: s.tracks[id].active = false

proc stopMusic*(s: Synth) =
  ## Stops all tracks (notes already playing ring out).
  for t in s.tracks.mitems: t.active = false

proc playing*(s: Synth): bool =
  ## Whether any track is still scheduling notes.
  for t in s.tracks:
    if t.active: return true

proc schedule(s: Synth, n: int) =
  ## Starts the track events falling into the next `n` samples.
  for t in s.tracks.mitems:
    while t.active:
      if t.idx >= t.events.len:
        if t.loop: (t.start += t.length; t.idx = 0)
        else: (t.active = false; break)
      let e = t.events[t.idx]
      let at = t.start + e.at
      if at >= s.clock + n: break
      let delay = max(0, at - s.clock)
      let vol = e.patch.vol * t.vol * s.musicVolume
      if e.hit:
        s.drum(e.drum, vol, e.patch.pan, delay, t.bus)
      else:
        var p = e.patch
        p.vol = vol
        discard s.spawn(e.freq, e.dur, p, delay, 0, false, t.bus)
      inc t.idx

# 2025 sampler compatibility ---------------------------------------------------

proc clicks*(s: Synth, pos, amt: int) =
  ## `make_noise` from 2025: |amt| short blips spread over the frame, pitch from
  ## pos (0..100), stepping up (amt > 0) or down (amt < 0).
  let n = abs(amt)
  let dir = if amt < 0: -1 else: 1
  for k in 0 ..< n:
    let f = 340'f32 + float32(floorMod(pos + k * dir + 100, 100)) * 50
    s.tone(f, 100 / SampleRate, 0.5, Sine, 0, Env(attack: 0, decay: 0, sustain: 1, release: 0.0005), k / n)

proc beep*(s: Synth, freq, vol, dur: float32) =
  ## `make_beep` from 2025: a sine fading out over `dur` (linearly here).
  s.tone(freq, 0.0, vol, Sine, 0, Env(attack: 0, decay: 0, sustain: 1, release: dur))

# ---------------------------------------------------------------------------
# Rendering

proc renderFrame*(s: Synth): lent seq[int16] =
  ## Mixes the next frame's samples into `s.pcm` (interleaved stereo int16).
  ## Sample counts are exact per frame number, so fps not dividing 48000 can't drift.
  let n = (s.frameNo + 1) * SampleRate div s.fps - s.frameNo * SampleRate div s.fps
  inc s.frameNo
  s.schedule(n)
  s.clock += n
  s.mix.setLen(n * 2)
  for x in s.mix.mitems: x = 0
  for b in s.buses.mitems:
    b.buf.setLen(n * 2)
    for x in b.buf.mitems: x = 0
  for v in s.voices.mitems:
    if not v.alive: continue
    let dst = if v.bus == 0: addr s.mix else: addr s.buses[v.bus - 1].buf
    var i = 0
    if v.delay > 0:
      i = min(v.delay, n)
      v.delay -= i
    while i < n:
      v.vol += (v.volTarget - v.vol) * 0.003   # ~7ms smoothing for setVolume/setPan
      v.gl += (v.glTarget - v.gl) * 0.003
      v.gr += (v.grTarget - v.gr) * 0.003
      let lvl = if v.chip == Chip.Modern: v.level(v.pos) else: v.chipLevel()
      let x = v.sample() * lvl * v.vol
      dst[][2 * i] += x * v.gl
      dst[][2 * i + 1] += x * v.gr
      inc v.pos
      inc i
      if v.finished: (v.alive = false; break)
  # buses: ping-pong delay (mono in, echoes alternate left / right), then into the mix
  for b in s.buses.mitems:
    for i in 0 ..< n:
      let l = b.buf[2 * i]
      let r = b.buf[2 * i + 1]
      let a = b.dl[b.pos]
      let c = b.dr[b.pos]
      b.dl[b.pos] = (l + r) * 0.5 + c * b.feedback
      b.dr[b.pos] = a
      b.pos = (b.pos + 1) mod b.dl.len
      s.mix[2 * i] += l + a * b.wet
      s.mix[2 * i + 1] += r + c * b.wet
  # the chip's output stage
  template ci: untyped = chips[s.chipMode]
  if s.chipMode != Chip.Modern:
    for i in 0 ..< n:
      for c in 0 .. 1:
        var x = s.mix[2 * i + c]
        for stage in 0 .. 1:
          if ci.highPass[stage] > 0: x = s.hp[stage][c].run(x)
        if s.lpk > 0:
          s.lpy[c] += s.lpk * (x - s.lpy[c])
          x = s.lpy[c]
        if ci.led > 0: x = s.led[c].run(x)
        s.mix[2 * i + c] = x
  # drop finished voices beyond the cap (the fading-out copies of stolen ones)
  while s.voices.len > s.maxVoices and not s.voices[^1].alive: s.voices.setLen(s.voices.len - 1)
  s.startedThisFrame.setLen(0)
  # Limiter: the detector sees the input 1ms before it's output, holds peaks
  # for 20ms and releases over ~100ms, aiming at a ceiling below the soft knee.
  const ceiling = 0.89'f32
  const lookahead = 48
  let release = float32(exp(-1.0 / (0.1 * SampleRate)))
  s.pcm.setLen(n * 2)
  for i in 0 ..< n:
    let l = s.mix[2 * i] * s.master
    let r = s.mix[2 * i + 1] * s.master
    let p = max(abs(l), abs(r))
    if p >= s.peak: (s.peak = p; s.peakHold = 960)
    elif s.peakHold > 0: dec s.peakHold
    else: s.peak = max(p, s.peak * release + (1 - release) * p)
    let target = ceiling / max(ceiling, s.peak)
    s.gain += (target - s.gain) * (if target < s.gain: 1 / lookahead else: 0.0005)
    let j = s.delayPos
    let dl = s.delayLine[j]
    let dr = s.delayLine[j + 1]
    s.delayLine[j] = l
    s.delayLine[j + 1] = r
    s.delayPos = (j + 2) mod s.delayLine.len
    for c, x in [dl * s.gain, dr * s.gain]:
      let a = abs(x)
      let y = if a < 0.9: a else: 0.9 + 0.1 * tanh((a - 0.9) / 0.1)
      s.pcm[2 * i + c] = int16(clamp(copySign(y, x) * 32767, -32767, 32767))
  s.pcm

# ---------------------------------------------------------------------------
# Live playback, from the main thread

const liveChunk = 2048  # frames per stream sub-buffer (~43ms)

proc startLive*(s: Synth) =
  ## Opens the audio device for live playback (the viewer does this).
  initAudioDevice()
  if not isAudioDeviceReady():
    traceLog(Warning, "audio device unavailable, live sound disabled")
    return
  setAudioStreamBufferSizeDefault(liveChunk)  # must precede loadAudioStream
  s.live.stream = new AudioStream
  s.live.stream[] = loadAudioStream(SampleRate, 16, 2)
  s.live.buf = newSeq[int16](liveChunk * 2)
  playAudioStream(s.live.stream[])
  s.live.ok = true

proc submit(s: Synth, render: bool) =
  while isAudioStreamProcessed(s.live.stream[]):
    if render:
      while s.live.fifo.len < liveChunk * 2:
        for x in s.renderFrame(): s.live.fifo.addLast x
    for i in 0 ..< liveChunk * 2:
      s.live.buf[i] = if s.live.fifo.len > 0: s.live.fifo.popFirst else: 0
    updateAudioStreamRaw(s.live.stream[], s.live.buf[0].addr, liveChunk)

proc pumpLive*(s: Synth) =
  ## Call every tick while playing live: renders frames as the device needs
  ## them, so playback never runs dry or piles up whatever the frame rate.
  if s.live.ok: s.submit(render = true)

proc queueLive*(s: Synth, pcm: openArray[int16]) =
  ## Plays frames rendered elsewhere (e.g. for a recording) as they come.
  if not s.live.ok: return
  for x in pcm: s.live.fifo.addLast x
  while s.live.fifo.len > liveChunk * 2 * 3: s.live.fifo.popFirst
  s.submit(render = false)

proc clearLive*(s: Synth) =
  ## Drops queued samples (after pausing, speed changes, restarts).
  s.live.fifo.clear()

proc closeLive*(s: Synth) =
  ## Closes the live stream and the audio device.
  if s.live.ok:
    s.live.ok = false
    s.live.stream = nil  # unloads the stream; must happen before closeAudioDevice
    closeAudioDevice()
