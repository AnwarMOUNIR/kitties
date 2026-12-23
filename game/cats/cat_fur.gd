class_name CatFur
extends RefCounted
## Original procedural fur + painted-marking finish for the Kitten Tower chibi cats.
##
## - Fur finish: tileable strand albedo ("fur_detail") + strand normal ("fur_normal") generated
##   in-house by tools/gen_fur_textures.py, sampled triplanar in the cat's rest pose so the
##   strands stick to the body while the rig animates. Albedo detail + light-reactive strand
##   relief + warm mottling + soft sheen (roughness/rim/backlight), no plastic specular.
## - Painted markings: coat patterns (tabby dorsal stripe, curved flank bands, forehead "M",
##   cheek bars, leg rings, tail rings, cream bib + muzzle, solid dorsal) are painted as smooth
##   3D fields in rest space. They wrap continuously over overlapping ellipsoids (no bead rows,
##   no z-fighting, no floating patches) and rotate with the part because rest space is stored
##   per mesh (model_to_rest, computed once at build).
## - Face/mesh helpers: iris dome material with radial amber/hazel/green/blue gradient and soft
##   vertical pupil, rounded-triangle pillow ears, fur-tuft leaves, curved tapered whiskers,
##   and `ribbon_on_ellipsoid` for small conforming brow ribbons.
##
## Public API used by CatBuilder: `config(cat_def)`, `make_material(...)`, `finish(rig)`,
## `make_iris_material(color, style)`, `dome_mesh()`, `ear_mesh(...)`, `tuft_mesh(...)`,
## `curve_tube_mesh(points, r0, r1)`, `ribbon_on_ellipsoid(...)`.

const TEX_DETAIL := "res://assets/textures/fur_detail.png"
const TEX_NORMAL := "res://assets/textures/fur_normal.png"
const HAIR_TINTS := {
	# warm oak -> chestnut: low-contrast natural variation for the bench top
}

