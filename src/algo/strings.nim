## String matching: KMP prefix function and all-occurrences search, the
## Z-function, and periodicity ("is this id a block repeated k times?").
## All work on any `openArray` with `==` (strings, seq[int], ...).

func prefixFunction*[T](s: openArray[T]): seq[int] =
  ## pi[i] = length of the longest proper prefix of s[0..i] that is also its suffix.
  result = newSeq[int](s.len)
  for i in 1 ..< s.len:
    var k = result[i - 1]
    while k > 0 and s[i] != s[k]: k = result[k - 1]
    if s[i] == s[k]: inc k
    result[i] = k

func findAll*[T](text, pattern: openArray[T]): seq[int] =
  ## Start indices of all (overlapping) occurrences of `pattern` in `text` – KMP, O(n + m).
  if pattern.len == 0: return
  let pi = prefixFunction(pattern)
  var k = 0
  for i in 0 ..< text.len:
    while k > 0 and text[i] != pattern[k]: k = pi[k - 1]
    if text[i] == pattern[k]: inc k
    if k == pattern.len:
      result.add i - k + 1
      k = pi[k - 1]

func zFunction*[T](s: openArray[T]): seq[int] =
  ## z[i] = length of the longest common prefix of s and s[i..^1] (z[0] = len).
  result = newSeq[int](s.len)
  if s.len == 0: return
  result[0] = s.len
  var (l, r) = (0, 0)
  for i in 1 ..< s.len:
    if i < r: result[i] = min(r - i, result[i - l])
    while i + result[i] < s.len and s[result[i]] == s[i + result[i]]: inc result[i]
    if i + result[i] > r: (l, r) = (i, i + result[i])

func automaton*(pattern: string): seq[array[char, int32]] =
  ## String-matching automaton (CLRS 32.3): delta[q][c] is the state after
  ## reading c in state q (= length of the longest prefix of pattern that is a
  ## suffix of what was read); state pattern.len means "match". Built in
  ## O(m·256) from the prefix function.
  let pi = prefixFunction(pattern)
  result = newSeq[array[char, int32]](pattern.len + 1)
  for q in 0 .. pattern.len:
    for c in char.low .. char.high:
      if q < pattern.len and pattern[q] == c: result[q][c] = int32(q + 1)
      elif q > 0: result[q][c] = result[pi[q - 1]][c]

func period*[T](s: openArray[T]): int =
  ## Length of the shortest block that s is a whole number of repetitions of
  ## (s.len if none): "123123123" -> 3, "1231" -> 4.
  if s.len == 0: return 0
  let p = s.len - prefixFunction(s)[^1]
  if s.len mod p == 0: p else: s.len

func isRepeated*[T](s: openArray[T], times = 2): bool =
  ## s is some block repeated exactly `times` times ("abab" with 2 → true).
  if s.len mod times != 0 or s.len == 0: return false
  let b = s.len div times
  for i in b ..< s.len:
    if s[i] != s[i - b]: return false
  true

func isRepetition*[T](s: openArray[T]): bool =
  ## s is some block repeated at least twice.
  period(s) < s.len

when isMainModule:
  import std/[unittest, sequtils]
  test "kmp / z":
    check prefixFunction("abacaba") == @[0, 0, 1, 0, 1, 2, 3]
    check findAll("abababa", "aba") == @[0, 2, 4]
    check findAll(@[1, 2, 1, 2, 1], @[2, 1]) == @[1, 3]
    check zFunction("aabxaab") == @[7, 1, 0, 0, 3, 1, 0]
  test "automaton":
    let d = automaton("ababaca")
    var q = 0'i32
    var ends: seq[int]
    for i, c in "bacbababacabcababacaba":
      q = d[q][c]
      if q == 7: ends.add i
    check ends == findAll("bacbababacabcababacaba", "ababaca").mapIt(it + 6)
  test "periods":
    check period("123123123") == 3 and period("1231") == 4 and period("1111") == 1
    check isRepeated("6464", 2) and not isRepeated("64646", 2) and isRepeated("222", 3)
    check isRepetition("824824824") and not isRepetition("1234")
