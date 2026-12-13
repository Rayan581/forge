// Sprite flash / tint for combat feedback (FORGE).
// flash_amount 0..1 blends the sprite's own pixels (alpha kept) toward flash_color:
//   hurt = white 1.0 -> 0, telegraph = orange -> red ramp, dash i-frames = cyan.
// rim_amount 0..1 adds a 1-art-pixel "moonlight" rim on the silhouette's top (full) and side
// (half) edges, so characters separate from the dark floor without an outline (the frames are
// tightly packed 16x16 strips, so nothing may be drawn outside the frame). Inner pixels only.
// Instance uniforms: ONE shared material for every sprite (keeps 2D batching), values are set
// per node with CanvasItem.set_instance_shader_parameter() (see Flash.gd).
shader_type canvas_item;

instance uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
instance uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
instance uniform vec4 rim_color : source_color = vec4(0.75, 0.85, 1.0, 1.0);
instance uniform float rim_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 c = COLOR;
	if (rim_amount > 0.0 && c.a > 0.5) {
		vec2 px = TEXTURE_PIXEL_SIZE;
		float up = texture(TEXTURE, UV - vec2(0.0, px.y)).a;
		float lf = texture(TEXTURE, UV - vec2(px.x, 0.0)).a;
		float rt = texture(TEXTURE, UV + vec2(px.x, 0.0)).a;
		float edge = step(up, 0.5) + 0.5 * max(step(lf, 0.5), step(rt, 0.5));
		c.rgb = mix(c.rgb, rim_color.rgb, clamp(edge, 0.0, 1.0) * rim_amount);
	}
	c.rgb = mix(c.rgb, flash_color.rgb, clamp(flash_amount, 0.0, 1.0));
	COLOR = c;
}
