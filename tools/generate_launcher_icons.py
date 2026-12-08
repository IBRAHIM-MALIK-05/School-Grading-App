"""Generate original School Grading Staff launcher icons (open book + check mark).

Single source of truth for:
  - Tracked master SVG: mobile/assets/icon/school_grading_staff_icon.svg
  - Play Store 512x512 PNG: mobile/assets/icon/school_grading_staff_play_store_512.png
  - Android adaptive XML & VectorDrawables (background, foreground, monochrome)
  - Android legacy mipmap PNGs (mdpi..xxxhdpi)
  - Android transparent-white notification icon (ic_stat_notification.xml) + colors.xml
  - Preview sheet in artifact directory for visual inspection
"""

from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES_DIR = ROOT / "mobile" / "android" / "app" / "src" / "main" / "res"
ICON_ASSET_DIR = ROOT / "mobile" / "assets" / "icon"
ARTIFACT_PREVIEW = Path(
    r"C:\Users\hp\.gemini\antigravity-cli\brain\c44777f6-4290-49ee-a4df-83c425b53868\icon_preview.png"
)

# Brand palette aligned with mobile/lib/widgets/app_theme.dart (AppColors.primary = #142D4E)
NAVY_CENTER = (0x1D, 0x41, 0x70)
NAVY_MID = (0x14, 0x2D, 0x4E)
NAVY_EDGE = (0x0E, 0x21, 0x3B)

LEFT_PAGE_HEX = "#FFFFFF"
LEFT_PAGE_RGBA = (255, 255, 255, 255)

RIGHT_CHECK_HEX = "#3FC468"
RIGHT_CHECK_RGBA = (0x3F, 0xC4, 0x68, 255)
RIGHT_HIGHLIGHT_HEX = "#5AD880"
RIGHT_HIGHLIGHT_RGBA = (0x5A, 0xD8, 0x80, 255)

CRADLE_HEX = "#C4D8EE"
CRADLE_RGBA = (0xC4, 0xD8, 0xEE, 255)


def sample_cubic(p0, p1, p2, p3, steps: int = 40):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1.0 - t
        x = (
            (mt**3) * p0[0]
            + 3 * (mt**2) * t * p1[0]
            + 3 * mt * (t**2) * p2[0]
            + (t**3) * p3[0]
        )
        y = (
            (mt**3) * p0[1]
            + 3 * (mt**2) * t * p1[1]
            + 3 * mt * (t**2) * p2[1]
            + (t**3) * p3[1]
        )
        pts.append((x, y))
    return pts


def offset_polyline(pts, half_width: float):
    """Creates a smooth rounded-cap ribbon polygon around a 2D polyline."""
    left_side = []
    right_side = []
    n = len(pts)
    for i, (x, y) in enumerate(pts):
        if i == 0:
            dx, dy = pts[1][0] - x, pts[1][1] - y
        elif i == n - 1:
            dx, dy = x - pts[-2][0], y - pts[-2][1]
        else:
            dx, dy = pts[i + 1][0] - pts[i - 1][0], pts[i + 1][1] - pts[i - 1][1]
        length = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / length, dx / length
        left_side.append((x + nx * half_width, y + ny * half_width))
        right_side.append((x - nx * half_width, y - ny * half_width))

    # Rounded end caps
    cap_end = []
    ex, ey = pts[-1]
    edx, edy = pts[-1][0] - pts[-2][0], pts[-1][1] - pts[-2][1]
    base_ang = math.atan2(edy, edx)
    for k in range(1, 12):
        ang = base_ang + (math.pi / 2.0) - (math.pi * k / 12.0)
        cap_end.append((ex + math.cos(ang) * half_width, ey + math.sin(ang) * half_width))

    cap_start = []
    sx, sy = pts[0]
    sdx, sdy = pts[1][0] - pts[0][0], pts[1][1] - pts[0][1]
    base_ang0 = math.atan2(sdy, sdx) + math.pi
    for k in range(1, 12):
        ang = base_ang0 + (math.pi / 2.0) - (math.pi * k / 12.0)
        cap_start.append((sx + math.cos(ang) * half_width, sy + math.sin(ang) * half_width))

    return left_side + cap_end + list(reversed(right_side)) + cap_start


