class_name UIKit
extends RefCounted
## Design-system tokens + component builders for the Kitten Tower UI.
## House language: Apple HIG judgment + Carbon grid/tokens, tuned into a cozy cream
## paper toy-shop: Fredoka display, Nunito body, one rose primary, mint/honey accents.

# --- color roles ---
const PAPER := Color("#FFF7EC")
const SURFACE := Color("#FFFDF8")
const SURFACE_ALT := Color("#F8EBDD")
const SURFACE_DEEP := Color("#F2E0CE")
const INK := Color("#3B2A26")
const INK_SOFT := Color("#6E5A52")
const INK_FAINT := Color("#9A857B")
const LINE := Color("#E7D5C4")
const LINE_STRONG := Color("#D4BEA9")
const ROSE := Color("#E8577E")
const ROSE_HOVER := Color("#F06B90")
const ROSE_PRESS := Color("#CC4166")
const ROSE_SOFT := Color("#FDE3EA")
const MINT := Color("#2FAE99")
const MINT_HOVER := Color("#3AC2AC")
const MINT_SOFT := Color("#DDF5F0")
const HONEY := Color("#F0B23C")
const HONEY_DARK := Color("#C9881A")
const HONEY_SOFT := Color("#FFF1CF")
const SKY := Color("#5E9FE5")
const SKY_SOFT := Color("#E3F0FD")
const SUCCESS := Color("#248A65")
const SUCCESS_SOFT := Color("#DFF4EA")
const WARNING := Color("#B96E0F")
const WARNING_SOFT := Color("#FFF0D6")
const DANGER := Color("#C93F38")
const DANGER_SOFT := Color("#FCE3E0")
const INFO_SOFT := Color("#E4EEFB")
const OVERLAY_INK := Color("#221A2E")
const PAPER_ON_DARK := Color("#FFF4E6")
const FOCUS := Color("#3C7BC9")
const WHITE := Color("#FFFFFF")

const SPACE := [2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80]

static var _fonts: Dictionary = {}
static var _font_iface: TextServer = null

static func _iface() -> TextServer:
	if _font_iface == null:
		_font_iface = TextServerManager.get_primary_interface()
	return _font_iface

static func font(kind: String = "body", weight: int = 500) -> Font:
	var key := kind + ":" + str(weight)
	if _fonts.has(key):
		return _fonts[key]
	var base_path := "res://assets/fonts/Fredoka.ttf" if kind == "display" else "res://assets/fonts/Nunito.ttf"
	var f: Font = load(base_path)
	if f != null:
		var fv := FontVariation.new()
		fv.base_font = f
		if _iface() != null:
			var tag: int = _iface().name_to_tag("wght")
			fv.variation_opentype = {tag: weight}
		# slight optical rounding on display type
		fv.spacing_glyph = 0
		f = fv
	_fonts[key] = f
	return f

# --- primitives ---

static func label(text: String, opts: Dictionary = {}) -> Label:
	var l := Label.new()
	l.text = text
	var kind := str(opts.get("font", "body"))
	var weight := int(opts.get("weight", 600 if kind == "display" else 500))
	l.add_theme_font_override("font", font(kind, weight))
	l.add_theme_font_size_override("font_size", int(opts.get("size", 16)))
	l.add_theme_color_override("font_color", opts.get("color", INK))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if opts.get("wrap", false) else TextServer.AUTOWRAP_OFF
	if opts.has("width"):
		l.custom_minimum_size.x = float(opts["width"])
	if opts.has("max_width"):
		l.custom_minimum_size.x = minf(l.custom_minimum_size.x, float(opts["max_width"]))
	l.horizontal_alignment = {"left": HORIZONTAL_ALIGNMENT_LEFT, "center": HORIZONTAL_ALIGNMENT_CENTER, "right": HORIZONTAL_ALIGNMENT_RIGHT}.get(str(opts.get("align", "left")), HORIZONTAL_ALIGNMENT_LEFT)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if opts.has("uppercase") and bool(opts["uppercase"]):
		l.text = l.text.to_upper()
	if opts.has("line_spacing"):
		l.add_theme_constant_override("line_spacing", int(opts["line_spacing"]))
	if opts.has("outline"):
		l.add_theme_color_override("font_outline_color", opts.get("outline_color", Color(0, 0, 0, 0.35)))
		l.add_theme_constant_override("outline_size", int(opts["outline"]))
	return l

