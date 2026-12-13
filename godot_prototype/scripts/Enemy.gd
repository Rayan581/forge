class_name Enemy
extends CharacterBody2D

signal enemy_defeated(enemy_node: Enemy)
signal enemy_damaged(amount: float, hit_position: Vector2)
## Animation / VFX hooks. `kind` is one of &"melee", &"fireball", &"slam", &"lunge", &"bite".
signal attack_windup_started(kind: StringName)
signal attack_impact(kind: StringName)

# Order is part of the shared contract (CONTRACT.md section 1) - do not reorder.
enum Archetype { MELEE_CRAWLER, RANGED_PYROMANCER, HEAVY_BRUTE, AGILE_SKIRMISHER, SWARMER }

## Stat multipliers on the PPO base values: [hp, dmg, speed, aggro] (contract section 1).
## Pyromancer aggro is max(aggro, 420) and handled specially in configure_parameters().
const ARCHETYPE_MULTIPLIERS := {
	Archetype.MELEE_CRAWLER: [1.0, 1.0, 1.0, 1.0],
	Archetype.RANGED_PYROMANCER: [0.75, 0.9, 0.92, 1.0],
	Archetype.HEAVY_BRUTE: [2.0, 1.4, 0.55, 0.8],
	Archetype.AGILE_SKIRMISHER: [0.8, 0.8, 1.3, 1.2],
	Archetype.SWARMER: [0.35, 0.45, 1.15, 1.0],
}

# Heavy Brute tuning
const SLAM_TRIGGER_RANGE := 110.0
const SLAM_RADIUS := 90.0
const SLAM_WINDUP := 0.7
const SLAM_COOLDOWN := 2.2
const SLAM_RECOVER := 0.35
# Apex boss tuning (Floor-5 exit-room champion; a HEAVY_BRUTE with extra behaviour, see _process_apex_ai)
const APEX_WINDUP_MIN := [0.35, 0.28, 0.22]
const APEX_WINDUP_MAX := [0.80, 0.60, 0.45]
const APEX_WIDE_RADIUS := 150.0
const APEX_COMBO_RECOVER := 0.12
const APEX_FINAL_RECOVER := 0.3
const APEX_DASH_TELL := 0.3
const APEX_DASH_DURATION := 0.35
const APEX_DASH_SPEED := 460.0
const APEX_DASH_MIN_DIST := 190.0
const APEX_DASH_COOLDOWN := [3.0, 2.2, 1.6]
const APEX_PHASE2_HP := 0.66
const APEX_PHASE3_HP := 0.33
const APEX_SPEED_MULT := [1.0, 1.15, 1.3]
# Agile Skirmisher tuning
# Telegraph raised 0.20 -> 0.28 s for readability; the post-lunge cooldown is shortened by the same
# 0.08 s (SKIRM_COOLDOWN - SKIRM_TELL_EXTRA) so the attack cycle (and DPS) is unchanged.
const SKIRM_TELEGRAPH := 0.28
const SKIRM_TELL_EXTRA := 0.08
const LUNGE_DURATION := 0.25
const LUNGE_SPEED_MULT := 2.5
const RETREAT_DURATION := 0.6
const LUNGE_RECOVER := 0.15 # first 0.15 s of the retreat: planted after the lunge (punish window)
const SKIRM_COOLDOWN := 1.4
# Swarmer tuning
const SWARM_BITE_RATE := 0.7
const SWARM_BITE_REACH := 30.0
# Swarmer bite tell (0.12 s crouch); the cooldown after a bite is SWARM_BITE_RATE - SWARM_TELL so the
# bite period stays 0.7 s. A target that left reach + SWARM_LEEWAY during the tell is missed.
const SWARM_TELL := 0.12
const SWARM_LEEWAY := 12.0
# Melee Crawler strike: 0.22 s telegraph -> strike -> 0.18 s planted recovery. Cooldown after the
# strike is attack_rate - CRAWLER_WINDUP, so in sustained contact the strike period stays 0.8 s.
# The strike lands if the target is still within attack_reach + CRAWLER_LEEWAY (dodgeable).
const CRAWLER_WINDUP := 0.22
const CRAWLER_RECOVER := 0.18
const CRAWLER_LEEWAY := 14.0
# Hit reaction (feel): light archetypes are briefly stunned (AI paused, knockback still applies).
const HIT_STUN := {0: 0.12, 4: 0.15} # MELEE_CRAWLER, SWARMER
# Player-hit knockback: snappier impulse with faster decay; travel distance unchanged (~63 px at
# knockback_scale 1.0: 420^2/(2*1400) == 520^2/(2*2150)).
const HIT_KNOCKBACK := 520.0
const HIT_KNOCKBACK_DECAY := 2150.0
const BASE_KNOCKBACK_DECAY := 1400.0
const HURT_FLASH_TIME := 0.14
@export var archetype: Archetype = Archetype.MELEE_CRAWLER

@export var max_health: float = 60.0
var current_health: float = 60.0
@export var attack_damage: float = 20.0
@export var move_speed: float = 125.0
@export var aggro_radius: float = 240.0
@export var attack_reach: float = 38.0
@export var attack_rate: float = 0.8

# Ranged Pyromancer specific variables
var standoff_min: float = 140.0
var standoff_max: float = 280.0
var is_charging: bool = false
var charge_timer: float = 0.0
var charge_duration: float = 0.5 # 0.5s yellow telegraph tell
var aim_direction: Vector2 = Vector2.RIGHT

var player_ref: Node2D = null
var attack_cooldown_timer: float = 0.0
var is_flashing: bool = false
var flash_timer: float = 0.0
var wander_timer: float = 0.0
var wander_direction: Vector2 = Vector2.ZERO

# Persistent Knockback Impulse System
var knockback_velocity: Vector2 = Vector2.ZERO
var knockback_decay: float = 1400.0 # Decays 420px/s impulse smoothly over ~0.30s

## WIND_UP = telegraphed attack preparation (brute slam, skirmisher lunge tell).
## LUNGE / RETREAT / ORBIT are skirmisher phases. Original five values keep their order.
enum State { WANDER, CHASE, KITE, CHARGING, ATTACK, WIND_UP, LUNGE, RETREAT, ORBIT }
var current_state: State = State.WANDER

# Per-archetype runtime state
var knockback_scale: float = 1.0       # fraction of incoming knockback applied (brute 0.3)
var base_modulate: Color = Color.WHITE # resting sprite tint (set by _apply_archetype_visuals)
var visual_scale: float = 1.0          # sprite scale multiplier
var body_radius: float = 16.0          # collision radius (also used for shadow/health bar)
var bar_color: Color = Color(0.95, 0.2, 0.25, 0.95)
var phase_timer: float = 0.0           # elapsed time in the current WIND_UP/LUNGE/RETREAT/recover phase
var lunge_dir: Vector2 = Vector2.RIGHT
var lunge_hit: bool = false
var orbit_dir: float = 1.0
var orbit_switch_timer: float = 2.0
var orbit_radius: float = 140.0

## Apex boss state (is_apex is set by Room for the Floor-5 exit-room champion).
signal apex_phase_changed(phase: int)
var is_apex: bool = false
var apex_phase: int = 1
var apex_windup: float = SLAM_WINDUP
var apex_radius: float = SLAM_RADIUS
var apex_combo_left: int = 0
var apex_dash_cd: float = 1.5
var apex_dash_dir: Vector2 = Vector2.RIGHT
var apex_dash_hit: bool = false

