"""Generate distinct School Grading Admin icons (book + check mark + gold Admin shield).

Keeps Staff Android launcher icons untouched while producing tracked Admin web/desktop assets:
  - Tracked SVG: mobile/assets/icon/admin/school_grading_admin_icon.svg
  - Squircle RGBA PNGs (transparent outer corners): 512, 192, 32 (favicon)
  - Full-bleed maskable RGBA PNGs (PWA): 512, 192
  - Multi-size Windows ICO (16..256 RGBA): mobile/assets/icon/admin/school_grading_admin.ico
  - Preview sheet in artifact directory for visual inspection
"""

from __future__ import annotations

import sys
from pathlib import Path
from PIL import Image, ImageDraw

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import generate_launcher_icons as staff_icons  # noqa: E402

ROOT = TOOLS_DIR.parent
ADMIN_ICON_DIR = ROOT / "mobile" / "assets" / "icon" / "admin"
ARTIFACT_PREVIEW = Path(
    r"C:\Users\hp\.gemini\antigravity-cli\brain\c44777f6-4290-49ee-a4df-83c425b53868\admin_icon_preview.png"
)

# Gold Admin shield palette (pairs with AppColors.primary navy & Staff check green)
NAVY_HALO_RGBA = (0x0E, 0x21, 0x3B, 255)
NAVY_HALO_HEX = "#0E213B"
SHIELD_GOLD_RGBA = (0xF5, 0xB8, 0x20, 255)
SHIELD_GOLD_HEX = "#F5B820"
SHIELD_HIGHLIGHT_RGBA = (0xFF, 0xDD, 0x6B, 255)
SHIELD_HIGHLIGHT_HEX = "#FFDD6B"
SHIELD_RIM_RGBA = (0xC6, 0x82, 0x0A, 255)
SHIELD_RIM_HEX = "#C6820A"
SHIELD_CORE_RGBA = (0x14, 0x2D, 0x4E, 255)
SHIELD_CORE_HEX = "#142D4E"


def _scale_pt(pt, scale: float, ox: float, oy: float):
    return (ox + pt[0] * scale, oy + pt[1] * scale)


def _shield_poly(cx: float, cy: float, half_w: float, top_offset: float, bottom_offset: float):
    """Smooth pointed heraldic shield polygon around (cx, cy)."""
    top_y = cy - top_offset
    shoulder_y = cy - top_offset * 0.62
    mid_y = cy + bottom_offset * 0.16
    tip_y = cy + bottom_offset

    left_curve = staff_icons.sample_cubic(
        (cx - half_w, shoulder_y),
        (cx - half_w, mid_y + (tip_y - mid_y) * 0.34),
        (cx - half_w * 0.56, tip_y - (tip_y - mid_y) * 0.24),
        (cx, tip_y),
        20,
    )
    right_curve = staff_icons.sample_cubic(
        (cx, tip_y),
        (cx + half_w * 0.56, tip_y - (tip_y - mid_y) * 0.24),
        (cx + half_w, mid_y + (tip_y - mid_y) * 0.34),
        (cx + half_w, shoulder_y),
        20,
    )
    top_left = (cx - half_w * 0.88, top_y + top_offset * 0.18)
    top_center = (cx, top_y)
    top_right = (cx + half_w * 0.88, top_y + top_offset * 0.18)
    return [top_center, top_right, (cx + half_w, shoulder_y)] + list(reversed(right_curve))[1:-1] + [
        (cx, tip_y)
    ] + list(reversed(left_curve))[1:-1] + [(cx - half_w, shoulder_y), top_left]


def _shield_left_sheen_poly(cx: float, cy: float, half_w: float, top_offset: float, bottom_offset: float):
    """Left vertical half of the gold shield for subtle two-tone depth."""
    top_y = cy - top_offset
    shoulder_y = cy - top_offset * 0.62
    mid_y = cy + bottom_offset * 0.16
    tip_y = cy + bottom_offset
    left_curve = staff_icons.sample_cubic(
        (cx - half_w, shoulder_y),
        (cx - half_w, mid_y + (tip_y - mid_y) * 0.34),
        (cx - half_w * 0.56, tip_y - (tip_y - mid_y) * 0.24),
        (cx, tip_y),
        20,
    )
    return [
        (cx, top_y),
        (cx, tip_y),
    ] + list(reversed(left_curve))[1:-1] + [
        (cx - half_w, shoulder_y),
        (cx - half_w * 0.88, top_y + top_offset * 0.18),
    ]


