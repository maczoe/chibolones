shader_type spatial;
render_mode unshaded, cull_disabled;
// The calm night sky (W4 Orion): a still vertical gradient with a starred
// field — no warp, no drift. Stars are 4-point sparkles (thin cross rays ++
// soft core + glow skirt) that breathe: scale sweeps on a sine curve with a
// per-star phase. Speed drives the breath (def carries ~0.6; 0 = still sky).
// Order matters: every function is declared before use (Godot shaders are
// C-ordered — a helper below its caller breaks the whole wall material).

uniform vec3 color_a : source_color = vec3(0.02, 0.03, 0.09);   // deep night
uniform vec3 color_b : source_color = vec3(0.05, 0.10, 0.24);   // faint horizon
uniform vec3 color_c : source_color = vec3(0.80, 0.86, 1.00);   // star light
uniform float speed : hint_range(0.0, 3.0) = 0.6;               // breath clock
uniform float pattern_scale : hint_range(0.5, 12.0) = 6.0;
// Ticked by the board every physics frame (a material has no TIME use with
// the def contract; the board sets sky_time so headless tests stay silent).
uniform float sky_time = 0.0;

// HASH: stable per-cell randoms (position, size, phase) — stars never
// wander, they only breathe.
float _hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

// A 4-point star falloff: bright small core plus two orthogonal thin rays,
// all from one distance read on a cross-shaped metric.
float _sparkle(vec2 q, float core, float ray_half_width) {
	float dist = min(
		length(vec2(q.x, abs(q.y) * 0.33)),
		length(vec2(q.y, abs(q.x) * 0.33))
	);
	float rays = clamp(1.0 - dist / ray_half_width, 0.0, 1.0);
	float d = length(q);
	float core_glow = clamp(1.0 - d / core, 0.0, 1.0);
	return rays * rays + core_glow * core_glow;
}

// One grid cell's star: 0.0 when the cell carries none (hash > 0.34). The
// breathe curve sweeps the star's scale 0.7..1.3 on the clock.
float _star_cell(vec2 cell, vec2 in_cell, out float size_class) {
	float star_hash = _hash(cell + vec2(0.3, 0.7));
	size_class = 0.0;
	if (star_hash > 0.34) {
		return 0.0;
	}
	size_class = 0.5 + 0.5 * _hash(cell + vec2(9.3, 3.3));
	vec2 center = vec2(
		0.18 + 0.64 * _hash(cell + vec2(1.2, 2.9)),
		0.18 + 0.64 * _hash(cell + vec2(3.7, 5.9))
	);
	float phase = _hash(cell + vec2(5.1, 7.7)) * 6.2831853;
	float breathe = 1.0 + 0.3 * sin(sky_time * speed + phase);
	vec2 q = (in_cell - center) / breathe;
	float core = mix(0.05, 0.10, size_class);
	return _sparkle(q, core, core * 3.2);
}

void fragment() {
	// Night gradient: dark high, faint horizon low — like the look before
	// the sparkle pass, only the star field itself changed.
	vec3 sky = mix(color_a, color_b, 1.0 - UV.y);
	vec3 col = sky * 0.9;
	// Static star field, laid out on a per-cell grid.
	vec2 space = UV * pattern_scale;
	vec2 cell = floor(space);
	vec2 in_cell = fract(space);
	float size_class;
	float star = _star_cell(cell, in_cell, size_class);
	// Core + rays by class brightness, plus the glow skirt.
	col += color_c * star * (0.55 + 0.45 * size_class);
	if (star > 0.0) {
		vec2 center = vec2(
			0.18 + 0.64 * _hash(cell + vec2(1.2, 2.9)),
			0.18 + 0.64 * _hash(cell + vec2(3.7, 5.9))
		);
		float halo = exp(-length(in_cell - center) * 5.5);
		col += color_c * halo * 0.18;
	}
	ALBEDO = col;
}
