# The widths of the letters (share of the font size) for geometry.lua, from a font close to the game's.
from PIL import ImageFont
f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed.ttf", 100)
chars = [chr(c) for c in range(32, 127)] + list("äöüÄÖÜß×·–…≥≤°%«»")
print("return {")
for c in chars:
    print('["%s"]=%.3f,' % (c.replace("\\", "\\\\").replace('"', '\\"'), f.getlength(c) / 100 * 0.97))
print("}")