def render_admin_foreground_layer(size: int, padding_scale: float = 1.0) -> Image.Image:
    """Renders book+check shifted subtly up-left plus gold Admin shield in bottom-right."""
    ss = 8
    w = size * ss
    layer = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    # Global scale around canvas center (54, 54) in 108-unit vector coordinates
    u = w / 108.0

    def map_point(x: float, y: float):
        sx = 54.0 + (x - 54.0) * padding_scale
        sy = 54.0 + (y - 54.0) * padding_scale
        return (sx * u, sy * u)

    # Open book + green check slightly scaled down & nudged up-left for shield clearance
    book_scale = 0.85
    book_ox, book_oy = 46.8 - 54.0 * book_scale, 47.6 - 54.0 * book_scale

    lp = [map_point(*_scale_pt(p, book_scale, book_ox, book_oy)) for p in staff_icons.left_page_poly()]
    rc = [map_point(*_scale_pt(p, book_scale, book_ox, book_oy)) for p in staff_icons.right_check_poly()]
    rh = [map_point(*_scale_pt(p, book_scale, book_ox, book_oy)) for p in staff_icons.right_highlight_poly()]
    cradle = [
        map_point(*_scale_pt(p, book_scale, book_ox, book_oy)) for p in staff_icons.CRADLE_POLY_108
    ]

    draw.polygon(lp, fill=staff_icons.LEFT_PAGE_RGBA)
    draw.polygon(rc, fill=staff_icons.RIGHT_CHECK_RGBA)
    draw.polygon(rh, fill=staff_icons.RIGHT_HIGHLIGHT_RGBA)
    draw.polygon(cradle, fill=staff_icons.CRADLE_RGBA)

    # Prominent gold Admin shield in bottom-right corner
    scx, scy = 74.0, 72.0
    halo_poly = [
        map_point(x, y) for x, y in _shield_poly(scx, scy, half_w=19.8, top_offset=18.2, bottom_offset=22.4)
    ]
    outer_rim = [
        map_point(x, y) for x, y in _shield_poly(scx, scy, half_w=16.5, top_offset=15.0, bottom_offset=18.8)
    ]
    gold_body = [
        map_point(x, y) for x, y in _shield_poly(scx, scy, half_w=14.9, top_offset=13.5, bottom_offset=17.0)
    ]
    left_sheen = [
        map_point(x, y)
        for x, y in _shield_left_sheen_poly(scx, scy, half_w=14.9, top_offset=13.5, bottom_offset=17.0)
    ]
    inner_crest = [
        map_point(x, y) for x, y in _shield_poly(scx, scy, half_w=6.8, top_offset=6.0, bottom_offset=8.2)
    ]

    draw.polygon(halo_poly, fill=NAVY_HALO_RGBA)
    draw.polygon(outer_rim, fill=SHIELD_RIM_RGBA)
    draw.polygon(gold_body, fill=SHIELD_GOLD_RGBA)
    draw.polygon(left_sheen, fill=SHIELD_HIGHLIGHT_RGBA)
    # Bold navy keyhole/crest center stays legible at 16x16 and 32x32
    draw.polygon(inner_crest, fill=SHIELD_CORE_RGBA)

    return layer.resize((size, size), Image.Resampling.LANCZOS)


def render_admin_full_icon(size: int, foreground_zoom: float = 1.0) -> Image.Image:
    """Renders opaque navy background + Admin foreground onto square canvas."""
    bg = staff_icons.draw_navy_background(size)
    fg = render_admin_foreground_layer(size, padding_scale=foreground_zoom)
    out = Image.alpha_composite(bg, fg)
    r, g, b, a = out.split()
    return Image.merge("RGBA", (r, g, b, Image.new("L", (size, size), 255)))


