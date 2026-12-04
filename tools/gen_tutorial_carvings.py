"""Generates the carved floor markings of FORGE's tutorial floor.

Each marking is a small pixel-art PNG drawn at the tileset's resolution (1 px here = 2 px in the
game, like Dungeon_Tileset.png). Strokes are hand-jittered polylines (no font), then shaded as a
groove cut into the stone: dark groove, darker inner shadow on the upper-left side, light chipped
lip on the lower-right side, plus random wear so the edges are uneven.

Usage:  python tools/gen_tutorial_carvings.py godot_prototype/assets/tutorial
"""
import math
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Stone colours sampled from Dungeon_Tileset.png (floor = 61,37,59).
GROOVE = (24, 12, 27)
SHADOW = (14, 6, 17)
LIP = (124, 90, 114)

# ---------------------------------------------------------------------------------------------
# Hand-drawn stroke alphabet on a 4 x 6 grid (x right, y down). Each glyph = list of polylines.
# ---------------------------------------------------------------------------------------------
G = {
    "A": [[(0, 6), (2, 0), (4, 6)], [(1, 4), (3, 4)]],
    "C": [[(4, 1), (3, 0), (1, 0), (0, 2), (0, 4), (1, 6), (3, 6), (4, 5)]],
    "D": [[(0, 0), (0, 6), (2.5, 6), (4, 4.5), (4, 1.5), (2.5, 0), (0, 0)]],
    "E": [[(4, 0), (0, 0), (0, 6), (4, 6)], [(0, 3), (3, 3)]],
    "F": [[(4, 0), (0, 0), (0, 6)], [(0, 3), (3, 3)]],
    "G": [[(4, 1), (3, 0), (1, 0), (0, 2), (0, 4), (1, 6), (3, 6), (4, 5), (4, 3.5), (2.5, 3.5)]],
    "H": [[(0, 0), (0, 6)], [(4, 0), (4, 6)], [(0, 3), (4, 3)]],
    "I": [[(1, 0), (3, 0)], [(2, 0), (2, 6)], [(1, 6), (3, 6)]],
    "J": [[(1, 0), (4, 0)], [(3, 0), (3, 5), (2, 6), (1, 6), (0, 5)]],
    "K": [[(0, 0), (0, 6)], [(4, 0), (0, 3.5)], [(1.3, 2.7), (4, 6)]],
    "L": [[(0, 0), (0, 6), (4, 6)]],
    "M": [[(0, 6), (0, 0), (2, 3), (4, 0), (4, 6)]],
    "N": [[(0, 6), (0, 0), (4, 6), (4, 0)]],
    "O": [[(1, 0), (3, 0), (4, 2), (4, 4), (3, 6), (1, 6), (0, 4), (0, 2), (1, 0)]],
    "P": [[(0, 6), (0, 0), (3, 0), (4, 1), (4, 2), (3, 3), (0, 3)]],
    "R": [[(0, 6), (0, 0), (3, 0), (4, 1), (4, 2), (3, 3), (0, 3)], [(2, 3), (4, 6)]],
    "S": [[(4, 1), (3, 0), (1, 0), (0, 1), (0, 2), (1, 3), (3, 3), (4, 4), (4, 5), (3, 6), (1, 6), (0, 5)]],
    "T": [[(0, 0), (4, 0)], [(2, 0), (2, 6)]],
    "U": [[(0, 0), (0, 5), (1, 6), (3, 6), (4, 5), (4, 0)]],
    "V": [[(0, 0), (2, 6), (4, 0)]],
    "W": [[(0, 0), (1, 6), (2, 2.5), (3, 6), (4, 0)]],
    "X": [[(0, 0), (4, 6)], [(4, 0), (0, 6)]],
    "Y": [[(0, 0), (2, 3), (4, 0)], [(2, 3), (2, 6)]],
    "+": [[(2, 1.5), (2, 4.5)], [(0.5, 3), (3.5, 3)]],
    "!": [[(2, 0), (2, 4)], [(2, 5.6), (2, 6)]],
    "?": [[(0, 1), (1, 0), (3, 0), (4, 1), (4, 2), (2, 3.5), (2, 4.3)], [(2, 5.6), (2, 6)]],
    "-": [[(0.5, 3), (3.5, 3)]],
}


