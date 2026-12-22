#!/usr/bin/env python3
"""Generate the minimalist 2-page A4 PDF cheat sheet for agy-profiles.

Usage:
    uv run --with reportlab --with pymupdf python docs/generate_cheatsheet.py
    uv run --with reportlab python docs/generate_cheatsheet.py --out path/to/output.pdf
"""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Sequence

from reportlab.lib.colors import HexColor
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen.canvas import Canvas

# ---------------------------------------------------------------------------
# Page geometry & minimalist editorial palette
# ---------------------------------------------------------------------------
PAGE_W, PAGE_H = A4  # 210 x 297 mm (595.28 x 841.89 pt)
MARGIN_X = 13.5 * mm
MARGIN_TOP = 12.0 * mm
MARGIN_BOTTOM = 10.5 * mm
CONTENT_W = PAGE_W - 2 * MARGIN_X
LEFT = MARGIN_X
RIGHT = PAGE_W - MARGIN_X
TOP = PAGE_H - MARGIN_TOP
FOOTER_Y = MARGIN_BOTTOM + 3.0

# Neutral editorial palette + single restrained slate-teal accent
INK = HexColor("#111827")        # Primary text
SLATE = HexColor("#374151")      # Secondary body text
MUTED = HexColor("#6B7280")      # Captions, metadata, comments
FAINT = HexColor("#9CA3AF")      # Footers, subtle labels
RULE = HexColor("#E5E7EB")       # Hairline dividers
RULE_STRONG = HexColor("#CBD5E1")
CODE_BG = HexColor("#F8FAFC")    # Subtle code-block tint
CODE_BORDER = HexColor("#E2E8F0")
CARD_BG = HexColor("#FFFFFF")
ACCENT = HexColor("#0F766E")     # Restrained slate-teal accent
ACCENT_SOFT = HexColor("#F0FDFA")
ACCENT_BORDER = HexColor("#CCFBF1")
WHITE = HexColor("#FFFFFF")

# ---------------------------------------------------------------------------
# Font registration (Windows crisp sans/mono with portable fallback)
# ---------------------------------------------------------------------------
FONT_SANS = "Helvetica"
FONT_SANS_BOLD = "Helvetica-Bold"
FONT_SANS_ITALIC = "Helvetica-Oblique"
FONT_SANS_SEMI = "Helvetica-Bold"
FONT_MONO = "Courier"
FONT_MONO_BOLD = "Courier-Bold"


def register_fonts() -> None:
    """Register Segoe UI + Consolas when available, else keep Helvetica/Courier."""
    global FONT_SANS, FONT_SANS_BOLD, FONT_SANS_ITALIC, FONT_SANS_SEMI
    global FONT_MONO, FONT_MONO_BOLD

    win_fonts = Path(r"C:\Windows\Fonts")
    candidates = {
        "SegoeUI": win_fonts / "segoeui.ttf",
        "SegoeUIBold": win_fonts / "segoeuib.ttf",
        "SegoeUIItalic": win_fonts / "segoeuii.ttf",
        "SegoeUISemibold": win_fonts / "seguisb.ttf",
        "Consolas": win_fonts / "consola.ttf",
        "ConsolasBold": win_fonts / "consolab.ttf",
    }

    loaded = {}
    for name, path in candidates.items():
        if path.is_file():
            try:
                pdfmetrics.registerFont(TTFont(name, str(path)))
                loaded[name] = True
            except Exception:
                loaded[name] = False

    if loaded.get("SegoeUI") and loaded.get("SegoeUIBold"):
        FONT_SANS = "SegoeUI"
        FONT_SANS_BOLD = "SegoeUIBold"
        FONT_SANS_ITALIC = "SegoeUIItalic" if loaded.get("SegoeUIItalic") else "SegoeUI"
        FONT_SANS_SEMI = "SegoeUISemibold" if loaded.get("SegoeUISemibold") else "SegoeUIBold"

    if loaded.get("Consolas"):
        FONT_MONO = "Consolas"
        FONT_MONO_BOLD = "ConsolasBold" if loaded.get("ConsolasBold") else "Consolas"


# ---------------------------------------------------------------------------
# Minimalist drawing primitives
# ---------------------------------------------------------------------------
def sw(text: str, font: str, size: float) -> float:
    return pdfmetrics.stringWidth(text, font, size)


def wrap_text(text: str, font: str, size: float, max_w: float) -> list[str]:
    """Word-wrap text cleanly to fit max_w."""
    words = text.split()
    if not words:
        return []
    lines: list[str] = []
    cur = words[0]
    for word in words[1:]:
        trial = f"{cur} {word}"
        if sw(trial, font, size) <= max_w:
            cur = trial
        else:
            lines.append(cur)
            cur = word
    lines.append(cur)
    return lines


def draw_wrapped(
    c: Canvas,
    text: str,
    x: float,
    y: float,
    font: str,
    size: float,
    color: HexColor,
    max_w: float,
    leading: float,
) -> float:
    """Draw wrapped text downward from baseline y; return y after last line."""
    c.setFont(font, size)
    c.setFillColor(color)
    for line in wrap_text(text, font, size, max_w):
        c.drawString(x, y, line)
        y -= leading
    return y


def draw_rich_line(
    c: Canvas,
    segments: Sequence[tuple[str, str, float, HexColor]],
    x: float,
    y: float,
) -> float:
    """Draw inline mixed-font segments on a single baseline; return final x."""
    cur_x = x
    for text, font, size, color in segments:
        c.setFont(font, size)
        c.setFillColor(color)
        c.drawString(cur_x, y, text)
        cur_x += sw(text, font, size)
    return cur_x


def draw_section_heading(c: Canvas, num: str, title: str, y: float, right_note: str = "") -> float:
    """Draw a clean editorial section label: '01 / INSTALL & REQUIREMENTS' + rule."""
    c.setFont(FONT_MONO_BOLD, 8.0)
    c.setFillColor(ACCENT)
    prefix = f"{num} / "
    c.drawString(LEFT, y, prefix)

    title_x = LEFT + sw(prefix, FONT_MONO_BOLD, 8.0)
    c.setFont(FONT_SANS_BOLD, 8.3)
    c.setFillColor(INK)
    c.drawString(title_x, y, title.upper())

    if right_note:
        c.setFont(FONT_SANS, 6.7)
        c.setFillColor(MUTED)
        c.drawRightString(RIGHT, y + 0.3, right_note)

    rule_y = y - 4.2
    c.setStrokeColor(RULE)
    c.setLineWidth(0.55)
    c.line(LEFT, rule_y, RIGHT, rule_y)

    c.setStrokeColor(ACCENT)
    c.setLineWidth(1.1)
    c.line(LEFT, rule_y, LEFT + 22, rule_y)
    return rule_y - 9.5