def render_admin_squircle_icon(size: int, foreground_zoom: float = 1.08) -> Image.Image:
    """Renders rounded-square (squircle-like) Admin icon with transparent corners for Windows ICO & web UI."""
    ss = 4 if size <= 64 else 2
    hi = size * ss
    base = render_admin_full_icon(hi, foreground_zoom=foreground_zoom)

    pad = max(1, int(round(hi * 0.03)))
    radius = max(4, int(round((hi - 2 * pad) * 0.24)))
    mask = Image.new("L", (hi, hi), 0)
    mdraw = ImageDraw.Draw(mask)
    mdraw.rounded_rectangle([pad, pad, hi - pad - 1, hi - pad - 1], radius=radius, fill=255)

    out = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    out.paste(base, (0, 0), mask)

    # Crisp subtle gold-tinted inner edge for dark taskbars/browser tabs
    border = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    bdraw = ImageDraw.Draw(border)
    stroke_w = max(1, int(round(hi * 0.018)))
    bdraw.rounded_rectangle(
        [pad, pad, hi - pad - 1, hi - pad - 1],
        radius=radius,
        outline=(0x31, 0x59, 0x8F, 220),
        width=stroke_w,
    )
    out = Image.alpha_composite(out, border)
    return out.resize((size, size), Image.Resampling.LANCZOS)


def write_multi_size_ico(path: Path, sizes=(16, 24, 32, 48, 64, 128, 256)) -> None:
    """Writes a Windows-compatible multi-size ICO using classic 32-bit BMP DIB frames.

    BMP DIB frames (XOR BGRA + 1bpp AND mask) decode reliably in Windows Explorer
    Desktop shortcuts, legacy GDI+ System.Drawing.Icon, and modern browsers.
    """
    imgs: list[Image.Image] = []
    for sz in sizes:
        zoom = 1.14 if sz <= 32 else 1.08
        imgs.append(render_admin_squircle_icon(sz, foreground_zoom=zoom))

    largest = imgs[-1]
    largest.save(
        path,
        format="ICO",
        bitmap_format="bmp",
        append_images=imgs[:-1],
    )


def generate_svg(path: Path) -> None:
    """Writes tracked SVG master icon matching the Python raster renderer."""
    book_scale = 0.85
    book_ox, book_oy = 46.8 - 54.0 * book_scale, 47.6 - 54.0 * book_scale

    def path_from_pts(pts):
        return staff_icons.poly_to_svg_path(pts)

    lp = path_from_pts([_scale_pt(p, book_scale, book_ox, book_oy) for p in staff_icons.left_page_poly()])
    rc = path_from_pts([_scale_pt(p, book_scale, book_ox, book_oy) for p in staff_icons.right_check_poly()])
    rh = path_from_pts([_scale_pt(p, book_scale, book_ox, book_oy) for p in staff_icons.right_highlight_poly()])
    cradle = path_from_pts([_scale_pt(p, book_scale, book_ox, book_oy) for p in staff_icons.CRADLE_POLY_108])

    scx, scy = 74.0, 72.0
    halo = path_from_pts(_shield_poly(scx, scy, 19.8, 18.2, 22.4))
    rim = path_from_pts(_shield_poly(scx, scy, 16.5, 15.0, 18.8))
    body = path_from_pts(_shield_poly(scx, scy, 14.9, 13.5, 17.0))
    sheen = path_from_pts(_shield_left_sheen_poly(scx, scy, 14.9, 13.5, 17.0))
    crest = path_from_pts(_shield_poly(scx, scy, 6.8, 6.0, 8.2))

    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 108 108">
  <defs>
    <radialGradient id="navyBg" cx="50%" cy="42%" r="72%">
      <stop offset="0%" stop-color="#1D4170"/>
      <stop offset="55%" stop-color="#142D4E"/>
      <stop offset="100%" stop-color="#0E213B"/>
    </radialGradient>
  </defs>
  <rect x="3" y="3" width="102" height="102" rx="24" fill="url(#navyBg)" stroke="#31598F" stroke-width="1.8"/>
  <path d="{lp}" fill="{staff_icons.LEFT_PAGE_HEX}"/>
  <path d="{rc}" fill="{staff_icons.RIGHT_CHECK_HEX}"/>
  <path d="{rh}" fill="{staff_icons.RIGHT_HIGHLIGHT_HEX}"/>
  <path d="{cradle}" fill="{staff_icons.CRADLE_HEX}"/>
  <path d="{halo}" fill="{NAVY_HALO_HEX}"/>
  <path d="{rim}" fill="{SHIELD_RIM_HEX}"/>
  <path d="{body}" fill="{SHIELD_GOLD_HEX}"/>
  <path d="{sheen}" fill="{SHIELD_HIGHLIGHT_HEX}"/>
  <path d="{crest}" fill="{SHIELD_CORE_HEX}"/>
