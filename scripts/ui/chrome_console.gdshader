shader_type canvas_item;
render_mode unshaded;

uniform float phase = 0.0;
uniform float pulse = 0.0;
uniform vec4 playfield = vec4(360.0, 166.0, 1200.0, 700.0);

const vec3 ROSE = vec3(1.0, 0.094, 0.392);
const vec3 VIOLET = vec3(0.69, 0.34, 1.0);
const vec3 BLACK = vec3(0.027, 0.013, 0.044);

float stripe(float d, float center, float halfwidth) {
	return 1.0 - smoothstep(halfwidth - 0.6, halfwidth + 0.6, abs(d - center));
}

float panel(vec2 q, float corner) {
	return max(max(q.x, q.y), (q.x + q.y + corner) * 0.7071);
}

// Polished bevel reflecting a dark horizon between two banks of softboxes.
vec3 alloy(float t, float sky) {
	float u = clamp(t, 0.0, 1.0);
	vec3 col = mix(vec3(0.99, 0.84, 0.78), vec3(0.42, 0.27, 0.33), smoothstep(0.0, 0.3, u));
	col = mix(col, vec3(1.0, 0.94, 0.96), smoothstep(0.31, 0.48, u));
	col *= 1.0 - 0.88 * smoothstep(0.46, 0.55, u);
	col += smoothstep(0.6, 0.94, u) * vec3(0.80, 0.54, 0.51);
	return col * (0.53 + 0.53 * sky);
}

void fragment() {
	vec2 p = UV * vec2(1920.0, 1080.0);
	vec2 local = p - playfield.xy;
	vec2 box = abs(local - playfield.zw * 0.5) - playfield.zw * 0.5;
	float d = panel(box, 15.0);
	float sweep = p.x + p.y * 0.66 - phase * 144.0;
	float shimmer = pow(0.5 + 0.5 * cos(sweep * 0.009), 8.0);
	vec3 led = mix(ROSE, VIOLET, smoothstep(948.0, 972.0, p.x));
	vec4 layer = vec4(BLACK, 0.0);
	// Recessed dashboard, machined chevrons along the two interface strips.
	float side = abs(p.x - 960.0);
	float deck = max(p.y - 138.0, (side - 875.0) * 0.55 + p.y - 141.0);
	float chin = max(887.0 - p.y, (side - 600.0) * 1.16 + 887.0 - p.y);
	float trim = min(deck, chin);
	if (trim < 8.0) {
		float grain = 0.012 * sin((p.y + 0.33 * p.x) * 1.48);
		vec3 enamel = BLACK + vec3(0.082, 0.019, 0.043) * (0.3 + 0.7 * exp(-abs(trim) / 43.0)) + grain;
		enamel += led * 0.09 * shimmer;
		enamel += vec3(0.092, 0.060, 0.066) * (1.0 - smoothstep(0.0, 8.0, abs(trim + 9.0)));
		enamel += led * stripe(trim, -4.0, 1.0) * 0.72;
		enamel = mix(enamel, alloy(trim / 6.0, 0.5 + 0.5 * cos(sweep * 0.02)), stripe(trim, 3.0, 3.0));
		if (deck < chin) {
			float cut = side - 238.0 - (p.y - 68.0) * 0.35;
			enamel += led * (0.25 * exp(-abs(cut) * 0.05) + 0.83 * stripe(cut, 6.0, 1.4));
			enamel = mix(enamel, alloy(p.y / 138.0, 0.55 + 0.44 * shimmer), stripe(cut, 0.0, 3.8));
		}
		layer = vec4(enamel, 0.90);
	}
	// Smoked glass, inset vignette. Leave only a trace of the booth visible.
	if (d < 0.0) {
		vec2 cell = abs(mod(local, 30.0) - 15.0);
		float dots = 1.0 - smoothstep(0.5, 1.6, length(cell));
		float reflection = smoothstep(0.0, 0.06, UV.y) * (1.0 - smoothstep(0.06, 0.65, UV.y));
		vec3 glass = vec3(0.034, 0.025, 0.064) + vec3(0.03, 0.01, 0.018) * reflection;
		glass += 0.079 * dots;
		float ticks = stripe(mod(local.y + 5.0, 10.0), 5.0, 0.85);
		float length_px = 8.0 + 6.0 * stripe(mod(local.y + 25.0, 50.0), 25.0, 1.0);
		glass += led * 0.52 * ticks * step(-length_px, box.x) * step(box.y, -28.0);
		glass += led * (0.09 + 0.026 * pulse) * exp(d / 25.0);
		glass += led * (1.0 - smoothstep(0.0, 9.0, abs(d))) * 0.19;
		layer = vec4(glass, 0.949);
	} else if (d < 24.0) {
		float sky = 0.42 + 0.28 * cos(sweep * 0.033) + 0.27 * sin(sweep * 0.008);
		vec3 metal = alloy((d - 6.0) / 12.0, sky);
		metal += vec3(1.0, 0.8, 0.7) * shimmer * 0.53;
		vec3 color = mix(BLACK, metal, stripe(d, 12.0, 6.0));
		color += led * (stripe(d, 2.0, 1.55) + 0.32 * stripe(d, 11.0, 7.0));
		color += vec3(1.0, 0.8, 0.75) * stripe(d, 20.5, 0.8) * (0.5 + 0.45 * sky);
		layer = vec4(color, 1.0);
	} else if (d < 75.0 && trim > 8.0) {
		layer = vec4(vec3(0.025, 0.0, 0.019), 0.81 * exp(-(d - 24.0) / 13.0));
	}
	COLOR = layer;
}
