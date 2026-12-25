from pathlib import Path
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
font_path = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "assets/runtime/fonts/NotoSansMono-Regular.ttf"
output = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "boot/fallback_font.c"

font = ImageFont.truetype(str(font_path), 14, layout_engine=ImageFont.Layout.BASIC)
rows = []
for code in range(32, 128):
    image = Image.new("L", (8, 16), 0)
    if code != 127:
        ImageDraw.Draw(image).text((0, 12), chr(code), font=font, fill=255, anchor="ls")
    rows.append([sum((0x80 >> x) for x in range(8) if image.getpixel((x, y)) >= 100) for y in range(16)])

with output.open("w", encoding="ascii") as f:
    f.write("#include <stdint.h>\n\nconst uint8_t fos_fallback_font[96][16] = {\n")
    for glyph in rows:
        f.write("    {" + ",".join(f"0x{v:02x}" for v in glyph) + "},\n")
    f.write("};\n")
    f.write("\nconst uint8_t *fos_fallback_glyph(int c) { return fos_fallback_font[c]; }\n")
print(f"wrote {output}")
