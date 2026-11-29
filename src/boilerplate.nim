## Day scaffolding (run through nimble, see aoc2026.nimble):
##
##   new N [wait] [paste] [novis] [force]
##       Downloads the input, scrapes the first sample and the expected part 1
##       answer from the puzzle page (asking you to confirm), and generates
##       src/dayNN.nim (with a test) and vis/visNN.nim. `wait` sleeps until the
##       puzzle unlocks; `paste` skips scraping and asks you to paste instead.
##   part2 N [paste]
##       After solving part 1: adds the part 2 test from the updated page and
##       records the accepted part 1 answer.
##   answers [N...|all]
##       Records accepted answers into inputs/dayNN.ans (the runner checks them).
##   fetch N
##       Just downloads the input.

import std/[os, strutils, terminal, sequtils]
import aocweb, common

proc nn(day: int): string = align($day, 2, '0')
proc dayPath(day: int): string = "src/day" & nn(day) & ".nim"
proc visPath(day: int): string = "vis/vis" & nn(day) & ".nim"
proc samplePath(day: int): string = "inputs/day" & nn(day) & ".sample.txt"
proc htmlPath(day: int): string = "inputs/day" & nn(day) & ".html"
proc ansPath(day: int): string = "inputs/day" & nn(day) & ".ans"

let interactive = isatty(stdin)

proc ask(question, default: string): string =
  ## Prompt with a default, accepted with Enter (or at the end of piped input).
  stdout.write question & (if default.len > 0: " [" & default & "]" else: "") & ": "
  stdout.flushFile
  var line: string
  if not stdin.readLine(line):
    if not interactive: echo default
    return default
  if not interactive: echo line
  line = line.strip
  if line.len == 0: default else: line

proc readBlock(): string =
  ## Pasted text until a line containing only END (or EOF).
  var lines: seq[string]
  var line: string
  while stdin.readLine(line):
    if line.strip == "END": break
    if lines.len == 0 and line.strip.len == 0: continue  # sloppy paste: leading blank lines
    lines.add line.strip(leading = false, chars = {'\r'})
  let text = lines.join("\n").strip(leading = false, chars = {'\n'})
  if text.len == 0: "" else: text & "\n"

proc preview(s: string, n = 8): string =
  let ls = s.lines
  result = ls[0 ..< min(n, ls.len)].mapIt("    │ " & it).join("\n")
  if ls.len > n: result.add "\n    │ … (" & $(ls.len - n) & " more lines)"

proc pickSample(candidates: seq[Sample], what: string): string =
  ## Lets the user choose among the <pre><code> blocks (or paste one).
  if candidates.len == 0:
    echo "No sample found on the page for ", what, "; paste it, then a line with END:"
    return readBlock()
  for i, c in candidates:
    let lead = if c.leadIn.len > 70: "…" & c.leadIn[^69 .. ^1] else: c.leadIn
    echo "  [", i + 1, "] ", lead, "\n", preview(c.text)
  let choice = ask("Sample for " & what & " (number, or p to paste)", "1")
  if choice == "p":
    echo "Paste the sample, then a line with END:"
    return readBlock()
  let i = try: parseInt(choice) - 1 except ValueError: 0
  var s = candidates[clamp(i, 0, candidates.high)].text
  if not s.endsWith("\n"): s.add "\n"
  s

proc nimLiteral(s: string): string =
  ## Multi-line string literal for the generated test. Falls back to an escaped
  ## literal when raw text would be fragile (quotes, trailing whitespace that
  ## editors like to trim).
  let fragile = s.lines.anyIt(it.len > 0 and it[^1] in {' ', '\t'})
  if "\"\"\"" notin s and not s.endsWith("\"") and not fragile: "\"\"\"\n" & s & "\"\"\""
  else: "\"" & s.multiReplace(("\\", "\\\\"), ("\"", "\\\""), ("\n", "\\n")) & "\""

proc puzzlePage(day: int): string =
  ## Puzzle page HTML (also cached in inputs/), "" on failure. Part 1 is public,
  ## part 2 and accepted answers need the cookie.
  if not isUnlocked(year, day): return ""
  let (ok, html) = fetchPuzzle(year, day)
  if not ok: return ""
  createDir("inputs")
  writeFile(htmlPath(day), html)
  html

