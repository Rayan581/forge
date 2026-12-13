## Player settings that persist across runs (user://forge_settings.cfg).
##
## The consent screen is shown every time the player presses Play; the answer covers that run only.
## consent_decided: the consent screen has been answered at least once.
## consent_given:   the answer for the current (or last) run: record its gameplay data and ask the
##                  post-floor difficulty rating. Declining records nothing and asks no rating.
## (The old "rate_floors" menu option was removed: agreeing now always includes the rating, and the
## rating card's "Don't ask again this run" checkbox is the per-run opt-out.)
class_name GameSettings
extends RefCounted

## Tests point this at a scratch file so they never touch a real player's settings.
static var file_path: String = "user://forge_settings.cfg"

var consent_decided: bool = false
var consent_given: bool = false

## Accessibility: camera shake on hits/kills/deaths. Static so every reader (Main's camera, the
## HUD, the pause and main menus) sees the same value without sharing a GameSettings instance.
## Set it with set_screen_shake(); load_from_disk() refreshes it. Default on.
static var screen_shake: bool = true

## Minimap fog of war: when true the minimap draws only visited rooms and the unexplored rooms
## right next to them (as outlines). Default OFF so the study build keeps the full map it was
## tested with; the developer panel toggles it and it is saved like screen_shake.
const MINIMAP_FOG_DEFAULT := false
static var minimap_fog: bool = MINIMAP_FOG_DEFAULT

## Loads from file_path; missing file or keys keep the defaults above.
func load_from_disk() -> GameSettings:
	var cfg := ConfigFile.new()
	if cfg.load(file_path) == OK:
		consent_decided = bool(cfg.get_value("privacy", "consent_decided", false))
		consent_given = bool(cfg.get_value("privacy", "consent_given", false))
		screen_shake = bool(cfg.get_value("accessibility", "screen_shake", true))
		minimap_fog = bool(cfg.get_value("display", "minimap_fog", MINIMAP_FOG_DEFAULT))
	else:
		screen_shake = true
		minimap_fog = MINIMAP_FOG_DEFAULT
	if not consent_decided:
		consent_given = false # an unanswered prompt never counts as consent
	return self

func save_to_disk() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("privacy", "consent_decided", consent_decided)
	cfg.set_value("privacy", "consent_given", consent_given)
	cfg.set_value("accessibility", "screen_shake", screen_shake)
	cfg.set_value("display", "minimap_fog", minimap_fog)
	return cfg.save(file_path) == OK

## Turns camera shake on/off and stores it, keeping every other key in the file as it is.
static func set_screen_shake(on: bool) -> void:
	screen_shake = on
	var cfg := ConfigFile.new()
	cfg.load(file_path) # missing file: start empty
	cfg.set_value("accessibility", "screen_shake", on)
	cfg.save(file_path)

## Turns minimap fog of war on/off and stores it, keeping every other key in the file as it is.
static func set_minimap_fog(on: bool) -> void:
	minimap_fog = on
	var cfg := ConfigFile.new()
	cfg.load(file_path)
	cfg.set_value("display", "minimap_fog", on)
	cfg.save(file_path)

func set_consent(given: bool) -> void:
	consent_decided = true
	consent_given = given
	save_to_disk()

## True when the post-floor difficulty rating should be shown (the player agreed to record this run).
func should_ask_rating() -> bool:
	return consent_given

static func remove_file() -> void:
	var p := ProjectSettings.globalize_path(file_path)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
