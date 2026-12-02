"""Animation frames for the notch, built from the ten Clawds in make_clawds.py.

Run:  python3 tools/frames.py
Out:  Sources/ClawdNotch/Frames.swift (the pixel grids the app draws) and tools/preview.png (every frame, to eyeball).
"""
import json
import sys
from pathlib import Path

from PIL import Image

AVATARS = Path.home() / "Developer/Saagii21/goatagency/goat academy/caude code avatar/clawds"
sys.path.insert(0, str(AVATARS))
import make_clawds as mc  # noqa: E402
from make_clawds import cells, dots, sparkle  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

# Extra arm poses for the in-between frames.
L, R = mc.LEFT, mc.RIGHT
mc.ARMS["type_l"] = L + [(1, 6), (1, 7), (2, 7)] + R + [(14, 6), (14, 7), (14, 8), (13, 8)]  # left hand lifted off the keys
mc.ARMS["type_r"] = L + [(1, 6), (1, 7), (1, 8), (2, 8)] + R + [(14, 6), (14, 7), (13, 7)]
mc.ARMS["wave2"] = L + [(0, 3), (-1, 2), (-1, 1)] + R  # waving hand tipped outward
mc.ARMS["scratch_down"] = L + [(1, 6)] + R


def shift(grid, dc=0, dr=0):
    return {(c + dc, r + dr): ch for (c, r), ch in grid.items()}


def moved(art, dc=0, dr=0):
    rows, c, r = art
    return rows, c + dc, r + dr


BANG = (["Y", "Y", "Y", ".", "Y"], 7, -7)  # "!" over his head: he needs you

# Movie night: idle, waiting for your next prompt. A kernel goes up and comes down.
movie = [cells("right_up", "none", "open" if i % 2 else None, False,
               [mc.GLASSES_3D, mc.BUCKET, moved(mc.KERNEL, 0, dr)])
         for i, dr in enumerate([2, 0, -2, 0])]

# Wizard: thinking. Sparkles orbit the wand.
spark_sets = [
    [("P", 21, -5), ("Y", 20, -7), ("H", 17, -9), ("P", 13, -10)],
    [("P", 22, -6), ("Y", 19, -8), ("H", 16, -10), ("P", 21, -9)],
    [("P", 21, -8), ("Y", 22, -4), ("H", 18, -6), ("P", 14, -11)],
    [("P", 19, -6), ("Y", 21, -10), ("H", 23, -6), ("P", 16, -8)],
]
wizard = [cells("right_up", "happy", "smile", True,
                [mc.WIZARD_HAT, mc.WAND] + [d for col, c, r in s for d in dots(col, (c, r))])
          for s in spark_sets]

# Coder: running a shell command. Hands take turns on the keys, cursor blinks, code bits float.
LAPTOP_OFF = (mc.LAPTOP[0][:3] + ["sEGEEEEEEs"], 3, 5)  # same screen, underscore cursor gone
bits = lambda dr: dots("G", (2, -3 + dr), (3, -3 + dr)) + dots("B", (7, -5 - dr), (8, -5 - dr), (9, -5 - dr)) \
    + dots("H", (12, -3 + dr), (13, -3 + dr))
coder = [cells(arms, "open", None, True, [screen, mc.LAPTOP_BASE, mc.SWEAT] + bits(dr))
         for arms, screen, dr in [("type", mc.LAPTOP, 0), ("type_l", mc.LAPTOP, -1),
                                  ("type", LAPTOP_OFF, -1), ("type_r", LAPTOP_OFF, 0)]]

# Builder: editing a file. Hammer up, then down on the floor with a spark.
HAMMER_DOWN = [(["c"] * 3, 16, 5), (["SSSSs", "SSSSs"], 14, 8), sparkle(20, 7)]
builder = [cells("right_up", "open", "open", True, [mc.HARD_HAT, mc.HAMMER, mc.SWING]),
           cells("side", "closed", "open", True, [mc.HARD_HAT] + HAMMER_DOWN)]

# Camera: reading files. The red light blinks and the lens glints.
CAMERA_OFF = (["..EEE...", "EEEEEEEE", "EEsssEEE", "EsbWbsEE", "EEsssEEE", "EEEEEEEE"], 8, 0)
grey = lambda art: ([r.replace("E", "g") for r in art[0]], art[1], art[2])  # a black camera vanishes on the black notch
camera = [cells("side", "closed", "tongue_side", True, [grey(cam)]) for cam in (mc.CAMERA, CAMERA_OFF)]

# Skater: on the web. Board flat, then mid-ollie with him lifted a row.
BOARD_FLAT = (["hhhhhhhhhhhhhh", "..E.......E..."], 0, 10)
speed_lines = {(c0 + c, r0 + r): ch for art, c0, r0 in [moved(mc.SPEED, -2)]
               for r, row in enumerate(art) for c, ch in enumerate(row) if ch != "."}
skater = [cells("wave", "none", "smirk", False, [mc.SHADES, BOARD_FLAT, mc.SPEED]),
          {**shift(cells("wave", "none", "smirk", False, [mc.SHADES, mc.BOARD]), 0, -1), **speed_lines}]