const FUR_SHADER_CODE := """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D fur_detail : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D fur_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 base_color : source_color = vec3(0.72, 0.42, 0.24);
uniform vec3 stripe_color : source_color = vec3(0.28, 0.13, 0.07);
uniform vec3 cream_color : source_color = vec3(0.96, 0.89, 0.79);
uniform mat4 model_to_rest = mat4(1.0);
uniform vec3 body_c = vec3(0.0, 0.34, 0.01);
uniform vec3 body_r = vec3(0.228, 0.25, 0.195);
uniform vec3 head_c = vec3(0.0, 0.625, -0.01);
uniform vec3 head_r = vec3(0.232, 0.198, 0.212);
uniform float allow_pattern = 0.0;
uniform float mode_tabby = 0.0;
uniform float mode_dorsal = 0.0;
uniform float flag_dorsal = 0.0;
uniform float flag_flank = 0.0;
uniform float flag_forehead_m = 0.0;
uniform float flag_cheek = 0.0;
uniform float flag_tail_rings = 0.0;
uniform float tail_kind = 0.0;
uniform float flag_bib = 0.0;
uniform float flag_cream_mask = 0.0;
uniform float fur_scale = 11.0;
uniform float fur_strength = 0.34;
uniform float mottle = 0.30;
uniform float relief = 0.38;
uniform float rim_amt = 0.44;
uniform float rough_base = 0.83;
uniform float brightness = 1.0;

varying vec3 v_rpos;
varying vec3 v_rn;

void vertex() {
	v_rpos = (model_to_rest * vec4(VERTEX, 1.0)).xyz;
	v_rn = normalize(transpose(inverse(mat3(model_to_rest))) * NORMAL);
}

float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 tail_pt(int i) {
	if (i == 0) return vec3(0.000, 0.338, 0.236);
	if (i == 1) return vec3(0.038, 0.382, 0.285);
	if (i == 2) return vec3(0.078, 0.426, 0.324);
	if (i == 3) return vec3(0.124, 0.466, 0.349);
	if (i == 4) return vec3(0.173, 0.501, 0.356);
	if (i == 5) return vec3(0.221, 0.524, 0.347);
	if (i == 6) return vec3(0.265, 0.541, 0.325);
	if (i == 7) return vec3(0.300, 0.553, 0.294);
	return vec3(0.324, 0.561, 0.265);
}

float tail_param(vec3 p) {
	float best = 1e9;
	float bt = 0.0;
	for (int i = 0; i < 8; i++) {
		vec3 a = tail_pt(i);
		vec3 b = tail_pt(i + 1);
		vec3 ba = b - a;
		vec3 pa = p - a;
		float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
		float d = length(pa - ba * h);
		if (d < best) { best = d; bt = (float(i) + h) / 8.0; }
	}
	return bt;
}

// Tabby painted field on the body: dorsal stripe + curved flank bands + cream bib/belly.
// Returns (stripe weight, cream weight).
vec2 body_marks(vec3 p) {
	vec3 q = (p - body_c) / body_r;
	float lat = asin(clamp(q.y, -1.0, 1.0));
	float lon = atan(abs(q.x), q.z);
	float lq = length(q);
	float env = 1.0 - smoothstep(1.42, 1.95, lq);
	if (env <= 0.001) { return vec2(0.0); }
	float s = 0.0;
	if (flag_dorsal > 0.5) {
		float ty = clamp((lat + 0.72) / 2.16, 0.0, 1.0);
		float tp = smoothstep(0.02, 0.13, ty) * (1.0 - smoothstep(0.86, 1.0, ty));
		float hw = 0.098 * (0.70 + 0.30 * tp);
		float m = (1.0 - smoothstep(hw - 0.024, hw + 0.024, abs(q.x))) * tp;
		m *= smoothstep(0.04, 0.17, q.z);
		s = max(s, m);
	}
	if (flag_flank > 0.5) {
		float t = (lon - 0.20) / 1.72;
		if (t > 0.0 && t < 1.0) {
			float tw = pow(sin(t * 3.14159265), 0.55);
			for (int k = 0; k < 6; k++) {
				float latk = 1.00 - 0.275 * float(k);
				float dl = lon - 0.45;
				float lc = latk - 0.56 * dl - 0.07 * dl * dl;
				float hw = 0.104 * tw + 0.012;
				float band = 1.0 - smoothstep(hw - 0.022, hw + 0.022, abs(lat - lc));
				s = max(s, band * tw);
			}
		}
	}
	s *= env;
	// arm + thigh rings (tabby only; read from front and 3/4)
	if (flag_flank > 0.5) {
		float ax = abs(p.x);
		float limb_zone = smoothstep(0.183, 0.208, ax) * smoothstep(-0.15, -0.085, p.z) * (1.0 - smoothstep(0.075, 0.120, p.z));
		if (limb_zone > 0.0) {
			for (int k = 0; k < 3; k++) {
				float yc = 0.470 - 0.056 * float(k);
				float band = 1.0 - smoothstep(0.019, 0.041, abs(p.y - yc));
				s = max(s, band * limb_zone * 0.96);
			}
			for (int k = 0; k < 3; k++) {
				float yc = 0.256 - 0.066 * float(k);
				float band = 1.0 - smoothstep(0.018, 0.040, abs(p.y - yc));
				s = max(s, band * limb_zone * 0.96);
			}
		}
	}
	float c = 0.0;
	if (flag_bib > 0.5) {
		float cx = 0.26 + 0.23 * smoothstep(0.55, -0.35, q.y) + 0.10 * smoothstep(-0.45, 0.45, q.y);
		float fm = 1.0 - smoothstep(cx - 0.09, cx + 0.09, abs(q.x));
		float fz = 1.0 - smoothstep(-0.62, -0.28, q.z);
		float ftop = 1.0 - smoothstep(0.76, 0.95, q.y);
		c = fm * fz * ftop * env;
	}
	return vec2(s, c);
}

// Tabby painted field on the head: forehead "M", cheek bars, cream muzzle/chin, dorsal cap.
vec2 head_marks(vec3 p) {
	if (mode_tabby < 0.5 && mode_dorsal < 0.5) { return vec2(0.0); }
	vec3 q = (p - head_c) / head_r;
	float lq = length(q);
	float env = 1.0 - smoothstep(1.00, 1.26, lq);
	if (env <= 0.001) { return vec2(0.0); }
	float fx = q.x;
	float fy = q.y;
	float fz = q.z;
	float s = 0.0;
	float c = 0.0;
	if (mode_tabby > 0.5) {
		if (flag_forehead_m > 0.5) {
			float ty = clamp((fy - 0.18) / 0.78, 0.0, 1.0);
			float tp = smoothstep(0.0, 0.15, ty) * (1.0 - smoothstep(0.78, 1.0, ty));
			float hw = 0.060 * (0.62 + 0.60 * ty);
			float front = 1.0 - smoothstep(0.18, 0.48, fz);
			float m = (1.0 - smoothstep(hw - 0.020, hw + 0.020, abs(fx))) * tp * front;
			s = max(s, m);
			for (int k = 0; k < 2; k++) {
				float sx = (k == 0) ? -1.0 : 1.0;
				float ty2 = clamp((fy - 0.26) / 0.64, 0.0, 1.0);
				float tp2 = smoothstep(0.0, 0.18, ty2) * (1.0 - smoothstep(0.70, 1.0, ty2));
				float u = clamp((0.90 - fy) / 0.64, 0.0, 1.5);
				float xc = sx * (0.060 + 0.40 * pow(u, 1.25));
				float hw2 = 0.056 * (0.42 + 0.58 * tp2);
				float front2 = 1.0 - smoothstep(-0.12, 0.16, fz);
				float m2 = (1.0 - smoothstep(hw2 - 0.018, hw2 + 0.018, abs(fx - xc))) * tp2 * front2;
				s = max(s, m2 * 0.95);
			}
		}
		if (flag_cheek > 0.5) {
			float side = smoothstep(0.42, 0.68, abs(fx));
			float nz = 1.0 - smoothstep(-0.02, 0.30, fz);
			for (int k = 0; k < 2; k++) {
				float yc = 0.045 - 0.12 * fz - 0.19 * float(k);
				float hw = 0.052 * (0.7 + 0.3 * side);
				float band = 1.0 - smoothstep(hw - 0.020, hw + 0.020, abs(fy - yc));
				s = max(s, band * side * nz);
			}
		}
		if (flag_cream_mask > 0.5) {
			float lim = fy + 0.15 + 0.28 * abs(fx);
			float cm = 1.0 - smoothstep(-0.12, 0.03, lim);
			float cf = 1.0 - smoothstep(-0.38, 0.02, fz);
			c = cm * cf;
		}
	}
	if (flag_dorsal > 0.5) {
		float back = smoothstep(0.04, 0.34, fz);
		float top = smoothstep(0.10, 0.46, fy);
		float hw = 0.085 * (0.75 + 0.25 * back);
		float m = (1.0 - smoothstep(hw - 0.026, hw + 0.026, abs(fx))) * back * top;
		s = max(s, m);
	}
	return vec2(s * env, c * env);
}

void fragment() {
	vec3 p = v_rpos;
	vec3 rn = normalize(v_rn);
	vec3 w = pow(abs(rn), vec3(5.0));
	w /= max(w.x + w.y + w.z, 1e-5);
	vec3 fq = p * fur_scale;
	vec3 dcol = texture(fur_detail, fq.zy).rgb * w.x + texture(fur_detail, fq.xz).rgb * w.y + texture(fur_detail, fq.xy).rgb * w.z;
	vec3 ncol = texture(fur_normal, fq.zy).xyz * w.x + texture(fur_normal, fq.xz).xyz * w.y + texture(fur_normal, fq.xy).xyz * w.z;
	vec2 nxy = ncol.xy * 2.0 - 1.0;
	float var = (dcol.r - 0.5) * 2.0;
	float mot = (dcol.g - 0.5) * 2.0;
	float shn = (dcol.b - 0.5) * 2.0;
	// light-reactive strand relief (fake micro-normal shading from the normal map)
	float rel = nxy.x * 0.62 + nxy.y * 0.78;
	vec3 col = base_color * brightness;
	col *= 1.0 + var * fur_strength + mot * mottle + rel * relief * 0.32;
	col += base_color * vec3(0.20, 0.08, -0.04) * mot * 0.22;
	float stripe_w = 0.0;
	float cream_w = 0.0;
	if (allow_pattern > 0.5) {
		vec2 bm = body_marks(p);
		vec2 hm = head_marks(p);
		stripe_w = max(bm.x, hm.x);
		cream_w = max(bm.y, hm.y);
		if (flag_tail_rings > 0.5) {
			if (tail_kind < 0.5) {
				if (p.z > 0.225 && p.y > 0.30 && p.x < 0.45) {
					float tt = tail_param(p);
					float ring = 0.0;
					for (int k = 0; k < 4; k++) {
						float tc = 0.19 + 0.215 * float(k);
						ring = max(ring, 1.0 - smoothstep(0.036, 0.062, abs(tt - tc)));
					}
					stripe_w = max(stripe_w, ring);
					cream_w = max(cream_w, smoothstep(0.900, 0.960, tt));
				}
			} else if (tail_kind < 1.5) {
				if (p.z > 0.235 && p.y > 0.33 && abs(p.x) < 0.17) {
					float ring = 0.0;
					for (int k = 0; k < 2; k++) {
						ring = max(ring, 1.0 - smoothstep(0.024, 0.046, abs(p.y - (0.405 + 0.070 * float(k)))));
					}
					stripe_w = max(stripe_w, ring);
					cream_w = max(cream_w, smoothstep(0.512, 0.548, p.y));
				}
			} else if (tail_kind < 2.5) {
				if (p.z > 0.22 && p.y > 0.36 && abs(p.x) < 0.15) {
					float ring = 0.0;
					for (int k = 0; k < 3; k++) {
						ring = max(ring, 1.0 - smoothstep(0.022, 0.044, abs(p.y - (0.415 + 0.060 * float(k)))));
					}
					stripe_w = max(stripe_w, ring * 0.92);
					cream_w = max(cream_w, smoothstep(0.580, 0.618, p.y));
				}
			} else if (tail_kind < 3.5) {
				if (p.z > 0.22 && p.y > 0.36 && abs(p.x) < 0.14 && p.y < 0.535) {
					float ring = 0.0;
					for (int k = 0; k < 2; k++) {
						ring = max(ring, 1.0 - smoothstep(0.022, 0.044, abs(p.y - (0.405 + 0.065 * float(k)))));
					}
					stripe_w = max(stripe_w, ring * 0.92);
					cream_w = max(cream_w, smoothstep(0.505, 0.530, p.y));
				}
			}
		}
	}
	float shade = 1.0 + var * fur_strength * 0.72 + mot * mottle * 0.55 + rel * relief * 0.28;
	vec3 scol = stripe_color * shade * 0.97;
	vec3 ccol = cream_color * (1.0 + var * fur_strength * 0.62 + mot * mottle * 0.45 + rel * relief * 0.20);
	col = mix(col, scol, clamp(stripe_w, 0.0, 1.0));
	col = mix(col, ccol, clamp(cream_w, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = clamp(rough_base - shn * 0.09 + var * 0.05, 0.35, 1.0);
	SPECULAR = 0.27 + shn * 0.05;
	RIM = rim_amt;
	RIM_TINT = 0.62;
	BACKLIGHT = col * 0.085;
}
"""

