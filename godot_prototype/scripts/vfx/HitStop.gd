## Hit-stop ("freeze frame"): briefly slows Engine.time_scale on impactful moments.
##
## Static helper (no autoload needed): HitStop.request(0.05).
## Safety rules:
##  - never stacks: a new request only EXTENDS the current freeze (capped at MAX_DURATION) and
##    the lowest scale wins; it never multiplies time_scale;
##  - the restore timer runs in real time (ignore_time_scale) and while the tree is paused, so
##    time_scale can never stay low because of the pause menu or the floor-rating prompt;
##  - release() is also called by Main on pause, death, floor transition and return to menu, and
##    Main._process has a watchdog that force-restores if the timer ever went missing;
##  - disabled while the tree is paused (no freeze under menus).
## Telemetry: wall-clock floor timers would count the frozen time; `lost_msec` accumulates the
## simulated time lost to hit-stop so Main can subtract it from completion_time.
class_name HitStop
extends RefCounted

const MAX_DURATION := 0.12
const DEFAULT_SCALE := 0.05

static var enabled: bool = true
static var active: bool = false
static var end_msec: int = 0
static var lost_msec: float = 0.0
static var _scale: float = 1.0
static var _token: int = 0

static func request(duration: float, scale: float = DEFAULT_SCALE) -> void:
	if not enabled or duration <= 0.0:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.paused:
		return
	duration = minf(duration, MAX_DURATION)
	scale = clampf(scale, 0.01, 1.0)
	var now := Time.get_ticks_msec()
	var new_end := now + int(duration * 1000.0)
	if active and new_end <= end_msec and scale >= _scale:
		return # already covered by the running freeze: no stacking
	var covered_from := maxi(now, end_msec) if active else now
	lost_msec += float(maxi(new_end - covered_from, 0)) * (1.0 - scale)
	end_msec = maxi(new_end, end_msec)
	_scale = minf(scale, _scale) if active else scale
	active = true
	Engine.time_scale = _scale
	_token += 1
	var tok := _token
	var remaining := float(end_msec - now) / 1000.0
	tree.create_timer(remaining, true, false, true).timeout.connect(func() -> void:
		if HitStop._token == tok:
			HitStop.release())

## Restores normal speed at once (safe to call any time).
static func release() -> void:
	if active:
		var now := Time.get_ticks_msec()
		if now < end_msec: # cut short: give back the part that was not frozen
			lost_msec = maxf(0.0, lost_msec - float(end_msec - now) * (1.0 - _scale))
	active = false
	_scale = 1.0
	_token += 1
	if Engine.time_scale != 1.0:
		Engine.time_scale = 1.0

## Watchdog: force-restore if a freeze outlived its end time (e.g. timer lost on tree change).
static func watchdog() -> void:
	if active and Time.get_ticks_msec() > end_msec + 150:
		release()
