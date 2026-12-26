shader_type spatial;
render_mode cull_disabled, depth_draw_never;
// Windshield. Cracks spread from `hit` as `cracks` goes from 0 to 1.

uniform mat4 to_car = mat4(1.0);
uniform vec4 tint : source_color = vec4(0.74, 0.88, 0.89, 0.115);
uniform float cracks : hint_range(0.0, 1.0) = 0.0;
uniform vec2 hit = vec2(0.3, 0.9);

varying vec2 pane;

float rand(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void vertex() {
	pane = (to_car * vec4(VERTEX, 1.0)).xy;
	pane.y *= 1.5; // It leans back, so it is taller than it looks.
}

void fragment() {
	vec2 from = pane - hit * vec2(1.0, 1.5);
	float dist = length(from);
	float angle = atan(from.y, from.x) / 6.28318 + 0.5;
	float line = 0.0;
	const float SPOKES = 13.0;
	for (int i = 0; i < 13; i++) {
		float a = (float(i) + rand(float(i)) * 0.8) / SPOKES;
		a += sin(dist * (9.0 + 6.0 * rand(float(i) + 7.0)) + float(i)) * 0.012;
		float off = abs(fract(angle - a + 0.5) - 0.5) * 6.28318 * dist;
		float reach = (0.35 + rand(float(i) + 3.0)) * cracks;
		line = max(line, (1.0 - smoothstep(0.003, 0.009, off)) * step(dist, reach));
	}
	float sector = floor(angle * SPOKES);
	for (int i = 1; i < 5; i++) {
		float ring = float(i) * 0.085 * (0.8 + 0.4 * rand(sector + float(i) * 5.0));
		line = max(line, (1.0 - smoothstep(0.002, 0.007, abs(dist - ring))) * step(ring, cracks * 0.42));
	}
	float shattered = (1.0 - smoothstep(0.0, 0.09, dist)) * step(0.01, cracks);
	float white = max(line * 0.8, shattered * 0.55);
	ALBEDO = mix(tint.rgb, vec3(0.85, 0.92, 0.95), white);
	ALPHA = max(tint.a, white);
	ROUGHNESS = 0.15;
}
