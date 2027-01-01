#!/usr/bin/env python3
"""Generate Sources/HNCore/Models/ThemeCatalog.swift with 4 built-in Toilet Hacker themes
and all 50 Apollo-Reborn gallery themes, calibrated for comfortable long-form reading."""

from __future__ import annotations

import colorsys
import json
import os
import pathlib
import subprocess

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT_PATH = REPO_ROOT / "Sources/HNCore/Models/ThemeCatalog.swift"
APOLLO_CACHE = pathlib.Path("/tmp/apollo-theme-inspect/repo")
THEMES_DIR = APOLLO_CACHE / "theme-gallery/themes"


def ensure_apollo_themes() -> pathlib.Path:
    if THEMES_DIR.is_dir() and len(list(THEMES_DIR.glob("*.json"))) >= 50:
        return THEMES_DIR
    APOLLO_CACHE.parent.mkdir(parents=True, exist_ok=True)
    if not APOLLO_CACHE.exists():
        subprocess.run(
            [
                "git",
                "clone",
                "--depth",
                "1",
                "--filter=blob:none",
                "--sparse",
                "https://github.com/Apollo-Reborn/Apollo-Reborn.git",
                str(APOLLO_CACHE),
            ],
            check=True,
        )
    subprocess.run(
        ["git", "-C", str(APOLLO_CACHE), "sparse-checkout", "set", "theme-gallery/themes"],
        check=True,
    )
    return THEMES_DIR


def hex_to_rgb(hex_str: str) -> tuple[float, float, float]:
    h = hex_str.lstrip("#")
    v = int(h, 16)
    return ((v >> 16) & 255) / 255.0, ((v >> 8) & 255) / 255.0, (v & 255) / 255.0


def rgb_to_int(rgb: tuple[float, float, float]) -> int:
    r = max(0, min(255, int(round(rgb[0] * 255.0))))
    g = max(0, min(255, int(round(rgb[1] * 255.0))))
    b = max(0, min(255, int(round(rgb[2] * 255.0))))
    return (r << 16) | (g << 8) | b


def fmt_hex(value: int) -> str:
    return f"0x{value:06X}"


def rel_lum(rgb: tuple[float, float, float]) -> float:
    def lin(c: float) -> float:
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4

    return 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])


def contrast(a: tuple[float, float, float], b: tuple[float, float, float]) -> float:
    l1, l2 = rel_lum(a), rel_lum(b)
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)


def blend(
    a: tuple[float, float, float], b: tuple[float, float, float], t: float
) -> tuple[float, float, float]:
    return (
        a[0] + (b[0] - a[0]) * t,
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
    )


def cap_saturation(rgb: tuple[float, float, float], max_s: float) -> tuple[float, float, float]:
    h, s, v = colorsys.rgb_to_hsv(*rgb)
    if s > max_s:
        s = max_s
    return colorsys.hsv_to_rgb(h, s, v)


def tune_contrast(
    fg: tuple[float, float, float],
    bgs: list[tuple[float, float, float]],
    target_ratio: float,
    is_dark: bool,
    max_ratio: float | None = None,
    max_saturation: float | None = None,
) -> tuple[float, float, float]:
    base = cap_saturation(fg, max_saturation) if max_saturation is not None else fg
    h, s, _ = colorsys.rgb_to_hsv(*base)

    # Search lightness/value cleanly along the hue axis so text stays authentic and readable.
    def min_c(c: tuple[float, float, float]) -> float:
        return min(contrast(c, bg) for bg in bgs)

    current = base
    cur_c = min_c(current)
    if cur_c >= target_ratio and (max_ratio is None or cur_c <= max_ratio):
        return current

    # Try pure HSV value sweep first, then blend gently toward neutral white/near-black if needed.
    neutral = (0.96, 0.96, 0.97) if is_dark else (0.07, 0.07, 0.08)

    if cur_c < target_ratio:
        if is_dark:
            # First lift V up to 1.0, then desaturate toward crisp off-white only as much as needed.
            for step in range(1, 61):
                t = step / 60.0
                cand = blend(current, neutral, t)
                if min_c(cand) >= target_ratio:
                    return cand
            return neutral
        else:
            # Deepen V down toward near-black while keeping subtle theme tint.
            for step in range(1, 61):
                t = step / 60.0
                cand = blend(current, neutral, t)
                if min_c(cand) >= target_ratio:
                    return cand
            return neutral

    # If max_ratio is specified and contrast is too high (e.g. muted/tertiary text), pull gently toward bg.
    if max_ratio is not None and cur_c > max_ratio:
        anchor_bg = bgs[0]
        target_mid = (target_ratio + max_ratio) * 0.5
        best = current
        best_diff = abs(cur_c - target_mid)
        for step in range(1, 61):
            t = step / 60.0
            cand = blend(current, anchor_bg, t)
            c_val = min_c(cand)
            if c_val >= target_ratio:
                diff = abs(c_val - target_mid)
                if diff < best_diff:
                    best = cand
                    best_diff = diff
        return best

    return colorsys.hsv_to_rgb(h, s, colorsys.rgb_to_hsv(*current)[2])


