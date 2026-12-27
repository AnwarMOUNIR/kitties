extends Node
## Lightweight GitHub Releases Auto-Updater for Kitten Tower beta testers.
## Checks https://api.github.com/repos/AnwarMOUNIR/kitties/releases/latest at launch
## (standalone Windows builds only; fail-silent if offline or no release exists).
## When a newer release with a Windows `.zip` (containing KittenTower.exe + KittenTower.pck)
## or `.pck` asset is found, it downloads it, swaps the files via a tiny `.bat` helper,
## and relaunches the updated game automatically.

const REPO := "AnwarMOUNIR/kitties"
const API_URL := "https://api.github.com/repos/" + REPO + "/releases/latest"

var _http: HTTPRequest
var _dl_http: HTTPRequest
var _banner: CanvasLayer
var _banner_label: Label
var _target_ver := ""
var _asset_name := ""
var _download_path := ""

func _ready() -> void:
	# Only auto-update standalone Windows .exe builds (never interfere with editor or headless tests)
	if DisplayServer.get_name() == "headless" or OS.get_name() != "Windows" or not OS.has_feature("standalone"):
		return
	call_deferred("_check_for_update")

func _check_for_update() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	add_child(_http)
	_http.request_completed.connect(_on_release_checked)
	var headers := PackedStringArray([
		"User-Agent: KittenTower-Updater/" + Catalog.VERSION,
		"Accept: application/vnd.github+json",
	])
	_http.request(API_URL, headers)

func _parse_semver(tag: String) -> Array[int]:
	var clean := tag.strip_edges().trim_prefix("v").trim_prefix("V")
	var parts := clean.split("-")[0].split(".")
	var nums: Array[int] = [0, 0, 0]
	for i in mini(3, parts.size()):
		nums[i] = int(parts[i])
	return nums

func _is_newer(remote_tag: String, local_ver: String) -> bool:
	var r := _parse_semver(remote_tag)
	var l := _parse_semver(local_ver)
	for i in 3:
		if r[i] > l[i]:
			return true
		if r[i] < l[i]:
			return false
	return false

func _on_release_checked(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (data is Dictionary):
		return
	var tag := str(data.get("tag_name", ""))
	if tag == "" or not _is_newer(tag, Catalog.VERSION):
		return
	var assets: Variant = data.get("assets", [])
	if not (assets is Array):
		return
	# Prefer a Windows .zip bundle (KittenTower.exe + KittenTower.pck); fallback to direct .pck
	var pick_url := ""
	var pick_name := ""
	for a in assets:
		if not (a is Dictionary):
			continue
		var nm := str(a.get("name", ""))
		var nl := nm.to_lower()
		var url := str(a.get("browser_download_url", ""))
		if url == "":
			continue
		var is_non_win := ("mac" in nl or "osx" in nl or "darwin" in nl or "linux" in nl or "server" in nl)
		if nl.ends_with(".zip") and ("win" in nl or "portable" in nl) and not is_non_win:
			pick_url = url
			pick_name = nm
			break
		if pick_url == "" and nl.ends_with(".pck") and not is_non_win:
			pick_url = url
			pick_name = nm
	if pick_url == "":
		return
	_target_ver = tag
	_asset_name = pick_name
	_start_download(pick_url)

func _show_banner(msg: String) -> void:
	if _banner == null:
		_banner = CanvasLayer.new()
		_banner.layer = 120
		add_child(_banner)
		var panel := PanelContainer.new()
		panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		panel.offset_top = 18
		panel.offset_left = -220
		panel.offset_right = 220
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#241C35EE")
		sb.border_color = Color("#F57A9E")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(16)
		sb.set_content_margin_all(12)
		panel.add_theme_stylebox_override("panel", sb)
		_banner_label = Label.new()
		_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner_label.add_theme_color_override("font_color", Color("#FFF8EE"))
		_banner_label.add_theme_font_size_override("font_size", 15)
		panel.add_child(_banner_label)
		_banner.add_child(panel)
	_banner_label.text = msg

func _start_download(url: String) -> void:
	_show_banner("Updating Kitten Tower to %s..." % _target_ver)
	var up_dir := ProjectSettings.globalize_path("user://update")
	DirAccess.make_dir_recursive_absolute(up_dir)
	_download_path = up_dir.path_join(_asset_name)
	_dl_http = HTTPRequest.new()
	_dl_http.download_file = _download_path
	_dl_http.timeout = 180.0
	add_child(_dl_http)
	_dl_http.request_completed.connect(_on_download_done)
	var headers := PackedStringArray(["User-Agent: KittenTower-Updater/" + Catalog.VERSION])
	_dl_http.request(url, headers)

func _on_download_done(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or not FileAccess.file_exists(_download_path):
		if _banner != null:
			_banner.queue_free()
			_banner = null
		return
	_show_banner("Installing %s and restarting..." % _target_ver)
	var exe_path := OS.get_executable_path().replace("/", "\\")
	var app_dir := exe_path.get_base_dir()
	var dl_win := _download_path.replace("/", "\\")
	var bat_path := ProjectSettings.globalize_path("user://update/apply_update.bat").replace("/", "\\")
	var script := "@echo off\r\n"
	script += "timeout /t 2 /nobreak >nul\r\n"
	if dl_win.to_lower().ends_with(".zip"):
		script += "powershell -NoProfile -ExecutionPolicy Bypass -Command \"Expand-Archive -LiteralPath '%s' -DestinationPath '%s' -Force\"\r\n" % [dl_win, app_dir]
	else:
		script += "copy /Y \"%s\" \"%s\\KittenTower.pck\" >nul\r\n" % [dl_win, app_dir]
	script += "del /F /Q \"%s\" >nul 2>&1\r\n" % dl_win
	script += "start \"\" \"%s\"\r\n" % exe_path
	var f := FileAccess.open(bat_path, FileAccess.WRITE)
	if f != null:
		f.store_string(script)
		f.close()
		OS.create_process("cmd.exe", PackedStringArray(["/c", bat_path]), false)
		get_tree().quit()