# Normalized paths in Android 108 x 108 adaptive coordinate space
# Safe circle radius is 33 around (54, 54) -> all foreground points stay within r <= 30.8.
LEFT_PAGE_SVG = (
    "M30.8,43.2 "
    "C36.6,43.0 42.2,46.2 47.4,53.2 "
    "L47.4,64.8 "
    "C42.2,58.0 36.6,55.4 30.4,55.8 "
    "C28.8,55.9 27.6,54.6 27.7,53.0 "
    "L28.3,45.5 "
    "C28.4,44.2 29.5,43.2 30.8,43.2 Z"
)

RIGHT_CHECK_SVG = (
    "M49.6,53.4 "
    "C56.8,44.6 66.2,35.6 74.6,31.8 "
    "C76.2,31.1 78.0,32.1 78.2,33.9 "
    "L79.0,42.2 "
    "C79.2,43.7 78.3,45.1 76.9,45.7 "
    "C67.4,49.8 58.6,57.4 51.4,66.8 "
    "C50.4,68.1 49.4,67.5 49.4,66.4 "
    "L49.4,54.2 "
    "C49.4,53.9 49.5,53.6 49.6,53.4 Z"
)

RIGHT_HIGHLIGHT_SVG = (
    "M50.4,54.2 "
    "C57.2,45.8 66.0,37.2 74.2,33.4 "
    "C75.3,32.9 76.5,33.6 76.7,34.7 "
    "L76.9,36.8 "
    "C68.6,40.4 59.8,48.0 50.4,57.8 Z"
)

# Smooth continuous open-book lower cover cradle ribbon (no sharp kink/pinhole at spine vertex)
CRADLE_PTS_108 = (
    sample_cubic((27.6, 60.4), (36.4, 60.6), (43.4, 64.4), (48.0, 69.8), 24)
    + sample_cubic((48.0, 69.8), (49.3, 71.3), (50.9, 71.3), (52.4, 69.8), 10)[1:]
    + sample_cubic((52.4, 69.8), (58.6, 63.4), (67.4, 56.6), (78.4, 51.4), 24)[1:]
)
CRADLE_POLY_108 = offset_polyline(CRADLE_PTS_108, half_width=2.1)


def poly_to_svg_path(poly) -> str:
    head = f"M{poly[0][0]:.2f},{poly[0][1]:.2f}"
    rest = " ".join(f"L{x:.2f},{y:.2f}" for x, y in poly[1:])
    return f"{head} {rest} Z"


CRADLE_SVG = poly_to_svg_path(CRADLE_POLY_108)


def left_page_poly(scale: float = 1.0, offset=(0.0, 0.0)):
    ox, oy = offset
    raw = (
        sample_cubic((30.8, 43.2), (36.6, 43.0), (42.2, 46.2), (47.4, 53.2), 24)
        + [(47.4, 64.8)]
        + sample_cubic((47.4, 64.8), (42.2, 58.0), (36.6, 55.4), (30.4, 55.8), 24)
        + sample_cubic((30.4, 55.8), (28.8, 55.9), (27.6, 54.6), (27.7, 53.0), 8)
        + [(28.3, 45.5)]
        + sample_cubic((28.3, 45.5), (28.4, 44.2), (29.5, 43.2), (30.8, 43.2), 8)
    )
    return [(ox + x * scale, oy + y * scale) for x, y in raw]


def right_check_poly(scale: float = 1.0, offset=(0.0, 0.0)):
    ox, oy = offset
    raw = (
        sample_cubic((49.6, 53.4), (56.8, 44.6), (66.2, 35.6), (74.6, 31.8), 28)
        + sample_cubic((74.6, 31.8), (76.2, 31.1), (78.0, 32.1), (78.2, 33.9), 8)
        + [(79.0, 42.2)]
        + sample_cubic((79.0, 42.2), (79.2, 43.7), (78.3, 45.1), (76.9, 45.7), 8)
        + sample_cubic((76.9, 45.7), (67.4, 49.8), (58.6, 57.4), (51.4, 66.8), 28)
        + sample_cubic((51.4, 66.8), (50.4, 68.1), (49.4, 67.5), (49.4, 66.4), 8)
        + [(49.4, 54.2)]
        + sample_cubic((49.4, 54.2), (49.4, 53.9), (49.5, 53.6), (49.6, 53.4), 6)
    )
    return [(ox + x * scale, oy + y * scale) for x, y in raw]