</svg>
'''
    path.write_text(svg, encoding="utf-8")


def write_preview_sheet(path: Path) -> None:
    """Writes visual comparison sheet comparing Admin icon vs Staff icon at multiple sizes."""
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet = Image.new("RGBA", (920, 420), (242, 245, 249, 255))
    draw = ImageDraw.Draw(sheet)

    draw.text((28, 18), "Staff Icon (Book + Check)", fill=(20, 45, 78, 255))
    draw.text((310, 18), "Admin Squircle (Light BG)", fill=(20, 45, 78, 255))
    draw.text((600, 18), "Admin Sizes (Dark Tab / Taskbar)", fill=(20, 45, 78, 255))

    staff_240 = staff_icons.render_full_icon(240, foreground_zoom=1.06)
    sheet.paste(staff_240, (28, 48))

    admin_240 = render_admin_squircle_icon(240, foreground_zoom=1.08)
    sheet.alpha_composite(admin_240, (310, 48))

    # Dark strip simulating browser tab bar & Windows dark taskbar
    draw.rounded_rectangle([600, 48, 892, 288], radius=16, fill=(32, 34, 37, 255))
    x = 626
    for sz in (128, 64, 32, 16):
        zoom = 1.14 if sz <= 32 else 1.08
        ic = render_admin_squircle_icon(sz, foreground_zoom=zoom)
        y = 168 - sz // 2
        sheet.alpha_composite(ic, (x, y))
        x += sz + 14

    # Small light-surface sizes
    draw.text((310, 305), "Admin maskable 96px:", fill=(20, 45, 78, 255))
    sheet.alpha_composite(render_admin_full_icon(72, foreground_zoom=1.0), (500, 305))
    sheet.alpha_composite(render_admin_squircle_icon(48, foreground_zoom=1.08), (600, 316))
    sheet.alpha_composite(render_admin_squircle_icon(32, foreground_zoom=1.14), (668, 324))
    sheet.alpha_composite(render_admin_squircle_icon(16, foreground_zoom=1.14), (716, 332))

    sheet.save(path, format="PNG")


def main() -> None:
    ADMIN_ICON_DIR.mkdir(parents=True, exist_ok=True)

    generate_svg(ADMIN_ICON_DIR / "school_grading_admin_icon.svg")
    render_admin_squircle_icon(512, foreground_zoom=1.08).save(
        ADMIN_ICON_DIR / "school_grading_admin_512.png", format="PNG"
    )
    render_admin_squircle_icon(192, foreground_zoom=1.08).save(
        ADMIN_ICON_DIR / "school_grading_admin_192.png", format="PNG"
    )
    render_admin_squircle_icon(32, foreground_zoom=1.14).save(
        ADMIN_ICON_DIR / "school_grading_admin_favicon_32.png", format="PNG"
    )
    render_admin_full_icon(512, foreground_zoom=0.92).save(
        ADMIN_ICON_DIR / "school_grading_admin_maskable_512.png", format="PNG"
    )
    render_admin_full_icon(192, foreground_zoom=0.92).save(
        ADMIN_ICON_DIR / "school_grading_admin_maskable_192.png", format="PNG"
    )
    write_multi_size_ico(ADMIN_ICON_DIR / "school_grading_admin.ico")
    write_preview_sheet(ARTIFACT_PREVIEW)

    print("Generated Admin icon assets in", ADMIN_ICON_DIR)


if __name__ == "__main__":
    main()
