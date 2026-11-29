# begin Nimble config (version 2)
when withDir(thisDir(), system.fileExists("nimble.paths")):
  include "nimble.paths"
# end Nimble config

switch("path", thisDir() & "/src")
switch("path", thisDir() & "/vis")
switch("path", thisDir() & "/vis/core")
switch("mm", "orc")
if projectName() == "vis":
  switch("include", thisDir() & "/vis/core/rlprelude.nim")
switch("threads", "on")
switch("outdir", thisDir() & "/out")
# per checkout, so copies of the repo don't overwrite each other's C files
switch("nimcache", thisDir() & "/nimcache/" & projectName() &
  (if defined(danger): "_danger" elif defined(release): "_r" else: "_d"))
switch("hint", "Conf:off")
switch("hint", "Link:off")
switch("hint", "SuccessX:off")