static func rich(text: String, opts: Dictionary = {}) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = text
	r.add_theme_font_override("normal_font", font("body", int(opts.get("weight", 500))))
	r.add_theme_font_override("bold_font", font("body", 700))
	r.add_theme_font_size_override("normal_font_size", int(opts.get("size", 16)))
	r.add_theme_font_size_override("bold_font_size", int(opts.get("size", 16)))
	r.add_theme_color_override("default_color", opts.get("color", INK))
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if opts.has("width"):
		r.custom_minimum_size.x = float(opts["width"])
	return r

static func vbox(sep: int = 8) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

static func hbox(sep: int = 8) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

static func spacer(w: float = 0.0, h: float = 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if w > 0.0 and h == 0.0:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if h > 0.0 and w == 0.0:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

static func stylebox(bg: Color, radius: int = 16, border: Color = Color(0, 0, 0, 0), border_w: int = 0, pad: int = 0, shadow: bool = false, shadow_size: int = 16, shadow_color: Color = Color(0.28, 0.16, 0.1, 0.14)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 10
	sb.anti_aliasing = true
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	if pad > 0:
		sb.content_margin_left = pad
		sb.content_margin_right = pad
		sb.content_margin_top = pad
		sb.content_margin_bottom = pad
	if shadow:
		sb.shadow_color = shadow_color
		sb.shadow_size = shadow_size
		sb.shadow_offset = Vector2(0, 4)
	return sb

static func panel(opts: Dictionary = {}) -> PanelContainer:
	var p := PanelContainer.new()
	var bg: Color = opts.get("bg", SURFACE)
	var radius := int(opts.get("radius", 24))
	var pad := int(opts.get("pad", 24))
	var border: Color = opts.get("border", LINE)
	var bw := int(opts.get("border_w", 1))
	var shadow := bool(opts.get("shadow", true))
	var sb := stylebox(bg, radius, border, bw, pad, shadow, int(opts.get("shadow_size", 22)), opts.get("shadow_color", Color(0.28, 0.16, 0.1, 0.16)))
	if opts.has("top_highlight"):
		sb.border_width_top = 2
		sb.border_color = opts["top_highlight"]
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_STOP if bool(opts.get("modal", false)) else Control.MOUSE_FILTER_PASS
	return p

static func backdrop_panel(opts: Dictionary = {}) -> PanelContainer:
	# Semi-opaque cream panel that sits over the live 3D world with soft warmth.
	var o := {"bg": Color("#FFF8EEF5"), "radius": 28, "pad": 28, "border": Color("#FFF1E0"), "border_w": 2, "shadow": true, "shadow_size": 28}
	o.merge(opts, true)
	return panel(o)

static func dark_panel(opts: Dictionary = {}) -> PanelContainer:
	var o := {"bg": Color("#231B2EF2"), "radius": 24, "pad": 24, "border": Color("#3B3050"), "border_w": 1, "shadow": true, "shadow_size": 26, "shadow_color": Color(0, 0, 0, 0.35)}
	o.merge(opts, true)
	return panel(o)

static func icon(icon_name: String, size: float = 24.0, color: Color = INK) -> KTIcons:
	var ic := KTIcons.new()
	ic.setup(icon_name, size, color)
	return ic

static func badge(icon_name: String, bg: Color, fg: Color, size: float = 44.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(size, size)
	p.add_theme_stylebox_override("panel", stylebox(bg, int(size * 0.5), Color(0, 0, 0, 0), 0, 0))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := icon(icon_name, size * 0.54, fg)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(ic)
	return p

static func chip(text: String, opts: Dictionary = {}) -> PanelContainer:
	var icon_name := str(opts.get("icon", ""))
	var bg: Color = opts.get("bg", SURFACE_ALT)
	var fg: Color = opts.get("fg", INK)
	var fs := int(opts.get("size", 14))
	var p := PanelContainer.new()
	var sb := stylebox(bg, 999, opts.get("border", Color(0, 0, 0, 0)), int(opts.get("border_w", 0)), 0)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := hbox(6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.add_child(h)
	if icon_name != "":
		h.add_child(icon(icon_name, fs + 4, fg))
	h.add_child(label(text, {"size": fs, "weight": 700, "color": fg}))
	return p

static func coin_chip(amount: int, opts: Dictionary = {}) -> PanelContainer:
	var h := hbox(6)
	var p := PanelContainer.new()
	var bg: Color = opts.get("bg", HONEY_SOFT)
	p.add_theme_stylebox_override("panel", stylebox(bg, 999, Color("#F5D58D"), 1, 0))
	p.add_child(h)
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.content_margin_left = 10
	sb.content_margin_right = 14
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	h.add_child(icon("coin", 22, HONEY_DARK))
	h.add_child(label(str(amount), {"size": 18, "weight": 700, "color": Color("#6B470F")}))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

# --- buttons ---

static func _kind_styles(kind: String, size_name: String) -> Dictionary:
	var pad_x := 22
	var h := 52
	var fs := 18
	match size_name:
		"sm":
			pad_x = 14; h = 40; fs = 15
		"lg":
			pad_x = 30; h = 62; fs = 21
		"xl":
			pad_x = 34; h = 70; fs = 24
	var radius := 18 if h < 60 else 22
	match kind:
		"primary":
			return {"normal": stylebox(ROSE, radius, Color("#C94469"), 1, 0, true, 10, Color(0.7, 0.2, 0.35, 0.28)), "hover": stylebox(ROSE_HOVER, radius, Color("#D25076"), 1, 0, true, 12, Color(0.7, 0.2, 0.35, 0.3)), "pressed": stylebox(ROSE_PRESS, radius, Color("#B63A5C"), 1, 0), "disabled": stylebox(Color("#EFC7CF"), radius, Color("#E5B8C2"), 1, 0), "fg": WHITE, "fg_disabled": Color("#FFF7F8"), "pad": pad_x, "h": h, "fs": fs}
		"mint":
			return {"normal": stylebox(MINT, radius, Color("#238E7D"), 1, 0, true, 10, Color(0.1, 0.45, 0.4, 0.22)), "hover": stylebox(MINT_HOVER, radius, Color("#279A87"), 1, 0, true, 12, Color(0.1, 0.45, 0.4, 0.24)), "pressed": stylebox(Color("#238E7D"), radius, Color("#1C7869"), 1, 0), "disabled": stylebox(Color("#BFE5DD"), radius, Color("#B2DCD3"), 1, 0), "fg": WHITE, "fg_disabled": Color("#F4FFFC"), "pad": pad_x, "h": h, "fs": fs}
		"honey":
			return {"normal": stylebox(Color("#F6C45A"), radius, Color("#D9A43B"), 1, 0, true, 10, Color(0.55, 0.36, 0.08, 0.24)), "hover": stylebox(Color("#FFD273"), radius, Color("#DFAC45"), 1, 0, true, 12, Color(0.55, 0.36, 0.08, 0.26)), "pressed": stylebox(Color("#DFA73E"), radius, Color("#C38F2B"), 1, 0), "disabled": stylebox(Color("#F2E0BC"), radius, Color("#E8D3A8"), 1, 0), "fg": Color("#4B320B"), "fg_disabled": Color("#9A8663"), "pad": pad_x, "h": h, "fs": fs}
		"secondary":
			return {"normal": stylebox(SURFACE, radius, LINE_STRONG, 2, 0, true, 8, Color(0.28, 0.16, 0.1, 0.12)), "hover": stylebox(Color("#FFF9F0"), radius, Color("#C9AC93"), 2, 0, true, 10, Color(0.28, 0.16, 0.1, 0.14)), "pressed": stylebox(SURFACE_ALT, radius, Color("#B89B84"), 2, 0), "disabled": stylebox(Color("#F7EFE5"), radius, Color("#EADFD3"), 2, 0), "fg": INK, "fg_disabled": Color("#B5A69D"), "pad": pad_x, "h": h, "fs": fs}
		"ghost":
			return {"normal": stylebox(Color(0, 0, 0, 0), radius, Color(0, 0, 0, 0), 0, 0), "hover": stylebox(Color("#F4E4D4"), radius, Color(0, 0, 0, 0), 0, 0), "pressed": stylebox(Color("#EAD7C4"), radius, Color(0, 0, 0, 0), 0, 0), "disabled": stylebox(Color(0, 0, 0, 0), radius, Color(0, 0, 0, 0), 0, 0), "fg": INK, "fg_disabled": Color("#B5A69D"), "pad": pad_x, "h": h, "fs": fs}
		"danger":
			return {"normal": stylebox(DANGER, radius, Color("#A6312B"), 1, 0), "hover": stylebox(Color("#DB514A"), radius, Color("#B43A33"), 1, 0), "pressed": stylebox(Color("#B0352F"), radius, Color("#922B26"), 1, 0), "disabled": stylebox(Color("#EBC3C0"), radius, Color("#E0B3AF"), 1, 0), "fg": WHITE, "fg_disabled": Color("#FFF4F3"), "pad": pad_x, "h": h, "fs": fs}
		"dark":
			return {"normal": stylebox(Color("#30263F"), radius, Color("#46395C"), 1, 0, true, 10, Color(0, 0, 0, 0.25)), "hover": stylebox(Color("#3D3150"), radius, Color("#57486F"), 1, 0), "pressed": stylebox(Color("#251D32"), radius, Color("#3A2F4D"), 1, 0), "disabled": stylebox(Color("#4A4355"), radius, Color("#565061"), 1, 0), "fg": PAPER_ON_DARK, "fg_disabled": Color("#8F8799"), "pad": pad_x, "h": h, "fs": fs}
		"soft_rose":
			return {"normal": stylebox(ROSE_SOFT, radius, Color("#F6C4D2"), 2, 0), "hover": stylebox(Color("#FBD5DF"), radius, Color("#EFB0C2"), 2, 0), "pressed": stylebox(Color("#F6C5D3"), radius, Color("#E59DB1"), 2, 0), "disabled": stylebox(Color("#F9EFF0"), radius, Color("#EFE0E2"), 2, 0), "fg": ROSE_PRESS, "fg_disabled": Color("#C9AEB5"), "pad": pad_x, "h": h, "fs": fs}
		_:
			return _kind_styles("secondary", size_name)

## Builds a polished button with vector icon + label child, focus/hover/active/disabled styles.
## opts: kind, size ("sm"/"md"/"lg"/"xl"), icon, on_press, disabled, full_width, align ("center"/"left"), min_width, tooltip
static func button(text: String, opts: Dictionary = {}) -> Button:
	var kind := str(opts.get("kind", "primary"))
	var size_name := str(opts.get("size", "md"))
	var st := _kind_styles(kind, size_name)
	var b := Button.new()
	b.text = ""
	b.focus_mode = Control.FOCUS_ALL if not bool(opts.get("no_focus", false)) else Control.FOCUS_NONE
	b.disabled = bool(opts.get("disabled", false))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(float(opts.get("min_width", 0.0)), float(st["h"]))
	if text != "":
		var fnt := font("display" if size_name in ["lg", "xl"] else "body", 700)
		var tw := fnt.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(st["fs"])).x
		var icon_extra := (float(st["fs"]) + 4.0 + 10.0) if str(opts.get("icon", "")) != "" else 0.0
		b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, tw + icon_extra + float(st["pad"]) * 2.0 + 6.0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL if bool(opts.get("full_width", false)) else Control.SIZE_SHRINK_BEGIN
	if opts.has("tooltip"):
		b.tooltip_text = str(opts["tooltip"])
	var pad := int(st["pad"])
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = (st[state] as StyleBoxFlat).duplicate()
		sb.content_margin_left = pad
		sb.content_margin_right = pad
		if state == "normal" or state == "disabled":
			b.add_theme_stylebox_override(state, sb)
		elif state == "hover":
			b.add_theme_stylebox_override("hover", sb)
			b.add_theme_stylebox_override("hover_pressed", sb)
		else:
			b.add_theme_stylebox_override("pressed", sb)
	var f_sb := StyleBoxFlat.new()
	f_sb.bg_color = Color(0, 0, 0, 0)
	f_sb.border_color = FOCUS
	f_sb.set_border_width_all(0)
	f_sb.border_width_left = 3
	f_sb.border_width_right = 3
	f_sb.border_width_top = 3
	f_sb.border_width_bottom = 3
	f_sb.set_corner_radius_all(20 if int(st["h"]) >= 60 else 16)
	f_sb.expand_margin_left = 3
	f_sb.expand_margin_right = 3
	f_sb.expand_margin_top = 3
	f_sb.expand_margin_bottom = 3
	b.add_theme_stylebox_override("focus", f_sb)
	b.add_theme_color_override("font_color", st["fg"])
	var content := HBoxContainer.new()
	content.name = "Content"
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 10)
	content.alignment = BoxContainer.ALIGNMENT_BEGIN if str(opts.get("align", "center")) == "left" else BoxContainer.ALIGNMENT_CENTER
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 0
	content.offset_right = 0
	content.offset_top = 0
	content.offset_bottom = 0
	b.add_child(content)
	var icon_name := str(opts.get("icon", ""))
	if icon_name != "":
		var ic := icon(icon_name, float(st["fs"]) + 4.0, st["fg_disabled"] if b.disabled else st["fg"])
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if b.disabled:
			ic.modulate = Color(1, 1, 1, 0.85)
		content.add_child(ic)
	var lbl := label(text, {"size": st["fs"], "weight": 700, "color": st["fg_disabled"] if b.disabled else st["fg"], "font": "display" if size_name in ["lg", "xl"] else "body"})
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	content.add_child(lbl)
	if bool(opts.get("full_width", false)):
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL if str(opts.get("align", "center")) == "left" else Control.SIZE_SHRINK_CENTER
	var cb = opts.get("on_press", null)
	if cb != null:
		b.pressed.connect(func():
			AudioDir.play_ui("click")
			cb.call())
	b.mouse_entered.connect(func(): if not b.disabled: AudioDir.play_ui("hover"))
	b.focus_entered.connect(func(): if not b.disabled: AudioDir.play_ui("hover"))
	if b.disabled:
		b.mouse_default_cursor_shape = Control.CURSOR_ARROW
	return b

static func icon_button(icon_name: String, opts: Dictionary = {}) -> Button:
	var o := opts.duplicate(true)
	o["icon"] = icon_name
	o["min_width"] = opts.get("min_width", opts.get("size_px", 48))
	o["size"] = opts.get("btn_size", "sm")
	return button("", o)

## Toggle pill button (on/off) with accessible pressed state; returns Button.
static func toggle(value: bool, on_change: Callable, opts: Dictionary = {}) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = value
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(float(opts.get("width", 92)), 44)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.add_theme_stylebox_override("normal", stylebox(SURFACE_ALT, 999, LINE_STRONG, 2, 0))
	b.add_theme_stylebox_override("hover", stylebox(Color("#F3E2D0"), 999, Color("#C9AC93"), 2, 0))
	b.add_theme_stylebox_override("pressed", stylebox(ROSE, 999, Color("#C94469"), 2, 0))
	b.add_theme_stylebox_override("hover_pressed", stylebox(ROSE_HOVER, 999, Color("#D25076"), 2, 0))
	b.add_theme_stylebox_override("focus", _focus_ring(999))
	var lbl := label("", {"size": 16, "weight": 700})
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(lbl)
	var sync := func(on: bool):
		lbl.text = Loc.t("common.on") if on else Loc.t("common.off")
		lbl.add_theme_color_override("font_color", WHITE if on else INK_SOFT)
	sync.call(value)
	b.toggled.connect(func(on: bool):
		AudioDir.play_ui("toggle")
		sync.call(on)
		on_change.call(on))
	b.mouse_entered.connect(func(): AudioDir.play_ui("hover"))
	return b

static func _focus_ring(radius: int = 16) -> StyleBoxFlat:
	var f_sb := StyleBoxFlat.new()
	f_sb.bg_color = Color(0, 0, 0, 0)
	f_sb.border_color = FOCUS
	f_sb.set_border_width_all(3)
	f_sb.set_corner_radius_all(radius)
	f_sb.expand_margin_left = 3
	f_sb.expand_margin_right = 3
	f_sb.expand_margin_top = 3
	f_sb.expand_margin_bottom = 3
	return f_sb

static func slider_row(title: String, value: float, on_change: Callable, opts: Dictionary = {}) -> VBoxContainer:
	var box := vbox(4)
	var top := hbox(8)
	top.add_child(label(title, {"size": 16, "weight": 600, "color": INK}))
	top.add_child(spacer(1, 0))
	var val_lbl := label(str(int(round(value * 100.0))) + "%", {"size": 14, "weight": 700, "color": INK_SOFT})
	top.add_child(val_lbl)
	box.add_child(top)
	var sl := KitSlider.new()
	sl.min_value = float(opts.get("min", 0.0))
	sl.max_value = float(opts.get("max", 1.0))
	sl.step = float(opts.get("step", 0.05))
	sl.value = value
	sl.custom_minimum_size = Vector2(280, 32)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.value_changed.connect(func(v: float):
		val_lbl.text = str(int(round(v * 100.0))) + "%" if opts.get("percent", true) else str(snappedf(v, 0.01))
		on_change.call(v))
	box.add_child(sl)
	return box

# --- layout helpers ---

static func set_margins(ctrl: Control, left: int, top: int, right: int, bottom: int) -> void:
	ctrl.offset_left = left
	ctrl.offset_top = top
	ctrl.offset_right = -right
	ctrl.offset_bottom = -bottom

static func screen_root_safe() -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func team_accent(cat_id: String) -> Color:
	var c := Catalog.cat(cat_id)
	return Color(str(c.get("accent", "#E8577E")))

static func darken(c: Color, amt: float = 0.15) -> Color:
	return c.darkened(amt)

static func lighten(c: Color, amt: float = 0.15) -> Color:
	return c.lightened(amt)

static func focus_first(tree: SceneTree, root: Control) -> void:
	await tree.process_frame
	var target := _first_focusable(root)
	if target != null:
		target.call_deferred("grab_focus")

static func _first_focusable(n: Node) -> Control:
	if n is Control:
		var c := n as Control
		if c.focus_mode == Control.FOCUS_ALL and not c.is_visible_in_tree():
			return null
		if c.visible and c.focus_mode == Control.FOCUS_ALL and not (c is Button and (c as Button).disabled):
			return c
	for ch in n.get_children():
		var r := _first_focusable(ch)
		if r != null:
			return r
	return null