def build_rails(
    accent_rgb: tuple[float, float, float], bgs: list[tuple[float, float, float]], is_dark: bool
) -> list[int]:
    ah, a_s, _ = colorsys.rgb_to_hsv(*accent_rgb)
    # Harmonious 6-step hue progression anchored to the theme's signature accent.
    hue_offsets = [0.0, 0.52, 0.34, 0.78, 0.12, 0.90]
    rails: list[int] = []
    sat = min(0.68, max(0.36, a_s)) if is_dark else min(0.72, max(0.42, a_s))
    base_v = 0.86 if is_dark else 0.66
    for offset in hue_offsets:
        rh = (ah + offset) % 1.0
        raw = colorsys.hsv_to_rgb(rh, sat, base_v)
        tuned = tune_contrast(raw, bgs, target_ratio=3.0, is_dark=is_dark)
        rails.append(rgb_to_int(tuned))
    return rails


def calibrate_variant(raw: dict[str, str], is_dark: bool) -> dict[str, object]:
    bg = hex_to_rgb(raw["background"])
    surface = hex_to_rgb(raw["card"])
    elevated = hex_to_rgb(raw.get("raised", raw["card"]))
    text_raw = hex_to_rgb(raw["text"])
    muted_raw = hex_to_rgb(raw["mutedText"])
    accent_raw = hex_to_rgb(raw["accent"])

    # If a "dark" theme has a mid-toned background (e.g. Fairy Floss #46425B) where even
    # white text cannot reach 10.5:1, gently deepen bg/surface/elevated along the same hue.
    if is_dark:
        h, s, v = colorsys.rgb_to_hsv(*bg)
        white_ref = (0.96, 0.96, 0.97)
        if contrast(white_ref, surface) < 9.2 or contrast(white_ref, bg) < 11.0:
            scale = 0.68
            bg = colorsys.hsv_to_rgb(h, min(s, 0.34), v * scale)
            sh, ss, sv = colorsys.rgb_to_hsv(*surface)
            surface = colorsys.hsv_to_rgb(sh, min(ss, 0.34), sv * scale)
            eh, es, ev = colorsys.rgb_to_hsv(*elevated)
            elevated = colorsys.hsv_to_rgb(eh, min(es, 0.34), ev * (scale + 0.08))

    bgs = [bg, surface]

    # Ensure primary text stays calm in chroma and hits AAA clarity (>= 10.5:1) against both bg & surface.
    max_text_s = 0.15 if is_dark else 0.22
    primary = tune_contrast(
        text_raw, bgs, target_ratio=10.5, is_dark=is_dark, max_saturation=max_text_s
    )
    muted_primary = tune_contrast(
        text_raw,
        bgs,
        target_ratio=7.4,
        max_ratio=8.6,
        is_dark=is_dark,
        max_saturation=max_text_s,
    )
    if rgb_to_int(muted_primary) == rgb_to_int(primary):
        muted_primary = blend(primary, bg, 0.16)
    secondary = tune_contrast(
        muted_raw,
        bgs,
        target_ratio=5.4,
        max_ratio=7.2,
        is_dark=is_dark,
        max_saturation=0.26,
    )
    tertiary = tune_contrast(
        muted_raw,
        bgs,
        target_ratio=3.9,
        max_ratio=4.6,
        is_dark=is_dark,
        max_saturation=0.20,
    )

    separator = blend(bg, primary, 0.14 if is_dark else 0.12)
    code_bg = blend(surface, primary, 0.06 if is_dark else 0.05)

    # Preserve each theme's iconic accent hue, adjusting lightness only if contrast < 4.5:1.
    accent = tune_contrast(accent_raw, bgs, target_ratio=4.5, is_dark=is_dark)
    quote_border = blend(accent, separator, 0.55)
    rails = build_rails(accent, bgs, is_dark=is_dark)

    return {
        "background": rgb_to_int(bg),
        "surface": rgb_to_int(surface),
        "elevatedSurface": rgb_to_int(elevated),
        "primaryText": rgb_to_int(primary),
        "mutedPrimaryText": rgb_to_int(muted_primary),
        "secondaryText": rgb_to_int(secondary),
        "tertiaryText": rgb_to_int(tertiary),
        "separator": rgb_to_int(separator),
        "accent": rgb_to_int(accent),
        "codeBackground": rgb_to_int(code_bg),
        "quoteBorder": rgb_to_int(quote_border),
        "rails": rails,
    }


