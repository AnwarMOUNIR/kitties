shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 color_deep : source_color = vec3(0.75, 0.16, 0.08);
uniform vec3 color_mid : source_color = vec3(1.0, 0.32, 0.12);
uniform vec3 color_hot : source_color = vec3(1.0, 0.72, 0.25);
uniform float speed = 0.35;

varying vec3 wpos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz * 0.65;
	float t = TIME * speed;
	float n = noise2(p * 1.5 + vec2(t, -t * 0.7)) * 0.6 + noise2(p * 3.1 + vec2(-t * 1.4, t)) * 0.4;
	float swirl = sin(p.x * 2.2 + n * 5.0 + t * 2.0) * 0.5 + 0.5;
	float crust = smoothstep(0.55, 0.82, noise2(p * 0.9 + vec2(t * 0.4, 0.0)) * 0.7 + n * 0.3);
	vec3 col = mix(color_deep, color_mid, smoothstep(0.18, 0.72, swirl * 0.6 + n * 0.5));
	col = mix(col, color_hot, smoothstep(0.62, 0.95, swirl * 0.7 + n * 0.45));
	col = mix(col, color_deep * 0.72, crust * 0.55);
	ALBEDO = col * 1.12;
	EMISSION = col * 1.55;
}
