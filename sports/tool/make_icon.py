"""Generates the launcher icon set: a white cricket ball with red stitching on
the brand red. Supersampled for clean edges."""
import math
from PIL import Image, ImageDraw

RED = (226, 28, 40, 255)
RED_DARK = (179, 20, 30, 255)
WHITE = (254, 255, 255, 255)
SS = 4  # supersampling

OUT = r"C:\Users\Shon\Desktop\pro\cricket_app\android\app\src\main\res"


def ball(size, scale=1.0):
    """Transparent image with the ball centred, diameter = 0.62 * size."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = cy = s / 2
    r = s * 0.31 * scale

    # Ball body with a soft vertical shade.
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=WHITE)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(220, 224, 228, 255), width=max(1, int(s * 0.004)))

    # Seam: a bulging curve from top to bottom.
    seam = []
    for i in range(0, 61):
        t = i / 60
        y = cy - r * 0.94 + 2 * r * 0.94 * t
        x = cx + r * 0.42 * math.sin(math.pi * t)
        seam.append((x, y))
    w = max(1, int(s * 0.012 * scale))
    d.line(seam, fill=RED, width=w, joint="curve")

    # Stitches perpendicular to the seam.
    for i in range(1, 9):
        t = i / 9
        y = cy - r * 0.94 + 2 * r * 0.94 * t
        x = cx + r * 0.42 * math.sin(math.pi * t)
        dx = r * 0.42 * math.pi * math.cos(math.pi * t) / 60.0
        dy = 2 * r * 0.94 / 60.0
        n = math.hypot(dx, dy)
        if n == 0:
            continue
        nx, ny = -dy / n, dx / n
        L = r * 0.16
        d.line([(x - nx * L, y - ny * L), (x + nx * L, y + ny * L)], fill=RED, width=w)

    return img.resize((size, size), Image.LANCZOS)


def full_icon(size):
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    radius = int(s * 0.22)
    # vertical gradient background
    for y in range(s):
        t = y / max(1, s - 1)
        c = tuple(int(RED[i] * (1 - t) + RED_DARK[i] * t) for i in range(3)) + (255,)
        d.line([(0, y), (s, y)], fill=c)
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, s - 1, s - 1], radius=radius, fill=255)
    img.putalpha(mask)
    b = ball(s, scale=0.92)
    img.alpha_composite(b)
    return img.resize((size, size), Image.LANCZOS)


def foreground(size):
    """Adaptive foreground: content inside the safe zone (66%)."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    img.alpha_composite(ball(s, scale=0.62))
    return img.resize((size, size), Image.LANCZOS)


legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
adaptive = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}

for dpi, size in legacy.items():
    full_icon(size).save(f"{OUT}\\mipmap-{dpi}\\ic_launcher.png")
    # Round variant: same art, the OS masks it.
    full_icon(size).save(f"{OUT}\\mipmap-{dpi}\\ic_launcher_round.png")

for dpi, size in adaptive.items():
    foreground(size).save(f"{OUT}\\mipmap-{dpi}\\ic_launcher_foreground.png")

print("icons written")