## Leash: when leash_rect.size != 0 the enemy is kept inside this rect (coordinates of its parent).
var leash_rect: Rect2 = Rect2()
var leash_home: Vector2 = Vector2.ZERO
## How far past the room rect a visible player may be chased before the enemy breaks off and returns.
var leash_chase_range: float = 320.0
var _returning: bool = false
## Matches Room._leash_rect()'s inset: leash_rect.grow(ARENA_MARGIN) is the room interior.
const ARENA_MARGIN: float = 40.0

# Pyromancer line-of-sight (walls = physics layer 3 -> mask bit 4). Cached so we don't raycast every frame.
const WALL_MASK := 4
const LOS_CHECK_INTERVAL := 0.1
var _los_timer: float = 0.0
var _has_los: bool = false
var swarm_offset_rad: float = 0.0      # flank angle offset (swarmer), set by Room via set_swarm_offset_deg()

## Per-archetype animated art (SpriteFrames built by tools/build_sprite_frames.py).
## Every set has: idle, move, attack, hurt, death.
const ARCHETYPE_FRAMES := {
	Archetype.MELEE_CRAWLER: preload("res://assets/sprites/crawler/crawler_frames.tres"),
	Archetype.RANGED_PYROMANCER: preload("res://assets/sprites/pyromancer/pyromancer_frames.tres"),
	Archetype.HEAVY_BRUTE: preload("res://assets/sprites/enemies/brute/brute_frames.tres"),
	Archetype.AGILE_SKIRMISHER: preload("res://assets/sprites/enemies/skirmisher/skirmisher_frames.tres"),
	Archetype.SWARMER: preload("res://assets/sprites/enemies/swarmer/swarmer_frames.tres"),
}
## [feet row inside the frame, frame height] in source pixels, used to plant the feet on the shadow.
const ARCHETYPE_FEET := {
	Archetype.MELEE_CRAWLER: [15.0, 16.0],
	Archetype.RANGED_PYROMANCER: [15.0, 16.0],
	Archetype.HEAVY_BRUTE: [32.0, 32.0],
	Archetype.AGILE_SKIRMISHER: [19.5, 20.0],
	Archetype.SWARMER: [15.5, 16.0],
}
const ATTACK_ANIM_TIME := 0.25
const DEATH_ANIM_TIME := 0.45
const DEATH_POP := 0.07
var sprite_base_y: float = -2.0        # resting local y of the sprite (feet on the shadow)
var attack_anim_timer: float = 0.0     # one-shot strike pose (crawler strike, bite, fireball release)
var is_dying: bool = false             # death animation playing; body is inert (no collision/damage)
var projectile_scene: PackedScene = preload("res://scenes/ProjectileFireball.tscn")

# Combat-feel state (visual / reaction only)
var flash_sprite: CanvasItem = null # sprite carrying the shared flash material (Flash.gd)
var stun_timer: float = 0.0
var recover_timer: float = 0.0       # crawler post-strike recovery
var _hit_squash_t: float = 0.0
var _hit_dir: Vector2 = Vector2.RIGHT

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")

func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if not sprite and has_node("AnimatedSprite2D"):
		sprite = $AnimatedSprite2D
	if sprite:
		flash_sprite = Flash.install(sprite)
		# Cool 1-px silhouette rim so dark sprites separate from the dark floor (visual only)
		Flash.set_rim(flash_sprite, 0.38, Flash.RIM_ENEMY)
	_apply_archetype()
	if is_apex:
		make_apex() # _apply_archetype() just reset aggro_radius; re-apply the apex settings
	current_health = max_health
	attack_windup_started.connect(_sfx_windup)
	attack_impact.connect(_sfx_impact)
	apex_phase_changed.connect(func(_p): Sfx.play_at(&"boss_roar", global_position))

# --- Sound (AudioManager via Sfx). Archetypes share the sounds at different pitches. ---
const ARCHETYPE_PITCH := {
	Archetype.MELEE_CRAWLER: 1.0,
	Archetype.RANGED_PYROMANCER: 1.12,
	Archetype.HEAVY_BRUTE: 0.68,
	Archetype.AGILE_SKIRMISHER: 1.22,
	Archetype.SWARMER: 1.5,
}

func _sfx_pitch() -> float:
	return 0.6 if (is_apex or is_final_boss) else float(ARCHETYPE_PITCH.get(archetype, 1.0))

func _sfx_windup(kind: StringName) -> void:
	match kind:
		&"slam":
			Sfx.play_at(&"slam_windup", global_position, 0.85 if (is_apex or is_final_boss) else 1.0)
		&"lunge":
			Sfx.play_at(&"lunge_tell", global_position, 0.8 if is_apex else 1.0)

func _sfx_impact(kind: StringName) -> void:
	match kind:
		&"slam":
			Sfx.play_at(&"slam_impact_boss" if (is_apex or is_final_boss) else &"slam_impact", global_position)
		&"lunge":
			Sfx.play_at(&"skirm_slash", global_position, 0.75 if is_apex else 1.0)
		&"bite":
			Sfx.play_at(&"swarm_bite", global_position)

func _sfx_death() -> void:
	Sfx.play_enemy(&"death", archetype, global_position, is_apex or is_final_boss)

func set_archetype(p_archetype: Archetype) -> void:
	archetype = p_archetype
	_apply_archetype()

func _apply_archetype() -> void:
	if archetype == Archetype.RANGED_PYROMANCER:
		attack_reach = 360.0
		attack_rate = 1.6
		standoff_min = 140.0
		standoff_max = 280.0
		aggro_radius = 420.0
	elif archetype == Archetype.HEAVY_BRUTE:
		attack_reach = SLAM_TRIGGER_RANGE
		attack_rate = SLAM_COOLDOWN
		knockback_scale = 0.3
		aggro_radius = 240.0
	elif archetype == Archetype.AGILE_SKIRMISHER:
		attack_reach = 40.0
		attack_rate = SKIRM_COOLDOWN
		orbit_radius = randf_range(120.0, 160.0)
		orbit_dir = 1.0 if randf() < 0.5 else -1.0
		aggro_radius = 240.0
	elif archetype == Archetype.SWARMER:
		attack_reach = SWARM_BITE_REACH
		attack_rate = SWARM_BITE_RATE
		aggro_radius = 240.0
	else:
		attack_reach = 38.0
		attack_rate = 0.8
		standoff_min = 34.0
		standoff_max = 38.0
		aggro_radius = 240.0
	if archetype == Archetype.SWARMER:
		knockback_scale = 1.15 # tiny imps fly a bit further
	elif archetype != Archetype.HEAVY_BRUTE:
		knockback_scale = 1.0
	_apply_archetype_visuals()

