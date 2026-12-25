shader_type spatial;
// Car bodywork that can be dented. Dents are set by scripts/dents.gd.

const int MAX_DENTS = 12;

uniform vec4 dent_spot[MAX_DENTS]; // xyz: centre in car space, w: radius
uniform vec4 dent_push[MAX_DENTS]; // xyz: how far and which way the metal moves
uniform int dent_count = 0;
uniform mat4 to_car = mat4(1.0); // Mesh space to car space
uniform mat4 from_car = mat4(1.0);
uniform float soot : hint_range(0.0, 1.0) = 0.0; // Burnt hood

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D surface_map : hint_default_white, filter_linear_mipmap_anisotropic; // g: roughness, b: metal
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform float normal_scale = 1.0;
uniform vec4 emission : source_color = vec4(0.0);
uniform float emission_energy = 0.0;
uniform bool vertex_paint = false; // Colour comes from the vertices
uniform float vertex_glow = 0.0; // ...and shines this much

varying vec3 car_pos;
varying float dent_amount;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

vec3 push_at(vec3 p) {
	if (dent_count == 0) {
		return vec3(0.0);
	}
	vec3 total = vec3(0.0);
	for (int i = 0; i < dent_count; i++) {
		float near = 1.0 - smoothstep(0.0, dent_spot[i].w, distance(p, dent_spot[i].xyz));
		total += dent_push[i].xyz * near;
	}
	// Crumple rather than a smooth bowl, and hoods buckle upwards.
	float fold = noise(p * 5.5 + 20.0);
	float along = length(total);
	total *= 0.55 + 0.9 * fold;
	total.y += along * smoothstep(0.35, 0.55, p.y) * (fold - 0.3) * 0.55;
	return clamp(total, vec3(-0.2, -0.12, -0.42), vec3(0.2, 0.14, 0.42));
}

void vertex() {
	vec3 p = (to_car * vec4(VERTEX, 1.0)).xyz;
	car_pos = p;
	vec3 push = push_at(p);
	dent_amount = clamp(length(push) * 6.0, 0.0, 1.0);
	if (dent_amount > 0.01) {
		mat3 turn = mat3(to_car);
		vec3 n = normalize(turn * NORMAL);
		vec3 t = normalize(cross(n, abs(n.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		vec3 b = cross(n, t);
		const float STEP = 0.06;
		vec3 dt = t * STEP + push_at(p + t * STEP) - push;
		vec3 db = b * STEP + push_at(p + b * STEP) - push;
		vec3 bent = cross(dt, db);
		if (dot(bent, n) < 0.0) {
			bent = -bent;
		}
		n = normalize(mix(n, normalize(bent + n * 0.0001), 0.9));
		VERTEX = (from_car * vec4(p + push, 1.0)).xyz;
		NORMAL = normalize(mat3(from_car) * n);
	}
}

void fragment() {
	vec4 base = texture(albedo_map, UV) * albedo;
	if (vertex_paint) {
		base.rgb *= pow(COLOR.rgb, vec3(2.2));
	}
	vec3 surface = texture(surface_map, UV).rgb;
	float rough = surface.g * roughness;
	float metal = surface.b * metallic;
	// Paint scrapes off in streaks where the metal has moved.
	float streak = noise(car_pos * vec3(13.0, 70.0, 13.0)) * 0.55 + noise(car_pos * 48.0) * 0.25 + noise(car_pos * 6.0) * 0.2;
	float scraped = smoothstep(0.58, 0.8, streak + dent_amount * 0.12) * smoothstep(0.15, 0.7, dent_amount);
	float grime = dent_amount * 0.6 * noise(car_pos * 7.0);
	base.rgb *= 1.0 - grime;
	base.rgb = mix(base.rgb, vec3(0.3, 0.29, 0.28), scraped * 0.8);
	rough = mix(rough, 0.5, scraped);
	metal = mix(metal, 0.45, scraped);
	float burnt = soot * smoothstep(0.7, 1.5, car_pos.z) * smoothstep(0.3, 0.5, car_pos.y);
	burnt *= smoothstep(0.15, 0.6, noise(car_pos * 3.5) + soot * 0.35);
	base.rgb *= 1.0 - burnt * 0.88;
	ALBEDO = base.rgb;
	ROUGHNESS = mix(rough, 1.0, burnt);
	METALLIC = metal * (1.0 - burnt);
	NORMAL_MAP = texture(normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	EMISSION = emission.rgb * emission_energy;
	if (vertex_paint) {
		EMISSION += pow(COLOR.rgb, vec3(2.2)) * vertex_glow;
	}
}