POPULAR_SLUGS = {
    "dracula",
    "catppuccin-latte",
    "catppuccin-macchiato",
    "catppuccin-mocha",
    "nord",
    "tokyo-night",
    "tokyo-night-storm",
    "tokyo-night-moon",
    "gruvbox-dark",
    "gruvbox-material",
    "solarized-dark",
    "solarized-light",
    "ros-pine",
    "ros-pine-moon",
    "ros-pine-dawn",
    "one-dark-pro",
    "atom-one-dark",
    "github-dark",
    "github-light",
    "github-dark-dimmed",
    "kanagawa-wave",
    "kanagawa-dragon",
    "monokai-pro",
    "monokai-classic",
}

WARM_SLUGS = {
    "ayu-dark",
    "ayu-mirage",
    "everforest-dark",
    "everforest-light",
    "horizon",
    "material-darker",
    "sublime-mariana",
    "visual-studio-dark-plus",
    "jetbrains-darcula",
}

VIBRANT_SLUGS = {
    "cyberpunk-2077",
    "fairy-floss",
    "laserwave",
    "radical",
    "shades-of-purple",
    "snazzy",
    "synthwave-84",
    "poimandres",
}


def category_for(slug: str) -> str:
    if slug in POPULAR_SLUGS:
        return "popular"
    if slug in WARM_SLUGS:
        return "warm"
    if slug in VIBRANT_SLUGS:
        return "vibrant"
    return "cool"


def format_variant(v: dict[str, object], indent: str) -> str:
    rails_str = ", ".join(fmt_hex(r) for r in v["rails"])  # type: ignore[union-attr]
    return "\n".join(
        [
            f"{indent}ThemeVariantTokens(",
            f"{indent}    background: {fmt_hex(v['background'])},",  # type: ignore[arg-type]
            f"{indent}    surface: {fmt_hex(v['surface'])},",  # type: ignore[arg-type]
            f"{indent}    elevatedSurface: {fmt_hex(v['elevatedSurface'])},",  # type: ignore[arg-type]
            f"{indent}    primaryText: {fmt_hex(v['primaryText'])},",  # type: ignore[arg-type]
            f"{indent}    mutedPrimaryText: {fmt_hex(v['mutedPrimaryText'])},",  # type: ignore[arg-type]
            f"{indent}    secondaryText: {fmt_hex(v['secondaryText'])},",  # type: ignore[arg-type]
            f"{indent}    tertiaryText: {fmt_hex(v['tertiaryText'])},",  # type: ignore[arg-type]
            f"{indent}    separator: {fmt_hex(v['separator'])},",  # type: ignore[arg-type]
            f"{indent}    accent: {fmt_hex(v['accent'])},",  # type: ignore[arg-type]
            f"{indent}    codeBackground: {fmt_hex(v['codeBackground'])},",  # type: ignore[arg-type]
            f"{indent}    quoteBorder: {fmt_hex(v['quoteBorder'])},",  # type: ignore[arg-type]
            f"{indent}    rails: [{rails_str}]",
            f"{indent})",
        ]
    )


