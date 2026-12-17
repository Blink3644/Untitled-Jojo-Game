shader_type spatial;
// World-space voxel surface for map pieces. Any box in the map gets the look of 5 cm
// voxels without storing voxels: every surface point is snapped to the voxel it sits in,
// and the voxel's colour comes from a pattern (plain, checker tiles, stone blocks, planks)
// plus a per-voxel and per-block shade. Thin grooves between voxels fade out with distance
// so they never shimmer. Real voxel data replaces this only where things can break.

uniform vec4 color_a : source_color = vec4(0.5, 0.45, 0.4, 1.0);
uniform vec4 color_b : source_color = vec4(0.4, 0.36, 0.32, 1.0);
uniform vec4 mortar_color : source_color = vec4(0.12, 0.1, 0.1, 1.0);
// 0 plain, 1 checker (floor tiles), 2 blocks (stone/brick courses), 3 planks.
uniform int pattern = 0;
uniform float cell = 0.05;
// Pattern size in metres: x = block width / tile size / plank width, y = block height.
uniform vec2 block = vec2(0.6, 0.3);
uniform float mortar_cells = 1.0;
uniform float voxel_jitter = 0.05;   // per-voxel brightness spread
uniform float block_jitter = 0.10;   // per-block brightness spread
uniform float groove = 0.22;         // darkness of the gaps between voxels
uniform float grime_height = 0.0;    // darker toward the bottom of walls, 0 = off
uniform float grime_strength = 0.35;
uniform float roughness_value = 0.85;
uniform float metallic_value = 0.0;
uniform float specular_value = 0.35;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;

// Breakable voxels (scripts/destruction/) set these per instance: a loose piece draws in
// its own space (pattern glued to it) from where it broke off, and cracked voxels near
// holes carry a darker vertex colour.
instance uniform float local_space = 0.0;
instance uniform vec3 space_origin = vec3(0.0);
instance uniform float tint_amount = 0.0;
// Fresh break faces (vertex alpha 0) lighten toward dusty stone by this much; loose
// pieces get a soft view-angle rim glow so they read against a dark room.
instance uniform float fresh_amount = 0.0;
instance uniform float rim_amount = 0.0;

// Sag (VoxelStructure, layer 2): a part that lost a support dips in a smooth bowl,
// deepest over the lost support at xz = sag.xz, fading to nothing `sag_span` metres
// away; only what is above sag.y dips (the stump of the support stays put). w = depth
// in metres. The pattern stays glued to the undisplaced position.
instance uniform vec4 sag = vec4(0.0);
instance uniform float sag_span = 1.0;

varying vec3 world_pos;
varying vec3 world_nrm;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	if (local_space > 0.5) {
		world_pos = VERTEX + space_origin;
		world_nrm = NORMAL;
	} else {
		world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
		if (sag.w > 0.0) {
			float d = length(world_pos.xz - sag.xz) / max(sag_span, 0.01);
			float bowl = d < 1.0 ? 0.5 + 0.5 * cos(d * PI) : 0.0;
			float above = smoothstep(sag.y - 0.1, sag.y + 0.2, world_pos.y);
			VERTEX.y -= sag.w * bowl * above;
		}
	}
}

void fragment() {
	vec3 n = world_nrm;
	vec3 an = abs(n);
	// Step half a voxel inward so the voxel that owns this face is picked.
	vec3 p = world_pos - n * cell * 0.5;
	vec3 vox = floor(p / cell);
	vec3 local = fract(world_pos / cell);

	// The two in-plane axes: u horizontal, v vertical (or the second floor axis).
	vec2 uv_m;      // metres in plane
	vec2 uv_cell;   // position inside the voxel, 0..1
	bool floor_like = an.y > max(an.x, an.z);
	if (floor_like) {
		uv_m = p.xz;
		uv_cell = local.xz;
	} else if (an.x > an.z) {
		uv_m = vec2(p.z, p.y);
		uv_cell = local.zy;
	} else {
		uv_m = vec2(p.x, p.y);
		uv_cell = local.xy;
	}
	// Snap pattern lookups to the voxel grid so tiles and blocks have voxel edges.
	vec2 uv_snap = (floor(uv_m / cell) + 0.5) * cell;

	vec3 base = color_a.rgb;
	float block_id = 0.0;
	bool in_mortar = false;
	float mortar_w = mortar_cells * cell;
	if (pattern == 1) {
		vec2 t = floor(uv_snap / block.x);
		float parity = mod(t.x + t.y, 2.0);
		base = mix(color_a.rgb, color_b.rgb, parity);
		block_id = t.x * 17.0 + t.y * 131.0;
		vec2 f = uv_snap - t * block.x;
		in_mortar = mortar_cells > 0.0 && (f.x < mortar_w || f.y < mortar_w);
	} else if (pattern == 2) {
		vec2 b = block;
		if (floor_like) { b = vec2(block.x, block.x); }
		float row = floor(uv_snap.y / b.y);
		float off = mod(row, 2.0) * 0.5 * b.x;
		float col = floor((uv_snap.x + off) / b.x);
		vec2 f = vec2(uv_snap.x + off - col * b.x, uv_snap.y - row * b.y);
		in_mortar = f.x < mortar_w || f.y < mortar_w;
		block_id = col * 31.0 + row * 197.0;
		base = mix(color_a.rgb, color_b.rgb, hash13(vec3(col, row, 7.0)));
	} else if (pattern == 3) {
		float plank = floor(uv_snap.x / block.x);
		float seg = floor((uv_snap.y + hash13(vec3(plank, 3.0, 1.0)) * 4.0) / 2.4);
		vec2 f = vec2(uv_snap.x - plank * block.x, 0.0);
		in_mortar = f.x < mortar_w;
		block_id = plank * 13.0 + seg * 71.0;
		base = mix(color_a.rgb, color_b.rgb, hash13(vec3(plank, seg, 2.0)));
	}
	if (in_mortar) {
		base = mortar_color.rgb;
	}
	float shade = 1.0;
	shade += (hash13(vox) - 0.5) * 2.0 * voxel_jitter;
	if (!in_mortar) {
		shade += (hash13(vec3(block_id, 5.0, 9.0)) - 0.5) * 2.0 * block_jitter;
	}
	if (grime_height > 0.0) {
		float g = clamp(1.0 - world_pos.y / grime_height, 0.0, 1.0);
		shade -= g * g * grime_strength;
	}
	// Grooves between voxels, faded out once a voxel gets smaller than ~3 pixels.
	vec2 fw = fwidth(world_pos.xz / cell) + fwidth(vec2(world_pos.y / cell));
	float px = max(fw.x, fw.y);
	float edge = min(min(uv_cell.x, 1.0 - uv_cell.x), min(uv_cell.y, 1.0 - uv_cell.y));
	float g_line = 1.0 - smoothstep(0.0, 0.12, edge);
	float fade = 1.0 - smoothstep(0.15, 0.4, px);
	shade -= g_line * groove * fade;

	vec3 tint = mix(vec3(1.0), COLOR.rgb, tint_amount);
	vec3 albedo = clamp(base * shade * tint, 0.0, 1.0);
	if (COLOR.a < 0.5) {
		albedo = mix(albedo, vec3(0.78, 0.72, 0.63) * shade, fresh_amount);
	}
	ALBEDO = albedo;
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
	SPECULAR = specular_value;
	EMISSION = emission_color.rgb * emission_energy;
	if (rim_amount > 0.0) {
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
		EMISSION += albedo * rim * rim_amount + albedo * 0.06 * rim_amount;
	}
}