def draw_code_block(
    c: Canvas,
    x: float,
    y_top: float,
    w: float,
    lines: Sequence[str | tuple[str, str]],
    font_size: float = 6.9,
    leading: float = 10.2,
    pad_x: float = 7.5,
    pad_y: float = 6.0,
    left_accent: bool = False,
) -> float:
    """Draw a subtle neutral code block.

    Each item in lines is either a plain code string or (code_part, comment_part).
    Comment strings render in MUTED color for easy scannability.
    Returns bottom y coordinate.
    """
    h = pad_y * 2 + (len(lines) - 1) * leading + font_size * 0.95
    y_bot = y_top - h

    c.setFillColor(CODE_BG)
    c.setStrokeColor(CODE_BORDER)
    c.setLineWidth(0.5)
    c.roundRect(x, y_bot, w, h, 2.5, stroke=1, fill=1)

    if left_accent:
        c.setFillColor(ACCENT)
        c.rect(x, y_bot + 1.5, 1.8, h - 3.0, stroke=0, fill=1)

    cur_y = y_top - pad_y - font_size * 0.72
    for item in lines:
        if isinstance(item, tuple):
            code, comment = item
            cur_x = x + pad_x
            if code.startswith("#"):
                c.setFont(FONT_MONO, font_size)
                c.setFillColor(MUTED)
                c.drawString(cur_x, cur_y, code)
                cur_x += sw(code, FONT_MONO, font_size)
            else:
                c.setFont(FONT_MONO, font_size)
                c.setFillColor(INK)
                c.drawString(cur_x, cur_y, code)
                cur_x += sw(code, FONT_MONO, font_size)
            if comment:
                c.setFont(FONT_MONO, font_size - 0.15)
                c.setFillColor(MUTED)
                c.drawString(cur_x, cur_y, comment)
        else:
            c.setFont(FONT_MONO, font_size)
            c.setFillColor(MUTED if item.lstrip().startswith("#") else INK)
            c.drawString(x + pad_x, cur_y, item)
        cur_y -= leading

    return y_bot


def draw_footer(c: Canvas, page_num: int, total_pages: int = 2) -> None:
    line_y = FOOTER_Y + 9.5
    c.setStrokeColor(RULE)
    c.setLineWidth(0.5)
    c.line(LEFT, line_y, RIGHT, line_y)

    c.setFont(FONT_SANS, 6.6)
    c.setFillColor(MUTED)
    c.drawString(LEFT, FOOTER_Y, "github.com/razban96/agy-profiles")

    c.setFillColor(FAINT)
    c.drawCentredString(PAGE_W / 2.0, FOOTER_Y, "MIT License  ·  Windows 10/11  ·  PowerShell 7+")

    c.setFont(FONT_SANS_SEMI, 6.6)
    c.setFillColor(SLATE)
    c.drawRightString(RIGHT, FOOTER_Y, f"Page {page_num} / {total_pages}")


def draw_arrow_head(c: Canvas, x: float, y: float, direction: str = "down", size: float = 3.0) -> None:
    p = c.beginPath()
    if direction == "down":
        p.moveTo(x, y)
        p.lineTo(x - size * 0.72, y + size * 1.15)
        p.lineTo(x + size * 0.72, y + size * 1.15)
    elif direction == "right":
        p.moveTo(x, y)
        p.lineTo(x - size * 1.15, y + size * 0.72)
        p.lineTo(x - size * 1.15, y - size * 0.72)
    p.close()
    c.drawPath(p, stroke=0, fill=1)