const IRIS_SHADER_CODE := """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 iris_color : source_color = vec3(0.78, 0.50, 0.20);
uniform float pupil_w = 0.190;
uniform float pupil_h = 0.350;
uniform float glow = 0.20;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	vec3 warm_light = vec3(1.0, 0.94, 0.76);
	vec3 light = mix(iris_color, warm_light, 0.68) * 1.20;
	vec3 mid = mix(iris_color, warm_light, 0.18);
	vec3 edge = iris_color * 0.42;
	vec3 col = mix(light, mid, smoothstep(0.06, 0.52, r));
	col = mix(col, edge, smoothstep(0.58, 0.94, r));
	float a = atan(p.y, p.x);
	float fib = 0.5 + 0.5 * sin(a * 23.0 + sin(a * 7.0) * 2.2 + r * 11.0);
	col *= 1.0 + (fib - 0.5) * 0.20 * smoothstep(0.20, 0.44, r);
	// luminous lower crescent
	float cres = smoothstep(0.10, -0.58, p.y) * smoothstep(0.86, 0.46, r) * smoothstep(0.14, 0.40, r);
	col += iris_color * 0.32 * cres;
	// soft vertical-ish pupil
	vec2 pd = vec2(p.x / pupil_w, p.y / pupil_h);
	float d = length(pd);
	float pm = 1.0 - smoothstep(0.84, 1.05, d);
	vec3 pcol = mix(vec3(0.075, 0.043, 0.030), vec3(0.020, 0.013, 0.011), smoothstep(0.2, 0.8, 1.0 - d));
	col = mix(col, pcol, pm);
	// limbal ring
	float limb = smoothstep(0.82, 1.0, r);
	col = mix(col, vec3(0.150, 0.085, 0.055), limb * 0.80);
	ALBEDO = col;
	ROUGHNESS = 0.13;
	SPECULAR = 0.72;
	EMISSION = col * glow;
}
"""

