shader_type sky;
// Night sky for the mansion: deep violet-to-teal gradient, stars, a big moon with a halo
// and mottled face where the first directional light (the Moon node) comes from.

uniform vec3 zenith_color : source_color = vec3(0.012, 0.012, 0.04);
uniform vec3 horizon_color : source_color = vec3(0.09, 0.07, 0.16);
uniform vec3 ground_color : source_color = vec3(0.01, 0.008, 0.015);
uniform vec3 moon_color : source_color = vec3(1.0, 0.95, 0.82);
uniform float moon_size = 0.055;       // angular radius in radians (~3x the real moon)
uniform float halo_strength = 0.35;
uniform float moon_energy = 3.2;
uniform float star_density = 0.0006;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x), mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col = mix(horizon_color, zenith_color, smoothstep(0.0, 0.55, h));
	col = mix(col, ground_color, smoothstep(0.0, -0.08, h));
	// Stars: one candidate per small cell of the sky dome, twinkle-free.
	if (h > 0.02) {
		vec2 sp = vec2(atan(d.x, d.z), acos(clamp(d.y, -1.0, 1.0))) * 260.0;
		vec2 cell = floor(sp);
		float r = hash12(cell);
		if (r < star_density * 60.0) {
			vec2 c = cell + vec2(hash12(cell + 7.1), hash12(cell + 3.7));
			float dist = length(sp - c);
			float b = smoothstep(0.35, 0.0, dist) * (0.4 + hash12(cell + 1.3) * 1.6);
			col += vec3(0.85, 0.88, 1.0) * b * smoothstep(0.02, 0.25, h);
		}
	}
	if (LIGHT0_ENABLED) {
		vec3 to_moon = LIGHT0_DIRECTION;  // in sky shaders this points toward the light
		float ang = acos(clamp(dot(d, to_moon), -1.0, 1.0));
		float halo = exp(-ang * 9.0) * halo_strength + exp(-ang * 2.5) * halo_strength * 0.25;
		col += moon_color * halo * vec3(0.55, 0.6, 0.9);
		if (ang < moon_size) {
			// Moon face: tangent-plane coordinates for a mottled surface.
			vec3 t1 = normalize(cross(to_moon, vec3(0.0, 1.0, 0.0)));
			vec3 t2 = cross(t1, to_moon);
			vec2 uv = vec2(dot(d, t1), dot(d, t2)) / moon_size;
			float maria = noise(uv * 3.0 + 4.0) * 0.6 + noise(uv * 7.0) * 0.4;
			float face = 1.0 - smoothstep(0.55, 0.75, maria) * 0.35;
			float limb = sqrt(max(1.0 - dot(uv, uv), 0.0));
			float edge = 1.0 - smoothstep(moon_size * 0.92, moon_size, ang);
			col = mix(col, moon_color * moon_energy * face * (0.75 + 0.25 * limb), edge);
		}
	}
	COLOR = col;
}
