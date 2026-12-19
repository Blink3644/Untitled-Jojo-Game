class_name MenuStyle
extends Resource
## Colours, fonts and sizes of the main menu's manga-panel look (see MangaTheme and
## MangaBackdrop). Tune data/ui/menu_style.tres; no code change needed.

@export_group("Colours")
@export var ink: Color = Color("#000000")
@export var panel: Color = Color("#0d0d0d")
@export var paper: Color = Color("#ffffff")
@export var yellow: Color = Color("#ffd400")
@export var pink: Color = Color("#ff2e88")
@export var stage: Color = Color("#2b0b46")
@export var lilac: Color = Color("#c48bff")
## Hint lines and other quiet text on the black panel.
@export var muted: Color = Color("#bdbdbd")

@export_group("Fonts")
@export var display_font: Font
@export var body_font: Font
@export var body_bold_font: Font

@export_group("Sizes")
## Font sizes at the 720 p reference height; the menu scales with the window.
@export var title_size: int = 58
## Negative pulls the title's two lines together.
@export var title_line_spacing: int = -22
@export var subtitle_size: int = 30
@export var button_size: int = 28
## The first screen's big Play button.
@export var play_size: int = 56
@export var hint_size: int = 16
@export var body_size: int = 18
## Slant of buttons and fields (StyleBoxFlat.skew.x).
@export var skew: float = 0.18
@export var border_width: int = 3
## Offset of the pink block behind the focused button.
@export var focus_shadow: Vector2 = Vector2(10, 8)

@export_group("Backdrop")
## White frame around each panel and the black gap between panels.
@export var panel_border: float = 4.0
@export var gutter: float = 16.0
@export var speed_line_count: int = 52
## Halftone dot spacing and radius in the character panel.
@export var dot_spacing: float = 10.0
@export var dot_radius: float = 1.5
## Seconds per side-to-side sway of the character in the preview, and how far it turns.
@export var preview_turn_seconds: float = 9.0
@export var preview_swing_degrees: float = 25.0