static var _fur_shader: Shader
static var _iris_shader: Shader
static var _tex_detail: Texture2D
static var _tex_normal: Texture2D
static var _tex_ready := false

# ---------------------------------------------------------------------------
# Coat config
# ---------------------------------------------------------------------------

static func config(cat_def: Dictionary) -> Dictionary:
	var coat: Dictionary = cat_def.get("coat", {})
	var pat := str(coat.get("pattern", "tabby"))
	var bw := 1.07 if bool(coat.get("stocky", false)) else 1.0
	var hs := float(cat_def.get("head_scale", 1.0))
	var tabby := pat == "tabby"
	var mode := "none"
	if tabby:
		mode = "tabby"
	elif bool(coat.get("dorsal", false)):
		mode = "dorsal"
	var stripe := _col(coat, "stripe", "#5A2D1C")
	if pat == "solid" and str(cat_def.get("id", "")) == "ombre":
		stripe = Color("#6A5588")
	var ttype := str(coat.get("tail_type", "ringed"))
	var tk := 0.0
	if ttype == "stub":
		tk = 1.0
	elif ttype == "plume":
		tk = 2.0
	elif ttype == "tuft":
		tk = 3.0
	elif ttype != "ringed":
		tk = 4.0
	return {
		"mode": mode,
		"stripe": stripe,
		"cream": _col(coat, "cream", "#F9E8CE"),
		"body_c": Vector3(0.0, 0.34, 0.01),
		"body_r": Vector3(0.228 * bw, 0.25, 0.195 * bw),
		"head_c": Vector3(0.0, 0.625, -0.01),
		"head_r": Vector3(0.232 * hs, 0.198, 0.212),
		"dorsal": 1.0 if (bool(coat.get("dorsal", false)) or tabby) else 0.0,
		"flank": 1.0 if (bool(coat.get("flank_bands", false)) and tabby) else 0.0,
		"forehead_m": 1.0 if (bool(coat.get("forehead_m", false)) and tabby) else 0.0,
		"cheek": 1.0 if (bool(coat.get("cheek_bars", false)) and tabby) else 0.0,
		"tail_rings": 1.0 if tk < 3.5 else 0.0,
		"tail_kind": tk,
		"bib": 1.0 if (bool(coat.get("bib", false)) and tabby) else 0.0,
		"cream_mask": 1.0 if tabby else 0.0,
		"stocky": bw,
		"head_scale": hs,
		"pattern": pat,
	}

