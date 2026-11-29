## Minimal adventofcode.com client: downloads inputs, fetches puzzle pages and
## scrapes sample inputs / expected answers out of them.
##
## The session cookie is read from $AOC_COOKIE or a `.cookie` file (either the
## bare token or `session=<token>`). HTTP goes through `curl`, so there is no
## OpenSSL dependency; the cookie is passed on stdin so it never shows up in `ps`.

import std/[os, osproc, strutils, streams, times, algorithm]

const userAgent* = "github.com/p88h/aoc2026 nim tooling"

proc cookie*(): string =
  var raw = getEnv("AOC_COOKIE")
  if raw.len == 0 and fileExists(".cookie"): raw = readFile(".cookie")
  raw = raw.strip()
  if raw.startsWith("session="): raw = raw[8..^1]
  raw

proc unlockTime*(year, day: int): Time =
  ## Puzzles unlock at midnight US Eastern (UTC-5) on December `day`.
  dateTime(year, mDec, day, 5, 0, 0, zone = utc()).toTime

proc isUnlocked*(year, day: int): bool = day in 1..25 and getTime() >= unlockTime(year, day)

proc waitForUnlock*(year, day: int) =
  ## Sleeps (with a countdown) until the puzzle unlocks, plus a small grace delay.
  let target = unlockTime(year, day) + initDuration(seconds = 2)
  while getTime() < target:
    let left = (target - getTime()).inSeconds
    stdout.write "\rDay " & $day & " unlocks in " & $(left div 3600) & "h " & align($((left div 60) mod 60), 2, '0') &
      "m " & align($(left mod 60), 2, '0') & "s   "
    stdout.flushFile
    sleep(min(1000, max(50, int(left * 1000))))
  stdout.write "\r" & repeat(' ', 40) & "\r"

proc httpGet*(url: string): tuple[ok: bool, body: string] =
  ## GET `url` with the session cookie. Returns ok=false on HTTP errors.
  let c = cookie()
  let args = @["-sS", "-f", "-L", "--connect-timeout", "10", "--max-time", "60", "--retry", "4",
               "--retry-delay", "2", "-A", userAgent, "-H", "@-", url]
  let p = try: startProcess("curl", args = args, options = {poUsePath})
          except OSError: (stderr.writeLine "curl not found"; return (false, ""))
  if c.len > 0: p.inputStream.write("Cookie: session=" & c & "\n")
  p.inputStream.close()
  let body = p.outputStream.readAll()
  let err = p.errorStream.readAll()
  let code = p.waitForExit()
  p.close()
  if code != 0:
    stderr.writeLine "GET " & url & " failed (curl exit " & $code & "): " & err.strip()
    return (false, "")
  (true, body)

proc fetchInput*(year, day: int, path: string): bool =
  ## Downloads the puzzle input into `path`. Refuses to hit the server before the
  ## puzzle unlocks or without a cookie.
  if day notin 1..25: return false
  if cookie().len == 0:
    stderr.writeLine "No session cookie: set AOC_COOKIE or create .cookie to download " & path
    return false
  if not isUnlocked(year, day):
    stderr.writeLine "Day " & $day & " is not unlocked yet"
    return false
  stderr.writeLine "Downloading " & path
  let (ok, body) = httpGet("https://adventofcode.com/" & $year & "/day/" & $day & "/input")
  if not ok or body.len == 0: return false
  createDir(path.parentDir)
  writeFile(path, body)
  true

# ---------------------------------------------------------------------------
# Puzzle page scraping. AoC markup is very regular, so plain string scanning is
# enough: articles are <article class="day-desc">, samples are <pre><code>,
# highlighted results are <code><em>..</em></code>.

proc unescapeHtml*(s: string): string =
  s.multiReplace(("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " "),
                 ("&amp;", "&"))

proc stripTags*(s: string): string =
  var inTag = false
  for c in s:
    if c == '<': inTag = true
    elif c == '>': inTag = false
    elif not inTag: result.add c

iterator spans(s, a, b: string): (int, int) =
  ## (start of `a`, start of `b`) for each non-overlapping a...b span.
  var i = 0
  while true:
    let start = s.find(a, i)
    if start < 0: break
    let stop = s.find(b, start + a.len)
    if stop < 0: break
    yield (start, stop)
    i = stop + b.len

iterator between(s, a, b: string): string =
  var i = 0
  while true:
    let start = s.find(a, i)
    if start < 0: break
    let stop = s.find(b, start + a.len)
    if stop < 0: break
    yield s[start + a.len ..< stop]
    i = stop + b.len

proc articles*(html: string): seq[string] =
  ## Puzzle description articles: [part one] or [part one, part two].
  for a in html.between("<article class=\"day-desc\">", "</article>"): result.add a

type Sample* = tuple[text, leadIn: string]

proc withoutPre(s: string): string =
  ## `s` with <pre>...</pre> blocks removed (highlighted cells in samples aren't answers).
  var i = 0
  while true:
    let a = s.find("<pre>", i)
    if a < 0: break
    result.add s[i ..< a]
    let b = s.find("</pre>", a)
    if b < 0: return
    i = b + 6
  result.add s[i .. ^1]

proc samples*(article: string): seq[Sample] =
  ## The <pre><code> blocks of an article as plain text, with the sentence
  ## that introduces each. Blocks introduced by "...For example...:" come
  ## first – puzzles often show a diagram before the actual example input.
  var preferred, rest: seq[Sample]
  for (a, b) in article.spans("<pre><code>", "</code></pre>"):
    let p = article.rfind("<p>", last = a)
    let lead = (if p >= 0: article[p ..< a] else: "").stripTags.unescapeHtml.strip
    let text = article[a + 11 ..< b].stripTags.unescapeHtml
    let last = lead[max(0, lead.rfind(". ")) .. ^1].toLowerAscii
    if lead.endsWith(":") and "example" in last: preferred.add (text, lead)
    else: rest.add (text, lead)
  preferred & rest

proc emphasized*(article: string): seq[string] =
  ## Text of all <code><em>X</em></code> / <em><code>X</code></em> spans outside
  ## samples, in page order. The expected sample answer is almost always the
  ## last one. Spans with markup inside (`<em><code>-40</code> degrees</em>`)
  ## are skipped.
  let s = article.withoutPre
  var found: seq[(int, string)]
  for (open, close) in [("<code><em>", "</em></code>"), ("<em><code>", "</code></em>")]:
    var i = 0
    while true:
      let a = s.find(open, i)
      if a < 0: break
      let b = s.find(close, a + open.len)
      if b >= 0 and s.find('<', a + open.len) == b:
        found.add (a, s[a + open.len ..< b].unescapeHtml)
        i = b + close.len
      else:
        i = a + open.len
  found.sort()
  for (_, t) in found: result.add t

proc solvedAnswers*(html: string): seq[string] =
  ## Answers already accepted for this account ("Your puzzle answer was X").
  for a in html.between("Your puzzle answer was <code>", "</code>"): result.add a.unescapeHtml

proc fetchPuzzle*(year, day: int): tuple[ok: bool, html: string] =
  let (ok, body) = httpGet("https://adventofcode.com/" & $year & "/day/" & $day)
  (ok, body)