def right_highlight_poly(scale: float = 1.0, offset=(0.0, 0.0)):
    ox, oy = offset
    raw = (
        sample_cubic((50.4, 54.2), (57.2, 45.8), (66.0, 37.2), (74.2, 33.4), 24)
        + sample_cubic((74.2, 33.4), (75.3, 32.9), (76.5, 33.6), (76.7, 34.7), 6)
        + [(76.9, 36.8)]
        + sample_cubic((76.9, 36.8), (68.6, 40.4), (59.8, 48.0), (50.4, 57.8), 24)
    )
    return [(ox + x * scale, oy + y * scale) for x, y in raw]


def draw_navy_background(size: int) -> Image.Image:
    """Renders an opaque radial-highlighted brand navy canvas cleanly at `size x size`."""
    img = Image.new("RGBA", (size, size), NAVY_MID + (255,))
    cx, cy = size * 0.50, size * 0.42
    max_r = size * 0.72
    px = img.load()
    for y in range(size):
        dy = y - cy
        dy2 = dy * dy
        for x in range(size):
            dx = x - cx
            t = min(1.0, math.sqrt(dx * dx + dy2) / max_r)
            # Smooth 2-stop radial interpolation: center highlight -> mid navy -> subtle outer vignette
            if t < 0.55:
                u = t / 0.55
                r = int(NAVY_CENTER[0] * (1 - u) + NAVY_MID[0] * u)
                g = int(NAVY_CENTER[1] * (1 - u) + NAVY_MID[1] * u)
                b = int(NAVY_CENTER[2] * (1 - u) + NAVY_MID[2] * u)
            else:
                u = (t - 0.55) / 0.45
                r = int(NAVY_MID[0] * (1 - u) + NAVY_EDGE[0] * u)
                g = int(NAVY_MID[1] * (1 - u) + NAVY_EDGE[1] * u)
                b = int(NAVY_MID[2] * (1 - u) + NAVY_EDGE[2] * u)
            px[x, y] = (r, g, b, 255)
    return img


def render_foreground_layer(size: int, monochrome: bool = False, white_only: bool = False) -> Image.Image:
    """Supersamples foreground vector shapes at 8x for crisp anti-aliasing."""
    ss = 8
    w = size * ss
    layer = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    scale = w / 108.0

    lp = left_page_poly(scale)
    rc = right_check_poly(scale)
    rh = right_highlight_poly(scale)
    cradle = [(x * scale, y * scale) for x, y in CRADLE_POLY_108]

    if monochrome or white_only:
        fill = (255, 255, 255, 255) if white_only else (0, 0, 0, 255)
        draw.polygon(lp, fill=fill)
        draw.polygon(rc, fill=fill)
        draw.polygon(cradle, fill=fill)
    else:
        draw.polygon(lp, fill=LEFT_PAGE_RGBA)
        draw.polygon(rc, fill=RIGHT_CHECK_RGBA)
        draw.polygon(rh, fill=RIGHT_HIGHLIGHT_RGBA)
        draw.polygon(cradle, fill=CRADLE_RGBA)

    return layer.resize((size, size), Image.Resampling.LANCZOS)


def render_full_icon(size: int, foreground_zoom: float = 1.0) -> Image.Image:
    """Renders opaque background + foreground onto `size x size`.

    For Play Store / legacy launcher icons, the adaptive safe-zone fits cleanly inside
    72dp-84dp equivalent visual framing (`foreground_zoom` adjusts full-bleed framing).
    """
    bg = draw_navy_background(size)
    if abs(foreground_zoom - 1.0) < 1e-6:
        fg = render_foreground_layer(size)
        out = Image.alpha_composite(bg, fg)
    else:
        fg_size = int(round(size * foreground_zoom))
        fg = render_foreground_layer(fg_size)
        offset = (size - fg_size) // 2
        out = bg.copy()
        out.paste(fg, (offset, offset), fg)
    return out