## ALL per-archetype visuals live here: SpriteFrames, scale, feet placement, collider radius and
## health-bar colour. Art is 16-px (32-px for the brute) pixel art drawn at an integer x2.
func _apply_archetype_visuals() -> void:
	base_modulate = FINAL_BOSS_TINT if is_final_boss else Color.WHITE
	visual_scale = 2.0
	body_radius = 16.0
	bar_color = Color(0.95, 0.2, 0.25, 0.95)
	match archetype:
		Archetype.RANGED_PYROMANCER:
			bar_color = Color(1.0, 0.5, 0.1, 0.95)
		Archetype.HEAVY_BRUTE:
			body_radius = 22.0
			bar_color = Color(0.7, 0.08, 0.1, 0.95)
		Archetype.AGILE_SKIRMISHER:
			bar_color = Color(0.2, 0.85, 0.8, 0.95)
		Archetype.SWARMER:
			body_radius = 10.0
			bar_color = Color(0.5, 0.9, 0.25, 0.95)
	var feet: Array = ARCHETYPE_FEET[archetype]
	sprite_base_y = body_radius * 0.75 - (float(feet[0]) - float(feet[1]) * 0.5) * visual_scale
	if sprite:
		sprite.sprite_frames = ARCHETYPE_FRAMES[archetype]
		sprite.modulate = base_modulate
		sprite.scale = Vector2.ONE * visual_scale
		sprite.position = Vector2(0.0, sprite_base_y)
		sprite.play(&"idle")
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col and col.shape is CircleShape2D:
		# The scene's shape sub-resource is shared between instances: give each enemy its own.
		var shp := (col.shape as CircleShape2D).duplicate() as CircleShape2D
		shp.radius = body_radius
		col.shape = shp

## Swarmer flank angle (Room passes -40, 0, +40 degrees for the three pack members).
func set_swarm_offset_deg(deg: float) -> void:
	swarm_offset_rad = deg_to_rad(deg)

## True during a telegraph phase (brute slam wind-up, skirmisher lunge tell, pyromancer charge).
func is_winding_up() -> bool:
	return current_state == State.WIND_UP or current_state == State.CHARGING

## True while the damaging phase of an attack is active (melee strike range, lunge, slam recovery).
func is_attacking() -> bool:
	return current_state == State.ATTACK or current_state == State.LUNGE

func configure_parameters(p_health: float, p_damage: float, p_speed: float, p_aggro: float) -> void:
	var m: Array = ARCHETYPE_MULTIPLIERS[archetype]
	max_health = p_health * m[0]
	attack_damage = p_damage * m[1]
	move_speed = p_speed * m[2]
	if archetype == Archetype.RANGED_PYROMANCER:
		aggro_radius = maxf(p_aggro, 420.0) # Room-wide casting vision
	else:
		aggro_radius = p_aggro * m[3]
		
	current_health = max_health
	queue_redraw()

func _physics_process(delta: float) -> void:
	if current_health <= 0:
		return
		
	if attack_cooldown_timer > 0.0:
		attack_cooldown_timer -= delta
		
	if is_flashing:
		flash_timer -= delta
		if flash_timer <= 0.0:
			is_flashing = false
			if sprite:
				sprite.modulate = base_modulate
	_hit_squash_t = maxf(0.0, _hit_squash_t - delta)

	if not is_instance_valid(player_ref):
		player_ref = get_tree().get_first_node_in_group("player")

	var move_velocity = Vector2.ZERO

	# A returning enemy notices the player again once it is back inside the chase range (60 px of
	# hysteresis, so it doesn't flip-flop at the boundary) and has line of sight or the player is in the room.
	if _returning and player_ref and _player_dist_outside_leash() < leash_chase_range - 60.0 \
			and (_player_in_arena() or _can_see_player(delta)):
		_returning = false

	if stun_timer > 0.0:
		# Hit-stun: AI paused for a beat (knockback below still carries the body)
		stun_timer -= delta
	elif player_ref and leash_rect.size != Vector2.ZERO and (_returning or (not _player_in_arena() and not _can_see_player(delta))):
		# Arena enemy with nothing to react to: either the player is not visible (no seeing through
		# walls, but a clear line down the corridor counts) or it gave up a chase and is heading home.
		current_state = State.WANDER
		phase_timer = 0.0
		if _dist_outside_leash() > 0.0:
			# Outside the room (chased too far / lost sight): walk back in.
			move_velocity = (leash_rect.get_center() - position).normalized() * move_speed * 0.8
		else:
			_returning = false
			# Idle patrol inside the room; steer back toward the centre near the edges.
			move_velocity = _wander(delta) * 0.8
			var inner := leash_rect.grow(-24.0)
			if inner.size.x > 0.0 and inner.size.y > 0.0 and not inner.has_point(position):
				wander_direction = (leash_rect.get_center() - position).normalized()
				wander_timer = randf_range(1.0, 2.0)
				move_velocity = wander_direction * move_speed * 0.4
	elif player_ref:
		if leash_rect.size != Vector2.ZERO and _dist_outside_leash() > leash_chase_range:
			_returning = true # chased far enough: break off and head back to the room
		var dist_to_player = global_position.distance_to(player_ref.global_position)
		var dir_to_player = (player_ref.global_position - global_position).normalized()
		aim_direction = dir_to_player
		
		match archetype:
			Archetype.MELEE_CRAWLER:
				move_velocity = _process_crawler_ai(dist_to_player, dir_to_player, delta)
			Archetype.RANGED_PYROMANCER:
				move_velocity = _process_pyromancer_ai(dist_to_player, dir_to_player, delta)
			Archetype.HEAVY_BRUTE:
				move_velocity = _process_brute_ai(dist_to_player, dir_to_player, delta)
			Archetype.AGILE_SKIRMISHER:
				move_velocity = _process_skirmisher_ai(dist_to_player, dir_to_player, delta)
			Archetype.SWARMER:
				move_velocity = _process_swarmer_ai(dist_to_player, dir_to_player, delta)
	else:
		move_velocity = Vector2.ZERO
		current_state = State.WANDER
		
	# Decay Persistent Knockback Force
	if knockback_velocity != Vector2.ZERO:
		knockback_velocity = knockback_velocity.move_toward(Vector2.ZERO, knockback_decay * delta)
		
	# Apply Combined Velocity
	velocity = move_velocity + knockback_velocity

	# Sprite visual juice (the animation itself is chosen in _update_animation)
	if sprite:
		if abs(velocity.x) > 5.0:
			sprite.flip_h = (velocity.x < 0.0)
		var hover := 0.0
		if archetype == Archetype.MELEE_CRAWLER:
			if current_state == State.CHASE and not is_flashing:
				var scuttle = sin(Time.get_ticks_msec() / 65.0) * 0.06
				sprite.scale = Vector2(visual_scale * (1.0 + scuttle), visual_scale * (1.0 - scuttle))
			elif current_state == State.WIND_UP:
				var crouch := 1.0 + 0.1 * clampf(phase_timer / CRAWLER_WINDUP, 0.0, 1.0)
				sprite.scale = Vector2(visual_scale * crouch, visual_scale / crouch)
			else:
				sprite.scale = Vector2.ONE * visual_scale
		elif archetype != Archetype.RANGED_PYROMANCER:
			_update_new_archetype_visuals()
		else:
			# Pyromancer floating levitation bob (charge glow = shader tint in _update_feedback)
			hover = sin(Time.get_ticks_msec() / 110.0) * 2.0
			sprite.scale = Vector2.ONE * visual_scale
			if not is_flashing:
				sprite.modulate = base_modulate
		sprite.position = Vector2(0.0, sprite_base_y + hover)
		_update_animation(delta)
		_update_feedback()
		
	move_and_slide()
	_apply_leash()
	queue_redraw()

## How far outside the room rect this enemy is (0 when inside).
func _dist_outside_leash() -> float:
	var clamped := Vector2(
		clampf(position.x, leash_rect.position.x, leash_rect.end.x),
		clampf(position.y, leash_rect.position.y, leash_rect.end.y))
	return position.distance_to(clamped)