def built_in_themes() -> list[dict[str, object]]:
    light_default = {
        "background": 0xFFFFFF,
        "surface": 0xF6F6F8,
        "elevatedSurface": 0xEFEFF2,
        "primaryText": 0x141416,
        "mutedPrimaryText": 0x3A3C42,
        "secondaryText": 0x5B5E68,
        "tertiaryText": 0x767985,
        "separator": 0xE5E5EC,
        "accent": 0xC94F00,
        "codeBackground": 0xF2F3F5,
        "quoteBorder": 0xD2D4DC,
        "rails": [0xEA580C, 0x2563EB, 0x059669, 0x7C3AED, 0xD97706, 0xDB2777],
    }
    paper = {
        "background": 0xFAF6EE,
        "surface": 0xF2ECE0,
        "elevatedSurface": 0xEFE7D8,
        "primaryText": 0x241F1A,
        "mutedPrimaryText": 0x453E36,
        "secondaryText": 0x62584B,
        "tertiaryText": 0x7C7163,
        "separator": 0xE1D8C6,
        "accent": 0xBD4800,
        "codeBackground": 0xEDE5D5,
        "quoteBorder": 0xCBBFA9,
        "rails": [0xC2410C, 0x1D4ED8, 0x047857, 0x6D28D9, 0xB45309, 0xBE185D],
    }
    dark_default = {
        "background": 0x121316,
        "surface": 0x1B1D22,
        "elevatedSurface": 0x23262D,
        "primaryText": 0xF2F3F5,
        "mutedPrimaryText": 0xC5C8D1,
        "secondaryText": 0x9CA0AA,
        "tertiaryText": 0x7A7E89,
        "separator": 0x282B33,
        "accent": 0xFF7A2F,
        "codeBackground": 0x1E2027,
        "quoteBorder": 0x3C414E,
        "rails": [0xFF7A2F, 0x3B82F6, 0x10B981, 0xA855F7, 0xF59E0B, 0xEC4899],
    }
    oled = {
        "background": 0x000000,
        "surface": 0x101114,
        "elevatedSurface": 0x181A1F,
        "primaryText": 0xF5F5F7,
        "mutedPrimaryText": 0xC2C5CD,
        "secondaryText": 0x989BA5,
        "tertiaryText": 0x747883,
        "separator": 0x22252C,
        "accent": 0xFF7A2F,
        "codeBackground": 0x14161B,
        "quoteBorder": 0x353944,
        "rails": [0xFF7A2F, 0x3B82F6, 0x10B981, 0xA855F7, 0xF59E0B, 0xEC4899],
    }
    return [
        {
            "id": "default-light",
            "name": "Default Light",
            "category": "builtIn",
            "isBuiltIn": True,
            "usesCustomAccentByDefault": True,
            "light": light_default,
            "dark": dark_default,
        },
        {
            "id": "paper",
            "name": "Paper",
            "category": "builtIn",
            "isBuiltIn": True,
            "usesCustomAccentByDefault": True,
            "light": paper,
            "dark": dark_default,
        },
        {
            "id": "default-dark",
            "name": "Default Dark",
            "category": "builtIn",
            "isBuiltIn": True,
            "usesCustomAccentByDefault": True,
            "light": light_default,
            "dark": dark_default,
        },
        {
            "id": "oled-black",
            "name": "OLED Black",
            "category": "builtIn",
            "isBuiltIn": True,
            "usesCustomAccentByDefault": True,
            "light": light_default,
            "dark": oled,
        },
    ]


def swift_escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"')


