"""
tools/contrast_check.py — WCAG 2.1 colour contrast checker for app_theme.dart
============================================================================
Computes the exact relative luminance and contrast ratio for every colour
pair defined in app/lib/theme/app_theme.dart.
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
    ("Light: body text on light bg",      "#14171A", "#F6F7F9", 4.5),
    ("Light: white text on primary",      "#FFFFFF", "#0B6B4F", 4.5),
    ("Light: primary on white card",      "#0B6B4F", "#FFFFFF", 4.5),
    ("Light: accent amber on white",      "#B45309", "#FFFFFF", 4.5),
    ("Light: error red on white",         "#B42318", "#FFFFFF", 4.5),
    ("Dark: body text on dark bg",        "#EEF1F4", "#11151A", 4.5),
    ("Dark: primary green on dark bg",    "#34C28F", "#11151A", 4.5),
    ("Dark: dark text on primary btn",    "#11151A", "#34C28F", 4.5),
    ("Dark: body text on dark card",      "#EEF1F4", "#1E2535", 4.5),
    ("HighContrast: white on black",      "#FFFFFF", "#000000", 4.5),
    ("HighContrast: black on white",      "#000000", "#FFFFFF", 4.5),
    ("HighContrast: yellow focus on blk", "#FFE000", "#000000", 3.0),
]

if __name__ == "__main__":
    print(f"{'Pair':<36} {'FG':<9} {'BG':<9} {'Ratio':>6} {'Min':>5} {'Pass'}")
    print("-" * 74)
    all_ok = True
    for name, fg, bg, req in PAIRS:
        ratio = contrast_ratio(fg, bg)
        ok = ratio >= req
        if not ok:
            all_ok = False
        print(f"{name:<36} {fg:<9} {bg:<9} {ratio:6.2f} {req:5.1f} {'PASS' if ok else 'FAIL'}")
    raise SystemExit(0 if all_ok else 1)