proc recordAnswers(day: int, html: string) =
  let got = solvedAnswers(html)
  if got.len > 0:
    createDir("inputs")
    writeFile(ansPath(day), got.join("\n") & "\n")
    echo "Recorded accepted answers in ", ansPath(day), ": ", got.join(", ")

proc checkLine(part: int, sampleRef, expected: string): string =
  let c = "check $part" & $part & "(parse(" & sampleRef & ")) == " & escape(expected)
  if expected.len > 0: return "    " & c & "\n"
  echo "No expected result given: the part ", part, " test is generated as skip() – fill it in."
  "    skip()  # TODO expected result: " & c & "\n"

proc dayTemplate(day: int, sample, expected: string): string = """## Advent of Code 2026, day """ & $day & """: https://adventofcode.com/2026/day/""" & $day & "\n\n" & """import common

type Data* = object
  lines*: seq[string]

proc parse*(input: string): Data =
  Data(lines: input.lines)

# Export the steps of the algorithm (an iterator or a `step` proc on a state
# object) when they're worth visualising: vis/vis""" & nn(day) & """.nim can then
# replay exactly the code that produced the answer.

proc part1*(d: Data): int =
  0

proc part2*(d: Data): int =
  0

when isMainModule:
  import std/unittest

  const sample1 = """ & nimLiteral(sample) & """


  test "part 1":
""" & checkLine(1, "sample1", expected) & """

  # @part2 – `nimble part2 """ & $day & """` adds the part 2 test here
"""

proc visTemplate(day: int): string = """## Day """ & $day & """ visualisation: `nimble vis """ & $day & """` (add `sample` for the example input)""" & "\n\n" & """import vislib, day""" & nn(day) & """


const window* = WindowCfg(fps: 60, fontSize: 16)

type State = ref object
  data: Data

proc init*(v: Vis): State =
  State(data: parse(v.input))

proc step*(s: State, v: Vis): bool =
  # See vis/vis00.nim for a full example: pace the solution's exported steps
  # with a Pacer/Stepper, draw with grid2d/scene3d, check answers in a hud.
  v.term.writeln("Day """ & $day & """", theme.gold)
  v.term.writeln($s.data.lines.len & " lines of input")
  v.hud(TopRight):
    h.stat("frame", v.frame)
  v.frame >= v.seconds(3)
"""

proc newDay(day: int, flags: seq[string]) =
  if fileExists(dayPath(day)) and "force" notin flags:
    quit dayPath(day) & " already exists (after part 1, use `nimble part2 " & $day & "`; `force` overwrites)"
  if cookie().len == 0:
    echo "Note: no session cookie (.cookie or AOC_COOKIE), the input can't be downloaded."
  var offline = "paste" in flags
  if not isUnlocked(year, day):
    if "wait" in flags or (not offline and interactive and
        ask("Day " & $day & " isn't unlocked yet. Wait for it? (y/n)", "y").toLowerAscii.startsWith("y")):
      waitForUnlock(year, day)
    else:
      echo "Day ", day, " isn't unlocked yet: scaffolding from a pasted sample (`nimble fetch ", day, "` later)."
      offline = true
  let input = inputPath(day)
  if not offline and not fileExists(input) and cookie().len > 0: discard fetchInput(year, day, input)

  var sample, expected: string
  let html = if offline: "" else: puzzlePage(day)
  let arts = html.articles
  if arts.len > 0:
    sample = pickSample(arts[0].samples, "part 1")
    let ems = arts[0].emphasized
    expected = ask("Expected part 1 result for the sample", if ems.len > 0: ems[^1] else: "")
  else:
    if "paste" notin flags: echo "Couldn't load the puzzle page."
    echo "Paste the part 1 sample, then a line with END:"
    sample = readBlock()
    expected = ask("Expected part 1 result", "")

  createDir("inputs")
  writeFile(samplePath(day), sample)
  writeFile(dayPath(day), dayTemplate(day, sample, expected))
  echo "Created ", dayPath(day), " (sample also in ", samplePath(day), ")"
  if "novis" notin flags and not fileExists(visPath(day)):
    writeFile(visPath(day), visTemplate(day))
    echo "Created ", visPath(day)
  if not fileExists(input):
    echo "The input isn't downloaded yet: add your cookie to .cookie and run `nimble fetch ", day, "`."
  echo "\nNext: nimble test ", day, "   nimble day ", day, "   nimble vis ", day, " sample"