class Carving:
    def __init__(self, w, h, seed):
        self.w, self.h = w, h
        self.rng = random.Random(seed)
        self.mask = Image.new("L", (w, h), 0)
        self.d = ImageDraw.Draw(self.mask)
        self.tf = None  # (origin x, origin y, scale) applied to every stroke while drawing a figure

    # -- primitives -----------------------------------------------------------------------------
    def j(self, amount=0.6):
        return self.rng.uniform(-amount, amount)

    def line(self, pts, width=2, wobble=0.6):
        """Polyline with a hand wobble: every segment is split and its points nudged."""
        if self.tf is not None:
            ox, oy, k = self.tf
            pts = [(ox + px * k, oy + py * k) for px, py in pts]
        out = []
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            n = max(1, int(math.hypot(x1 - x0, y1 - y0) / 5))
            for k in range(n):
                t = k / n
                out.append((x0 + (x1 - x0) * t + self.j(wobble), y0 + (y1 - y0) * t + self.j(wobble)))
        out.append((pts[-1][0] + self.j(wobble * 0.5), pts[-1][1] + self.j(wobble * 0.5)))
        self.d.line([(round(x), round(y)) for x, y in out], fill=255, width=width)

    def rect(self, x, y, w, h, width=2):
        # Slightly overshooting corners, like a box scratched in four strokes.
        o = 1
        self.line([(x - o, y), (x + w + self.j(0.8), y)], width)
        self.line([(x + w, y - o), (x + w, y + h + self.j(0.8))], width)
        self.line([(x + w + o, y + h), (x + self.j(0.8), y + h)], width)
        self.line([(x, y + h + o), (x, y + self.j(0.8))], width)

    def circle(self, cx, cy, r, width=2, start=0.0, sweep=360.0, steps=None):
        steps = steps or max(8, int(r * 1.6))
        pts = []
        for k in range(steps + 1):
            a = math.radians(start + sweep * k / steps)
            rr = r + self.j(0.35)
            pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))
        self.line(pts, width, wobble=0.2)

    def text(self, x, y, s, scale=1.5, width=2, gap=3.0):
        """Hand-lettered text, top-left at (x, y). Glyph box = 4*scale x 6*scale."""
        cx = x
        for ch in s.upper():
            if ch == " ":
                cx += 3.2 * scale
                continue
            tilt = self.j(0.25)
            yo = self.j(0.6)
            for poly in G[ch]:
                pts = [(cx + px * scale + (6 - py) * tilt * 0.15 * scale, y + yo + py * scale) for px, py in poly]
                self.line(pts, width, wobble=0.35)
            cx += 4 * scale + gap
        return cx

    def text_w(self, s, scale=1.5, gap=3.0):
        return sum(3.2 * scale if c == " " else 4 * scale + gap for c in s) - gap

    def text_c(self, cx, y, s, scale=1.5, width=2):
        return self.text(cx - self.text_w(s, scale) / 2, y, s, scale, width)

    def arrow(self, x0, y0, x1, y1, head=4, width=2):
        self.line([(x0, y0), (x1, y1)], width)
        a = math.atan2(y1 - y0, x1 - x0)
        for s in (-1, 1):
            b = a + math.pi + s * 0.6
            self.line([(x1, y1), (x1 + math.cos(b) * head, y1 + math.sin(b) * head)], width, wobble=0.2)

    def key(self, cx, cy, label, w=22, h=22, scale=1.8):
        self.rect(round(cx - w / 2), round(cy - h / 2), w, h)
        self.text(cx - self.text_w(label, scale, 2.0) / 2 + 0.5, cy - 3 * scale, label, scale, 2, 2.0)

    def key_glyph(self, cx, cy, draw, w=22, h=22):
        self.rect(round(cx - w / 2), round(cy - h / 2), w, h)
        draw(cx, cy)

    # -- stick figures ---------------------------------------------------------------------------
    def figure(self, x, y, pose="stand", flip=1, k=1.6):
        """Stick figure, feet at (x, y), about 22*k px tall."""
        self.tf = (x, y, k)
        x, y = 0.0, 0.0
        self.circle(x, y - 19, 3.2, steps=10)
        self.line([(x, y - 15.5), (x + 0.5 * flip, y - 8)])
        if pose == "walk":
            self.line([(x + 0.5 * flip, y - 8), (x + 4 * flip, y - 3), (x + 3 * flip, y)])
            self.line([(x + 0.5 * flip, y - 8), (x - 3 * flip, y - 3), (x - 5 * flip, y - 1)])
            self.line([(x, y - 13.5), (x + 4 * flip, y - 10)])
            self.line([(x, y - 13.5), (x - 4 * flip, y - 10.5)])
        elif pose == "swing":
            self.line([(x + 0.5 * flip, y - 8), (x + 3 * flip, y)])
            self.line([(x + 0.5 * flip, y - 8), (x - 3 * flip, y)])
            self.line([(x, y - 13.5), (x + 5 * flip, y - 14)])
            self.line([(x, y - 13.5), (x - 4 * flip, y - 10)])
            # sword + swing arc
            self.line([(x + 5 * flip, y - 14), (x + 13 * flip, y - 19)])
            self.circle(x + 2 * flip, y - 13, 13, start=-75 if flip > 0 else 255 - 30, sweep=110 if flip > 0 else -110, steps=12)
        else:
            self.line([(x + 0.5, y - 8), (x + 3, y)])
            self.line([(x + 0.5, y - 8), (x - 2.5, y)])
            self.line([(x, y - 13.5), (x + 4, y - 9)])
            self.line([(x, y - 13.5), (x - 4, y - 9)])
        self.tf = None

    def _begin(self, x, y, k):
        self.tf = (x, y, k)
        return 0.0, 0.0

    def rolling(self, x, y, k=1.6):
        """Figure curled in a roll, centre at (x, y), with motion lines."""
        x, y = self._begin(x, y, k)
        self.circle(x, y, 6.5, steps=14, start=200, sweep=300)
        self.circle(x + 2, y - 2.5, 2.2, steps=8)
        for n in range(3):
            self.line([(x - 10 - n * 2, y - 4 + n * 4), (x - 16 - n * 2, y - 4 + n * 4)], wobble=0.3)
        self.tf = None

    def crawler(self, x, y, k=1.6):
        """Little skull foe, feet at (x, y)."""
        x, y = self._begin(x, y, k)
        self.circle(x, y - 11, 4.5, steps=12)
        self.line([(x - 2.2, y - 11.5), (x - 1.2, y - 11.5)])
        self.line([(x + 1.2, y - 11.5), (x + 2.2, y - 11.5)])
        self.line([(x - 1.5, y - 6.5), (x - 1.5, y - 3)])
        self.line([(x + 1.5, y - 6.5), (x + 1.5, y - 3)])
        self.line([(x - 4, y - 5), (x - 6, y)])
        self.line([(x + 4, y - 5), (x + 6, y)])
        self.tf = None

    def spikes(self, x, y, n=3, k=1.6):
        x, y = self._begin(x, y, k)
        for m in range(n):
            bx = x + m * 6
            self.line([(bx, y), (bx + 3, y - 7), (bx + 6, y)], wobble=0.2)
        self.tf = None

    def flask(self, x, y, k=1.6):
        x, y = self._begin(x, y, k)
        self.line([(x - 1.5, y - 12), (x - 1.5, y - 8), (x - 5, y - 3), (x - 4, y), (x + 4, y), (x + 5, y - 3), (x + 1.5, y - 8), (x + 1.5, y - 12)])
        self.line([(x - 3, y - 12.5), (x + 3, y - 12.5)])
        self.line([(x - 3, y - 4), (x + 3, y - 4)])
        self.tf = None

    def heart(self, x, y, k=1.6):
        x, y = self._begin(x, y, k)
        self.line([(x, y), (x - 5, y - 5), (x - 5, y - 7.5), (x - 3, y - 9), (x - 1, y - 8), (x, y - 6.5),
                   (x + 1, y - 8), (x + 3, y - 9), (x + 5, y - 7.5), (x + 5, y - 5), (x, y)], wobble=0.25)
        self.tf = None

    def swirl(self, x, y, r=16):
        pts = []
        for n in range(40):
            a = n * 0.42
            rr = r * (1 - n / 46)
            pts.append((x + math.cos(a) * rr, y + math.sin(a) * rr))
        self.line(pts, wobble=0.3)

    def mouse(self, cx, cy):
        w, h = 17, 24
        x0, y0 = cx - w / 2, cy - h / 2
        self.line([(x0 + 2, y0), (x0 + w - 2, y0), (x0 + w, y0 + 3), (x0 + w, y0 + h - 4), (x0 + w - 3, y0 + h),
                   (x0 + 3, y0 + h), (x0, y0 + h - 4), (x0, y0 + 3), (x0 + 2, y0)], wobble=0.2)
        self.line([(x0, y0 + 9), (x0 + w, y0 + 9)], wobble=0.2)
        self.line([(cx, y0), (cx, y0 + 9)], wobble=0.1)
        # scratched-in fill of the left button
        for k in (3, 6):
            self.line([(x0 + 2, y0 + k), (cx - 2, y0 + k)], wobble=0.15)

    # -- shading ---------------------------------------------------------------------------------
    def render(self, path):
        m = self.mask.load()
        out = Image.new("RGBA", (self.w, self.h), (0, 0, 0, 0))
        o = out.load()
        rng = self.rng
        inside = lambda x, y: 0 <= x < self.w and 0 <= y < self.h and m[x, y] > 0
        for y in range(self.h):
            for x in range(self.w):
                if inside(x, y):
                    if rng.random() < 0.06:
                        continue  # worn-away pixel
                    # inner shadow where the groove meets stone on its upper/left side
                    edge_ul = not inside(x - 1, y) or not inside(x, y - 1)
                    base = SHADOW if edge_ul and rng.random() < 0.7 else GROOVE
                    a = int(rng.uniform(175, 235))
                    o[x, y] = (*base, a)
                elif inside(x - 1, y - 1) or inside(x, y - 1):
                    # chipped light lip below/right of the cut (light falls from the top-left)
                    if rng.random() < 0.78:
                        o[x, y] = (*LIP, int(rng.uniform(105, 165)))
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        out.save(path)


