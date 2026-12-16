#!/usr/bin/env python3
"""Generate the Flatwork TV cursor SVGs into ./src (static + animation frames).

Re-run after changing a colour or size. No dependencies beyond Python 3.
"""
import math, os

DARK = "#1b1818"     # outline, flatwork bg
LIGHT = "#ece9e9"    # ball fill, flatwork heading
ACCENT = "#8aa1a8"   # spinner bar, flatwork accent
DANGER = "#c97070"   # not-allowed
OUTLINE = 4.5        # px at 64x64
FRAMES = 24          # animation frames per turn
ARC_DEG = 110        # length of the spinner bar
SPIN_R = 22          # spinner radius (same footprint as pointer)

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "src")


def svg(body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" '
            f'viewBox="0 0 64 64">{body}</svg>\n')


def ball(r, fill=LIGHT):
    return (f'<circle cx="32" cy="32" r="{r}" fill="{fill}" '
            f'stroke="{DARK}" stroke-width="{OUTLINE}"/>')


def arc(start_deg, r=SPIN_R):
    a0, a1 = math.radians(start_deg), math.radians(start_deg + ARC_DEG)
    x0, y0 = 32 + r * math.cos(a0), 32 + r * math.sin(a0)
    x1, y1 = 32 + r * math.cos(a1), 32 + r * math.sin(a1)
    d = f"M{x0:.2f} {y0:.2f} A{r} {r} 0 0 1 {x1:.2f} {y1:.2f}"
    return (f'<path d="{d}" fill="none" stroke="{DARK}" stroke-width="11" stroke-linecap="round"/>'
            f'<path d="{d}" fill="none" stroke="{ACCENT}" stroke-width="6" stroke-linecap="round"/>')


STATIC = {
    "default": ball(18),
    "pointer": ball(25),
    "pressed": ball(12),
    "text": (f'<rect x="21" y="6" width="22" height="52" rx="11" fill="{LIGHT}" '
             f'stroke="{DARK}" stroke-width="{OUTLINE}"/>'
             f'<path d="M32 17 V47" stroke="{DARK}" stroke-width="4" stroke-linecap="round"/>'),
    "not-allowed": ball(25, DANGER) + (f'<path d="M22 42 L42 22" stroke="{LIGHT}" '
                                       'stroke-width="6" stroke-linecap="round"/>'),
}


def main():
    os.makedirs(SRC, exist_ok=True)
    for name, body in STATIC.items():
        with open(os.path.join(SRC, f"{name}.svg"), "w") as f:
            f.write(svg(body))
    for i in range(FRAMES):
        start = -90 + i * 360 / FRAMES
        with open(os.path.join(SRC, f"wait-{i:02d}.svg"), "w") as f:
            f.write(svg(arc(start)))
        with open(os.path.join(SRC, f"progress-{i:02d}.svg"), "w") as f:
            f.write(svg(ball(9) + arc(start)))
    print(f"wrote {len(STATIC)} static cursors and {FRAMES} frames each for wait/progress to {SRC}")


if __name__ == "__main__":
    main()