## How far outside the room rect the player is (0 when inside).
func _player_dist_outside_leash() -> float:
	if not is_instance_valid(player_ref) or get_parent() == null:
		return INF
	var p: Vector2 = get_parent().to_local(player_ref.global_position)
	var clamped := Vector2(
		clampf(p.x, leash_rect.position.x, leash_rect.end.x),
		clampf(p.y, leash_rect.position.y, leash_rect.end.y))
	return p.distance_to(clamped)

## Last-resort backstop only (tunnelling / huge knockback): normal containment is behavioural, i.e.
## enemies may chase a visible player out of the room up to leash_chase_range, then break off and return.
func _apply_leash() -> void:
	if leash_rect.size == Vector2.ZERO:
		return
	var bounds := leash_rect.grow(leash_chase_range + 150.0)
	var clamped := Vector2(
		clampf(position.x, bounds.position.x, bounds.end.x),
		clampf(position.y, bounds.position.y, bounds.end.y))
	if clamped != position:
		position = clamped
		knockback_velocity = Vector2.ZERO

func set_leash(rect: Rect2, chase_range: float = 320.0) -> void:
	leash_rect = rect
	leash_home = position
	leash_chase_range = chase_range

## True once the player is inside the room interior (the leash rect is the interior shrunk by
## ARENA_MARGIN, so grow it back). Door gaps and corridors lie outside this rect.
func _player_in_arena() -> bool:
	if not is_instance_valid(player_ref) or get_parent() == null:
		return false
	var local: Vector2 = get_parent().to_local(player_ref.global_position)
	return leash_rect.grow(ARENA_MARGIN).has_point(local)

## Turns this brute into the Apex boss (called by Room after configure_parameters()).
func make_apex() -> void:
	is_apex = true
	apex_phase = 1
	aggro_radius = maxf(aggro_radius, 700.0)
	apex_dash_cd = 1.5

## Final Boss (run goal): the Apex boss with a crimson tint. Room applies the stat buffs.
const FINAL_BOSS_TINT := Color(1.0, 0.5, 0.55)
var is_final_boss: bool = false
func make_final_boss() -> void:
	is_final_boss = true
	make_apex()
	base_modulate = FINAL_BOSS_TINT
	if sprite:
		sprite.modulate = base_modulate

func _process_crawler_ai(dist_to_player: float, dir_to_player: Vector2, delta: float) -> Vector2:
	var move_velocity = Vector2.ZERO
	# 0a. Telegraphed strike: plant, lean in, strike when the wind-up completes
	if current_state == State.WIND_UP:
		phase_timer += delta
		if phase_timer >= CRAWLER_WINDUP:
			perform_attack()
			return Vector2.ZERO
		return -dir_to_player * 40.0 if dist_to_player < 26.0 else Vector2.ZERO
	# 0b. Post-strike recovery: planted (punish window)
	if recover_timer > 0.0:
		recover_timer -= delta
		current_state = State.ATTACK
		return -dir_to_player * 40.0 if dist_to_player < 26.0 else Vector2.ZERO
	# 1. Contact Anti-Stuck Separation (< 34px: colliders are touching)
	if dist_to_player < 34.0:
		current_state = State.ATTACK
		move_velocity = -dir_to_player * 75.0
		if attack_cooldown_timer <= 0.0:
			_begin_crawler_windup()
	# 2. Attack Reach (34px - 38px): Hold position and strike
	elif dist_to_player <= attack_reach:
		current_state = State.ATTACK
		move_velocity = Vector2.ZERO
		if attack_cooldown_timer <= 0.0:
			_begin_crawler_windup()
	# 3. Chase Range
	elif dist_to_player <= aggro_radius:
		current_state = State.CHASE
		move_velocity = dir_to_player * move_speed
	# 4. Wander Range
	else:
		current_state = State.WANDER
		wander_timer -= delta
		if wander_timer <= 0.0:
			wander_timer = randf_range(1.5, 3.5)
			wander_direction = Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
		move_velocity = wander_direction * (move_speed * 0.45)

	return move_velocity

func _begin_crawler_windup() -> void:
	current_state = State.WIND_UP
	phase_timer = 0.0
	emit_signal("attack_windup_started", &"melee")

## True if no wall lies between this enemy and the player. Re-evaluated at most every LOS_CHECK_INTERVAL.
func _can_see_player(delta: float) -> bool:
	_los_timer -= delta
	if _los_timer > 0.0:
		return _has_los
	_los_timer = LOS_CHECK_INTERVAL
	if not is_instance_valid(player_ref):
		_has_los = false
		return false
	var query := PhysicsRayQueryParameters2D.create(global_position, player_ref.global_position, WALL_MASK)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	_has_los = get_world_2d().direct_space_state.intersect_ray(query).is_empty()
	return _has_los

func _process_pyromancer_ai(dist_to_player: float, dir_to_player: Vector2, delta: float) -> Vector2:
	var move_velocity = Vector2.ZERO
	var can_see := _can_see_player(delta)

	# Lost sight mid-cast (player ducked behind a wall): abort instead of firing into the wall.
	if is_charging and not can_see:
		is_charging = false
		charge_timer = 0.0

	if is_charging:
		current_state = State.CHARGING
		charge_timer += delta
		# Hold ground / slight drift while casting
		move_velocity = -dir_to_player * 18.0
		if charge_timer >= charge_duration:
			is_charging = false
			shoot_fireball(dir_to_player)
		return move_velocity
		
	# If player is outside aggro radius OR hidden behind a wall: Wander casually
	if dist_to_player > aggro_radius or not can_see:
		current_state = State.WANDER
		wander_timer -= delta
		if wander_timer <= 0.0:
			wander_timer = randf_range(2.0, 4.0)
			wander_direction = Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
		return wander_direction * (move_speed * 0.4)
		
	# Player is within aggro radius!
	# 1. Kiting Retreat: Player is too close (< 140px), back away to maintain distance
	if dist_to_player < standoff_min:
		current_state = State.KITE
		move_velocity = -dir_to_player * (move_speed * 1.15)
	# 2. Beyond preferred range (> 280px): Approach player
	elif dist_to_player > standoff_max:
		current_state = State.CHASE
		move_velocity = dir_to_player * move_speed
	# 3. In preferred standoff zone (140px - 280px): Strafe / hold ground
	else:
		current_state = State.ATTACK
		var strafe_dir = Vector2(-dir_to_player.y, dir_to_player.x)
		move_velocity = strafe_dir * 32.0
		
	# FIREBALL CAST TRIGGER:
	# Whenever cooldown is ready and player is within room aggro range, start charging!
	if attack_cooldown_timer <= 0.0 and dist_to_player <= aggro_radius:
		start_charging()
			
	return move_velocity

# ---------------------------------------------------------------------------
# HEAVY BRUTE: slow tank, telegraphed ground slam
# ---------------------------------------------------------------------------
func _process_brute_ai(dist_to_player: float, dir_to_player: Vector2, delta: float) -> Vector2:
	if is_apex:
		return _process_apex_ai(dist_to_player, dir_to_player, delta)
	if current_state == State.WIND_UP:
		phase_timer += delta
		if phase_timer >= SLAM_WINDUP:
			_do_slam()
			return Vector2.ZERO
		# Lumbering step-in: close to ~70 px so a player who stands still is inside the 90 px
		# radius at impact, while a player who moves away is not (the slam is dodgeable).
		var step := minf(maxf(dist_to_player - 70.0, 0.0) / SLAM_WINDUP, 110.0)
		return dir_to_player * step
	if current_state == State.ATTACK and phase_timer > 0.0:
		# Post-slam recovery: planted for a moment
		phase_timer -= delta
		return Vector2.ZERO
	if dist_to_player <= SLAM_TRIGGER_RANGE and attack_cooldown_timer <= 0.0:
		current_state = State.WIND_UP
		phase_timer = 0.0
		emit_signal("attack_windup_started", &"slam")
		return Vector2.ZERO
	if dist_to_player <= aggro_radius or dist_to_player <= SLAM_TRIGGER_RANGE:
		if dist_to_player > 55.0:
			current_state = State.CHASE
			return dir_to_player * move_speed
		current_state = State.CHASE
		return -dir_to_player * 40.0 if dist_to_player < 40.0 else Vector2.ZERO
	return _wander(delta)

