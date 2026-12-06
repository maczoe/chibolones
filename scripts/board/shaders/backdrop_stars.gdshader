shader_type spatial;
render_mode unshaded, cull_disabled;
// The calm night sky (W4 Orion): a still vertical gradient with a static
// procedurally-starred field — no warp, no drift, nothing animates. Three
// colors and the scale are kept so every BoardDef paints it; SPEED IS
// IGNORED on purpose: this sky never moves (def board sets 0.0 anyway).

uniform vec3 color_a : source_color = vec3(0.02, 0.03, 0.09);   // deep night
uniform vec3 color_b : source_color = vec3(0.05, 0.10, 0.24);   // faint horizon
uniform vec3 color_c : source_color = vec3(0.80, 0.86, 1.00);   // star light
uniform float speed : hint_range(0.0, 3.0) = 0.0;               // unused
uniform float pattern_scale : hint_range(0.5, 12.0) = 6.0;

// HASH: stable per-cell randoms so stars never twinkle or move.
float _hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float _star_cell(vec2 cell, vec2 uv_in_cell) {
	vec2 center = vec2(
		0.18 + 0.64 * _hash(cell + vec2(0.3, 0.7)),
		0.18 + 0.64 * _hash(cell + vec2(1.2, 2.9))
	);
	float star_hash = _hash(cell + vec2(5.1, 7.7));
	// A third of the cells carry a star, in three size classes.
	if (star_hash > 0.34) {
		return 0.0;
	}
	float radius = 0.035 + 0.045 * _hash(cell + vec2(9.3, 3.3));
	float d = length(uv_in_cell - center);
	return clamp(1.0 - d / radius, 0.0, 1.0);
}

void fragment() {
	vec3 sky = mix(color_a, color_b, 1.0 - UV.y);
	vec3 col = sky * 0.9;
	// Static star field, laid out on a per-cell grid.
	vec2 space = UV * pattern_scale;
	vec2 cell = floor(space);
	vec2 in_cell = fract(space);
	float star = _star_cell(cell, in_cell);
	col += color_c * star;
	ALBEDO = col;
}
