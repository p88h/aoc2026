## Shared prelude for all days: `import common` gives you the usual std modules,
## small parsing helpers, a generic 2D grid that the visualisations understand
## as well (grids.nim, vis/core/grid2d.nim) and the algorithm toolbelt
## (algo.nim: graphs, flows, DP, number theory, geometry...).

import std/[strutils, sequtils, tables, sets, algorithm, math, deques, heapqueue, hashes, options, strformat]
export strutils, sequtils, tables, sets, algorithm, math, deques, heapqueue, hashes, options, strformat

import std/os
import aocweb, grids, algo

export grids, algo

const
  year* = 2026
  root* = currentSourcePath().parentDir.parentDir  ## the checkout; inputs/ and resources/ are relative to it

proc useRoot*() =
  ## Makes relative paths (inputs/, resources/, out/) work wherever a binary is started from.
  if dirExists(root): setCurrentDir(root)

# ---------------------------------------------------------------------------
# Input handling

proc inputPath*(day: int): string =
  ## inputs/dayNN.txt; day 0 is the bundled demo whose input lives in resources/.
  if day == 0: "resources/day00.txt" else: "inputs/day" & align($day, 2, '0') & ".txt"

proc readInput*(day: int): string =
  ## Contents of inputs/dayNN.txt, downloading it first if it's missing.
  let path = inputPath(day)
  if not fileExists(path):
    discard fetchInput(year, day, path)
  if not fileExists(path):
    raise newException(IOError, "missing input " & path & (if cookie().len == 0: " (put your session cookie into .cookie)"
                                                         else: " (`nimble fetch " & $day & "` once it's unlocked)"))
  readFile(path)

proc lines*(s: string): seq[string] =
  ## Split into lines, dropping `\r` and a single trailing newline.
  result = s.replace("\r", "").split('\n')
  if result.len > 0 and result[^1].len == 0: result.setLen(result.len - 1)

proc blocks*(s: string): seq[string] =
  ## Paragraphs separated by blank (or whitespace-only) lines, each without
  ## trailing newline.
  var cur: seq[string]
  for l in s.replace("\r", "").split('\n'):
    if l.strip.len == 0:
      if cur.len > 0: result.add cur.join("\n")
      cur.setLen(0)
    else:
      cur.add l
  if cur.len > 0: result.add cur.join("\n")

proc ints*(s: openArray[char], into: var seq[int], signed = true) =
  ## Appends all integers embedded in `s` to `into`. With `signed`, a '-'
  ## right before a number makes it negative unless it follows a digit, so
  ## "x=-3" gives -3 but the range "11-22" gives 11, 22.
  var i = 0
  while i < s.len:
    if s[i] in Digits:
      let neg = signed and i > 0 and s[i-1] == '-' and (i < 2 or s[i-2] notin Digits)
      var n = 0
      while i < s.len and s[i] in Digits:
        n = n * 10 + (ord(s[i]) - ord('0'))
        inc i
      into.add(if neg: -n else: n)
    else:
      inc i

proc ints*(s: openArray[char], signed = true): seq[int] =
  ## All integers embedded in `s` (see the appending overload).
  ints(s, result, signed)

iterator intLines*(s: string, signed = true): seq[int] =
  ## `ints` of each line of `s`, without splitting `s` into strings. Blank
  ## lines yield an empty seq; a final newline doesn't add one.
  var buf: seq[int]
  var i = 0
  while i < s.len:
    var j = s.find('\n', i)
    if j < 0: j = s.len
    buf.setLen(0)
    ints(s.toOpenArray(i, j - 1), buf, signed)
    yield buf
    i = j + 1
