"""
tools/contrast_check.py — WCAG 2.1 colour contrast checker for app_theme.dart
============================================================================
Computes the exact relative luminance and contrast ratio for every B&W
colour pair defined in app/lib/theme/app_theme.dart (#FFFFFF, #000000,
#595959, #E6E6E6).
"""


def _srgb_to_linear(c: int) -> float:
    v = c / 255.0
    return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4


def luminance(hex_color: str) -> float:
    h = hex_color.lstrip("#")
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    return 0.2126 * _srgb_to_linear(r) + 0.7152 * _srgb_to_linear(g) + 0.0722 * _srgb_to_linear(b)


def contrast_ratio(fg: str, bg: str) -> float:
    l1, l2 = luminance(fg), luminance(bg)
    lighter, darker = max(l1, l2), min(l1, l2)
    return (lighter + 0.05) / (darker + 0.05)


PAIRS = [
    ("Light: primary text on white",       "#000000", "#FFFFFF", 4.5),
    ("Light: muted text on white",         "#595959", "#FFFFFF", 4.5),
    ("Light: white text on primary btn",   "#FFFFFF", "#000000", 4.5),
    ("Light: white text on secondary",     "#FFFFFF", "#595959", 4.5),
    ("Light: black text on light grey",    "#000000", "#E6E6E6", 4.5),
    ("Light: dark grey text on light grey","#595959", "#E6E6E6", 4.5),
    ("Dark: primary text on black",        "#FFFFFF", "#000000", 4.5),
    ("Dark: muted text on black",          "#E6E6E6", "#000000", 4.5),
    ("Dark: black text on primary btn",    "#000000", "#FFFFFF", 4.5),
    ("Dark: white text on dark grey card", "#FFFFFF", "#595959", 4.5),
    ("Dark: black text on light grey",     "#000000", "#E6E6E6", 4.5),
]

if __name__ == "__main__":
    print(f"{'Pair':<40} {'FG':<9} {'BG':<9} {'Ratio':>6} {'Min':>5} {'Pass'}")
    print("-" * 78)
    all_ok = True
    for name, fg, bg, req in PAIRS:
        ratio = contrast_ratio(fg, bg)
        ok = ratio >= req
        if not ok:
            all_ok = False
        print(f"{name:<40} {fg:<9} {bg:<9} {ratio:6.2f} {req:5.1f} {'PASS' if ok else 'FAIL'}")
    raise SystemExit(0 if all_ok else 1)