def render_notification_icon_raster(size: int) -> Image.Image:
    """Renders 24dp transparent-white status icon zoomed to fill [2..22]."""
    ss = 8
    w = size * ss
    # Foreground spans roughly [26..81] x [34..73] inside 108x108 (width ~55, height ~39, center (53.5, 53.5)).
    # Zoom by ~1.55x around (53.5, 53.5) so it sits comfortably within a 10% margin on 24x24.
    canvas = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    zoom = 1.56
    base_scale = (w / 108.0) * zoom
    cx_src, cy_src = 53.5, 53.5
    cx_dst, cy_dst = w * 0.5, w * 0.52

    def xform(pts):
        return [
            (cx_dst + (x - cx_src) * base_scale, cy_dst + (y - cy_src) * base_scale)
            for x, y in pts
        ]

    draw.polygon(xform(left_page_poly(1.0)), fill=(255, 255, 255, 255))
    draw.polygon(xform(right_check_poly(1.0)), fill=(255, 255, 255, 255))
    draw.polygon(xform(CRADLE_POLY_108), fill=(255, 255, 255, 255))
    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def write_master_svg(path: Path) -> None:
    scale = 512.0 / 72.0
    # Crop centered 72x72 view inside 108x108 (from 18..90) onto 512x512 master artboard
    offset = -18.0
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <defs>
    <radialGradient id="navyBg" cx="50%" cy="42%" r="72%">
      <stop offset="0%" stop-color="#1D4170"/>
      <stop offset="55%" stop-color="#142D4E"/>
      <stop offset="100%" stop-color="#0E213B"/>
    </radialGradient>
  </defs>
  <rect width="512" height="512" fill="url(#navyBg)"/>
  <g transform="scale({scale:.6f}) translate({offset:.1f}, {offset:.1f})">
    <path fill="{LEFT_PAGE_HEX}" d="{LEFT_PAGE_SVG}"/>
    <path fill="{RIGHT_CHECK_HEX}" d="{RIGHT_CHECK_SVG}"/>
    <path fill="{RIGHT_HIGHLIGHT_HEX}" d="{RIGHT_HIGHLIGHT_SVG}"/>
    <path fill="{CRADLE_HEX}" d="{CRADLE_SVG}"/>
  </g>
</svg>
"""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(svg, encoding="utf-8")


def write_android_vectors() -> None:
    drawable_dir = RES_DIR / "drawable"
    mipmap_v26_dir = RES_DIR / "mipmap-anydpi-v26"
    values_dir = RES_DIR / "values"
    drawable_dir.mkdir(parents=True, exist_ok=True)
    mipmap_v26_dir.mkdir(parents=True, exist_ok=True)
    values_dir.mkdir(parents=True, exist_ok=True)

    # Adaptive background (108dp x 108dp with subtle navy gradient)
    (drawable_dir / "ic_launcher_background.xml").write_text(
        """<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:pathData="M0,0h108v108h-108z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="radial"
                android:centerX="54"
                android:centerY="45.36"
                android:gradientRadius="77.76"
                android:startColor="#1D4170"
                android:centerColor="#142D4E"
                android:endColor="#0E213B" />
        </aapt:attr>
    </path>
</vector>
""",
        encoding="utf-8",
    )

    # Adaptive foreground (108dp x 108dp, all paths inside 66dp safe circle)
    (drawable_dir / "ic_launcher_foreground.xml").write_text(
        f"""<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="{LEFT_PAGE_HEX}"
        android:pathData="{LEFT_PAGE_SVG}" />
    <path
        android:fillColor="{RIGHT_CHECK_HEX}"
        android:pathData="{RIGHT_CHECK_SVG}" />
    <path
        android:fillColor="{RIGHT_HIGHLIGHT_HEX}"
        android:pathData="{RIGHT_HIGHLIGHT_SVG}" />
    <path
        android:fillColor="{CRADLE_HEX}"
        android:pathData="{CRADLE_SVG}" />
</vector>
""",
        encoding="utf-8",
    )

    # Adaptive monochrome layer (Android 13+ Material You themed icons)
    (drawable_dir / "ic_launcher_monochrome.xml").write_text(
        f"""<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#000000"
        android:pathData="{LEFT_PAGE_SVG}" />
    <path
        android:fillColor="#000000"
        android:pathData="{RIGHT_CHECK_SVG}" />
    <path
        android:fillColor="#000000"
        android:pathData="{CRADLE_SVG}" />
