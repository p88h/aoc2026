## Flavours of classic sound chips for the synth (`v.audio.chip = Chip.NES`).
##
## Not register-level emulation – the handful of things that make each chip
## sound like itself, applied to the synth's voices:
##
## * pitch snapped to what the chip's clock dividers can produce (POKEY's
##   out-of-tune high notes, the slight detune everywhere else)
## * the chip's waveforms: pulses with fixed duty steps, 4-bit stepped
##   triangles and wave tables, the YM's "buzzer" envelope tones, POKEY's
##   polynomial distortion, Paula's 8-bit sample loops played without
##   interpolation; noise from an LFSR
## * volume in coarse steps (16, logarithmic on the YM), updated at the rate the
##   hardware envelope or a music driver would
## * the output filtering (NES high-passes, Amiga's RC filter and LED filter)
##
## The synth's waveform names map onto what each chip has, e.g. on the NES
## `Saw` becomes a 25% pulse and `Sine` the stepped triangle.
##
## The profiles are tweakable: change `chips[Chip.Paula].led = 3300` (LED filter
## on), `chips[Chip.NES].highPass = [0'f32, 0]` etc., then (re)assign
## `v.audio.chip` – the output filters are set up then.

import std/math

type
  Chip* {.pure.} = enum
    Modern    ## the plain synth
    NES       ## Ricoh 2A03: pulses 12.5/25/50/75%, 4-bit triangle, LFSR noise
    GameBoy   ## GB APU: pulses, 32-step 4-bit wave channel, LFSR noise
    SID       ## MOS 6581: saw, triangle, PWM pulse, noise, gritty output
    YM2149    ## Atari ST / AY: squares, buzzer envelope tones, log volume
    Pokey     ## Atari 8-bit: 8-bit dividers (detuned highs), poly distortion
    Paula     ## Amiga: 8-bit sample loops, no interpolation, LED filter

  ChipInfo* = object
    name*: string
    volSteps*: int        ## envelope levels (0 = continuous)
    logVolume*: bool      ## levels 3 dB apart instead of linear
    envRate*: float32     ## Hz at which the volume level is updated (0 = every sample)
    noiseBits*: int       ## LFSR length
    highPass*: array[2, float32]  ## output high-pass cutoffs (0 = none)
    lowPass*: float32     ## output one-pole low-pass (0 = none)
    led*: float32         ## 2-pole low-pass (Amiga LED filter), 0 = off
    width*: float32       ## stereo width: 1 = as panned, Paula pans hard