# ---------------------------------------------------------------------------
# APEX BOSS: varied-telegraph slam combos, gap-closing dash, 3 phases, wide-area slams
# ---------------------------------------------------------------------------
func _apex_update_phase() -> void:
	var ratio := current_health / maxf(max_health, 0.001)
	var want := 3 if ratio <= APEX_PHASE3_HP else (2 if ratio <= APEX_PHASE2_HP else 1)
	if want > apex_phase:
		apex_phase = want
		attack_cooldown_timer = minf(attack_cooldown_timer, 0.3)
		apex_phase_changed.emit(apex_phase)

func _apex_begin_windup(fast: bool = false, wide: bool = false) -> void:
	var i := apex_phase - 1
	apex_windup = randf_range(APEX_WINDUP_MIN[i], APEX_WINDUP_MAX[i])
	if fast:
		apex_windup = maxf(0.2, apex_windup * 0.55)
	apex_radius = APEX_WIDE_RADIUS if wide else SLAM_RADIUS
	current_state = State.WIND_UP
	phase_timer = 0.0
	emit_signal("attack_windup_started", &"slam")

func _apex_roll_combo() -> int:
	match apex_phase:
		1: return 1 if randf() < 0.4 else 0
		2: return 1 + (1 if randf() < 0.4 else 0)
		_: return 2 + (1 if randf() < 0.4 else 0)

func _process_apex_ai(dist_to_player: float, dir_to_player: Vector2, delta: float) -> Vector2:
	_apex_update_phase()
	var pi := apex_phase - 1
	if apex_dash_cd > 0.0:
		apex_dash_cd -= delta
	var speed := move_speed * float(APEX_SPEED_MULT[pi])

	if current_state == State.CHARGING:
		phase_timer += delta
		apex_dash_dir = dir_to_player
		if phase_timer >= APEX_DASH_TELL:
			current_state = State.LUNGE
			phase_timer = 0.0
			apex_dash_hit = false
			emit_signal("attack_impact", &"lunge")
		return Vector2.ZERO
	if current_state == State.LUNGE:
		phase_timer += delta
		if not apex_dash_hit and dist_to_player < 55.0 and player_ref and player_ref.has_method("take_damage"):
			apex_dash_hit = true
			player_ref.take_damage(attack_damage * 0.5, apex_dash_dir)
		if phase_timer >= APEX_DASH_DURATION or dist_to_player < 60.0:
			apex_combo_left = _apex_roll_combo()
			_apex_begin_windup(true, apex_phase >= 2 and randf() < 0.5)
			return Vector2.ZERO
		return apex_dash_dir * APEX_DASH_SPEED

	if current_state == State.WIND_UP:
		phase_timer += delta
		if phase_timer >= apex_windup:
			var last := apex_combo_left <= 0
			_do_slam(apex_radius, APEX_FINAL_RECOVER if last else APEX_COMBO_RECOVER, SLAM_COOLDOWN * (1.0 - 0.15 * pi))
			return Vector2.ZERO
		var step := minf(maxf(dist_to_player - 70.0, 0.0) / maxf(apex_windup, 0.1), 140.0)
		return dir_to_player * step
	if current_state == State.ATTACK and phase_timer > 0.0:
		phase_timer -= delta
		if phase_timer <= 0.0 and apex_combo_left > 0:
			apex_combo_left -= 1
			_apex_begin_windup(true, apex_phase >= 2 and apex_combo_left == 0 and randf() < 0.7)
		return Vector2.ZERO

	if dist_to_player > APEX_DASH_MIN_DIST and apex_dash_cd <= 0.0 and dist_to_player <= aggro_radius:
		apex_dash_cd = float(APEX_DASH_COOLDOWN[pi])
		current_state = State.CHARGING
		phase_timer = 0.0
		apex_dash_dir = dir_to_player
		emit_signal("attack_windup_started", &"lunge")
		return Vector2.ZERO
	if dist_to_player <= SLAM_TRIGGER_RANGE + 20.0 and attack_cooldown_timer <= 0.0:
		apex_combo_left = _apex_roll_combo()
		_apex_begin_windup(false, apex_phase >= 2 and randf() < 0.3)
		return Vector2.ZERO
	if dist_to_player > 55.0:
		current_state = State.CHASE
		return dir_to_player * speed
	current_state = State.CHASE
	return -dir_to_player * 40.0 if dist_to_player < 40.0 else Vector2.ZERO

func _do_slam(radius: float = SLAM_RADIUS, recover: float = SLAM_RECOVER, cooldown: float = SLAM_COOLDOWN) -> void:
	attack_cooldown_timer = cooldown
	current_state = State.ATTACK
	phase_timer = recover
	if is_instance_valid(player_ref):
		var d := global_position.distance_to(player_ref.global_position)
		if d <= radius and player_ref.has_method("take_damage"):
			player_ref.take_damage(attack_damage, (player_ref.global_position - global_position).normalized())
	var wave := SlamShockwave.new()
	wave.setup(radius, 0.4, Color(1.0, 0.45, 0.2) if radius <= SLAM_RADIUS else Color(1.0, 0.15, 0.1))
	if get_parent():
		get_parent().add_child(wave)
		wave.global_position = global_position
		ImpactFX.slam_dust(get_parent(), global_position + Vector2(0, body_radius * 0.6), radius)
	_hit_squash_t = 0.12 # slam squash
	_hit_dir = Vector2.DOWN
	if is_instance_valid(player_ref) and global_position.distance_to(player_ref.global_position) < 320.0:
		get_tree().call_group("forge_main", "add_camera_trauma", 0.22 if (is_apex or is_final_boss) else 0.14)
	emit_signal("attack_impact", &"slam")

# ---------------------------------------------------------------------------
# AGILE SKIRMISHER: orbit -> telegraph -> lunge -> retreat
# ---------------------------------------------------------------------------
func _lunge_travel() -> float:
	return move_speed * LUNGE_SPEED_MULT * LUNGE_DURATION

