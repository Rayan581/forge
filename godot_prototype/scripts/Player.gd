class_name Player
extends CharacterBody2D

signal health_changed(current_hp: float, max_hp: float)
signal player_damaged(amount: float)
signal player_healed(amount: float)
signal player_died
signal player_moved
signal player_dashed

@export var max_health: float = 100.0
var current_health: float = 100.0
@export var move_speed: float = 220.0
@export var attack_damage: float = 35.0
@export var attack_cooldown: float = 0.35

var can_attack: bool = true
var is_invulnerable: bool = false
var invulnerable_timer: float = 0.0
var facing_direction: Vector2 = Vector2.DOWN
var is_swinging: bool = false
var swing_timer: float = 0.0
var swing_angle: float = 0.0

# Dodge Roll / Dash System (Spacebar)
var is_dashing: bool = false
var dash_timer: float = 0.0
var dash_duration: float = 0.20
var dash_speed_multiplier: float = 2.45
var dash_cooldown: float = 1.0
var dash_cooldown_timer: float = 0.0
var dash_direction: Vector2 = Vector2.DOWN

# Persistent Knockback Impulse System
var knockback_velocity: Vector2 = Vector2.ZERO
var knockback_decay: float = 1300.0 # Decays ~340px/s impulse smoothly over ~0.26s

@onready var collision_shape: CollisionShape2D = $CollisionShape2D
# --- Sprite animation (AnimatedSprite2D driven by game state) ---
# The attack animation is 6 frames @ 30 fps (0.2 s); the slash arc is on its frames 3-4, so the
# damage query fires ATTACK_HIT_DELAY (= 3 frames) after the swing starts. The total attack
# cooldown (attack_cooldown) is unchanged.
const ATTACK_ANIM_TIME := 0.2
const ATTACK_HIT_DELAY := 0.1
const HURT_ANIM_TIME := 0.25
var attack_anim_timer: float = 0.0
var hurt_anim_timer: float = 0.0
var is_moving: bool = false
var base_scale: Vector2 = Vector2(2, 2)
var base_pos: Vector2 = Vector2(0, -15)

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")

# --- Combat feel (visual only; no gameplay numbers here) ---
const HURT_FLASH_TIME := 0.12      # white shader flash on taking damage
const GHOST_INTERVAL := 0.03       # dash afterimage spawn interval
const DASH_READY_PULSE := 0.28     # "dash ready" ring pulse when the cooldown ends
const HITSTOP_HIT := 0.045         # freeze on a landed swing
const HITSTOP_KILL := 0.075        # ... when the swing kills
const HITSTOP_HEAVY := 0.06        # ... when it hits a brute / boss
const HITSTOP_HURT := 0.07         # freeze when the player is hit
var flash_sprite: CanvasItem = null # sprite carrying the shared flash material (Flash.gd)
var _hurt_flash_t: float = 0.0
var _squash: Vector2 = Vector2.ONE  # multiplies base_scale; eases back to ONE
var _ghost_t: float = 0.0
var _dash_ready_t: float = 0.0
var _swing_mirror: bool = false
# Input buffer (feel): an attack/dodge press is remembered for INPUT_BUFFER_MSEC of REAL time, so a
# press during a hit-stop freeze (or a few ms before the cooldown ends) is not lost. It never
# shortens attack_cooldown / dash_cooldown.
const INPUT_BUFFER_MSEC := 120
var _attack_buffered_at: int = -100000
var _dodge_buffered_at: int = -100000
## Direction of the last hit taken (Main uses it for a directional camera kick).
var last_hit_dir: Vector2 = Vector2.ZERO

func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	current_health = max_health
	emit_signal("health_changed", current_health, max_health)
	if not sprite and has_node("AnimatedSprite2D"):
		sprite = $AnimatedSprite2D
	if sprite:
		base_scale = sprite.scale
		base_pos = sprite.position
		flash_sprite = Flash.install(sprite)
		Flash.set_rim(flash_sprite, 0.4, Flash.RIM_PLAYER) # warm rim: the hero pops off the floor
	# Footstep audio (owned by the audio module; reads this node's velocity).
	if ResourceLoader.exists("res://scripts/audio/Footsteps.gd"):
		add_child(load("res://scripts/audio/Footsteps.gd").new())

func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed("attack"):
		_attack_buffered_at = Time.get_ticks_msec()
	elif event.is_action_pressed("dodge"):
		_dodge_buffered_at = Time.get_ticks_msec()