var chips*: array[Chip, ChipInfo] = [
  ChipInfo(name: "modern synth", width: 1),
  ChipInfo(name: "NES · Ricoh 2A03", volSteps: 16, envRate: 240, noiseBits: 15, highPass: [90'f32, 440],
           lowPass: 14000, width: 1),
  ChipInfo(name: "Game Boy · DMG APU", volSteps: 16, envRate: 64, noiseBits: 15, highPass: [30'f32, 0],
           width: 1),
  ChipInfo(name: "C64 · MOS 6581 SID", volSteps: 256, noiseBits: 23, highPass: [20'f32, 0], lowPass: 12000,
           width: 1),
  ChipInfo(name: "Atari ST · YM2149", volSteps: 16, logVolume: true, envRate: 50, noiseBits: 17,
           highPass: [20'f32, 0], width: 1),
  ChipInfo(name: "Atari 800 · POKEY", volSteps: 16, envRate: 60, noiseBits: 17, highPass: [20'f32, 0], width: 1),
  ChipInfo(name: "Amiga · Paula", volSteps: 64, envRate: 50, noiseBits: 0, lowPass: 4900, led: 0,
           width: 0.85)]  # led: 3300 for the A500 with its power LED lit (muffled)

proc info*(c: Chip): ChipInfo =
  ## The (tweakable) profile of `c` from `chips`.
  chips[c]

func snap(f, clock, k: float, lo, hi: int, offset = 0.0): float32 =
  ## f = clock / (k * (period + offset)) with an integer period in lo..hi.
  let p = clamp(round(clock / (k * f) - offset), lo.float, hi.float)
  float32(clock / (k * (p + offset)))

func paulaSteps*(f: float32): int =
  ## Sample loop length for a note on Paula: 32 samples, shorter for high notes
  ## (the DMA can't fetch faster than period 124), as trackers did.
  result = 32
  while result > 4 and f * result.float32 > 3546895 / 124: result = result div 2

func chipFreq*(c: Chip, f: float32, stepped: bool): float32 =
  ## The nearest frequency the chip can play; `stepped` for table/triangle
  ## voices whose period covers 32 steps.
  if f <= 0: return f
  let f = f.float
  case c
  of Chip.Modern: f.float32
  of Chip.NES: snap(f, 1789773, (if stepped: 32 else: 16), 8, 2047, 1)
  of Chip.GameBoy: snap(f, (if stepped: 65536 else: 131072), 1, 1, 2048)  # f = clock / (2048 - x)
  of Chip.SID:
    const res = 985248 / 16777216  # 16-bit frequency register on a PAL clock
    float32(clamp(round(f / res), 1, 65535) * res)
  of Chip.YM2149: snap(f, 2000000, 16, 1, 4095)
  of Chip.Pokey:
    # 8-bit channels from the 64 kHz clock; joined 16-bit ones below their range
    if f >= 63921 / 512: snap(f, 63921, 2, 0, 255, 1) else: snap(f, 1789790, 2, 0, 65535, 7)
  of Chip.Paula: snap(f, 3546895, paulaSteps(f).float, 124, 65535)

proc quantizeLevel*(c: Chip, level: float32): float32 =
  ## Envelope level (0..1) in the chip's volume steps.
  template ci: untyped = chips[c]  # no copy: this runs per sample on some chips
  if ci.volSteps == 0 or level <= 0: return level
  if ci.logVolume:
    let i = round(float(ci.volSteps - 1) + 2 * log2(level.float))
    if i <= 0: 0'f32 else: float32(pow(2.0, (i - float(ci.volSteps - 1)) / 2))
  else:
    float32(round(level * float32(ci.volSteps - 1)) / float32(ci.volSteps - 1))

func quantize*(x: float32, bits: int): float32 =
  ## A -1..1 sample in `bits` of resolution.
  let levels = float32((1 shl bits) - 1)
  round((x + 1) / 2 * levels) / levels * 2 - 1

func stepStart*(phase: float32, steps: int): float32 =
  ## `phase` (0..1) snapped down to one of `steps` levels.
  floor(phase * steps.float32) / steps.float32

func lfsrNext*(r: var uint32, bits: int, short = false) =
  ## One clock of a Fibonacci LFSR of `bits` (taps 0 and 1, NES/GB style; the
  ## short mode feeds back from bit 6 for metallic, periodic noise).
  let tap = if short: 6 else: 1
  let fb = (r xor (r shr tap)) and 1
  r = (r shr 1) or (fb shl (bits - 1))
  if r == 0: r = 1

type
  OnePole* = object
    a, x1, y1: float32
  Biquad* = object
    b0, b1, b2, a1, a2: float32
    x1, x2, y1, y2: float32

func highPass*(fc: float32): OnePole =
  ## One-pole high-pass at `fc` Hz.
  let rc = 1 / (2 * PI * fc)
  OnePole(a: rc / (rc + 1 / 48000))

proc run*(f: var OnePole, x: float32): float32 {.inline.} =
  ## Filters one sample.
  result = f.a * (f.y1 + x - f.x1)
  f.x1 = x
  f.y1 = result

func lowPass2*(fc: float32, q = 0.7071'f32): Biquad =
  ## RBJ low-pass.
  let w = 2 * PI * fc / 48000
  let alpha = sin(w) / (2 * q)
  let a0 = 1 + alpha
  Biquad(b0: (1 - cos(w)) / 2 / a0, b1: (1 - cos(w)) / a0, b2: (1 - cos(w)) / 2 / a0,
         a1: -2 * cos(w) / a0, a2: (1 - alpha) / a0)

proc run*(f: var Biquad, x: float32): float32 {.inline.} =
  ## Filters one sample.
  result = f.b0 * x + f.b1 * f.x1 + f.b2 * f.x2 - f.a1 * f.y1 - f.a2 * f.y2
  f.x2 = f.x1; f.x1 = x
  f.y2 = f.y1; f.y1 = result