func _process_skirmisher_ai(dist_to_player: float, dir_to_player: Vector2, delta: float) -> Vector2:
	if current_state == State.WIND_UP:
		phase_timer += delta
		if phase_timer >= SKIRM_TELEGRAPH:
			current_state = State.LUNGE
			phase_timer = 0.0
			lunge_hit = false
			lunge_dir = dir_to_player
			attack_cooldown_timer = SKIRM_COOLDOWN - SKIRM_TELL_EXTRA # cycle length unchanged
			emit_signal("attack_impact", &"lunge")
		return -dir_to_player * 15.0
	if current_state == State.LUNGE:
		phase_timer += delta
		if not lunge_hit and dist_to_player < 40.0 and player_ref and player_ref.has_method("take_damage"):
			lunge_hit = true
			player_ref.take_damage(attack_damage, lunge_dir)
			apply_knockback(-lunge_dir * 120.0)
		if phase_timer >= LUNGE_DURATION:
			current_state = State.RETREAT
			phase_timer = 0.0
		return lunge_dir * move_speed * LUNGE_SPEED_MULT
	if current_state == State.RETREAT:
		phase_timer += delta
		if phase_timer >= RETREAT_DURATION:
			current_state = State.ORBIT
			phase_timer = 0.0
		if phase_timer < LUNGE_RECOVER:
			return Vector2.ZERO # planted recovery right after the lunge
		return -dir_to_player * move_speed
	if dist_to_player > aggro_radius:
		return _wander(delta)
	current_state = State.ORBIT
	orbit_switch_timer -= delta
	if orbit_switch_timer <= 0.0:
		orbit_switch_timer = randf_range(1.5, 3.0)
		orbit_dir = -orbit_dir
	var ready := attack_cooldown_timer <= 0.0
	# When ready, tighten the orbit so the lunge can actually reach the target.
	var target_r := orbit_radius
	var lunge_range := _lunge_travel() + 30.0
	if ready:
		target_r = clampf(lunge_range - 10.0, 60.0, orbit_radius)
		if dist_to_player <= minf(lunge_range, orbit_radius + 20.0):
			current_state = State.WIND_UP
			phase_timer = 0.0
			emit_signal("attack_windup_started", &"lunge")
			return Vector2.ZERO
	var tangent := Vector2(-dir_to_player.y, dir_to_player.x) * orbit_dir
	var radial := dir_to_player * clampf((dist_to_player - target_r) * 3.0, -move_speed, move_speed)
	return (tangent * move_speed * 0.9 + radial).limit_length(move_speed)

# ---------------------------------------------------------------------------
# SWARMER: pack member approaching on an offset angle, light bites
# ---------------------------------------------------------------------------
func _process_swarmer_ai(dist_to_player: float, dir_to_player: Vector2, delta: float) -> Vector2:
	if current_state == State.WIND_UP:
		phase_timer += delta
		if phase_timer >= SWARM_TELL:
			current_state = State.ATTACK
			_swarm_bite(dir_to_player, dist_to_player <= attack_reach + SWARM_LEEWAY)
		return Vector2.ZERO
	if dist_to_player < 22.0:
		current_state = State.ATTACK
		if attack_cooldown_timer <= 0.0:
			_begin_swarm_tell()
		return -dir_to_player * 60.0
	if dist_to_player <= attack_reach:
		current_state = State.ATTACK
		if attack_cooldown_timer <= 0.0:
			_begin_swarm_tell()
		return Vector2.ZERO
	if dist_to_player <= aggro_radius:
		current_state = State.CHASE
		# Flank: offset the heading, fading the offset out as we close so the pack converges.
		var t := clampf((dist_to_player - 40.0) / 80.0, 0.0, 1.0)
		return dir_to_player.rotated(swarm_offset_rad * t) * move_speed
	return _wander(delta)

func _begin_swarm_tell() -> void:
	current_state = State.WIND_UP
	phase_timer = 0.0
	emit_signal("attack_windup_started", &"bite")

func _swarm_bite(dir_to_player: Vector2, in_reach: bool = true) -> void:
	attack_cooldown_timer = SWARM_BITE_RATE - SWARM_TELL # bite period unchanged (tell + cooldown)
	_strike_pose()
	if in_reach and player_ref and player_ref.has_method("take_damage"):
		player_ref.take_damage(attack_damage, dir_to_player)
		apply_knockback(-dir_to_player * 140.0)
	emit_signal("attack_impact", &"bite")

func _wander(delta: float) -> Vector2:
	current_state = State.WANDER
	wander_timer -= delta
	if wander_timer <= 0.0:
		wander_timer = randf_range(1.5, 3.5)
		wander_direction = Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
	return wander_direction * (move_speed * 0.45)

## Tint/scale feedback for the new archetypes (placeholder; replaced by animations later).
func _update_new_archetype_visuals() -> void:
	var s := visual_scale
	if is_flashing:
		sprite.scale = Vector2.ONE * s
		return
	match current_state:
		State.WIND_UP, State.CHARGING:
			# Anticipation crouch that deepens with the wind-up (tint = shader, _update_feedback)
			var p := maxf(_windup_progress(), 0.0)
			var f := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 35.0)
			sprite.modulate = base_modulate
			var squash := 1.0 + 0.06 * p + 0.04 * f * p
			sprite.scale = Vector2(s * squash, s / squash)
		State.LUNGE:
			sprite.modulate = base_modulate.lerp(Color.WHITE, 0.5)
			sprite.scale = Vector2(s * 1.25, s * 0.8)
		State.CHASE, State.ORBIT:
			sprite.modulate = base_modulate
			var bob := sin(Time.get_ticks_msec() / 70.0) * 0.07
			sprite.scale = Vector2(s * (1.0 + bob), s * (1.0 - bob))
		_:
			sprite.modulate = base_modulate
			sprite.scale = Vector2.ONE * s

## Wind-up progress 0..1 of the current telegraph, or -1 when not telegraphing.
func _windup_progress() -> float:
	if is_dying:
		return -1.0
	if archetype == Archetype.RANGED_PYROMANCER:
		return clampf(charge_timer / charge_duration, 0.0, 1.0) if is_charging else -1.0
	if current_state == State.WIND_UP:
		match archetype:
			Archetype.HEAVY_BRUTE:
				return clampf(phase_timer / maxf(apex_windup if is_apex else SLAM_WINDUP, 0.01), 0.0, 1.0)
			Archetype.AGILE_SKIRMISHER:
				return clampf(phase_timer / SKIRM_TELEGRAPH, 0.0, 1.0)
			Archetype.SWARMER:
				return clampf(phase_timer / SWARM_TELL, 0.0, 1.0)
			_:
				return clampf(phase_timer / CRAWLER_WINDUP, 0.0, 1.0)
	if is_apex and current_state == State.CHARGING:
		return clampf(phase_timer / APEX_DASH_TELL, 0.0, 1.0)
	return -1.0

## Shader flash + hit squash, applied after the per-archetype pose code each frame.
## Priority: hurt flash (white) > telegraph tint (orange -> red, pulsing near the hit).
func _update_feedback() -> void:
	if not sprite:
		return
	if is_flashing:
		# Full white for the first frames, then fade (reads as a crisp hit, not a tint)
		var k := clampf(flash_timer / (HURT_FLASH_TIME * 0.6), 0.0, 1.0)
		Flash.set_flash(flash_sprite, k, Color.WHITE)
	else:
		var p := _windup_progress()
		if p >= 0.0:
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 30.0)
			var amt := 0.18 + 0.32 * p + (0.15 * pulse if p > 0.7 else 0.0)
			Flash.set_flash(flash_sprite, amt, Flash.tell_color(p))
		else:
			Flash.set_flash(flash_sprite, 0.0)
	if _hit_squash_t > 0.0:
		var heavy := archetype == Archetype.HEAVY_BRUTE
		var k2 := (_hit_squash_t / 0.12) * (0.12 if heavy else 0.25)
		# Squash along the hit: narrow when hit from the side, flat when hit vertically
		if absf(_hit_dir.x) >= absf(_hit_dir.y):
			sprite.scale *= Vector2(1.0 - k2, 1.0 + k2 * 0.8)
		else:
			sprite.scale *= Vector2(1.0 + k2, 1.0 - k2 * 0.8)

