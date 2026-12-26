import shutil
import subprocess
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "runtime"
UNICODES = (
    list(range(0x20, 0x7F))
    + list(range(0xA0, 0x180))
    + [0x2013, 0x2014, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2026, 0x2190, 0x2191, 0x2192, 0x2193, 0x2212, 0x20AC, 0x25CF]
)

ICONS = {
    "terminal": "utilities-terminal",
    "monitor": "utilities-system-monitor",
    "settings": "preferences-system",
    "files": "system-file-manager",
    "about": "help-browser",
    "folder": "folder",
    "image": "image-x-generic",
    "text": "text-x-generic",
    "binary": "application-x-executable",
    "computer": "computer",
    "wallpaper": "preferences-desktop-wallpaper",
    "sym-shutdown": "system-shutdown",
    "sym-reboot": "system-reboot",
    "sym-search": "edit-find",
    "sym-lock": "system-lock-screen",
    "sym-volume": "audio-volume-high",
    "sym-muted": "audio-volume-muted",
    "sym-network": "network-offline",
    "sym-info": "dialog-information",
    "sym-close": "window-close",
}


def build_font(source, weight, target):
    font = TTFont(str(source))
    pinned = instancer.instantiateVariableFont(font, {"wght": weight, "wdth": 100})
    options = subset.Options()
    options.layout_features = []
    options.hinting = False
    options.notdef_outline = True
    options.name_IDs = [1, 2, 3, 4, 6]
    options.drop_tables += ["GPOS", "GSUB", "GDEF", "STAT", "gasp", "DSIG"]
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=UNICODES)
    subsetter.subset(pinned)
    target.parent.mkdir(parents=True, exist_ok=True)
    pinned.save(str(target))


def rasterize(svg, png, size):
    for tool in (["rsvg-convert", "-w", str(size), "-h", str(size), "-o", str(png), str(svg)],
                 ["inkscape", str(svg), "-w", str(size), "-h", str(size), "-o", str(png)]):
        if shutil.which(tool[0]):
            subprocess.run(tool, check=True)
            return True
    return False


def gradient(size, c0, c1, angle_x, angle_y):
    width, height = size
    image = Image.new("RGB", size)
    pixels = []
    norm = abs(angle_x) * width + abs(angle_y) * height
    for y in range(height):
        for x in range(width):
            t = (x * angle_x + y * angle_y) / norm
            t = min(1.0, max(0.0, t))
            pixels.append(tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3)))
    image.putdata(pixels)
    return image


def wallpaper(name, c0, c1, shapes, size=(960, 540)):
    base = gradient(size, c0, c1, 0.6, 1.0).convert("RGBA")
    width, height = size
    for points, color in shapes:
        layer = Image.new("RGBA", size, (0, 0, 0, 0))
        ImageDraw.Draw(layer).polygon([(px * width, py * height) for px, py in points], fill=color)
        layer = layer.filter(ImageFilter.GaussianBlur(1.2))
        base = Image.alpha_composite(base, layer)
    glow = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([width * 0.55, -height * 0.4, width * 1.3, height * 0.6], fill=(255, 255, 255, 38))
    glow = glow.filter(ImageFilter.GaussianBlur(70))
    base = Image.alpha_composite(base, glow).convert("RGB")
    target = OUT / "wallpapers"
    target.mkdir(parents=True, exist_ok=True)
    base.save(target / f"{name}.png", optimize=True)
    base.resize((192, 108), Image.Resampling.LANCZOS).save(target / f"{name}.thumb.png", optimize=True)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    build_font(ROOT / "assets/fonts/NotoSans.ttf", 400, OUT / "fonts/NotoSans-Regular.ttf")
    build_font(ROOT / "assets/fonts/NotoSans.ttf", 700, OUT / "fonts/NotoSans-Bold.ttf")
    build_font(ROOT / "assets/fonts/NotoSansMono.ttf", 400, OUT / "fonts/NotoSansMono-Regular.ttf")

    (OUT / "icons").mkdir(parents=True, exist_ok=True)
    rendered = True
    for name, source in ICONS.items():
        svg = ROOT / "assets/icons/src" / f"{source}.svg"
        if not rasterize(svg, OUT / "icons" / f"{name}.png", 64):
            rendered = False
    (OUT / "cursors").mkdir(parents=True, exist_ok=True)
    if not rasterize(ROOT / "assets/cursors/left_ptr.svg", OUT / "cursors/left_ptr.png", 32):
        rendered = False
    if not rendered:
        print("no SVG rasterizer found (rsvg-convert or inkscape); kept existing PNGs", file=sys.stderr)

    wallpaper("fabric-blue", (29, 153, 243), (10, 22, 40),
              [([(0, 0.55), (0.45, 0), (0.7, 0), (0, 0.9)], (255, 255, 255, 22)),
               ([(0.2, 1), (0.8, 0.2), (1, 0.2), (1, 1)], (0, 20, 60, 70)),
               ([(0.55, 1), (1, 0.45), (1, 1)], (61, 174, 233, 60))])
    wallpaper("aurora", (28, 160, 150), (60, 20, 90),
              [([(0, 1), (0, 0.35), (0.6, 1)], (255, 255, 255, 26)),
               ([(0.35, 0), (1, 0), (1, 0.7)], (10, 10, 50, 80)),
               ([(0.1, 0.1), (0.5, 0.0), (0.2, 0.4)], (120, 255, 220, 40))])
    wallpaper("graphite", (74, 82, 92), (18, 20, 24),
              [([(0, 0.7), (0.5, 0), (0.65, 0), (0, 1)], (255, 255, 255, 14)),
               ([(0.3, 1), (1, 0.3), (1, 1)], (0, 0, 0, 80))])

    for name in sorted(p.name for p in (OUT / "fonts").iterdir()):
        print(name, (OUT / "fonts" / name).stat().st_size)


if __name__ == "__main__":
    main()
