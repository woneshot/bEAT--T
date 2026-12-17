shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform int pose = 0;
uniform float transition : hint_range(0, 1) = 0.0;
uniform float beat = 0.0;

// Registration is at eye level, not at the outside edges of the ponytail.
vec3 portrait_uv(vec2 uv, int cell) {
	vec2 anchor = vec2(0.604, 0.315);
	if (cell == 1) { anchor = vec2(0.523, 0.300); }
	if (cell == 2) { anchor = vec2(0.535, 0.255); }
	vec2 p = (uv - vec2(0.5, 0.355)) * 1.135 + anchor;
	vec2 tex = vec2((clamp(p.x, 0.005, 0.995) + float(cell)) / 3.0, p.y);
	float mask = smoothstep(0.0, 0.018, p.y) * (1.0 - smoothstep(0.78, 1.0, p.y));
	mask *= 1.0 - smoothstep(0.478, 0.5, abs(p.x - 0.5));
	return vec3(tex, mask);
}

vec4 premul(vec4 art, float mask) {
	art.a *= mask;
	art.rgb *= art.a;
	return art;
}

void fragment() {
	vec3 here = portrait_uv(UV, pose);
	vec3 next = portrait_uv(UV, (pose + 1) % 3);
	vec4 a = premul(texture(TEXTURE, here.xy), here.z);
	vec4 b = premul(texture(TEXTURE, next.xy), next.z);
	// A traveling softbox reflection covers the point where the two faces meet.
	float band = transition * 1.22 - 0.11 - dot(UV, vec2(0.66, 0.34));
	float w = smoothstep(-0.067, 0.067, band);
	vec4 figure = mix(a, b, w);
	vec2 shade_uv = vec2(0.006, 0.025);
	float shadow = mix(texture(TEXTURE, here.xy - shade_uv).a * here.z, texture(TEXTURE, next.xy - shade_uv).a * next.z, w);
	figure.rgb += vec3(0.12, 0.03, 0.05) * figure.a * (beat * 0.35 + 4.0 * w * (1.0 - w));
	figure.rgb += vec3(0.59, 0.29, 0.23) * figure.a * (1.0 - smoothstep(0.0, 0.036, abs(band)));
	figure.a += (1.0 - figure.a) * shadow * 0.65;
	COLOR = figure;
}