## True while the sprite should show its attack/telegraph pose.
func _is_attack_pose() -> bool:
	if attack_anim_timer > 0.0 or is_winding_up() or current_state == State.LUNGE:
		return true
	# Brute slam recovery (planted after the impact)
	return archetype == Archetype.HEAVY_BRUTE and current_state == State.ATTACK and phase_timer > 0.0

## Chooses the animation from game state (hurt > attack > move > idle) and lunges the sprite
## toward the target during one-shot strikes. Safe to call without a player.
func _update_animation(delta: float) -> void:
	if not sprite or is_dying:
		return
	if attack_anim_timer > 0.0:
		attack_anim_timer = maxf(0.0, attack_anim_timer - delta)
		var p := 1.0 - attack_anim_timer / ATTACK_ANIM_TIME
		sprite.position += aim_direction * 5.0 * sin(PI * p)
	var want: StringName = &"idle"
	if is_flashing:
		want = &"hurt"
	elif _is_attack_pose():
		want = &"attack"
	elif velocity.length() > 12.0:
		want = &"move"
	if sprite.animation != want:
		sprite.play(want)
	elif not sprite.is_playing() and sprite.sprite_frames.get_animation_loop(want):
		sprite.play(want)

func _strike_pose() -> void:
	attack_anim_timer = ATTACK_ANIM_TIME
	if sprite and sprite.sprite_frames and not is_dying:
		sprite.play(&"attack")

func _begin_death() -> void:
	is_dying = true
	is_charging = false
	remove_from_group("enemies")
	collision_layer = 0
	collision_mask = 0
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col:
		col.set_deferred("disabled", true)
	velocity = Vector2.ZERO
	var big := is_apex or is_final_boss or archetype == Archetype.HEAVY_BRUTE
	if get_parent():
		ImpactFX.death_burst(get_parent(), global_position + Vector2(0, sprite_base_y * 0.5), bar_color, big)
	if is_inside_tree():
		get_tree().call_group("forge_main", "enemy_kill_feedback", global_position)
	if sprite:
		sprite.play(&"death")
		sprite.modulate = base_modulate
		Flash.set_flash(flash_sprite, 1.0, Color.WHITE)
	# Pop (DEATH_POP s) -> squash flat + fade; total stays DEATH_ANIM_TIME (corpse inert throughout)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "modulate:a", 0.0, DEATH_ANIM_TIME - DEATH_POP).set_delay(DEATH_POP).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if sprite:
		var vs := visual_scale
		tw.tween_property(sprite, "scale", Vector2(vs * 1.3, vs * 1.3), DEATH_POP).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(sprite, "scale", Vector2(vs * 1.35, vs * 0.12), DEATH_ANIM_TIME - DEATH_POP).set_delay(DEATH_POP).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.tween_property(sprite, "position:y", sprite_base_y + 8.0 * vs, DEATH_ANIM_TIME - DEATH_POP).set_delay(DEATH_POP).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		if flash_sprite:
			tw.tween_method(_set_white_flash, 1.0, 0.0, 0.2).set_delay(DEATH_POP)
	tw.chain().tween_callback(queue_free)
	queue_redraw()

func _set_white_flash(v: float) -> void:
	Flash.set_flash(flash_sprite, v, Color.WHITE)

func start_charging() -> void:
	is_charging = true
	charge_timer = 0.0
	current_state = State.CHARGING
	Sfx.play_at(&"fireball_charge", global_position)

func shoot_fireball(target_dir: Vector2) -> void:
	attack_cooldown_timer = attack_rate
	attack_anim_timer = 0.2
	Sfx.play_at(&"fireball_shoot", global_position)
	if projectile_scene:
		var p = projectile_scene.instantiate()
		var spawn_pos = global_position + target_dir * 28.0
		get_parent().add_child(p)
		p.setup(target_dir, spawn_pos, attack_damage, 240.0)
		apply_knockback(-target_dir * 90.0)

func apply_knockback(impulse: Vector2) -> void:
	knockback_velocity = impulse * knockback_scale
	knockback_decay = BASE_KNOCKBACK_DECAY

## Crawler strike (end of its CRAWLER_WINDUP telegraph). Cooldown = attack_rate - CRAWLER_WINDUP so
## the strike period in sustained contact is still attack_rate; then a CRAWLER_RECOVER planted beat.
## Misses (whiffs) if the target left attack_reach + CRAWLER_LEEWAY during the telegraph.
func perform_attack() -> void:
	attack_cooldown_timer = maxf(attack_rate - CRAWLER_WINDUP, 0.05)
	recover_timer = CRAWLER_RECOVER
	current_state = State.ATTACK
	_strike_pose()
	Sfx.play_at(&"crawler_claw", global_position, _sfx_pitch())
	if player_ref and player_ref.has_method("take_damage"):
		var attack_dir = (player_ref.global_position - global_position).normalized()
		if global_position.distance_to(player_ref.global_position) <= attack_reach + CRAWLER_LEEWAY:
			player_ref.take_damage(attack_damage, attack_dir)
			apply_knockback(-attack_dir * 180.0)

func take_damage(amount: float, from_dir: Vector2 = Vector2.ZERO) -> void:
	if current_health <= 0 or is_dying:
		return
		
	current_health -= amount
	is_flashing = true
	flash_timer = HURT_FLASH_TIME
	_hit_squash_t = 0.12
	if from_dir != Vector2.ZERO:
		_hit_dir = from_dir
	if sprite:
		Flash.set_flash(flash_sprite, 1.0, Color.WHITE) # crisp white flash (shader)
		if current_health > 0:
			sprite.play(&"hurt")
		
	emit_signal("enemy_damaged", amount, global_position)
	if current_health > 0:
		Sfx.play_enemy(&"hurt", archetype, global_position, is_apex or is_final_boss)
	
	# If hit during early charge, brief interrupt; otherwise finishes casting
	if is_charging and charge_timer < charge_duration * 0.5:
		is_charging = false
		attack_cooldown_timer = 0.35
		
	# Apex: a counter-hit during slam recovery (phase 2+) cuts the recovery short and chains a slam
	if is_apex and apex_phase >= 2 and current_state == State.ATTACK and phase_timer > 0.0 \
			and current_health > 0 and randf() < 0.5:
		phase_timer = 0.001
		apex_combo_left = maxi(apex_combo_left, 1)

	# Apply persistent knockback impulse away from weapon hit (snappier: higher impulse, faster
	# decay, same distance), plus a short hit-stun on light archetypes.
	if from_dir != Vector2.ZERO:
		apply_knockback(from_dir * HIT_KNOCKBACK)
		knockback_decay = HIT_KNOCKBACK_DECAY
		if not is_apex and not is_final_boss:
			stun_timer = maxf(stun_timer, float(HIT_STUN.get(int(archetype), 0.0)))
		
	if current_health <= 0:
		# Signal immediately (room-clear logic unchanged); the corpse then plays its death
		# animation inertly (no collision, no damage, out of the "enemies" group) and frees itself.
		emit_signal("enemy_defeated", self)
		_sfx_death()
		_begin_death()

## Instantly defeats this enemy (used by the Defense Panel's testing toggle).
func kill() -> void:
	take_damage(current_health)

