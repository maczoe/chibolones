shader_type spatial;
render_mode unshaded, cull_disabled;
// The ring backdrop (W4 Basquetbol): slow concentric circles radiating from
// the wall's center, colored by the def's three-color cycle. Comic-court
// rhythm, not psychedelic: crisp bands over a deep court, ebbing outward.

uniform vec3 color_a : source_color = vec3(0.43, 0.19, 0.05);
uniform vec3 color_b : source_color = vec3(1.00, 0.55, 0.18);
uniform vec3 color_c : source_color = vec3(0.96, 0.83, 0.55);
uniform float speed : hint_range(0.0, 3.0) = 0.6;
uniform float pattern_scale : hint_range(0.5, 12.0) = 8.0;

void fragment() {
	// Radiate from the visual center of the wall (slightly above mid).
	vec2 from_center = (UV - vec2(0.5, 0.42)) * vec2(1.4, 1.0);
	// The slow ring clock: one band every ~2.2 units of radius.
	float clock = TIME * speed * 0.45;
	float radius = length(from_center) * pattern_scale - clock;
	float ring = fract(radius);
	// Crisp court bands: flat colors between thin bright seams.
	float seam = smoothstep(0.0, 0.06, ring) * (1.0 - smoothstep(0.82, 0.94, ring));
	vec3 band_a = mix(color_a, color_b, 0.5 * step(0.5, fract(radius * 0.25)));
	vec3 col = mix(color_a * 0.8, band_a, seam);
	// Sun-line: the outermost bright arc, like a court circle.
	col += color_c * smoothstep(0.94, 1.0, sin(ring * 6.2831853) * 0.5 + 0.5) * 0.22;
	ALBEDO = col;
}
