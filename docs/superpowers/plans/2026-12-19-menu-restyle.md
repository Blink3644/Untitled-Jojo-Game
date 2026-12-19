# Menu restyle (Manga panels) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle both main-menu screens to the A2 Manga panel look without changing menu behaviour.
**Architecture:** A `MenuStyle` resource in `data/ui/` holds every colour and size; `MangaTheme.build(style)` turns it into a Theme (StyleBoxFlat with skew for buttons); `MangaBackdrop` draws the page, panels, speed lines, dots and ゴ; `ModeButton` adds a hint line; `MenuCharacterPreview` shows the picked model turning in a transparent SubViewport.
**Tech Stack:** Godot 4.8, GDScript, two OFL fonts.
**Spec:** `docs/superpowers/specs/2026-12-19-menu-restyle-design.md`

## Global Constraints
- Static typing; snake_case files, PascalCase class_name. No `project.godot` edits.
- No JoJo logos or canon art. Fonts: Dela Gothic One (display), Chakra Petch (body), OFL, licences in `assets/fonts/`.
- Every existing unique node name in `main_menu.tscn` stays (main_menu.gd relies on them); no Lobby / flag changes.
- Colours: ink #000000, panel #0d0d0d, yellow #ffd400, pink #ff2e88, stage #2b0b46, lilac #c48bff, paper #ffffff.

## Review Focus
- Window sizes other than 1280x720 (1920x1080, 1024x600): panels scale with the window, no overlap or cut-off text. Test: shot at 1920x1080.
- Controller/keyboard only: focus always visible (yellow), Esc/ui_cancel on the Play screen goes Back. Test: `_test_menu_back_on_cancel`.
- No character pack installed: preview shows the capsule placeholder, no errors. Test: menu scene instantiates headless with id "".
- Disabled buttons (while joining): read as dimmed, not as focused. Theme has a disabled stylebox.
- Long name / long Tailscale message: info panel text wraps, does not overflow.

---
### Task 1: Style data, fonts, theme
**Files:** Create `scripts/ui/menu_style.gd` (class_name MenuStyle extends Resource), `data/ui/menu_style.tres`, `scripts/ui/manga_theme.gd` (class_name MangaTheme), `assets/fonts/*.ttf` + `OFL.txt`. Test: `tests/run_tests.gd::_test_menu_theme`.
**Produces:** `MangaTheme.build(style: MenuStyle) -> Theme`; theme type variations `ModeButton`, `PlayButton`, `GhostButton`, `TitleLabel`, `HintLabel`.
- [ ] Test: theme has Button styleboxes normal/hover/focus/pressed/disabled, `Button.font` is the body font, focus bg colour == style.yellow, normal skew != 0.
- [ ] Implement, run tests, commit.

### Task 2: Backdrop, mode buttons, preview, scene
**Files:** Create `scripts/ui/manga_backdrop.gd` (MangaBackdrop extends Control, `_draw`), `scripts/ui/mode_button.gd` (ModeButton extends Button, `@export var hint: String`), `scripts/ui/menu_character_preview.gd` (MenuCharacterPreview extends SubViewportContainer, `func show_character(id: String) -> void`); modify `scenes/main_menu.tscn`, `scripts/ui/main_menu.gd` (apply theme, call preview on pick, ui_cancel -> back, info panel name).
- [ ] Test `_test_menu_back_on_cancel`: instantiate menu, open Play, send ui_cancel, PlayBox hidden.
- [ ] Implement, headless import clean, tests pass, commit.

### Task 3: Visual check, before/after, clip, notes
- [ ] Shots at 1280x720 and 1920x1080 via `tools/mockups/shot_main_menu.gd` (xvfb), both screens; short full-speed clip of focus moving through Play.
- [ ] `changes/menu-restyle.md`, progress.md line, code-review, commit, PR.