static func _col(coat: Dictionary, key: String, fallback: String) -> Color:
	var raw: Variant = coat.get(key, fallback)
	if raw is Color:
		return raw
	return Color(str(raw))

# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------

static func _get_fur_shader() -> Shader:
	if _fur_shader == null:
		_fur_shader = Shader.new()
		_fur_shader.code = FUR_SHADER_CODE
	return _fur_shader

static func _get_iris_shader() -> Shader:
	if _iris_shader == null:
		_iris_shader = Shader.new()
		_iris_shader.code = IRIS_SHADER_CODE
	return _iris_shader

static func _ensure_textures() -> void:
	if _tex_ready:
		return
	_tex_ready = true
	_tex_detail = null
	_tex_normal = null
	if ResourceLoader.exists(TEX_DETAIL):
		var d: Resource = load(TEX_DETAIL)
		if d is Texture2D:
			_tex_detail = d
	if ResourceLoader.exists(TEX_NORMAL):
		var n: Resource = load(TEX_NORMAL)
		if n is Texture2D:
			_tex_normal = n
	if _tex_detail == null:
		_tex_detail = _fallback_tex(0)
	if _tex_normal == null:
		_tex_normal = _fallback_tex(1)

static func _fallback_tex(kind: int) -> ImageTexture:
	# Tiny deterministic stand-in if the generated PNGs are not imported yet; keeps the game
	# compiling and rendering during concurrent runs instead of failing on a missing import.
	var img := Image.create(16, 16, false, Image.FORMAT_RGB8)
	for y in 16:
		for x in 16:
			if kind == 0:
				var v := 0.5 + 0.10 * sin(float(x) * 1.7 + float(y) * 0.4) + 0.07 * sin(float(y) * 1.9)
				img.set_pixel(x, y, Color(v, 0.5 + 0.05 * sin(float(x) + float(y) * 0.3), 0.5 + 0.04 * sin(float(x) * 0.6)))
			else:
				img.set_pixel(x, y, Color(0.5, 0.5, 1.0))
	return ImageTexture.create_from_image(img)

static func make_material(color: Color, cfg: Dictionary, allow_pattern: bool = true, kind: String = "fur") -> ShaderMaterial:
	_ensure_textures()
	var m := ShaderMaterial.new()
	m.shader = _get_fur_shader()
	m.set_shader_parameter("fur_detail", _tex_detail)
	m.set_shader_parameter("fur_normal", _tex_normal)
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("stripe_color", cfg.get("stripe", Color("#4A2414")))
	m.set_shader_parameter("cream_color", cfg.get("cream", Color("#F8E7CF")))
	m.set_shader_parameter("body_c", cfg.get("body_c", Vector3(0.0, 0.34, 0.01)))
	m.set_shader_parameter("body_r", cfg.get("body_r", Vector3(0.228, 0.25, 0.195)))
	m.set_shader_parameter("head_c", cfg.get("head_c", Vector3(0.0, 0.625, -0.01)))
	m.set_shader_parameter("head_r", cfg.get("head_r", Vector3(0.232, 0.198, 0.212)))
	m.set_shader_parameter("allow_pattern", 1.0 if allow_pattern else 0.0)
	var mode := str(cfg.get("mode", "none"))
	m.set_shader_parameter("mode_tabby", 1.0 if mode == "tabby" else 0.0)
	m.set_shader_parameter("mode_dorsal", 1.0 if mode == "dorsal" else 0.0)
	for flag_name in ["dorsal", "flank", "forehead_m", "cheek", "tail_rings", "bib", "cream_mask"]:
		m.set_shader_parameter("flag_" + flag_name, float(cfg.get(flag_name, 0.0)))
	m.set_shader_parameter("tail_kind", float(cfg.get("tail_kind", 0.0)))
	m.set_shader_parameter("fur_scale", 15.0 if kind == "fur" else 16.0)
	m.set_shader_parameter("fur_strength", 0.26 if kind == "fur" else 0.19)
	m.set_shader_parameter("mottle", 0.13 if kind == "fur" else 0.09)
	m.set_shader_parameter("relief", 0.23 if kind == "fur" else 0.15)
	m.set_shader_parameter("rim_amt", 0.46 if kind == "fur" else 0.34)
	m.set_shader_parameter("rough_base", 0.83 if kind == "fur" else 0.88)
	m.set_shader_parameter("model_to_rest", Transform3D.IDENTITY)
	m.set_meta("cat_fur", true)
	m.set_meta("cat_kind", kind)
	return m

