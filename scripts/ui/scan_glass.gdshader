shader_type canvas_item;
render_mode unshaded;

// Static coated glass. Only the backdrop is filtered, never notes or text.
void fragment() {
	vec2 p = UV - 0.5;
	float edge = dot(p, p);
	float glint = 1.0 - smoothstep(0.0, 0.43, abs(p.x + p.y * 0.55 + 0.37));
	float tint = 0.045 * glint + 0.03 * (1.0 - UV.y);
	vec3 glass = vec3(0.019, 0.065, 0.117) + tint * vec3(0.55, 0.83, 1.0);
	COLOR = vec4(glass, 0.89 + 0.18 * edge);
}
