#!/usr/bin/env python3
import os
import sys


def main(assets_dir, out_path, resolution):
    entries = []
    for root, _, files in os.walk(assets_dir):
        for name in sorted(files):
            full = os.path.join(root, name)
            rel = os.path.relpath(full, assets_dir).replace(os.sep, "/")
            entries.append(rel)
    entries.sort()
    width, height = resolution.split("x")
    lines = [
        "set timeout=0",
        "set default=0",
        "insmod all_video",
        "set gfxmode=%sx%sx32,1024x768x32,800x600x32,auto" % (width, height),
        "set gfxpayload=%sx%sx32,1024x768x32,800x600x32" % (width, height),
        "",
        'menuentry "FOS" {',
        "    multiboot /boot/fos.elf",
        "    module /boot/desktop.bin desktop.bin",
    ]
    for rel in entries:
        lines.append("    module /boot/assets/%s %s" % (rel, rel))
    lines.append("    boot")
    lines.append("}")
    open(out_path, "w", newline="\n").write("\n".join(lines) + "\n")
    print("grub.cfg: %d asset modules" % len(entries))


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit("usage: make_grub_cfg.py assets_dir out.cfg [WxH]")
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else "800x600")
