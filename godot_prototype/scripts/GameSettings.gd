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

## Loads from file_path; missing file or keys keep the defaults above.
func load_from_disk() -> GameSettings:
	var cfg := ConfigFile.new()
	if cfg.load(file_path) == OK:
		consent_decided = bool(cfg.get_value("privacy", "consent_decided", false))
		consent_given = bool(cfg.get_value("privacy", "consent_given", false))
	if not consent_decided:
		consent_given = false # an unanswered prompt never counts as consent
	return self

func save_to_disk() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("privacy", "consent_decided", consent_decided)
	cfg.set_value("privacy", "consent_given", consent_given)
	return cfg.save(file_path) == OK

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