proc part2(day: int, flags: seq[string]) =
  if not fileExists(dayPath(day)): quit dayPath(day) & " doesn't exist, run `nimble new " & $day & "` first"
  let src = readFile(dayPath(day))
  const marker = "  # @part2"
  if marker notin src: quit "no `# @part2` marker left in " & dayPath(day) & " (part 2 test already added?)"
  var sample, expected: string
  let html = if "paste" in flags: "" else: puzzlePage(day)
  let arts = html.articles
  if arts.len >= 2:
    recordAnswers(day, html)
    var candidates = arts[1].samples
    let reuse = candidates.len == 0
    if reuse: candidates = arts[0].samples
    echo(if reuse: "Part 2 has no new sample, offering part 1's:" else: "Part 2 samples:")
    sample = pickSample(candidates, "part 2")
    let ems = arts[1].emphasized
    expected = ask("Expected part 2 result for the sample", if ems.len > 0: ems[^1] else: "")
  elif "paste" in flags:
    echo "Paste the part 2 sample, then a line with END (nothing to reuse sample1):"
    sample = readBlock()
    expected = ask("Expected part 2 result", "")
    if sample.len == 0 and expected.len == 0: quit "nothing entered, " & dayPath(day) & " left unchanged"
  else:
    if html.len == 0: quit "couldn't load the puzzle page; retry, or use `nimble part2 " & $day & " paste`"
    if "/auth/login" in html: quit "the page was served logged out: is the cookie missing or expired?"
    quit "part 2 isn't visible yet – is part 1 solved? (or use `paste`)"
  let first = if fileExists(samplePath(day)): readFile(samplePath(day)) else: ""
  let sampleRef = if sample.len == 0 or sample == first: "sample1" else: "sample2"
  var test = ""
  if sampleRef == "sample2":
    test.add "  const sample2 = " & nimLiteral(sample) & "\n\n"
    writeFile(samplePath(day).replace(".sample.", ".sample2."), sample)
  test.add "  test \"part 2\":\n" & checkLine(2, sampleRef, expected)
  let lineEnd = src.find('\n', src.find(marker))
  writeFile(dayPath(day), src[0 ..< src.find(marker)] & test & src[lineEnd + 1 .. ^1])
  echo "Added the part 2 test to ", dayPath(day)

proc main() =
  useRoot()
  let args = commandLineParams()
  if args.len < 1: quit "usage: boilerplate new|part2|answers|fetch N [options]"
  let flags = args[1 .. ^1].filterIt(not it.allCharsInSet(Digits))
  let days = args[1 .. ^1].filterIt(it.len > 0 and it.allCharsInSet(Digits)).mapIt(parseInt(it))
  if days.anyIt(it < 1 or it > 25): quit "day must be within 1..25"
  case args[0]
  of "new":
    if days.len != 1: quit "usage: nimble new N [wait] [paste] [novis] [force]"
    newDay(days[0], flags)
  of "part2":
    if days.len != 1: quit "usage: nimble part2 N [paste]"
    part2(days[0], flags)
  of "answers":
    var todo = days
    if todo.len == 0 or "all" in flags:
      for d in 1 .. 25:
        if fileExists(inputPath(d)): todo.add d
    for i, d in todo.deduplicate:
      if i > 0: sleep(1000)  # be polite
      let html = puzzlePage(d)
      if html.len > 0: recordAnswers(d, html)
  of "fetch":
    if days.len != 1: quit "usage: nimble fetch N"
    if not fetchInput(year, days[0], inputPath(days[0])): quit 1
  else: quit "unknown command " & args[0]

when isMainModule:
  main()
