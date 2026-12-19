# Menu restyle: Manga panels (design)

## Why
Elijah: the Play menu "isn't looking good, more stylized and finished please". Picked style A (Manga panels), refined as A2 (`/mnt/project-files/art/previews/menu/styles/A2_manga_panels.png`). Answer to the open question: restyle both screens.

## Goals
- Both menu screens (first screen: Name, Character, Play; Play screen: Host, Join, Test range, Vs CPU, Back) use the A2 look: black page with white-bordered slanted manga panels, menu panel left, character panel right (speed lines, halftone, inked ゴ), white info panel bottom right.
- Clear hierarchy: idle buttons are ink outlines, the focused/hovered one turns yellow with a pink offset shadow. Hint line under each button label.
- Join's IP field sits inside the Join row; Vs CPU's difficulty sits inside its row.
- Works with mouse, keyboard and controller (focus = the yellow state; Esc / ui_cancel = Back).

## Non-goals / anti-goals
- No JoJo logos, canon art or copyrighted images. No changes to menu logic, Lobby, or command-line flags.
- Not a failure mode we accept: a menu that only looks right at 1280x720, or text that is unreadable small (Elijah reviews on iPhone).

## Constraints
- Godot 4, GDScript, static typing. Keep `project.godot` edits to zero if possible (theme set on the menu root, not project-wide).
- Assets: two OFL fonts (Dela Gothic One, Chakra Petch) in `assets/fonts/` with their licenses.

## Approaches
1. **Theme resource + StyleBoxFlat (skew) + a small `_draw()` background** (picked): StyleBoxFlat supports skew, borders and shadows, so buttons need no custom drawing; panels and speed lines are drawn by one script. Cheap, data-driven, easy to tune.
2. Textured buttons (PNG nine-patch): rigid, needs art files per state, blurry at other sizes.
3. Shader-only background: nicer animation but harder to tune; can be added later on top of 1.

## Builder's calls
- Character panel: live turning model of the selected character in a SubViewport when a pack model loads; generic silhouette otherwise. (Model loading reuses the game's existing character loader.)
- Exact colours: ink #000, panel #0d0d0d, yellow #ffd400, pink #ff2e88, purple #2b0b46, lilac #c48bff.