func _buffered(at_msec: int) -> bool:
	return Time.get_ticks_msec() - at_msec <= INPUT_BUFFER_MSEC

func _physics_process(delta: float) -> void:
	if current_health <= 0:
		return
		
	if dash_cooldown_timer > 0.0:
		dash_cooldown_timer -= delta
		if dash_cooldown_timer <= 0.0:
			_dash_ready_t = DASH_READY_PULSE # subtle "dash ready" cue
		
	# 1. Player Input Vector
	var input_vector = Vector2.ZERO
	input_vector.x = Input.get_axis("move_left", "move_right")
	input_vector.y = Input.get_axis("move_up", "move_down")
	
	# Check Dodge Roll trigger
	var wants_dodge = Input.is_action_just_pressed("dodge") or _buffered(_dodge_buffered_at)
	if not wants_dodge and Input.is_key_pressed(KEY_SPACE) and not Input.is_action_just_pressed("attack"):
		wants_dodge = true
		
	if wants_dodge and dash_cooldown_timer <= 0.0 and not is_dashing:
		_dodge_buffered_at = -100000
		perform_dash(input_vector)
		
	var move_velocity = Vector2.ZERO
	is_moving = input_vector != Vector2.ZERO
	
	if is_dashing:
		dash_timer -= delta
		move_velocity = dash_direction * (move_speed * dash_speed_multiplier)
		_squash = _squash.lerp(Vector2(1.22, 0.8), 0.5)
		_ghost_t -= delta
		if _ghost_t <= 0.0:
			_ghost_t = GHOST_INTERVAL
			Afterimage.spawn_from(sprite, get_parent())
		if dash_timer <= 0.0:
			is_dashing = false
			_squash = Vector2(0.88, 1.12) # landing rebound
	elif input_vector != Vector2.ZERO:
		input_vector = input_vector.normalized()
		facing_direction = input_vector
		move_velocity = input_vector * move_speed
		emit_signal("player_moved")
		
		# The walk cycle supplies the bob; just face the direction of travel.
		if sprite and attack_anim_timer <= 0.0 and abs(facing_direction.x) > 0.1:
			sprite.flip_h = (facing_direction.x < 0.0)
			
	# 2. Decay Persistent Knockback Force
	if knockback_velocity != Vector2.ZERO:
		knockback_velocity = knockback_velocity.move_toward(Vector2.ZERO, knockback_decay * delta)
		
	# 3. Combine Input & Knockback Vectors (prevents bounce/stick trapping)
	velocity = move_velocity + knockback_velocity
	move_and_slide()
	
	# Attack Handling
	if (Input.is_action_just_pressed("attack") or _buffered(_attack_buffered_at)) and can_attack and not is_dashing:
		_attack_buffered_at = -100000
		perform_attack()
		
	# Timers
	if is_invulnerable and not is_dashing:
		invulnerable_timer -= delta
		if sprite:
			# Post-hit i-frames: steady 12.5 Hz blink so "can't be hit" is readable
			sprite.modulate.a = 0.35 if fmod(Time.get_ticks_msec() / 80.0, 2.0) > 1.0 else 1.0
		if invulnerable_timer <= 0.0:
			is_invulnerable = false
			if sprite:
				sprite.modulate = Color.WHITE
	elif not is_dashing:
		if sprite and sprite.modulate != Color.WHITE:
			sprite.modulate = Color.WHITE
	_update_feedback(delta)
			
	if is_swinging:
		swing_timer -= delta
		if swing_timer <= 0.0:
			is_swinging = false
	attack_anim_timer = maxf(0.0, attack_anim_timer - delta)
	hurt_anim_timer = maxf(0.0, hurt_anim_timer - delta)
	_update_animation()
			
	queue_redraw()

## Picks the looping base animation (idle/move). attack/hurt/death are one-shots started by
## perform_attack() / take_damage() and simply hold priority until their timers run out.
func _update_animation() -> void:
	if not sprite or current_health <= 0.0 or attack_anim_timer > 0.0 or hurt_anim_timer > 0.0:
		return
	var want := &"move" if (is_moving or is_dashing) else &"idle"
	if sprite.animation != want or not sprite.is_playing():
		sprite.play(want)

