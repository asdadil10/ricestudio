"""Render one Workshop terminal drawing from JSON on stdin, inside its project."""
import json
import os
from pathlib import Path
import sys
import tempfile
import unicodedata

from PIL import Image, ImageDraw


def check(condition, reason):
    if not condition:
        raise ValueError(reason)


def render(data, limit):
    if "text" in data:
        return data["text"].rstrip("\n")
    w, h = data["size"]
    check(1 <= w <= limit and 2 <= h <= 52 and h % 2 == 0, f"Use 1–{limit} columns and even height 2–52")
    mask = Image.new("1", (w, h))
    draw = ImageDraw.Draw(mask)
    for op, ink, *coords in data["shapes"]:
        check(ink in (0, 1) and op in ("ellipse", "polygon", "line"), "Use ellipse, polygon or line with ink 0 or 1")
        check(len(coords) % 2 == 0 and all(isinstance(v, int) and 0 <= v < (w if i % 2 == 0 else h)
                                           for i, v in enumerate(coords)), "Use integer points inside the canvas")
        getattr(draw, op)(coords, fill=ink)
    return "\n".join("".join(" ▀▄█"[mask.getpixel((x, y)) + 2 * mask.getpixel((x, y + 1))]
                             for x in range(w)).rstrip() for y in range(0, h, 2)).rstrip("\n")


def deliver(path, value):
    with tempfile.NamedTemporaryFile(dir=".", delete=False) as tmp:
        tmp.write(value.encode("utf-8"))
    try:
        os.link(tmp.name, path)
    finally:
        os.unlink(tmp.name)


def main():
    kind = json.loads(Path("brief.json").read_text())["task"]
    width, name = {"about": (54, "mark.txt"), "screensaver": (80, "saver.txt")}[kind]
    check(not Path("result.json").exists(), "Already delivered")
    text = render(json.load(sys.stdin), width)
    check(text.strip() and len(text) <= 8192 and all(c == "\n" or c.isprintable() for c in text),
          "Use visible text without tabs or controls")
    lines = text.split("\n")
    longest = max(sum(2 if unicodedata.east_asian_width(c) in "WF" else 1
                      for c in line if not unicodedata.combining(c)) for line in lines)
    check(longest <= width and len(lines) <= 26, f"Artwork exceeds {width}×26")
    deliver(name, text + "\n")
    deliver("result.json", json.dumps({kind: name}))
    print(f"Delivered {kind} {longest}×{len(lines)}. Finished.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError) as error:
        sys.exit(str(error))
