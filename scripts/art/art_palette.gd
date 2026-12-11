class_name ArtPalette
extends RefCounted
## The "Gaslight" palette from docs/art-direction.md, as light / mid / dark ramps.
##
## Mirrors the palette in docs/art/tools/make_concepts.py, in the same order, so a
## material's .vox colour index is the same everywhere (entry i is index i + 1). A
## .vox stores each material's mid tone; the toon shader picks light / dark from the
## ramp. Keep both lists in step when adding materials: append, never reorder.

const MATERIALS: Array = [
	["Skin warm", "#f2c7a5", "#d99a78", "#a86a55"],
	["Skin deep", "#c98b64", "#a06446", "#6e3f2e"],
	["A crimson", "#ef4f62", "#b52d3f", "#7a1c2e"],
	["Shirt cream", "#fff1d6", "#e3cfa8", "#b09a78"],
	["Trouser charcoal", "#5b5670", "#403c55", "#2a2740"],
	["Boot leather", "#8a5638", "#5f3722", "#3a2014"],
	["Brass", "#ffd36b", "#d79a2e", "#94621a"],
	["Hand wraps", "#ffffff", "#e2ddd2", "#b3ab9c"],
	["A hair, ink blue", "#4a4fa0", "#2c2f6a", "#181a40"],
	["B teal", "#46dccb", "#1f9a98", "#126266"],
	["Ivory", "#f5ecd9", "#d4c6a9", "#9f907a"],
	["B hair, magenta", "#e46ab4", "#a8388a", "#62205a"],
	["Hamon (glows)", "#fff6b8", "#ffd34a", "#ff9a1a"],
	["Ink", "#2a1a2a", "#1a121e", "#100a14"],
	["Brick", "#c8604f", "#8f3a34", "#5e2328"],
	["Brick alt", "#b4513f", "#7d302c", "#4f1d22"],
	["Cobble", "#9a8f98", "#6e6470", "#463f4c"],
	["Cobble alt", "#a99c9c", "#7a6e72", "#4c4248"],
	["Cast iron", "#6a7494", "#434a68", "#272c44"],
	["Timber", "#d19a5e", "#9c6838", "#66401f"],
	["Ring canvas", "#efe3c4", "#c9b894", "#8e7f64"],
	["Ring rope", "#ff6a6a", "#c83c46", "#842532"],
	["Gaslight (glows)", "#fff7cc", "#ffdc80", "#f0a848"],
	["Bottle green", "#4f9a62", "#2f6a44", "#1b432c"],
	["B violet", "#a866e6", "#6a2fa0", "#3e1a66"],
	["B hair, silver", "#ffffff", "#d6d8ea", "#9a9cc0"],
	["Skin pale", "#fbeae6", "#e0c2c4", "#a88894"],
	["B gloves + boots", "#5a3a6e", "#3a2448", "#241630"],
	["Vampire red (glows)", "#ff8aa0", "#e8204a", "#8a1030"],
	["A hair, auburn", "#f08a44", "#b04e22", "#6a2a14"],
]


## Glowing materials are reserved (Hamon gold, gaslight, vampire red): a converted
## model never gets them by accident.
static func is_emissive(material_index: int) -> bool:
	return (MATERIALS[material_index - 1][0] as String).ends_with("(glows)")


## .vox palette: 256 colours, entry i is colour index i + 1 (each material's mid tone).
static func vox_palette() -> PackedColorArray:
	var pal := PackedColorArray()
	pal.resize(256)
	pal.fill(Color.BLACK)
	for i: int in MATERIALS.size():
		pal[i] = Color.html(MATERIALS[i][2])
	return pal