# DJ: running a subagent. Notes bounce, the record label spins, one arm raises the roof.
NOTE_G = [r.replace("Y", "G") for r in mc.NOTE]
RECORD_SPUN = (["EEEEERRE"], 2, 6)
dj = [cells(arms, "closed", "open_high", True,
            [mc.HEADPHONES, mc.CUP_L, mc.CUP_R, rec, mc.DECK, (mc.NOTE, 17, -7 - up), (NOTE_G, -5, -5 + up)])
      for arms, rec, up in [("scratch", mc.RECORD, 0), ("scratch_down", RECORD_SPUN, 1)]]

# Voice: needs you. Waves at you with a "!" over his head.
voice = [cells("wave", "happy", "open", True, [mc.MIC, mc.WAVES, BANG]),
         cells("wave2", "happy", "open", True, [mc.MIC, BANG])]

# Champ: just finished. Confetti falls past the trophy.
CONFETTI = [("P", -3, -5), ("P", 19, 2), ("P", 6, -6), ("B", 0, -8), ("B", 21, -4), ("G", -4, 1), ("G", 9, -9),
            ("H", 20, -8), ("H", 3, -3), ("Y", -2, -2), ("Y", 11, -7)]
champ = [cells("up", "happy", "open" if i != 1 else "smile", True,
               [mc.TROPHY] + [d for col, c, r in CONFETTI for d in dots(col, (c, (r + 9 + i) % 12 - 9))])
         for i in range(3)]

# Cutter: compacting the context. Scissors open, then snip.
SCISSORS_SHUT = (["...S...", "..SS...", "..SS...", "...S...", "..S.S..", "HHH.HHH", "H.H.H.H", "HHH.HHH"], 13, -7)
cutter = [cells("right_up", "squint", "tongue_side", False, [mc.SCISSORS, mc.FILM_L, mc.FILM_R]),
          cells("right_up", "squint", "tongue_side", False, [SCISSORS_SHUT, mc.FILM_L, mc.FILM_R, mc.SNIP])]

# Plain Clawd for the menu bar icon.
icon = [cells("side", "open", None, False, [])]

# name: (frames, frame order). Each step in the order lasts one tick (0.15 s) in the app.
ANIMS = {
    "movie": (movie, [0] * 6 + [1, 2, 2, 1] + [0] * 4 + [3] * 2),
    "wizard": (wizard, [0, 0, 1, 1, 2, 2, 3, 3]),
    "coder": (coder, [0, 1, 2, 3]),
    "builder": (builder, [0, 0, 0, 1, 1]),
    "camera": (camera, [0] * 5 + [1] * 3),
    "skater": (skater, [0, 0, 1, 1, 1]),
    "dj": (dj, [0, 0, 1, 1]),
    "voice": (voice, [0, 0, 1, 1]),
    "champ": (champ, [0, 0, 1, 1, 2, 2]),
    "cutter": (cutter, [0, 0, 0, 1, 1]),
    "icon": (icon, [0]),
}


def crop(frames):
    """One box per animation, so his body stays put from frame to frame."""
    every = [cell for f in frames for cell in f]
    c0, r0 = min(c for c, _ in every), min(r for _, r in every)
    w, h = max(c for c, _ in every) - c0 + 1, max(r for _, r in every) - r0 + 1
    return [["".join(f.get((c0 + x, r0 + y), ".") for x in range(w)) for y in range(h)] for f in frames]


def swift(anims):
    pal = ",\n".join(f'    "{k}": 0x{v[1:]}' for k, v in mc.PAL.items())
    body = []
    for name, (rows_list, order) in anims.items():
        frames = ",\n".join("        [" + ", ".join(f'"{r}"' for r in rows) + "]" for rows in rows_list)
        body.append(f'    "{name}": Anim(frames: [\n{frames}\n    ], order: {order})')
    return ("// Generated by tools/frames.py from make_clawds.py. Edit that, then re-run it.\n\n"
            f"let palette: [Character: UInt32] = [\n{pal}\n]\n\n"
            "let anims: [String: Anim] = [\n" + ",\n".join(body) + "\n]\n")


def preview(anims, out, px=6):
    rows = [(name, crop(frames)) for name, (frames, _) in anims.items()]
    gap = 4
    width = max(sum(len(f[0]) + gap for f in fs) for _, fs in rows) * px
    height = sum(len(fs[0]) + gap for _, fs in rows) * px
    img = Image.new("RGB", (width, height), "#111111")
    y = 0
    for _, fs in rows:
        x = 0
        for f in fs:
            for r, line in enumerate(f):
                for c, ch in enumerate(line):
                    if ch != ".":
                        img.paste(mc.PAL[ch], ((x + c) * px, (y + r) * px, (x + c + 1) * px, (y + r + 1) * px))
            x += len(f[0]) + gap
        y += len(fs[0]) + gap
    img.save(out)


if __name__ == "__main__":
    cropped = {name: (crop(frames), order) for name, (frames, order) in ANIMS.items()}
    for name, (frames, order) in cropped.items():
        assert max(order) < len(frames), name
        assert all(ch in mc.PAL or ch == "." for f in frames for row in f for ch in row), name
    (ROOT / "Sources/ClawdNotch/Frames.swift").write_text(swift(cropped))
    (ROOT / "phone/src").mkdir(parents=True, exist_ok=True)  # the same grids for the phone page
    (ROOT / "phone/src/frames.json").write_text(json.dumps(
        {"palette": mc.PAL,
         "anims": {name: {"frames": frames, "order": order} for name, (frames, order) in cropped.items()}}))
    preview(ANIMS, ROOT / "tools/preview.png")
    print({name: f"{len(f[0][0])}x{len(f[0])}" for name, (f, _) in cropped.items()})