static func make_iris_material(iris_col: Color, style: String = "round") -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _get_iris_shader()
	m.set_shader_parameter("iris_color", iris_col)
	if style == "sleepy":
		m.set_shader_parameter("pupil_w", 0.27)
		m.set_shader_parameter("pupil_h", 0.31)
	elif style == "wide":
		m.set_shader_parameter("pupil_w", 0.165)
		m.set_shader_parameter("pupil_h", 0.31)
	else:
		m.set_shader_parameter("pupil_w", 0.190)
		m.set_shader_parameter("pupil_h", 0.350)
	return m

## Attach per-mesh rest matrices to every CatFur material in the rig (call once at build end).
static func finish(rig: CatRig) -> void:
	if rig == null or rig.visual == null:
		return
	var visual: Node3D = rig.visual
	var nodes := visual.find_children("*", "MeshInstance3D", true, false)
	for node in nodes:
		var mi := node as MeshInstance3D
		if mi == null or mi.material_override == null:
			continue
		var mat := mi.material_override as ShaderMaterial
		if mat == null or not mat.has_meta("cat_fur"):
			continue
		var dup := mat.duplicate() as ShaderMaterial
		dup.set_meta("cat_fur", true)
		dup.set_meta("cat_kind", mat.get_meta("cat_kind", "fur"))
		dup.set_shader_parameter("model_to_rest", _visual_xform(visual, mi))
		mi.material_override = dup

static func _visual_xform(visual: Node3D, mi: Node3D) -> Transform3D:
	var xf := mi.transform
	var p: Node = mi.get_parent()
	while p != null and p != visual:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf

# ---------------------------------------------------------------------------
# Original mesh helpers
# ---------------------------------------------------------------------------

static func _smooth_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	# Godot front faces are clockwise viewed from the front: face cross must oppose outward normal.
	var face := (b - a).cross(c - a)
	if face.dot(na + nb + nc) > 0.0:
		var tb := b; b = c; c = tb
		var tn := nb; nb = nc; nc = tn
	st.set_normal(na); st.add_vertex(a)
	st.set_normal(nb); st.add_vertex(b)
	st.set_normal(nc); st.add_vertex(c)

static func _ring_pt(center: Vector3, u: Vector3, v: Vector3, rx: float, rz: float, ang: float) -> Vector3:
	return center + u * (cos(ang) * rx) + v * (sin(ang) * rz)