# ---------------------------------------------------------------------------
# Page 1 — Setup, Accounts & Architecture
# ---------------------------------------------------------------------------
def build_page_1(c: Canvas) -> None:
    y = TOP

    # --- Header ---
    c.setFont(FONT_SANS_BOLD, 21.5)
    c.setFillColor(INK)
    c.drawString(LEFT, y - 16, "agy-profiles")

    # Subtle accent square dot beside title
    title_w = sw("agy-profiles", FONT_SANS_BOLD, 21.5)
    c.setFillColor(ACCENT)
    c.circle(LEFT + title_w + 6.5, y - 12.2, 2.2, stroke=0, fill=1)

    c.setFont(FONT_SANS, 8.7)
    c.setFillColor(SLATE)
    c.drawString(LEFT, y - 29.5, "Multi-Account Isolation for Google Antigravity CLI on Windows")

    # Right-aligned reference tag
    tag_text = "Windows  ·  PowerShell 7+  ·  A4 Reference"
    tag_w = sw(tag_text, FONT_SANS_SEMI, 6.7) + 12
    tag_h = 14.5
    tag_x = RIGHT - tag_w
    tag_y = y - 17.5
    c.setFillColor(ACCENT_SOFT)
    c.setStrokeColor(ACCENT_BORDER)
    c.setLineWidth(0.55)
    c.roundRect(tag_x, tag_y, tag_w, tag_h, 2.5, stroke=1, fill=1)
    c.setFont(FONT_SANS_SEMI, 6.7)
    c.setFillColor(ACCENT)
    c.drawString(tag_x + 6, tag_y + 4.8, tag_text)

    c.setFont(FONT_MONO, 6.6)
    c.setFillColor(MUTED)
    c.drawRightString(RIGHT, y - 29.5, "github.com/razban96/agy-profiles")

    # Clean header divider
    hdr_rule_y = y - 38.5
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.6)
    c.line(LEFT, hdr_rule_y, RIGHT, hdr_rule_y)
    c.setStrokeColor(ACCENT)
    c.setLineWidth(1.8)
    c.line(LEFT, hdr_rule_y, LEFT + 52, hdr_rule_y)

    # --- 01 / Install & Requirements ---
    y = hdr_rule_y - 14.0
    y = draw_section_heading(c, "01", "Install & Requirements", y)

    # Requirements horizontal metadata bar
    req_h = 22.0
    req_y_bot = y - req_h
    c.setFillColor(CODE_BG)
    c.setStrokeColor(RULE)
    c.setLineWidth(0.5)
    c.roundRect(LEFT, req_y_bot, CONTENT_W, req_h, 2.5, stroke=1, fill=1)

    reqs = [
        ("OS", "Windows 10 / 11", 0.21),
        ("SHELL", "PowerShell 7+ (pwsh)", 0.24),
        ("CLI", "agy.exe in PATH", 0.20),
        ("OPTIONAL", "wt.exe  ·  Developer Mode (auto fallback)", 0.35),
    ]
    rx = LEFT + 8
    for idx, (label, val, frac) in enumerate(reqs):
        col_w = CONTENT_W * frac
        if idx > 0:
            c.setStrokeColor(RULE)
            c.setLineWidth(0.5)
            c.line(rx - 6, req_y_bot + 4.5, rx - 6, req_y_bot + req_h - 4.5)
        c.setFont(FONT_SANS_BOLD, 5.9)
        c.setFillColor(ACCENT)
        c.drawString(rx, req_y_bot + 13.0, label)
        c.setFont(FONT_SANS, 7.1)
        c.setFillColor(INK)
        c.drawString(rx, req_y_bot + 4.9, val)
        rx += col_w

    y = req_y_bot - 9.0

    # Two-column clone/install + uninstall/update
    gap = 10.0
    left_w = CONTENT_W * 0.635
    right_w = CONTENT_W - left_w - gap
    right_x = LEFT + left_w + gap

    c.setFont(FONT_SANS_SEMI, 7.0)
    c.setFillColor(SLATE)
    c.drawString(LEFT, y, "Clone & Install")
    c.drawString(right_x, y, "Update / Uninstall")
    y_cards = y - 4.8

    b1_bot = draw_code_block(
        c, LEFT, y_cards, left_w,
        [
            "git clone https://github.com/razban96/agy-profiles.git",
            "cd agy-profiles",
            (".\\install.ps1", "          # adds marked block to $PROFILE"),
            ("# Optional flags:", " -Copy | -ProfilePath <path> | -WhatIf"),
        ],
        font_size=6.7, leading=10.3, pad_x=7.5, pad_y=6.0, left_accent=True,
    )
    b2_bot = draw_code_block(
        c, right_x, y_cards, right_w,
        [
            ("git pull", "             # pull latest"),
            (".\\uninstall.ps1", "      # clean remove"),
            "# Optional: -ProfilePath | -WhatIf",
            "# Keeps saved ~/.agy-profiles data",
        ],
        font_size=6.7, leading=10.3, pad_x=7.5, pad_y=6.0,
    )

    y = min(b1_bot, b2_bot) - 7.5
    draw_rich_line(c, [
        ("Installer note: ", FONT_SANS_SEMI, 6.8, SLATE),
        ("install.ps1 writes an idempotent ", FONT_SANS, 6.8, MUTED),
        ("# >>> agy-profiles >>>", FONT_MONO, 6.5, SLATE),
        (" ... ", FONT_SANS, 6.8, MUTED),
        ("# <<< agy-profiles <<<", FONT_MONO, 6.5, SLATE),
        (" block in $PROFILE. Restart pwsh or dot-source $PROFILE to load.", FONT_SANS, 6.8, MUTED),
    ], LEFT, y)

    # --- 02 / Save & Manage Accounts ---
    y -= 15.5
    y = draw_section_heading(c, "02", "Save & Manage Accounts", y, right_note="Each profile stores its own OAuth token file")

    steps = [
        (
            "1",
            "Create & sign into your first isolated profile",
            "Auto-initializes ~/.agy-profiles/work with shared links and launches browser OAuth. Use --no-browser on headless/SSH sessions.",
            [
                ("agy-profile work login", "                # browser OAuth (auto-inits profile)"),
                ("agy-profile work login --no-browser", "   # prints URL + paste code instead"),
            ],
        ),
        (
            "2",
            "Confirm your default account stayed untouched",
            "The 'default' profile unsets AGY_CLI_FORCE_FILE_TOKEN_STORAGE and continues reading Windows Credential Manager.",
            [
                ("agy-profile default login --status", "    # checks gemini:antigravity-unified"),
            ],
        ),
        (
            "3",
            "Add a second isolated account",
            "Repeat with any name matching ^[a-zA-Z0-9_-]+$ (for example: personal, client, staging). Zero credential overwrite.",
            [
                ("agy-profile personal login", "            # independent token file store"),
            ],
        ),
        (
            "4",
            "Inspect all accounts, quotas & link health",
            "Queries login status and usage JSON in parallel across all profiles. Add -SkipUsage for a quick auth + link check.",
            [
                ("agy-status", "                            # alias for agy-profiles-status"),
                ("agy-status -SkipUsage -Name work,personal", ""),
            ],
        ),
    ]

    for num, title, desc, code_lines in steps:
        # Small circle step badge
        cx = LEFT + 6.5
        cy = y - 3.0
        c.setFillColor(ACCENT_SOFT)
        c.setStrokeColor(ACCENT)
        c.setLineWidth(0.75)
        c.circle(cx, cy, 6.2, stroke=1, fill=1)
        c.setFont(FONT_SANS_BOLD, 6.8)
        c.setFillColor(ACCENT)
        c.drawCentredString(cx, cy - 2.4, num)

        tx = LEFT + 18.0
        c.setFont(FONT_SANS_BOLD, 7.8)
        c.setFillColor(INK)
        c.drawString(tx, y - 4.8, title)

        y_desc = y - 13.0
        y_after = draw_wrapped(c, desc, tx, y_desc, FONT_SANS, 6.85, MUTED, CONTENT_W - 18.0, 8.6)
        b_bot = draw_code_block(
            c, tx, y_after + 2.5, CONTENT_W - 18.0, code_lines,
            font_size=6.7, leading=9.3, pad_x=7.0, pad_y=4.0,
        )
        y = b_bot - 6.2

    # Mini sample output preview of agy-status
    tx = LEFT + 18.0
    sw_w = CONTENT_W - 18.0
    c.setFont(FONT_SANS_SEMI, 6.3)
    c.setFillColor(FAINT)
    c.drawString(tx, y + 1.5, "SAMPLE OUTPUT  ·  agy-status")
    y_tbl_top = y - 2.8
    sample_lines = [
        ("Profile   Account               Weekly             FiveHour           ClaudeGPT        Links", True),
        ("default   you@example.com       84% (12.05 14:00)  96% (05.05 18:30)  W:90% 5h:100%    system", False),
        ("* work    work@example.com      62% (11.05 09:00)  78% (05.05 16:45)  W:75% 5h:80%     OK (5/5)", False),
        ("personal  personal@example.com  95% (12.05 20:00)  100% (05.05 19:00) W:100% 5h:100%   OK (5/5)", False),
    ]
    row_h = 8.8
    tbl_h = 7.5 + len(sample_lines) * row_h
    tbl_bot = y_tbl_top - tbl_h
    c.setFillColor(CODE_BG)
    c.setStrokeColor(CODE_BORDER)
    c.setLineWidth(0.5)
    c.roundRect(tx, tbl_bot, sw_w, tbl_h, 2.5, stroke=1, fill=1)

    sy = y_tbl_top - 9.6
    for line, is_hdr in sample_lines:
        c.setFont(FONT_MONO_BOLD if is_hdr else FONT_MONO, 6.0)
        if is_hdr:
            c.setFillColor(ACCENT)
        elif line.startswith("* "):
            c.setFillColor(INK)
        else:
            c.setFillColor(SLATE)
        c.drawString(tx + 7.5, sy, line)
        if is_hdr:
            c.setStrokeColor(RULE_STRONG)
            c.setLineWidth(0.45)
            c.line(tx + 7.5, sy - 2.5, tx + sw_w - 7.5, sy - 2.5)
        sy -= row_h

    # --- 03 / How Isolation Works (Minimalist Vector Diagram) ---
    y = tbl_bot - 14.5
    y = draw_section_heading(c, "03", "How Isolation Works", y, right_note="Shared config, isolated credentials & history")

    diag_top = y
    diag_h = 208.0
    diag_bot = diag_top - diag_h

    # Subtle outer container frame
    c.setFillColor(WHITE)
    c.setStrokeColor(RULE)
    c.setLineWidth(0.6)
    c.roundRect(LEFT, diag_bot, CONTENT_W, diag_h, 3.5, stroke=1, fill=1)

    # Top entry node: agy-profile <name> [args...]
    entry_w = 216.0
    entry_h = 22.5
    entry_x = LEFT + (CONTENT_W - entry_w) / 2.0
    entry_y = diag_top - 9.0 - entry_h
    c.setFillColor(INK)
    c.roundRect(entry_x, entry_y, entry_w, entry_h, 3.0, stroke=0, fill=1)
    c.setFont(FONT_MONO_BOLD, 7.6)
    c.setFillColor(WHITE)
    c.drawCentredString(entry_x + entry_w / 2.0, entry_y + 11.4, "agy-profile <name> [args...]")
    c.setFont(FONT_SANS, 5.65)
    c.setFillColor(HexColor("#D1D5DB"))
    c.drawCentredString(entry_x + entry_w / 2.0, entry_y + 3.9, "prepends --no-server unless --server is passed")

    # Branching connector coordinates
    mid_x = LEFT + CONTENT_W / 2.0
    split_y = entry_y - 9.5

    def_w = 166.0
    def_x = LEFT + 14.0
    def_cx = def_x + def_w / 2.0

    iso_w = CONTENT_W - def_w - 40.0
    iso_x = def_x + def_w + 12.0
    iso_cx = iso_x + iso_w / 2.0

    card_top = split_y - 10.5

    # Lines from entry -> split -> two columns
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.9)
    c.line(mid_x, entry_y, mid_x, split_y)
    c.line(def_cx, split_y, iso_cx, split_y)
    c.line(def_cx, split_y, def_cx, card_top)
    c.setStrokeColor(ACCENT)
    c.setLineWidth(1.0)
    c.line(mid_x, split_y, iso_cx, split_y)
    c.line(iso_cx, split_y, iso_cx, card_top)

    c.setFillColor(RULE_STRONG)
    draw_arrow_head(c, def_cx, card_top, "down", 3.0)
    c.setFillColor(ACCENT)
    draw_arrow_head(c, iso_cx, card_top, "down", 3.0)

    # Small branch labels on horizontal wire
    c.setFillColor(WHITE)
    lbl1 = " name = 'default' "
    lbl1_w = sw(lbl1, FONT_MONO, 5.8)
    c.rect(def_cx + (mid_x - def_cx - lbl1_w) / 2.0, split_y - 3.0, lbl1_w, 6.2, stroke=0, fill=1)
    c.setFont(FONT_MONO, 5.8)
    c.setFillColor(MUTED)
    c.drawCentredString(def_cx + (mid_x - def_cx) / 2.0, split_y - 1.8, "name = 'default'")

    c.setFillColor(WHITE)
    lbl2 = " name = '<name>' "
    lbl2_w = sw(lbl2, FONT_MONO_BOLD, 5.8)
    c.rect(mid_x + (iso_cx - mid_x - lbl2_w) / 2.0, split_y - 3.0, lbl2_w, 6.2, stroke=0, fill=1)
    c.setFont(FONT_MONO_BOLD, 5.8)
    c.setFillColor(ACCENT)
    c.drawCentredString(mid_x + (iso_cx - mid_x) / 2.0, split_y - 1.8, "name = '<name>'")

    # --- Left Column: default (System) ---
    def_h = 110.0
    def_bot = card_top - def_h
    c.setFillColor(CODE_BG)
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.7)
    c.roundRect(def_x, def_bot, def_w, def_h, 2.5, stroke=1, fill=1)

    # Header strip
    c.setFont(FONT_MONO_BOLD, 7.6)
    c.setFillColor(INK)
    c.drawString(def_x + 9, card_top - 13.5, "default")
    c.setFont(FONT_SANS, 6.2)
    c.setFillColor(MUTED)
    c.drawRightString(def_x + def_w - 9, card_top - 13.2, "System Profile")
    c.setStrokeColor(RULE)
    c.setLineWidth(0.5)
    c.line(def_x + 8, card_top - 18.0, def_x + def_w - 8, card_top - 18.0)

    def_groups = [
        ("ENV", "Unsets AGY_CLI_FORCE_FILE_TOKEN_STORAGE", None),
        ("HOME", "Original %USERPROFILE%\\.gemini", None),
        ("AUTH", "Windows Credential Manager", "gemini:antigravity-unified"),
        ("DATA", "Shared default history & settings", None),
    ]
    dy = card_top - 29.0
    for k, v, v2 in def_groups:
        c.setFont(FONT_SANS_BOLD, 5.4)
        c.setFillColor(MUTED)
        c.drawString(def_x + 9, dy, k)
        c.setFont(FONT_MONO if ("\\" in v or "FORCE" in v) else FONT_SANS, 5.7 if "FORCE" in v else 6.1)
        c.setFillColor(SLATE)
        c.drawString(def_x + 9, dy - 8.2, v)
        if v2:
            c.setFont(FONT_MONO, 5.95)
            c.setFillColor(ACCENT)
            c.drawString(def_x + 9, dy - 16.0, v2)
            dy -= 26.5
        else:
            dy -= 19.2

    # Small note neatly below default card, above legend separator
    c.setFont(FONT_SANS_ITALIC, 5.9)
    c.setFillColor(MUTED)
    c.drawCentredString(def_cx, def_bot - 12.0, "Never modified or deleted by agy-profile-rm")

    # --- Right Column: <name> (Isolated) ---
    env_h = 39.0
    env_bot = card_top - env_h
    c.setFillColor(ACCENT_SOFT)
    c.setStrokeColor(ACCENT)
    c.setLineWidth(0.75)
    c.roundRect(iso_x, env_bot, iso_w, env_h, 2.5, stroke=1, fill=1)

    c.setFont(FONT_MONO_BOLD, 7.6)
    c.setFillColor(ACCENT)
    c.drawString(iso_x + 9, card_top - 12.0, "~/.agy-profiles/<name>")
    c.setFont(FONT_SANS_SEMI, 6.0)
    c.setFillColor(ACCENT)
    c.drawRightString(iso_x + iso_w - 9, card_top - 11.7, "Isolated Runtime")

    c.setFont(FONT_MONO, 6.0)
    c.setFillColor(INK)
    c.drawString(iso_x + 9, card_top - 22.6, "USERPROFILE = HOME = <profileDir>")
    c.drawString(iso_x + 9, card_top - 31.4, "AGY_CLI_FORCE_FILE_TOKEN_STORAGE = '1'")

    # Sub-card geometry: slightly compact so legend rule has generous clearance
    sub_gap = 8.0
    sub_w = (iso_w - sub_gap) / 2.0
    sub_left_x = iso_x
    sub_right_x = iso_x + sub_w + sub_gap
    sub_left_cx = sub_left_x + sub_w / 2.0
    sub_right_cx = sub_right_x + sub_w / 2.0

    sub_split_y = env_bot - 6.5
    sub_top = sub_split_y - 8.0
    sub_h = 74.0
    sub_bot = sub_top - sub_h

    c.setStrokeColor(ACCENT)
    c.setLineWidth(0.75)
    c.line(iso_cx, env_bot, iso_cx, sub_split_y)
    c.line(sub_left_cx, sub_split_y, sub_right_cx, sub_split_y)
    c.line(sub_left_cx, sub_split_y, sub_left_cx, sub_top)
    c.setStrokeColor(RULE_STRONG)
    c.line(iso_cx, sub_split_y, sub_right_cx, sub_split_y)
    c.line(sub_right_cx, sub_split_y, sub_right_cx, sub_top)

    c.setFillColor(ACCENT)
    draw_arrow_head(c, sub_left_cx, sub_top, "down", 2.6)
    c.setFillColor(RULE_STRONG)
    draw_arrow_head(c, sub_right_cx, sub_top, "down", 2.6)

    # Sub-card 1: Shared Links (live to ~/.gemini)
    c.setFillColor(WHITE)
    c.setStrokeColor(ACCENT_BORDER)
    c.setLineWidth(0.75)
    c.roundRect(sub_left_x, sub_bot, sub_w, sub_h, 1.5, stroke=1, fill=1)
    c.setFillColor(ACCENT)
    c.rect(sub_left_x + 0.5, sub_top - 2.2, sub_w - 1.0, 2.2, stroke=0, fill=1)

    c.setFillColor(ACCENT)
    c.circle(sub_left_x + 9.5, sub_top - 11.2, 2.1, stroke=0, fill=1)
    c.setFont(FONT_SANS_BOLD, 6.7)
    c.setFillColor(INK)
    c.drawString(sub_left_x + 15.0, sub_top - 13.4, "Shared Links (live)")

    shared_lines = [
        ("JUNCTION (no admin)", True),
        ("  skills\\", False),
        ("  config\\skills\\", False),
        ("SYMLINK / HARDLINK / COPY", True),
        ("  GEMINI.md", False),
        ("  settings.json", False),
        ("  config\\mcp_config.json", False),
    ]
    ly = sub_top - 24.0
    for txt, is_subhdr in shared_lines:
        if is_subhdr:
            c.setFont(FONT_SANS_BOLD, 5.15)
            c.setFillColor(ACCENT)
            c.drawString(sub_left_x + 8.0, ly, txt)
            ly -= 7.8
        else:
            c.setFont(FONT_MONO, 5.85)
            c.setFillColor(SLATE)
            c.drawString(sub_left_x + 8.0, ly, txt)
            ly -= 7.5

    # Sub-card 2: Isolated per Profile
    c.setFillColor(WHITE)
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.75)
    c.roundRect(sub_right_x, sub_bot, sub_w, sub_h, 1.5, stroke=1, fill=1)
    c.setFillColor(SLATE)
    c.rect(sub_right_x + 0.5, sub_top - 2.2, sub_w - 1.0, 2.2, stroke=0, fill=1)

    c.setStrokeColor(SLATE)
    c.setLineWidth(0.9)
    c.circle(sub_right_x + 9.5, sub_top - 11.2, 2.1, stroke=1, fill=0)
    c.setFont(FONT_SANS_BOLD, 6.7)
    c.setFillColor(INK)
    c.drawString(sub_right_x + 15.0, sub_top - 13.4, "Isolated per Profile")

    iso_lines = [
        ("SEPARATE CREDENTIALS & STATE", True),
        ("  antigravity-oauth-token-", False),
        ("    unified*", False),
        ("  conversations\\", False),
        ("  brain\\", False),
        ("  conversation_summaries.db", False),
        ("  antigravity-cli\\settings.json", False),
    ]
    ly = sub_top - 24.0
    for txt, is_subhdr in iso_lines:
        if is_subhdr:
            c.setFont(FONT_SANS_BOLD, 5.15)
            c.setFillColor(MUTED)
            c.drawString(sub_right_x + 8.0, ly, txt)
            ly -= 7.8
        else:
            c.setFont(FONT_MONO, 5.75)
            c.setFillColor(SLATE)
            c.drawString(sub_right_x + 8.0, ly, txt)
            ly -= 7.5

    # Diagram bottom legend strip (well below both sub-cards and default note)
    leg_y = diag_bot + 7.2
    c.setStrokeColor(RULE)
    c.setLineWidth(0.45)
    c.line(LEFT + 12, leg_y + 9.8, RIGHT - 12, leg_y + 9.8)

    c.setFillColor(ACCENT)
    c.circle(LEFT + 16, leg_y + 2.0, 2.0, stroke=0, fill=1)
    c.setFont(FONT_SANS, 5.95)
    c.setFillColor(MUTED)
    c.drawString(LEFT + 22, leg_y, "Live shared link (prefers ~/.agents\\skills if present; follows rooted GEMINI.md symlink)")

    c.setStrokeColor(SLATE)
    c.setLineWidth(0.8)
    c.circle(RIGHT - 132, leg_y + 2.0, 2.0, stroke=1, fill=0)
    c.drawString(RIGHT - 126, leg_y, "Isolated state (copy-once CLI settings)")

    # --- 04 / Safety & Disclaimer ---
    y = diag_bot - 14.0
    y = draw_section_heading(c, "04", "Safety & Disclaimer", y)

    call_h = 59.0
    call_bot = y - call_h
    c.setFillColor(ACCENT_SOFT)
    c.setStrokeColor(ACCENT_BORDER)
    c.setLineWidth(0.55)
    c.roundRect(LEFT, call_bot, CONTENT_W, call_h, 2.5, stroke=1, fill=1)

    c.setFillColor(ACCENT)
    c.rect(LEFT, call_bot + 0.5, 2.8, call_h - 1.0, stroke=0, fill=1)

    cy_txt = y - 12.0
    draw_rich_line(c, [
        ("Undocumented internal flag: ", FONT_SANS_BOLD, 7.05, INK),
        ("AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1", FONT_MONO_BOLD, 6.6, ACCENT),
        (" is verified on Windows ", FONT_SANS, 6.95, SLATE),
        ("agy 1.6.2", FONT_MONO, 6.6, INK),
        (" to bypass the shared Credential Manager slot.", FONT_SANS, 6.95, SLATE),
    ], LEFT + 11.0, cy_txt)
    y_after_disc = draw_wrapped(
        c,
        "Future Antigravity CLI releases may change or remove this flag. Review Google's Terms of Service and test with a non-critical account first before relying on it for production or primary accounts.",
        LEFT + 11.0, cy_txt - 9.8, FONT_SANS, 6.7, SLATE, CONTENT_W - 22.0, 8.7,
    )
    draw_rich_line(c, [
        ("Concurrency & storage: ", FONT_SANS_BOLD, 6.8, INK),
        ("--no-server", FONT_MONO, 6.45, INK),
        (" is inserted automatically before subcommands to prevent local-server port collisions across parallel sessions.", FONT_SANS, 6.7, SLATE),
    ], LEFT + 11.0, y_after_disc - 3.0)
    draw_rich_line(c, [
        ("File-backed OAuth tokens reside under ", FONT_SANS, 6.7, SLATE),
        ("C:\\Users\\<you>\\.agy-profiles", FONT_MONO, 6.35, SLATE),
        (" - protect your Windows account and disk accordingly.", FONT_SANS, 6.7, SLATE),
    ], LEFT + 11.0, y_after_disc - 11.0)

    draw_footer(c, 1, 2)