def main() -> None:
    themes_dir = ensure_apollo_themes()
    entries = built_in_themes()

    for path in sorted(themes_dir.glob("*.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        slug = data["slug"]
        name = data["name"]
        light = calibrate_variant(data["input"]["light"], is_dark=False)
        dark = calibrate_variant(data["input"]["dark"], is_dark=True)
        entries.append(
            {
                "id": slug,
                "name": name,
                "category": category_for(slug),
                "isBuiltIn": False,
                "usesCustomAccentByDefault": False,
                "light": light,
                "dark": dark,
            }
        )

    lines: list[str] = [
        "import Foundation",
        "",
        "// Generated by scripts/generate_theme_catalog.py.",
        "// Contains 4 built-in Toilet Hacker themes and all 50 Apollo-Reborn gallery themes,",
        "// calibrated for calm, high-contrast long-form reading.",
        "",
        "public struct ThemeVariantTokens: Sendable, Equatable {",
        "    public let background: UInt32",
        "    public let surface: UInt32",
        "    public let elevatedSurface: UInt32",
        "    public let primaryText: UInt32",
        "    public let mutedPrimaryText: UInt32",
        "    public let secondaryText: UInt32",
        "    public let tertiaryText: UInt32",
        "    public let separator: UInt32",
        "    public let accent: UInt32",
        "    public let codeBackground: UInt32",
        "    public let quoteBorder: UInt32",
        "    public let rails: [UInt32]",
        "",
        "    public init(",
        "        background: UInt32,",
        "        surface: UInt32,",
        "        elevatedSurface: UInt32,",
        "        primaryText: UInt32,",
        "        mutedPrimaryText: UInt32,",
        "        secondaryText: UInt32,",
        "        tertiaryText: UInt32,",
        "        separator: UInt32,",
        "        accent: UInt32,",
        "        codeBackground: UInt32,",
        "        quoteBorder: UInt32,",
        "        rails: [UInt32]",
        "    ) {",
        "        self.background = background",
        "        self.surface = surface",
        "        self.elevatedSurface = elevatedSurface",
        "        self.primaryText = primaryText",
        "        self.mutedPrimaryText = mutedPrimaryText",
        "        self.secondaryText = secondaryText",
        "        self.tertiaryText = tertiaryText",
        "        self.separator = separator",
        "        self.accent = accent",
        "        self.codeBackground = codeBackground",
        "        self.quoteBorder = quoteBorder",
        "        self.rails = rails",
        "    }",
        "}",
        "",
        "public enum ThemeCategory: String, CaseIterable, Sendable, Identifiable {",
        "    case builtIn",
        "    case popular",
        "    case warm",
        "    case cool",
        "    case vibrant",
        "",
        "    public var id: String { rawValue }",
        "",
        "    public var title: String {",
        "        switch self {",
        '        case .builtIn: "Classic"',
        '        case .popular: "Popular"',
        '        case .warm: "Warm"',
        '        case .cool: "Cool"',
        '        case .vibrant: "Vibrant"',
        "        }",
        "    }",
        "}",
        "",
        "public struct AppThemeDefinition: Identifiable, Sendable, Equatable {",
        "    public let id: String",
        "    public let name: String",
        "    public let category: ThemeCategory",
        "    public let isBuiltIn: Bool",
        "    public let usesCustomAccentByDefault: Bool",
        "    public let light: ThemeVariantTokens",
        "    public let dark: ThemeVariantTokens",
        "",
        "    public init(",
        "        id: String,",
        "        name: String,",
        "        category: ThemeCategory,",
        "        isBuiltIn: Bool,",
        "        usesCustomAccentByDefault: Bool,",
        "        light: ThemeVariantTokens,",
        "        dark: ThemeVariantTokens",
        "    ) {",
        "        self.id = id",
        "        self.name = name",
        "        self.category = category",
        "        self.isBuiltIn = isBuiltIn",
        "        self.usesCustomAccentByDefault = usesCustomAccentByDefault",
        "        self.light = light",
        "        self.dark = dark",
        "    }",
        "}",
        "",
        "public enum ThemeCatalog {",
        "    public static let defaultLightID = \"default-light\"",
        "    public static let defaultDarkID = \"default-dark\"",
        "",
        "    public static let all: [AppThemeDefinition] = [",
    ]

    for entry in entries:
        lines.extend(
            [
                "        AppThemeDefinition(",
                f'            id: "{swift_escape(str(entry["id"]))}",',
                f'            name: "{swift_escape(str(entry["name"]))}",',
                f'            category: .{entry["category"]},',
                f'            isBuiltIn: {"true" if entry["isBuiltIn"] else "false"},',
                f'            usesCustomAccentByDefault: {"true" if entry["usesCustomAccentByDefault"] else "false"},',
                "            light:",
                format_variant(entry["light"], "            "),  # type: ignore[arg-type]
                "            ,",
                "            dark:",
                format_variant(entry["dark"], "            "),  # type: ignore[arg-type]
                "        ),",
            ]
        )

    lines.extend(
        [
            "    ]",
            "",
            "    public static let byID: [String: AppThemeDefinition] = Dictionary(",
            "        uniqueKeysWithValues: all.map { ($0.id, $0) }",
            "    )",
            "",
            "    public static func theme(forID id: String, fallbackIsDark: Bool) -> AppThemeDefinition {",
            "        if let found = byID[id] {",
            "            return found",
            "        }",
            "        let fallbackID = fallbackIsDark ? defaultDarkID : defaultLightID",
            "        return byID[fallbackID] ?? all[0]",
            "    }",
            "}",
            "",
        ]
    )

    OUT_PATH.write_text("\n".join(lines), encoding="utf-8")
    print(f"Generated {OUT_PATH} with {len(entries)} themes.")


if __name__ == "__main__":
    main()
