## Dash ghost: a frozen copy of the player's current animation frame that fades out in place.
class_name Afterimage
extends Sprite2D

const LIFETIME := 0.22

static func spawn_from(src: AnimatedSprite2D, world: Node, color: Color = Color(0.45, 0.9, 1.0, 0.55)) -> void:
	if src == null or src.sprite_frames == null or world == null or not world.is_inside_tree():
		return
	var tex := src.sprite_frames.get_frame_texture(src.animation, src.frame)
	if tex == null:
		return
	var g := Afterimage.new()
	g.texture = tex
	g.flip_h = src.flip_h
	g.centered = src.centered
	g.offset = src.offset
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	g.z_index = 11 # just under the player (12)
	g.z_as_relative = false
	g.modulate = color
	world.add_child(g)
	g.global_transform = src.global_transform
	var tw := g.create_tween().set_parallel(true)
	tw.tween_property(g, "modulate:a", 0.0, LIFETIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(g, "scale", g.scale * Vector2(0.9, 1.05), LIFETIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(g.queue_free)
