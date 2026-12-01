## Video recording through ffmpeg, with an optional frame-locked audio track.
##
## Frames are raw RGBA bottom-up rows (straight from GL, ffmpeg flips them);
## audio is appended to a WAV as the synth produces it, exactly one video
## frame's worth at a time, so the two can't drift. Both are muxed at the end.
## A run that ends with an error is kept as `<name>.partial.mp4` rather than
## replacing a previous good recording.

import std/[os, strutils]
from audio import SampleRate

proc popen(cmd, mode: cstring): File {.importc, header: "<stdio.h>".}
proc pclose(f: File): cint {.importc, header: "<stdio.h>".}

type Recorder* = object
  path*: string              ## final output, e.g. out/day05.mp4
  fps: int32
  frames*: int
  pipe: File
  videoPath, wavPath, logPath: string
  wav: File
  wavFrames: int             ## stereo sample frames written
  running*: bool
  failed*: bool              ## ffmpeg missing or died, or muxing failed

proc startRecorder*(path: string, width, height, fps: int32, crf = 18, preset = "slow",
                    padColor = "0x0f0f23"): Recorder =
  ## Starts ffmpeg; check `running` – it's false when ffmpeg isn't available.
  result = Recorder(path: path, fps: fps)
  if findExe("ffmpeg").len == 0:
    stderr.writeLine "ffmpeg not found on PATH, not recording"
    result.failed = true
    return
  createDir(path.parentDir)
  let base = path.changeFileExt("")
  result.videoPath = base & ".video.mp4"
  result.wavPath = base & ".wav"
  result.logPath = base & ".ffmpeg.log"
  # yuv420p needs even dimensions: pad odd ones by a pixel
  let cmd = "ffmpeg -y -nostdin -hide_banner -loglevel error -f rawvideo -pix_fmt rgba -s " & $width & "x" &
    $height & " -r " & $fps & " -i - -vf 'vflip,pad=ceil(iw/2)*2:ceil(ih/2)*2:color=" & padColor & "' -c:v libx264 -preset " & preset &
    " -crf " & $crf & " -pix_fmt yuv420p -movflags +faststart " & quoteShell(result.videoPath) &
    " 2> " & quoteShell(result.logPath)
  let p = popen(cmd.cstring, "w")
  if p == nil:
    stderr.writeLine "could not start ffmpeg, not recording"
    result.failed = true
    return
  result.pipe = p
  result.running = true
  stderr.writeLine "Recording to " & path

proc cleanup(r: var Recorder) =
  if r.wav != nil:
    r.wav.close()
    r.wav = nil
  removeFile(r.wavPath)

proc exitStatus(code: cint): int = int(code) shr 8  # pclose returns a wait() status

proc abort(r: var Recorder, why: string) =
  stderr.writeLine why & " (see " & r.logPath & "), recording stopped"
  discard pclose(r.pipe)
  r.running = false
  r.failed = true
  r.cleanup()
  if fileExists(r.videoPath): moveFile(r.videoPath, r.path.changeFileExt("partial.mp4"))

proc addFrame*(r: var Recorder, rgba: openArray[byte]) =
  ## Sends one RGBA frame to ffmpeg (aborts the recording if it stops accepting).
  if not r.running: return
  try:
    if writeBuffer(r.pipe, rgba[0].unsafeAddr, rgba.len) != rgba.len:
      r.abort("ffmpeg stopped accepting frames")
      return
  except IOError:
    r.abort("ffmpeg stopped accepting frames")
    return
  inc r.frames

proc writeWavHeader(f: File, frames: int) =
  proc u32(f: File, v: int) = (var x = uint32(v); discard f.writeBuffer(x.addr, 4))
  proc u16(f: File, v: int) = (var x = uint16(v); discard f.writeBuffer(x.addr, 2))
  let bytes = frames * 4
  f.write "RIFF"; f.u32(36 + bytes); f.write "WAVE"
  f.write "fmt "; f.u32(16); f.u16(1); f.u16(2); f.u32(SampleRate); f.u32(SampleRate * 4); f.u16(4); f.u16(16)
  f.write "data"; f.u32(bytes)

proc addAudio*(r: var Recorder, stereo: openArray[int16]) =
  ## Interleaved stereo samples belonging to the frame just added (call it for
  ## every frame, silent or not, to keep the tracks aligned).
  if not r.running: return
  if r.wav == nil:
    r.wav = open(r.wavPath, fmWrite)
    writeWavHeader(r.wav, 0)
  if stereo.len > 0:
    discard r.wav.writeBuffer(stereo[0].unsafeAddr, stereo.len * 2)
  r.wavFrames += stereo.len div 2

proc finish*(r: var Recorder, audio = true, complete = true) =
  ## Waits for the encoder and muxes in the audio track (when any was added and
  ## `audio` is set – pass false when nothing ever made a sound). Incomplete runs
  ## (an exception, Ctrl-C) are saved next to the target as `.partial.mp4`.
  if not r.running: return
  r.running = false
  let code = pclose(r.pipe)
  if r.frames == 0:
    r.cleanup()
    removeFile(r.videoPath)
    removeFile(r.logPath)
    return
  if code != 0:
    stderr.writeLine "ffmpeg failed (exit " & $exitStatus(code) & "), see " & r.logPath
    r.failed = true
    r.cleanup()
    return
  let dest = if complete: r.path else: r.path.changeFileExt("partial.mp4")
  if r.wav != nil and audio:
    r.wav.setFilePos(0)
    writeWavHeader(r.wav, r.wavFrames)
    r.wav.close()
    r.wav = nil
    let mux = "ffmpeg -y -nostdin -hide_banner -loglevel error -i " & quoteShell(r.videoPath) & " -i " &
      quoteShell(r.wavPath) & " -c:v copy -c:a aac -b:a 192k -shortest -movflags +faststart " & quoteShell(dest) &
      " 2>> " & quoteShell(r.logPath)
    if execShellCmd(mux) != 0:
      stderr.writeLine "muxing audio failed, see " & r.logPath & "; video kept at " & r.videoPath
      r.failed = true
      return
    removeFile(r.videoPath)
  else:
    moveFile(r.videoPath, dest)
  r.cleanup()
  if getFileSize(r.logPath) == 0: removeFile(r.logPath)
  stderr.writeLine (if complete: "Saved " else: "Incomplete recording saved as ") & dest & " (" & $r.frames &
    " frames, " & formatFloat(r.frames / r.fps, ffDecimal, 1) & "s)"