## Rounded-triangle "pillow" ear: soft thick rim, domed front/back, rounded tip (never a sharp cone).
## Local frame: base at y=0, tip at y=height, front = -Z. Returns an ArrayMesh.
static func ear_mesh(width: float, height: float, depth: float, rows: int = 14, cols: int = 24, pointy: float = 0.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var grid: Array = []
	var norms: Array = []
	for j in range(rows + 1):
		var v := float(j) / float(rows)
		# width profile: fat rounded base, gently tapering to a soft dome tip
		var round_tip := 1.0
		if v > 0.72:
			round_tip = sqrt(maxf(0.0, 1.0 - pow((v - 0.72) / 0.28, 2.0)))
		var base_w := pow(maxf(0.0, 1.0 - pow(v, 2.8)), 0.62) * (0.64 + 0.36 * (1.0 - v))
		var wv := hw * base_w * round_tip
		if pointy > 0.0:
			var sharp_w := hw * pow(maxf(0.0, 1.0 - v), 0.60 + 0.30 * pointy) * (0.56 + 0.44 * sqrt(maxf(0.0, 1.0 - v * v))) * lerpf(round_tip, 1.0, pointy * 0.8)
			wv = lerpf(wv, sharp_w, clampf(pointy * 1.2, 0.0, 1.0))
		var thick := depth * (0.26 + 0.74 * pow(maxf(0.0, 1.0 - v), 0.55)) * lerpf(round_tip, 1.0, pointy * 0.7)
		var cy := height * v
		var cz := -0.010 * sin(v * PI) - 0.006 * v
		var row: Array = []
		var nrow: Array = []
		for i in range(cols):
			var a := TAU * float(i) / float(cols)
			var px := cos(a) * maxf(wv, 0.0012)
			var pz := cz + sin(a) * maxf(thick, 0.0012)
			var p := Vector3(px, cy, pz)
			row.append(p)
			var nn := Vector3(px / maxf(wv, 0.012), -0.16 * v, (pz - cz) / maxf(thick, 0.012))
			if nn.length() < 0.001:
				nn = Vector3(0, 0, -1)
			nrow.append(nn.normalized())
		grid.append(row)
		norms.append(nrow)
	for j in range(rows):
		for i in range(cols):
			var i2 := (i + 1) % cols
			var a: Vector3 = grid[j][i]
			var b: Vector3 = grid[j][i2]
			var c: Vector3 = grid[j + 1][i2]
			var d: Vector3 = grid[j + 1][i]
			_smooth_tri(st, a, b, c, norms[j][i], norms[j][i2], norms[j + 1][i2])
			_smooth_tri(st, a, c, d, norms[j][i], norms[j + 1][i2], norms[j + 1][i])
	# small rounded base cap so the ear never shows a hole if tilted
	var nc := Vector3(0, -1, 0)
	for i in range(cols):
		var i2 := (i + 1) % cols
		_smooth_tri(st, Vector3(0, 0, 0), grid[0][i2], grid[0][i], nc, nc, nc)
	return st.commit()

## Soft tapered fur tuft / leaf used for cheek tufts, chest ruff, ear fluff, tail plume.
## Grows along +Y from the origin, bends toward +Z; base is embedded at the origin.
static func tuft_mesh(length: float, width: float, bend: float = 0.35, rows: int = 9, cols: int = 10) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid: Array = []
	var norms: Array = []
	for j in range(rows + 1):
		var t := float(j) / float(rows)
		var r := width * (0.72 + 0.28 * sin(PI * minf(t * 1.5, 1.0))) * pow(maxf(0.0, 1.0 - t), 0.82)
		r = maxf(r, 0.0009)
		var cy := length * t
		var cz := bend * length * t * t
		var row: Array = []
		var nrow: Array = []
		for i in range(cols):
			var a := TAU * float(i) / float(cols)
			var px := cos(a) * r
			var pz := cz + sin(a) * r * 0.60
			row.append(Vector3(px, cy, pz))
			var nn := Vector3(cos(a) / maxf(r, 0.01), -0.22, sin(a) * 0.6 / maxf(r, 0.01) + 0.22)
			nrow.append(nn.normalized())
		grid.append(row)
		norms.append(nrow)
	for j in range(rows):
		for i in range(cols):
			var i2 := (i + 1) % cols
			_smooth_tri(st, grid[j][i], grid[j][i2], grid[j + 1][i2], norms[j][i], norms[j][i2], norms[j + 1][i2])
			_smooth_tri(st, grid[j][i], grid[j + 1][i2], grid[j + 1][i], norms[j][i], norms[j + 1][i2], norms[j + 1][i])
	return st.commit()

## Front dome mesh for the eye, UV mapped as a centred disc (iris shader reads UV).
static func dome_mesh(cols: int = 28, rings: int = 10) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid: Array = []
	var norms: Array = []
	var uvs: Array = []
	for j in range(rings + 1):
		var r := float(j) / float(rings)
		var row: Array = []
		var nrow: Array = []
		var urow: Array = []
		for i in range(cols + 1):
			var a := TAU * float(i) / float(cols)
			var x := r * cos(a)
			var y := r * sin(a)
			var z := -sqrt(maxf(0.0001, 1.0 - r * r * 0.94))
			row.append(Vector3(x, y, z))
			nrow.append(Vector3(x, y, z * 0.6).normalized())
			urow.append(Vector2(0.5 + x * 0.5, 0.5 + y * 0.5))
		grid.append(row)
		norms.append(nrow)
		uvs.append(urow)
	for j in range(rings):
		for i in range(cols):
			var a: Vector3 = grid[j][i]
			var b: Vector3 = grid[j][i + 1]
			var c: Vector3 = grid[j + 1][i + 1]
			var d: Vector3 = grid[j + 1][i]
			for tri in [[a, b, c, norms[j][i], norms[j][i + 1], norms[j + 1][i + 1], uvs[j][i], uvs[j][i + 1], uvs[j + 1][i + 1]], [a, c, d, norms[j][i], norms[j + 1][i + 1], norms[j + 1][i], uvs[j][i], uvs[j + 1][i + 1], uvs[j + 1][i]]]:
				var aa: Vector3 = tri[0]; var bb: Vector3 = tri[1]; var cc: Vector3 = tri[2]
				var naa: Vector3 = tri[3]; var nbb: Vector3 = tri[4]; var ncc: Vector3 = tri[5]
				var uaa: Vector2 = tri[6]; var ubb: Vector2 = tri[7]; var ucc: Vector2 = tri[8]
				var face := (bb - aa).cross(cc - aa)
				if face.dot(naa + nbb + ncc) > 0.0:
					var tb := bb; bb = cc; cc = tb
					var tn := nbb; nbb = ncc; ncc = tn
					var tu := ubb; ubb = ucc; ucc = tu
				st.set_normal(naa); st.set_uv(uaa); st.add_vertex(aa)
				st.set_normal(nbb); st.set_uv(ubb); st.add_vertex(bb)
				st.set_normal(ncc); st.set_uv(ucc); st.add_vertex(cc)
	return st.commit()

## Tapered curved tube through a polyline (whiskers, eyelids, philtrum, small lashes).
## Extra per-point radii can be supplied; r0->r1 taper is applied otherwise.
static func curve_tube_mesh(points: Array, r0: float, r1: float, sides: int = 6, radii: Array = []) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := points.size()
	if n < 2:
		return st.commit()
	var rings: Array = []
	var norms: Array = []
	for i in n:
		var p: Vector3 = points[i]
		var prev: Vector3 = points[maxi(0, i - 1)]
		var nxt: Vector3 = points[mini(n - 1, i + 1)]
		var tan := (nxt - prev)
		if tan.length() < 1e-6:
			tan = Vector3(0, 1, 0)
		tan = tan.normalized()
		var up := Vector3(0, 0, 1)
		if absf(tan.dot(up)) > 0.92:
			up = Vector3(0, 1, 0)
		var bin := tan.cross(up).normalized()
		var nor := bin.cross(tan).normalized()
		var rad: float = float(radii[i]) if i < radii.size() else lerpf(r0, r1, float(i) / float(n - 1))
		var row: Array = []
		var nrow: Array = []
		for k in sides:
			var a := TAU * float(k) / float(sides)
			var off := bin * cos(a) + nor * sin(a)
			row.append(p + off * rad)
			nrow.append(off)
		rings.append(row)
		norms.append(nrow)
	for i in range(n - 1):
		for k in sides:
			var k2 := (k + 1) % sides
			_smooth_tri(st, rings[i][k], rings[i][k2], rings[i + 1][k2], norms[i][k], norms[i][k2], norms[i + 1][k2])
			_smooth_tri(st, rings[i][k], rings[i + 1][k2], rings[i + 1][k], norms[i][k], norms[i + 1][k2], norms[i + 1][k])
	return st.commit()

## Smooth tapered ribbon conforming to an ellipsoid surface (spherical path in (lon, lat) radians;
## lon=0 is +Z/back, +/-PI is -Z/front). Offset is along the outward ellipsoid normal (metres).
## Used for subtle brows; the large coat stripes are painted in CatFur's rest-space field.
static func ribbon_on_ellipsoid(parent: Node3D, center: Vector3, radii: Vector3, path: Array, half_width: float, material: Material, offset: float = 0.003, taper: bool = true, shadow: bool = false) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := path.size()
	if rows < 2:
		return null
	var left: Array = []
	var mid: Array = []
	var right: Array = []
	var nrm: Array = []
	for i in rows:
		var pt: Vector2 = path[i]
		var prev: Vector2 = path[maxi(0, i - 1)]
		var nxt: Vector2 = path[mini(rows - 1, i + 1)]
		var tan := nxt - prev
		if tan.length() < 1e-6:
			tan = Vector2(0, 1)
		tan = tan.normalized()
		var perp := Vector2(-tan.y, tan.x)
		var t := float(i) / float(rows - 1)
		var w := half_width
		if taper:
			w *= sin(PI * clampf(t, 0.04, 0.96))
		var angs := [Vector2(pt.x + perp.x * w, pt.y + perp.y * w), pt, Vector2(pt.x - perp.x * w, pt.y - perp.y * w)]
		for k in 3:
			var ang: Vector2 = angs[k]
			var dir := Vector3(sin(ang.x) * cos(ang.y), sin(ang.y), cos(ang.x) * cos(ang.y))
			var surf := center + Vector3(dir.x * radii.x, dir.y * radii.y, dir.z * radii.z)
			var nrmv := Vector3(dir.x / radii.x, dir.y / radii.y, dir.z / radii.z).normalized()
			var v := surf + nrmv * offset
			if k == 0: left.append(v)
			elif k == 1: mid.append(v)
			else: right.append(v)
			if i == 0:
				nrm.append(nrmv)
	for i in range(rows - 1):
		for seg in [[left[i], mid[i], mid[i + 1], left[i + 1]], [mid[i], right[i], right[i + 1], mid[i + 1]]]:
			var a: Vector3 = seg[0]; var b: Vector3 = seg[1]; var c: Vector3 = seg[2]; var d: Vector3 = seg[3]
			var n := (b - a).cross(c - a)
			if n.length() < 1e-10:
				continue
			n = n.normalized()
			if n.dot(a - center) < 0.0:
				n = -n
			# front-face winding: face cross must oppose outward normal
			if (b - a).cross(c - a).dot(n) > 0.0:
				_smooth_tri(st, a, c, b, n, n, n)
				_smooth_tri(st, a, d, c, n, n, n)
			else:
				_smooth_tri(st, a, b, c, n, n, n)
				_smooth_tri(st, a, c, d, n, n, n)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if not shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi
