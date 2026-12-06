shader_type spatial;
render_mode unshaded, cull_disabled;
// The fire backdrop (W4 El Diablo): rising flame tongues over a scorched
// void. The def's three colors cycle as the heat ramp (dark -> ember ->
// flame); speed drives the upward crawl. Not a warp: layered noise columns
// that lick upward, so the wall reads as fire, not as a pattern.

uniform vec3 color_a : source_color = vec3(0.21, 0.02, 0.02);
uniform vec3 color_b : source_color = vec3(0.88, 0.24, 0.04);
uniform vec3 color_c : source_color = vec3(1.00, 0.75, 0.20);
uniform float speed : hint_range(0.0, 3.0) = 1.1;
uniform float pattern_scale : hint_range(0.5, 12.0) = 10.0;

float _hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

// Value noise: smooth field used for the flame columns' shape.
float _noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = _hash(cell);
	float b = _hash(cell + vec2(1.0, 0.0));
	float c = _hash(cell + vec2(0.0, 1.0));
	float d = _hash(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Layered column noise that climbs: each octave scrolls upward faster.
float _flame(vec2 uv, float t) {
	float value = 0.0;
	float amp = 0.55;
	vec2 p = uv * pattern_scale;
	for (int i = 0; i < 4; i++) {
		float oct = float(i);
		vec2 q = p * (1.0 + oct * 0.9) + vec2(oct * 13.7, -t * (1.0 + oct * 0.6));
		// Squash X so the tongues are tall and thin.
		value += amp * _noise(vec2(q.x * 0.55, q.y * 0.22));
		amp *= 0.55;
	}
	return value;
}

void fragment() {
	float t = TIME * speed;
	float flames = _flame(UV, t);
	// Height ramp: hotter low on the wall, cooler toward the top.
	float heat = clamp(1.0 - UV.y + flames * 0.55 - 0.15, 0.0, 1.0);
	vec3 col = mix(color_a, color_b, smoothstep(0.15, 0.65, heat));
	col = mix(col, color_c, smoothstep(0.62, 1.0, heat));
	// Ember speckles riding the flame edge.
	float spark = step(0.995, _hash(floor(UV * pattern_scale * 6.0) + floor(t * 2.0)));
	col += color_c * spark * heat * 0.6;
	ALBEDO = col;
}