## Shader flash + squash/stretch. Priority: hurt (white) > dash i-frames (cyan) > dash-ready pulse.
func _update_feedback(delta: float) -> void:
	_hurt_flash_t = maxf(0.0, _hurt_flash_t - delta)
	_dash_ready_t = maxf(0.0, _dash_ready_t - delta)
	if _hurt_flash_t > 0.0:
		Flash.set_flash(flash_sprite, _hurt_flash_t / HURT_FLASH_TIME, Color.WHITE)
	elif is_dashing:
		Flash.set_flash(flash_sprite, 0.45, Flash.DASH_CYAN)
	elif _dash_ready_t > 0.0:
		Flash.set_flash(flash_sprite, 0.5 * _dash_ready_t / DASH_READY_PULSE, Flash.DASH_CYAN)
	else:
		Flash.set_flash(flash_sprite, 0.0)
	if not is_dashing:
		_squash = _squash.lerp(Vector2.ONE, minf(1.0, delta * 14.0))
	if sprite:
		sprite.scale = base_scale * _squash

func _play_oneshot(anim: StringName) -> void:
	if sprite and sprite.sprite_frames and sprite.sprite_frames.has_animation(anim):
		sprite.play(anim)

func perform_dash(input_dir: Vector2) -> void:
	is_dashing = true
	dash_timer = dash_duration
	dash_cooldown_timer = dash_cooldown
	is_invulnerable = true
	invulnerable_timer = dash_duration + 0.06
	
	if input_dir != Vector2.ZERO:
		dash_direction = input_dir.normalized()
	else:
		dash_direction = facing_direction
	_ghost_t = 0.0
	_dash_ready_t = 0.0
		
	Sfx.play(&"player_dash")
	emit_signal("player_dashed")

func apply_knockback(impulse: Vector2) -> void:
	if not is_dashing:
		knockback_velocity = impulse

func perform_attack() -> void:
	can_attack = false
	
	# Attack target point based on mouse or facing direction
	var mouse_pos = get_global_mouse_position()
	var attack_dir = (mouse_pos - global_position).normalized()
	if attack_dir == Vector2.ZERO:
		attack_dir = facing_direction
	swing_angle = attack_dir.angle()
	
	# Swing animation: face the aim side, play the slash, land the hit on the arc frames.
	attack_anim_timer = ATTACK_ANIM_TIME
	if sprite and abs(attack_dir.x) > 0.05:
		sprite.flip_h = (attack_dir.x < 0.0)
	_play_oneshot(&"attack")
	Sfx.play(&"player_swing")
	await get_tree().create_timer(ATTACK_HIT_DELAY).timeout
	if is_instance_valid(self) and current_health > 0.0:
		is_swinging = true # aimed slash FX lands together with the sprite's arc frames
		swing_timer = 0.18
		_swing_mirror = not _swing_mirror # alternate the arc so combos read as back-and-forth swings
		SlashArc.spawn(self, swing_angle, _swing_mirror)
		_squash = Vector2(1.12, 0.9)
		_apply_attack_hit(attack_dir)
			
	# Cooldown timer (total swing time unchanged: ATTACK_HIT_DELAY + remainder == attack_cooldown)
	await get_tree().create_timer(maxf(attack_cooldown - ATTACK_HIT_DELAY, 0.0)).timeout
	can_attack = true

func _apply_attack_hit(attack_dir: Vector2) -> void:
	# Area query for enemies
	var space_state = get_world_2d().direct_space_state
	var query = PhysicsShapeQueryParameters2D.new()
	var circle = CircleShape2D.new()
	circle.radius = 58.0
	query.shape = circle
	query.transform = Transform2D(0.0, global_position + attack_dir * 36.0)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	
	var results = space_state.intersect_shape(query, 16)
	var landed := false
	var killed := false
	var heavy := false
	for hit in results:
		var body = hit.collider
		if body is Enemy and body != self:
			var alive: bool = not body.is_dying and body.current_health > 0.0
			if alive:
				landed = true
			body.take_damage(attack_damage, attack_dir)
			if alive:
				if body.current_health <= 0.0:
					killed = true
				if body.archetype == Enemy.Archetype.HEAVY_BRUTE or body.is_apex:
					heavy = true
				# Sparks at the contact point (enemy edge facing the player), in the archetype colour
				var contact: Vector2 = body.global_position - attack_dir * body.body_radius * 0.6
				ImpactFX.hit_sparks(body.get_parent(), contact + Vector2(0, -6), attack_dir, body.bar_color, body.current_health <= 0.0)
	if landed:
		Sfx.play(&"player_hit") # one impact per swing, however many enemies the arc catches
		# One hit-stop + camera kick per swing (no stacking across multiple enemies)
		HitStop.request(HITSTOP_KILL if killed else (HITSTOP_HEAVY if heavy else HITSTOP_HIT))
		get_tree().call_group("forge_main", "camera_kick", attack_dir, 3.0 if not killed else 5.0, 0.08 if not killed else 0.16)