func _draw() -> void:
	# Grounded contact shadow (stepped, on the art-pixel grid like the sprites; see PixelDraw)
	PixelDraw.shadow(self, Vector2(0, body_radius * 0.75), body_radius * 0.95, 0.5)
	if is_dying:
		return
	
	# Attack telegraphs, one colour language for every archetype (drawn in world scale):
	#   orange = attack incoming (fills up with the wind-up), red = about to hit (last 30 %, pulsing),
	#   the outline always shows the full danger area / path so the dodge target is clear.
	var inv: float = 1.0 / maxf(absf(scale.x), 0.01)
	var tp := _windup_progress()
	if tp >= 0.0:
		var col := Flash.tell_color(tp)
		var late := tp > 0.7
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 30.0)
		var edge_w := (3.0 + (1.5 * pulse if late else 0.0)) * inv
		match archetype:
			Archetype.HEAVY_BRUTE:
				if current_state == State.CHARGING: # apex dash: lane toward the target
					var dash_len := APEX_DASH_SPEED * APEX_DASH_DURATION * inv
					_draw_lane(apex_dash_dir, dash_len, 22.0 * inv, tp, col, edge_w)
				else: # slam: danger circle filling from the centre
					# Pixel rings (crisp edge = exact danger radius) over soft row-stepped fills
					var r := (apex_radius if is_apex else SLAM_RADIUS) * inv
					PixelDraw.disc(self, Vector2.ZERO, r, Color(col.r, col.g, col.b, 0.07))
					PixelDraw.disc(self, Vector2.ZERO, r * tp, Color(col.r, col.g, col.b, 0.12 + 0.2 * tp))
					PixelDraw.ring(self, Vector2.ZERO, r, Color(col.r, col.g, col.b, 0.6 + 0.35 * tp), 2 if late else 1)
					PixelDraw.ring(self, Vector2.ZERO, r * tp, Color(1.0, 0.9, 0.6, 0.8))
			Archetype.AGILE_SKIRMISHER: # lunge lane, fills along the path
				_draw_lane(aim_direction, _lunge_travel() * inv, 14.0 * inv, tp, col, edge_w)
			Archetype.RANGED_PYROMANCER: # collapsing ring + aim lane that grows toward the target
				var tell_radius := 28.0 * (1.0 - tp * 0.35)
				PixelDraw.ring(self, Vector2.ZERO, tell_radius, Color(col.r, col.g, col.b, 0.9), 2 if late else 1)
				PixelDraw.disc(self, Vector2.ZERO, 8.0 + tp * 7.0, Color(col.r, col.g, col.b, 0.35))
				_draw_lane(aim_direction, (40.0 + 100.0 * tp) * inv, 8.0 * inv, tp, col, 1.5 * inv)
			_: # crawler claw / swarmer bite: wedge toward the target, reach = real hit reach
				var reach := (attack_reach + (SWARM_LEEWAY if archetype == Archetype.SWARMER else CRAWLER_LEEWAY)) * inv
				_draw_wedge(aim_direction, reach, deg_to_rad(50.0), tp, col, edge_w)
		# Pixel "!" over the head in the last 30 %: the hit is about to land (dark-outlined so it
		# reads on any floor; blinks with the late-wind-up pulse)
		if late:
			var head := (Vector2(0, -(body_radius * 2.0 + 16.0)) * inv / 2.0).floor() * 2.0
			var outline := Color(0.12, 0.02, 0.03, 0.9)
			var bang := Flash.TELL_RED.lerp(Color(1, 0.9, 0.7), 0.35 * pulse)
			draw_rect(Rect2(head + Vector2(-4, -12), Vector2(8, 18)), outline)
			draw_rect(Rect2(head + Vector2(-2, -10), Vector2(4, 8)), bang)
			draw_rect(Rect2(head + Vector2(-2, 0), Vector2(4, 4)), bang)
	# (The old red crawler / orange pyromancer "aggro auras" were removed: orange and red are
	# reserved for attack telegraphs, so an idle aura must never use them. The rim light in
	# flash.gdshader now carries enemy readability.)
	
	# Pixel health bar: 2-unit grid, dark frame, archetype fill with a 1-art-pixel highlight row
	if current_health < max_health:
		var bar_w := 34.0 if archetype != Archetype.HEAVY_BRUTE else 48.0
		if archetype == Archetype.SWARMER:
			bar_w = 20.0
		var bar_h := 4.0
		var bar_y: float = floor(-(body_radius + 10.0) * (1.0 if archetype != Archetype.HEAVY_BRUTE else 1.25) / 2.0) * 2.0
		draw_rect(Rect2(-bar_w/2 - 2.0, bar_y - 2.0, bar_w + 4.0, bar_h + 4.0), Color(0.06, 0.04, 0.08, 0.95))
		draw_rect(Rect2(-bar_w/2, bar_y, bar_w, bar_h), Color(0.22, 0.08, 0.12, 0.9))
		var hp_ratio = clampf(current_health / max_health, 0.0, 1.0)
		var fill_w: float = maxf(round(bar_w * hp_ratio / 2.0) * 2.0, 2.0 if hp_ratio > 0.0 else 0.0)
		if fill_w > 0:
			var hp_color = bar_color
			draw_rect(Rect2(-bar_w/2, bar_y, fill_w, bar_h), hp_color)
			draw_rect(Rect2(-bar_w/2, bar_y, fill_w, 2.0), Color(hp_color.r, hp_color.g, hp_color.b).lerp(Color.WHITE, 0.3))

## Telegraph lane (dash / lunge / projectile path): faint full lane + fill up to progress p.
func _draw_lane(dir: Vector2, length: float, width: float, p: float, col: Color, edge_w: float) -> void:
	if dir == Vector2.ZERO:
		return
	var n := Vector2(-dir.y, dir.x) * width * 0.5
	var end := dir * length
	draw_colored_polygon(PackedVector2Array([n, end + n, end - n, -n]), Color(col.r, col.g, col.b, 0.1))
	var fe := dir * length * p
	draw_colored_polygon(PackedVector2Array([n, fe + n, fe - n, -n]), Color(col.r, col.g, col.b, 0.22 + 0.25 * p))
	draw_polyline(PackedVector2Array([n, end + n, end - n, -n]), Color(col.r, col.g, col.b, 0.7), edge_w * 0.6)
	# arrow head at the end of the lane
	draw_colored_polygon(PackedVector2Array([end + dir * width * 0.8, end + n * 1.4, end - n * 1.4]), Color(col.r, col.g, col.b, 0.5 + 0.4 * p))

## Telegraph wedge (melee claw / bite): faint full wedge + radial fill up to progress p.
func _draw_wedge(dir: Vector2, reach: float, half_angle: float, p: float, col: Color, _edge_w: float) -> void:
	if dir == Vector2.ZERO:
		return
	var a0 := dir.angle() - half_angle
	var pts := PackedVector2Array([Vector2.ZERO])
	var fill := PackedVector2Array([Vector2.ZERO])
	for k in range(9):
		var a := a0 + 2.0 * half_angle * float(k) / 8.0
		pts.append(Vector2.from_angle(a) * reach)
		fill.append(Vector2.from_angle(a) * reach * maxf(p, 0.05))
	draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.1))
	draw_colored_polygon(fill, Color(col.r, col.g, col.b, 0.25 + 0.3 * p))
	# Crisp pixel rim at the exact reach (2 art pixels thick once the hit is imminent)
	PixelDraw.ring(self, Vector2.ZERO, reach, Color(col.r, col.g, col.b, 0.85), 2 if p > 0.7 else 1, 1.0, a0, a0 + 2.0 * half_angle)