def draw_wasd(c, cx, cy):
    c.key(cx, cy - 12, "W")
    c.key(cx - 25, cy + 13, "A")
    c.key(cx, cy + 13, "S")
    c.key(cx + 25, cy + 13, "D")


def draw_arrow_keys(c, cx, cy):
    def ar(dx, dy):
        return lambda x, y: c.arrow(x - dx * 5, y - dy * 5, x + dx * 5, y + dy * 5, head=4)
    c.key_glyph(cx, cy - 12, ar(0, -1))
    c.key_glyph(cx - 25, cy + 13, ar(-1, 0))
    c.key_glyph(cx, cy + 13, ar(0, 1))
    c.key_glyph(cx + 25, cy + 13, ar(1, 0))


def main(out_dir):
    out = Path(out_dir)

    # Room 1: MOVE. Figure walking in the middle with four arrows, WASD left, arrow keys right.
    c = Carving(330, 100, 11)
    c.text_c(165, 4, "MOVE", scale=3.4)
    draw_wasd(c, 45, 62)
    c.figure(165, 92, "walk")
    c.arrow(147, 70, 129, 70, head=5)
    c.arrow(183, 70, 201, 70, head=5)
    c.arrow(165, 52, 165, 34, head=5)
    c.text_c(233, 64, "OR", scale=1.6)
    draw_arrow_keys(c, 292, 62)
    c.render(out / "carve_move.png")

    # "This way" arrow toward the first door.
    c = Carving(64, 26, 12)
    c.arrow(4, 13, 58, 13, head=9, width=3)
    c.render(out / "carve_arrow.png")

    # Skip tutorial.
    c = Carving(70, 22, 13)
    c.text_c(35, 4, "SKIP?", scale=2.2)
    c.render(out / "carve_skip.png")

    # Room 2: ATTACK. Mouse or J, figure swinging at a skull foe.
    c = Carving(240, 100, 21)
    c.text_c(120, 4, "ATTACK", scale=3.4)
    c.mouse(24, 68)
    c.text_c(54, 62, "OR", scale=1.6)
    c.key(84, 68, "J")
    c.figure(150, 94, "swing")
    c.crawler(210, 94)
    c.render(out / "carve_attack.png")

    # Room 3: DODGE ROLL. SPACE or SHIFT, figure rolling over spikes.
    c = Carving(300, 100, 31)
    c.text_c(150, 4, "DODGE ROLL", scale=3.4)
    c.key(40, 68, "SPACE", w=60, scale=1.7)
    c.text_c(88, 62, "OR", scale=1.6)
    c.key(134, 68, "SHIFT", w=54, scale=1.7)
    c.rolling(238, 62)
    c.spikes(220, 96, 3)
    c.render(out / "carve_dodge.png")

    # Flask = heal.
    c = Carving(70, 30, 41)
    c.flask(13, 27)
    c.text(26, 9, "+", scale=2.0)
    c.heart(56, 25)
    c.render(out / "carve_heal.png")

    # Room 4: clear the foes, then the portal. Crossed-out skull -> swirl -> figure.
    c = Carving(170, 50, 51)
    c.crawler(22, 44)
    c.line([(8, 14), (36, 46)], width=3)
    c.line([(36, 14), (8, 46)], width=3)
    c.arrow(50, 28, 80, 28, head=6)
    c.swirl(110, 28, 17)
    c.arrow(132, 28, 142, 28, head=5)
    c.figure(158, 46, "stand", k=1.5)
    c.render(out / "carve_portal.png")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/tutorial")
