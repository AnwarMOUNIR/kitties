extends RefCounted
## Config-gated Steam adapter stub for Kitten Tower.
##
## STATUS: external owner-blocked. No Steamworks SDK, GDExtension, AppID,
## DepotID or partner credentials exist in this repository, and this stub never
## fakes Steam calls or ships test issuers/secrets. The offline product is
## complete without it.
##
## What is real here:
##  - `get_status()` reports whether the build was exported with the
##    `steam_target` feature tag (preset "Steam Windows") AND the owner supplied
##    a numeric AppID at launch through the `KITTEN_STEAM_APP_ID` environment
##    variable. Without both, status is `configured = false` with an explicit
##    owner blocker reason.
##  - Every Steam-backed action fails closed with `steam_unavailable`; nothing
##    pretends to be a Steam achievement, lobby, overlay, identity or invite.
##
## What the owner must supply before real integration can be enabled and tested:
##  1. Steamworks partner account + published AppID and DepotID.
##  2. A vetted Steamworks binding for Godot 4.7.2 (decide: GodotSteam
##     GDExtension build pinned to 4.7.2, or the Steamworks SDK via a maintained
##     Godot binding) with license/provenance recorded.
##  3. Steamworks SDK redistributable (`steam_api64.dll` / `libsteam_api.so`)
##     and its launch/init contract (steam_appid.txt only in dev; never in a
##     depot without the real AppID).
##  4. Partner credentials for depot upload (steamcmd + build account) - never
##     committed; Steam Guard / CI secret storage decided by the owner.
##  5. Owner sign-off on the Steam feature scope (identity, lobbies/invites,
##     achievements, cloud saves) and store metadata.
##
## Wiring: the game may call `SteamBridge.get_status()` to show a truthful
## "Steam features unavailable in this build" state in the rooms/lobby screen.
## Once the owner supplies the inputs, replace this stub with the real adapter
## behind the same status contract and re-test the exported Steam target.

const CONFIG_ENV := "KITTEN_STEAM_APP_ID"
const FEATURE_TAG := "steam_target"
const BLOCKER_REASON := "owner_appid_credentials_and_steamworks_sdk_missing"


## Returns a truthful status dictionary. Never throws.
static func get_status() -> Dictionary:
	var feature_enabled := OS.has_feature(FEATURE_TAG)
	var raw_app_id := OS.get_environment(CONFIG_ENV).strip_edges()
	var app_id := 0
	if raw_app_id.is_valid_int():
		app_id = int(raw_app_id)
	var app_id_valid := app_id > 0
	var configured := feature_enabled and app_id_valid
	return {
		"configured": configured,
		"available": false,
		"feature": feature_enabled,
		"app_id": app_id if configured else 0,
		"backend": "stub_no_steamworks_binding",
		"reason": "" if configured else BLOCKER_REASON,
		"owner_blockers": [
			"steam_appid_and_depotid",
			"steamworks_sdk_and_engine_binding_for_4_7_2",
			"partner_upload_credentials",
			"owner_steam_scope_signoff",
		],
	}


static func is_configured() -> bool:
	return bool(get_status().get("configured", false))


static func is_available() -> bool:
	return false


static func get_app_id() -> int:
	return int(get_status().get("app_id", 0))


static func get_persona_name() -> String:
	return ""


## All Steam-backed actions fail closed until a real adapter replaces the stub.
static func _unavailable(action: String) -> Dictionary:
	return {
		"ok": false,
		"error": "steam_unavailable",
		"action": action,
		"reason": "steamworks_adapter_not_configured",
		"offline_play_unaffected": true,
	}


static func unlock_achievement(_achievement_id: String) -> Dictionary:
	return _unavailable("unlock_achievement")


static func submit_score(_leaderboard_id: String, _score: int) -> Dictionary:
	return _unavailable("submit_score")


static func open_invite_overlay() -> Dictionary:
	return _unavailable("open_invite_overlay")


static func get_lobby_state() -> Dictionary:
	var result := _unavailable("get_lobby_state")
	result["lobby"] = {}
	return result