func take_damage(amount: float, from_dir: Vector2 = Vector2.ZERO) -> void:
	if is_invulnerable or current_health <= 0:
		return
		
	current_health = maxf(0.0, current_health - amount)
	is_invulnerable = true
	invulnerable_timer = 0.6
	last_hit_dir = from_dir
	_hurt_flash_t = HURT_FLASH_TIME
	_squash = Vector2(0.8, 1.18) if absf(from_dir.y) > absf(from_dir.x) else Vector2(1.2, 0.84)
	HitStop.request(HITSTOP_HURT)
	emit_signal("health_changed", current_health, max_health)
	emit_signal("player_damaged", amount)
	
	# Apply persistent knockback impulse away from attacker
	if from_dir != Vector2.ZERO:
		apply_knockback(from_dir * 340.0)
		
	if current_health <= 0:
		attack_anim_timer = 0.0
		_squash = Vector2.ONE
		if sprite:
			sprite.modulate = Color.WHITE
			sprite.scale = base_scale
		Flash.set_flash(flash_sprite, 0.0)
		_play_oneshot(&"death")
		Sfx.play(&"player_death")
		Sfx.sting(&"sting_defeat")
		emit_signal("player_died")
	else:
		hurt_anim_timer = HURT_ANIM_TIME
		_play_oneshot(&"hurt")
		Sfx.play(&"player_hurt")

func heal(amount: float) -> void:
	var actual_heal = minf(amount, max_health - current_health)
	if actual_heal > 0:
		current_health = minf(max_health, current_health + actual_heal)
		emit_signal("health_changed", current_health, max_health)
		emit_signal("player_healed", actual_heal)

func reset(start_pos: Vector2) -> void:
	global_position = start_pos
	current_health = max_health
	is_invulnerable = false
	is_dashing = false
	is_swinging = false
	can_attack = true
	dash_cooldown_timer = 0.0
	knockback_velocity = Vector2.ZERO
	velocity = Vector2.ZERO
	attack_anim_timer = 0.0
	hurt_anim_timer = 0.0
	_hurt_flash_t = 0.0
	_dash_ready_t = 0.0
	_squash = Vector2.ONE
	last_hit_dir = Vector2.ZERO
	Flash.set_flash(flash_sprite, 0.0)
	if sprite:
		sprite.modulate = Color.WHITE
		sprite.rotation = 0.0
		sprite.position = base_pos
		sprite.scale = base_scale
		sprite.play(&"idle")
	emit_signal("health_changed", current_health, max_health)

func _draw() -> void:
	# Everything here is drawn on the 2-unit art-pixel grid (PixelDraw) so it matches the sprites.
	var feet := Vector2(0, 12)
	# Grounded contact shadow (two-tone stepped ellipse)
	PixelDraw.shadow(self, feet, 15.0, 0.5)
	# One cyan foot ring that doubles as the dash meter (was two overlapping rings):
	#   ready = full ring, cooling down = dim ring + bright arc filling clockwise from the top.
	var cyan := Flash.DASH_CYAN
	if dash_cooldown_timer > 0.0:
		var recharge := clampf(1.0 - (dash_cooldown_timer / dash_cooldown), 0.0, 1.0)
		PixelDraw.ring(self, feet, 17.0, Color(cyan.r, cyan.g, cyan.b, 0.18), 1, 0.45)
		if recharge > 0.02:
			PixelDraw.ring(self, feet, 17.0, Color(cyan.r, cyan.g, cyan.b, 0.6), 1, 0.45, -PI / 2.0, -PI / 2.0 + TAU * recharge)
	else:
		PixelDraw.ring(self, feet, 17.0, Color(cyan.r, cyan.g, cyan.b, 0.5), 1, 0.45)
		if _dash_ready_t > 0.0:
			# "Dash ready": a quick expanding pulse off the closed ring
			var k := 1.0 - _dash_ready_t / DASH_READY_PULSE
			PixelDraw.ring(self, feet, 17.0 + 10.0 * k, Color(cyan.r, cyan.g, cyan.b, 0.8 * (1.0 - k)), 1, 0.45)
	# (Dash i-frames read through the cyan sprite tint + afterimages; the sword slash is the
	# SlashArc node spawned in perform_attack.)
