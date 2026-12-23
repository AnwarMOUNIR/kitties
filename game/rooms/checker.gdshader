shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 color_a : source_color = vec3(0.96, 0.85, 0.66);
uniform vec3 color_b : source_color = vec3(0.94, 0.74, 0.55);
uniform vec3 grout_color : source_color = vec3(1.0, 0.95, 0.86);
uniform float tile_size = 0.55;
uniform float grout_width = 0.035;
uniform float grout_strength = 0.42;
uniform float roughness = 0.86;
uniform float grain_strength = 0.045;
uniform float tile_variation = 0.035;
uniform float checker_offset = 0.0;
uniform float sheen = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = abs(wnrm);
	vec2 uv;
	if (n.y > 0.65) {
		uv = wpos.xz;
	} else if (n.x > 0.65) {
		uv = wpos.zy;
	} else {
		uv = wpos.xy;
	}
	vec2 q = uv / tile_size + vec2(checker_offset, 0.0);
	vec2 cell = floor(q);
	vec2 f = fract(q);
	float chk = mod(cell.x + cell.y, 2.0);
	vec3 tile = mix(color_a, color_b, chk);
	// Slight painterly mottling within each tile (never noisy).
	float h = hash21(cell + vec2(3.1, 7.7));
	float h2 = hash21(floor(uv * 6.0) + cell * 0.37);
	tile *= 1.0 + (h - 0.5) * tile_variation * 2.0 + sin((uv.x + uv.y) * 2.6 + h * 6.0) * grain_strength * 0.5;
	tile += vec3(0.02, 0.015, 0.005) * (h2 - 0.5) * grain_strength * 2.0;
	// Soft painted grout line.
	vec2 aa = fwidth(q) * 1.25;
	float gx = smoothstep(0.0, grout_width + aa.x, f.x) * smoothstep(0.0, grout_width + aa.x, 1.0 - f.x);
	float gy = smoothstep(0.0, grout_width + aa.y, f.y) * smoothstep(0.0, grout_width + aa.y, 1.0 - f.y);
	float grout = 1.0 - gx * gy;
	tile = mix(tile, grout_color, clamp(grout * grout_strength, 0.0, 1.0));
	// Gentle vertical bounce darkening for walls near the floor, very subtle.
	if (n.x > 0.65 || n.z > 0.65) {
		float y = clamp(wpos.y / 11.5, 0.0, 1.0);
		tile *= mix(0.92, 1.03, smoothstep(0.0, 0.35, y));
	}
	ALBEDO = tile;
	ROUGHNESS = roughness;
	SPECULAR = 0.32 + sheen * 0.25;
}
