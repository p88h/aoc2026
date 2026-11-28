import raylib

initWindow(800, 600, "AoC Raylib Test")
setTargetFPS(60)

while not windowShouldClose():
  beginDrawing()
  clearBackground(RayWhite)
  drawText("Ready for Advent of Code!", 220, 280, 24, DarkGray)
  endDrawing()

closeWindow()