# ---------------------------------------------------------------------------
# Page 2 — Command Reference, Workflows & Troubleshooting
# ---------------------------------------------------------------------------
def build_page_2(c: Canvas) -> None:
    y = TOP

    # --- Compact running header ---
    c.setFont(FONT_SANS_BOLD, 11.5)
    c.setFillColor(INK)
    c.drawString(LEFT, y - 10.5, "agy-profiles")
    t_w = sw("agy-profiles", FONT_SANS_BOLD, 11.5)
    c.setFont(FONT_SANS, 8.7)
    c.setFillColor(MUTED)
    c.drawString(LEFT + t_w + 5, y - 10.2, "/  Command Reference, Workflows & Troubleshooting")

    c.setFont(FONT_SANS_SEMI, 6.7)
    c.setFillColor(ACCENT)
    c.drawRightString(RIGHT, y - 9.8, "QUICK REFERENCE  ·  A4")

    hdr_rule_y = y - 17.5
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.55)
    c.line(LEFT, hdr_rule_y, RIGHT, hdr_rule_y)
    c.setStrokeColor(ACCENT)
    c.setLineWidth(1.5)
    c.line(LEFT, hdr_rule_y, LEFT + 38, hdr_rule_y)

    # --- 05 / Command Reference ---
    y = hdr_rule_y - 16.5
    y = draw_section_heading(c, "05", "Command Reference", y, right_note="8 exported commands + alias 'agy-status'")

    col1_w = 104.0
    col2_w = 200.0
    col3_w = CONTENT_W - col1_w - col2_w
    c1_x = LEFT + 5.0
    c2_x = LEFT + col1_w + 4.0
    c3_x = LEFT + col1_w + col2_w + 6.0

    # Table header row
    hdr_h = 16.0
    c.setFillColor(CODE_BG)
    c.rect(LEFT, y - hdr_h, CONTENT_W, hdr_h, stroke=0, fill=1)
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.65)
    c.line(LEFT, y, RIGHT, y)
    c.line(LEFT, y - hdr_h, RIGHT, y - hdr_h)

    c.setFont(FONT_SANS_BOLD, 6.2)
    c.setFillColor(ACCENT)
    c.drawString(c1_x, y - 10.5, "COMMAND")
    c.drawString(c2_x, y - 10.5, "SYNTAX & KEY FLAGS")
    c.drawString(c3_x, y - 10.5, "DESCRIPTION")

    commands = [
        (
            "agy-profile-init",
            "<name> | -All [-Relink] [-Quiet]",
            "Create profile folders, directory junctions, file links (with fallback), and copy-once CLI settings.",
        ),
        (
            "agy-profile",
            "[<name> [agy args...]]",
            "Run one isolated agy command. No [CmdletBinding], so short flags (-p, -c, -i, -r) pass through.",
        ),
        (
            "agy-use",
            "<name> [-Start] [-AgyArgs <str[]>]",
            "Bind current shell to <name>: defines agy, adds [agy:<name>] prompt tag, sets AGY_ACTIVE_PROFILE.",
        ),
        (
            "agy-unuse",
            "(no arguments)",
            "Clear active profile binding and restore original prompt, agy function, and window title.",
        ),
        (
            "agy-tab",
            "<name> | -All [-IncludeDefault] [-Split]\n[-Dir <path>] [-NoStart] [-AgyArgs] [-DryRun]",
            "Open Windows Terminal tab(s) or split pane(s) pre-bound to profile(s). Uses -EncodedCommand for args.",
        ),
        (
            "agy-win",
            "<name> [-Dir <path>] [-NoStart]\n[-AgyArgs <str[]>] [-DryRun]",
            "Open a brand new Windows Terminal window bound to <name>.",
        ),
        (
            "agy-profiles-status\n(alias: agy-status)",
            "[-Name <str[]>] [-SkipUsage]\n[-TimeoutSec 15]",
            "Run login --status and usage --json in parallel; show email, weekly/5h quotas, and link health.",
        ),
        (
            "agy-profile-rm",
            "<name> [-WhatIf] [-Confirm]",
            "Unlink all reparse points without traversing targets, verify zero remain, then delete profile folder.",
        ),
    ]

    ry = y - hdr_h
    for cmd, syn, desc in commands:
        cmd_lines = cmd.split("\n")
        syn_lines = syn.split("\n")
        desc_lines = wrap_text(desc, FONT_SANS, 6.65, col3_w - 8.0)
        n_lines = max(len(cmd_lines), len(syn_lines), len(desc_lines))
        row_h = 8.0 + n_lines * 9.0
        row_bot = ry - row_h

        # Draw command
        cy_line = ry - 10.2
        for idx, line in enumerate(cmd_lines):
            c.setFont(FONT_MONO_BOLD if idx == 0 else FONT_MONO, 6.7 if idx == 0 else 5.85)
            c.setFillColor(INK if idx == 0 else ACCENT)
            c.drawString(c1_x, cy_line - idx * 8.6, line)

        # Draw syntax
        for idx, line in enumerate(syn_lines):
            c.setFont(FONT_MONO, 6.15)
            c.setFillColor(SLATE)
            c.drawString(c2_x, cy_line - idx * 8.6, line)

        # Draw description
        for idx, line in enumerate(desc_lines):
            c.setFont(FONT_SANS, 6.65)
            c.setFillColor(SLATE)
            c.drawString(c3_x, cy_line - idx * 8.6, line)

        c.setStrokeColor(RULE)
        c.setLineWidth(0.45)
        c.line(LEFT, row_bot, RIGHT, row_bot)
        ry = row_bot

    c.setFont(FONT_SANS_ITALIC, 6.25)
    c.setFillColor(MUTED)
    c.drawString(
        LEFT, ry - 9.0,
        "Tip: Tab completion is registered for profile names on all commands (includes 'default', plus 'off'/'clear'/'none' for agy-use).",
    )

    # --- 06 / Daily Workflows & Multi-Window Examples ---
    y = ry - 23.0
    y = draw_section_heading(c, "06", "Daily Workflows & Multi-Window Examples", y)

    gap = 10.0
    half_w = (CONTENT_W - gap) / 2.0
    right_col_x = LEFT + half_w + gap

    # Row 1 headings
    c.setFont(FONT_SANS_BOLD, 7.0)
    c.setFillColor(INK)
    c.drawString(LEFT, y, "A. Single-Shot & Short-Flag Pass-Through")
    c.drawString(right_col_x, y, "B. Bind Current Terminal Session")
    y_r1 = y - 4.8

    b_a = draw_code_block(
        c, LEFT, y_r1, half_w,
        [
            ("agy-profile work -p \"summarize git diff\"", ""),
            ("agy-profile personal -c", "        # continue last"),
            ("agy-profile client -i \"plan refactor\"", ""),
            ("agy-profile work -r <session-id>", ""),
            ("agy-profile work usage", "         # --no-server auto"),
            ("agy-profile", "                    # list profiles"),
        ],
        font_size=6.35, leading=9.8, pad_x=6.8, pad_y=5.8, left_accent=True,
    )
    b_b = draw_code_block(
        c, right_col_x, y_r1, half_w,
        [
            ("agy-use work -Start", "            # bind & launch"),
            "# Prompt becomes: [agy:work] PS D:\\code>",
            ("agy -p \"run tests\"", "             # routed to work"),
            ("agy-use default", "                # switch profile"),
            ("agy-use off", "                    # alias for unuse"),
            ("agy-unuse", "                      # restore shell"),
        ],
        font_size=6.35, leading=9.8, pad_x=6.8, pad_y=5.8,
    )

    y_r2_lbl = min(b_a, b_b) - 11.0
    c.setFont(FONT_SANS_BOLD, 7.0)
    c.setFillColor(INK)
    c.drawString(LEFT, y_r2_lbl, "C. Parallel Windows Terminal Tabs, Split Panes & Windows")
    c.setFont(FONT_SANS, 6.2)
    c.setFillColor(MUTED)
    c.drawRightString(RIGHT, y_r2_lbl, "Requires wt.exe  ·  preview safely with -DryRun")

    y_r2 = y_r2_lbl - 4.8
    # Full-width two-column code card for WT workflows
    wt_left = [
        ("agy-tab -All -Dir D:\\code", "                # tab per profile"),
        ("agy-tab -All -IncludeDefault -Dir D:\\code", ""),
        ("agy-tab work -Split -Dir D:\\code", "         # split pane"),
        ("agy-win personal -Dir D:\\code -NoStart", "   # new window"),
    ]
    wt_right = [
        ("agy-tab work -Dir D:\\code -AgyArgs \"-p\",\"check tests\"", ""),
        ("agy-tab work -DryRun -AgyArgs \"-p\",\"a; b\"", "  # preview"),
        "# AgyArgs uses base64 -EncodedCommand so ';' never",
        "# splits Windows Terminal commands inside wt.exe.",
    ]
    b_c1 = draw_code_block(
        c, LEFT, y_r2, half_w, wt_left,
        font_size=6.15, leading=9.8, pad_x=6.8, pad_y=5.8,
    )
    b_c2 = draw_code_block(
        c, right_col_x, y_r2, half_w, wt_right,
        font_size=6.05, leading=9.8, pad_x=6.8, pad_y=5.8,
    )

    # Compact status tip strip
    y_tip = min(b_c1, b_c2) - 8.0
    draw_rich_line(c, [
        ("Multi-window tip: ", FONT_SANS_SEMI, 6.6, ACCENT),
        ("Window titles update automatically to ", FONT_SANS, 6.6, MUTED),
        ("agy [<name>]", FONT_MONO, 6.3, SLATE),
        (" or ", FONT_SANS, 6.6, MUTED),
        ("agy: <name>", FONT_MONO, 6.3, SLATE),
        (" so parallel tabs stay easy to distinguish.", FONT_SANS, 6.6, MUTED),
    ], LEFT, y_tip)

    # --- 07 / Symlink Modes & Custom Root ---
    y = y_tip - 19.5
    y = draw_section_heading(c, "07", "Symlink Modes & Custom Root", y, right_note="Automatic fallback for file links")

    m_col1 = 96.0
    m_col2 = 152.0
    m_col3 = CONTENT_W - m_col1 - m_col2
    mc1_x = LEFT + 5.0
    mc2_x = LEFT + m_col1 + 4.0
    mc3_x = LEFT + m_col1 + m_col2 + 6.0

    mh_h = 14.5
    c.setFillColor(CODE_BG)
    c.rect(LEFT, y - mh_h, CONTENT_W, mh_h, stroke=0, fill=1)
    c.setStrokeColor(RULE_STRONG)
    c.setLineWidth(0.6)
    c.line(LEFT, y, RIGHT, y)
    c.line(LEFT, y - mh_h, RIGHT, y - mh_h)

    c.setFont(FONT_SANS_BOLD, 6.0)
    c.setFillColor(ACCENT)
    c.drawString(mc1_x, y - 9.6, "FILE LINK MODE")
    c.drawString(mc2_x, y - 9.6, "WHEN USED")
    c.drawString(mc3_x, y - 9.6, "BEHAVIOR & TRADE-OFF")

    modes = [
        ("SymbolicLink", "Developer Mode or Admin", "Live link across drives; preferred for GEMINI.md, settings.json, mcp_config.json."),
        ("HardLink", "Same volume (auto fallback)", "No admin needed; logs [HARDLINK]. Atomic editor saves can break hardlinks."),
        ("Copy", "Cross-drive, no Dev Mode", "Static copy; logs [WARN] Copied. Re-run -Relink after editing source config."),
    ]
    my = y - mh_h
    for mode, when, beh in modes:
        row_h = 16.5
        c.setFont(FONT_MONO_BOLD, 6.5)
        c.setFillColor(INK)
        c.drawString(mc1_x, my - 10.6, mode)
        c.setFont(FONT_SANS, 6.5)
        c.setFillColor(SLATE)
        c.drawString(mc2_x, my - 10.6, when)
        c.setFont(FONT_SANS, 6.4)
        c.setFillColor(SLATE)
        c.drawString(mc3_x, my - 10.6, beh)
        my -= row_h
        c.setStrokeColor(RULE)
        c.setLineWidth(0.45)
        c.line(LEFT, my, RIGHT, my)

    c.setFont(FONT_SANS_ITALIC, 6.1)
    c.setFillColor(MUTED)
    c.drawString(LEFT, my - 8.5, "Directory links (skills\\ and config\\skills\\) always use NTFS Junctions - no Administrator privileges or Developer Mode required.")

    # Custom root & relink inline cards
    y_env = my - 14.5
    e1 = draw_code_block(
        c, LEFT, y_env, half_w,
        [
            "# Custom storage root (default: ~\\.agy-profiles)",
            "$env:AGY_PROFILES_ROOT = 'D:\\agy-profiles'",
        ],
        font_size=6.25, leading=9.6, pad_x=6.8, pad_y=5.2,
    )
    e2 = draw_code_block(
        c, right_col_x, y_env, half_w,
        [
            "# Repair / re-link all profiles (backs up to .bak.<ts>)",
            "agy-profile-init -All -Relink",
        ],
        font_size=6.25, leading=9.6, pad_x=6.8, pad_y=5.2,
    )

    # --- 08 / Troubleshooting & Safe Removal ---
    y = min(e1, e2) - 19.5
    y = draw_section_heading(c, "08", "Troubleshooting & Safe Removal", y, right_note="See docs/TROUBLESHOOTING.md for details")

    left_qa = [
        (
            "Auth collision or wrong account signed in",
            "Bare 'agy login' writes to Windows Credential Manager (shared by default). Always authenticate via 'agy-profile <name> login' so AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1 is set.",
        ),
        (
            "--no-server ordering error",
            "agy expects '--no-server' BEFORE subcommands (e.g. 'agy --no-server usage'). agy-profile inserts it automatically unless you already pass '--server' or '--no-server'.",
        ),
        (
            "Windows Terminal (wt.exe) missing",
            "Install it via 'winget install Microsoft.WindowsTerminal'. Without wt.exe, agy-tab and agy-win throw an error; use 'agy-use <name>' in any existing shell instead.",
        ),
    ]
    right_qa = [
        (
            "Safe removal with agy-profile-rm",
            "Walks the profile with a non-traversing stack, removes reparse points (Directory::Delete(path, false) for junctions), verifies zero remain, then deletes. Refuses 'default'. Preview with -WhatIf.",
        ),
        (
            "Resetting or signing out one profile",
            "Run 'agy-profile <name> logout' or remove antigravity-oauth-token-unified* inside C:\\Users\\<you>\\.agy-profiles\\<name>, then run 'agy-profile <name> login' again.",
        ),
        (
            "MCP OAuth tokens & Developer Mode",
            "config\\mcp_config.json is shared, but MCP OAuth tokens are stored per profile - authorize OAuth MCP servers once per profile. Enable Settings > System > For developers for live symlinks.",
        ),
    ]

    qa_col_w = (CONTENT_W - 18.0) / 2.0
    qa_right_x = LEFT + qa_col_w + 18.0

    # Hairline vertical divider between troubleshooting columns
    div_top = y + 1.5
    div_x = LEFT + qa_col_w + 9.0

    ly_qa = y - 1.5
    for q, a in left_qa:
        c.setFillColor(ACCENT)
        c.rect(LEFT, ly_qa - 1.0, 2.2, 6.2, stroke=0, fill=1)
        c.setFont(FONT_SANS_BOLD, 7.0)
        c.setFillColor(INK)
        c.drawString(LEFT + 6.5, ly_qa - 0.5, q)
        ly_qa = draw_wrapped(c, a, LEFT + 6.5, ly_qa - 9.8, FONT_SANS, 6.35, SLATE, qa_col_w - 6.5, 8.6)
        ly_qa -= 7.0

    ry_qa = y - 1.5
    for q, a in right_qa:
        c.setFillColor(ACCENT)
        c.rect(qa_right_x, ry_qa - 1.0, 2.2, 6.2, stroke=0, fill=1)
        c.setFont(FONT_SANS_BOLD, 7.0)
        c.setFillColor(INK)
        c.drawString(qa_right_x + 6.5, ry_qa - 0.5, q)
        ry_qa = draw_wrapped(c, a, qa_right_x + 6.5, ry_qa - 9.8, FONT_SANS, 6.35, SLATE, qa_col_w - 6.5, 8.6)
        ry_qa -= 7.0

    div_bot = min(ly_qa, ry_qa) + 5.0
    c.setStrokeColor(RULE)
    c.setLineWidth(0.5)
    c.line(div_x, div_top, div_x, div_bot)

    draw_footer(c, 2, 2)


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
def generate_pdf(out_path: Path) -> None:
    register_fonts()
    out_path.parent.mkdir(parents=True, exist_ok=True)

    c = Canvas(str(out_path), pagesize=A4)
    c.setTitle("agy-profiles Cheat Sheet")
    c.setAuthor("github.com/razban96/agy-profiles")
    c.setSubject("Multi-Account Isolation for Google Antigravity CLI on Windows")
    c.setCreator("agy-profiles docs/generate_cheatsheet.py")

    build_page_1(c)
    c.showPage()
    build_page_2(c)
    c.save()


def main() -> None:
    default_out = Path(__file__).resolve().parent / "agy-profiles-cheatsheet.pdf"
    parser = argparse.ArgumentParser(description="Generate the 2-page A4 agy-profiles PDF cheat sheet.")
    parser.add_argument("--out", type=Path, default=default_out, help="Output PDF path")
    args = parser.parse_args()
    generate_pdf(args.out.resolve())
    print(f"Generated: {args.out.resolve()}")


if __name__ == "__main__":
    main()