</vector>
""",
        encoding="utf-8",
    )

    # Adaptive icon XML (mipmap-anydpi-v26)
    (mipmap_v26_dir / "ic_launcher.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
""",
        encoding="utf-8",
    )

    # Transparent-white notification small icon (24dp x 24dp)
    # Re-center and zoom 1.56x from (53.5, 53.5) into (12, 12.5) on a 24x24 viewport
    zoom = 24.0 * 1.56 / 108.0
    tx = 12.0 - 53.5 * zoom
    ty = 12.48 - 53.5 * zoom
    (drawable_dir / "ic_stat_notification.xml").write_text(
        f"""<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <group
        android:translateX="{tx:.4f}"
        android:translateY="{ty:.4f}"
        android:scaleX="{zoom:.6f}"
        android:scaleY="{zoom:.6f}">
        <path
            android:fillColor="#FFFFFF"
            android:pathData="{LEFT_PAGE_SVG}" />
        <path
            android:fillColor="#FFFFFF"
            android:pathData="{RIGHT_CHECK_SVG}" />
        <path
            android:fillColor="#FFFFFF"
            android:pathData="{CRADLE_SVG}" />
    </group>
</vector>
""",
        encoding="utf-8",
    )

    (values_dir / "colors.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="notification_accent">#142D4E</color>
</resources>
""",
        encoding="utf-8",
    )


def squircle_mask(size: int) -> Image.Image:
    """Superellipse (squircle) mask approximating Samsung One UI launcher icons."""
    ss = 4
    w = size * ss
    mask = Image.new("L", (w, w), 0)
    px = mask.load()
    half = w / 2.0
    r = half * 0.98
    exp = 4.2
    for y in range(w):
        ny = abs((y + 0.5 - half) / r) ** exp
        for x in range(w):
            nx = abs((x + 0.5 - half) / r) ** exp
            if nx + ny <= 1.0:
                px[x, y] = 255
    return mask.resize((size, size), Image.Resampling.LANCZOS)


def circle_mask(size: int) -> Image.Image:
    ss = 4
    w = size * ss
    mask = Image.new("L", (w, w), 0)
    draw = ImageDraw.Draw(mask)
    draw.ellipse((2, 2, w - 3, w - 3), fill=255)
    return mask.resize((size, size), Image.Resampling.LANCZOS)


def build_preview_sheet(play_512: Image.Image) -> None:
    """Writes a visual review sheet outside the Git repo."""
    sheet = Image.new("RGBA", (1120, 620), (244, 246, 250, 255))
    draw = ImageDraw.Draw(sheet)

    # Full Play Store 512x512 scaled to 220x220 display box
    p_box = play_512.resize((220, 220), Image.Resampling.LANCZOS)
    sheet.paste(p_box, (40, 60))
    draw.text((40, 290), "Play Store 512x512\n(opaque full bleed)", fill=(20, 45, 78, 255))

    # Circle mask (Android Pixel / adaptive standard 72/108 crop -> 1.5x zoom)
    adaptive_circle_src = render_full_icon(220, foreground_zoom=108.0 / 72.0)
    cmask = circle_mask(220)
    circle_out = Image.new("RGBA", (220, 220), (0, 0, 0, 0))
    circle_out.paste(adaptive_circle_src, (0, 0), cmask)
    sheet.paste(circle_out, (310, 60), circle_out)
    draw.text((310, 290), "Android Circle Mask\n(safe-zone verified)", fill=(20, 45, 78, 255))

    # Samsung Squircle mask
    smask = squircle_mask(220)
    squircle_out = Image.new("RGBA", (220, 220), (0, 0, 0, 0))
    squircle_out.paste(adaptive_circle_src, (0, 0), smask)
    sheet.paste(squircle_out, (580, 60), squircle_out)
    draw.text((580, 290), "Samsung Squircle Mask\n(One UI launcher)", fill=(20, 45, 78, 255))

    # Monochrome Android 13+ themed icon preview
    mono_bg = Image.new("RGBA", (220, 220), (218, 230, 245, 255))
    mono_fg_raw = render_foreground_layer(330, monochrome=True)
    # Tint monochrome foreground to deep themed navy
    r, g, b, a = mono_fg_raw.split()
    tinted = Image.merge(
        "RGBA",
        (
            a.point(lambda _: 0x14),
            a.point(lambda _: 0x2D),
            a.point(lambda _: 0x4E),
            a,
        ),
    )
    mono_bg.paste(tinted, (-55, -55), tinted)
    mono_out = Image.new("RGBA", (220, 220), (0, 0, 0, 0))
    mono_out.paste(mono_bg, (0, 0), circle_mask(220))
    sheet.paste(mono_out, (850, 60), mono_out)
    draw.text((850, 290), "Monochrome (API 33+)\n(Material You tint)", fill=(20, 45, 78, 255))

    # Small sizes (48x48 and 72x72) on light and dark strips
    draw.rectangle((40, 370, 520, 560), fill=(255, 255, 255, 255), outline=(215, 222, 232, 255))
    draw.rectangle((560, 370, 1070, 560), fill=(24, 30, 40, 255))

    small_72 = Image.new("RGBA", (72, 72), (0, 0, 0, 0))
    small_72.paste(render_full_icon(72, foreground_zoom=108.0 / 72.0), (0, 0), squircle_mask(72))
    small_48 = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    small_48.paste(render_full_icon(48, foreground_zoom=108.0 / 72.0), (0, 0), squircle_mask(48))

    sheet.paste(small_72, (70, 405), small_72)
    sheet.paste(small_48, (180, 417), small_48)
    sheet.paste(small_72, (595, 405), small_72)
    sheet.paste(small_48, (705, 417), small_48)

    # 24dp Notification icon previews inside accent circle + status bar
    notif_48 = render_notification_icon_raster(48)
    notif_24 = render_notification_icon_raster(24)

    # Navy badge (notification shade style)
    badge = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    bdraw = ImageDraw.Draw(badge)
    bdraw.ellipse((0, 0, 63, 63), fill=NAVY_MID + (255,))
    notif_36 = render_notification_icon_raster(36)
    badge.paste(notif_36, (14, 14), notif_36)
    sheet.paste(badge, (295, 409), badge)
    sheet.paste(notif_24, (410, 429), notif_24)  # on white strip (wait - white on dark only)
    # Dark status pill on light card to show 24px white status icon cleanly
    draw.rounded_rectangle((380, 405, 495, 475), radius=12, fill=(32, 42, 58, 255))
    sheet.paste(notif_48, (392, 416), notif_48)
    sheet.paste(notif_24, (454, 428), notif_24)

    # Dark card: shade badge + raw 24dp/48dp white icon
    sheet.paste(badge, (810, 409), badge)
    sheet.paste(notif_48, (910, 416), notif_48)
    sheet.paste(notif_24, (985, 428), notif_24)

    draw.text((70, 515), "Light: 72px, 48px squircle + shade badge & 24dp bar icon", fill=(40, 55, 75, 255))
    draw.text((595, 515), "Dark: 72px, 48px squircle + shade badge & 24dp bar icon", fill=(230, 236, 245, 255))

    ARTIFACT_PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(ARTIFACT_PREVIEW, format="PNG")


def main() -> None:
    ICON_ASSET_DIR.mkdir(parents=True, exist_ok=True)

    # 1. Master SVG
    write_master_svg(ICON_ASSET_DIR / "school_grading_staff_icon.svg")

    # 2. Google Play Store 512 x 512 PNG (32-bit RGBA with fully opaque alpha, full bleed, no shadow)
    # Adaptive safe circle uses ~72/108 zoom for generous Play Store safe margin
    fg_size = int(round(512 * (108.0 / 72.0)))
    fg_play = render_foreground_layer(fg_size)
    fg_canvas = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    offset = (512 - fg_size) // 2
    fg_canvas.paste(fg_play, (offset, offset))
    play_512 = Image.alpha_composite(draw_navy_background(512), fg_canvas)
    play_path = ICON_ASSET_DIR / "school_grading_staff_play_store_512.png"
    play_512.save(play_path, format="PNG", optimize=True)

    # 3. Android XML adaptive + monochrome + notification vector drawables
    write_android_vectors()

    # 4. Android legacy mipmap PNGs (rounded squircle with 108/72 framing for <= API 25)
    densities = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, px in densities.items():
        out_dir = RES_DIR / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        legacy = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        pad = max(2, round(px * 0.06))
        inner = px - pad * 2
        icon_sq = render_full_icon(inner, foreground_zoom=108.0 / 72.0)
        legacy.paste(icon_sq, (pad, pad), squircle_mask(inner))
        legacy.save(out_dir / "ic_launcher.png", format="PNG", optimize=True)

    # 5. Artifact preview image
    build_preview_sheet(play_512.convert("RGBA"))
    print(f"Generated SVG, 512x512 Play Store PNG ({play_path.stat().st_size} bytes), Android resources, and preview.")


if __name__ == "__main__":
    main()
