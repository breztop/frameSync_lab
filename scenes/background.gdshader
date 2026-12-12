// SPDX-License-Identifier: GPL-3.0-only
shader_type canvas_item;
render_mode unshaded;

uniform int mode = 0;
uniform float elapsed = 0.0;
uniform float speed = 1.0;
uniform float density = 1.0;
uniform float seed_value = 20260905.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + mod(seed_value, 65521.0)) * 43758.5453);
}

vec3 color_bars(vec2 uv, float time) {
	const vec3 bars[7] = {
		vec3(190.0, 190.0, 190.0), vec3(188.0, 201.0, 6.0), vec3(15.0, 210.0, 188.0),
		vec3(14.0, 222.0, 4.0), vec3(175.0, 0.0, 185.0), vec3(174.0, 0.0, 1.0), vec3(0.0, 0.0, 182.0)
	};
	float x = (uv.x - 0.125) / 0.75;
	bool left = x < 0.0;
	bool side = left || x >= 1.0;
	if (uv.y < 7.0 / 12.0) {
		return side ? vec3(102.0 / 255.0) : bars[int(clamp(floor(x * 7.0), 0.0, 6.0))] / 255.0;
	}
	if (uv.y < 2.0 / 3.0) {
		vec3 edge = left ? vec3(21.0, 255.0, 252.0) : vec3(2.0, 0.0, 243.0);
		return (side ? edge : vec3(190.0)) / 255.0;
	}
	if (uv.y < 0.75) {
		// Move the grayscale ramp within its fixed band, keeping the color bars stationary.
		float ramp = clamp((x - 0.20 + sin(time * 1.2) * 0.04) / 0.60, 0.0, 1.0);
		vec3 edge = left ? vec3(251.0, 255.0, 10.0) : vec3(232.0, 0.0, 1.0);
		return side ? edge / 255.0 : vec3(ramp);
	}
	if (side) {
		return vec3(38.0 / 255.0);
	}
	if (x >= 3.0 / 14.0 && x < 0.5) {
		return vec3(1.0);
	}
	if (x >= 0.81 && x < 6.0 / 7.0) {
		return vec3(10.0 / 255.0);
	}
	return vec3(0.0);
}

void fragment() {
	vec2 p = UV * vec2(1152.0, 648.0);
	vec3 color = vec3(0.035, 0.06, 0.095);
	float grid = step(1.0, mod(p.x, 48.0)) * step(1.0, mod(p.y, 48.0));
	color += (1.0 - grid) * 0.035;
	float t = elapsed * speed;
	if (mode == 1) {
		// A repeatable, panning procedural image; no external image loading.
		vec2 q = p + vec2(t * 24.0, t * 9.0);
		color += vec3(0.06, 0.12, 0.16) * (0.5 + 0.5 * sin(q.x * 0.014 + sin(q.y * 0.021)));
	} else if (mode == 2) {
		vec2 a = floor((p + vec2(t * 51.0, -t * 33.0)) * density / 4.0);
		vec2 b = floor((p + vec2(-t * 29.0, t * 47.0)) * density / 6.0);
		color = vec3(hash(a), hash(b), hash(a + b)) * 0.65;
	} else if (mode == 3) {
		color = color_bars(UV, t);
	}
	COLOR = vec4(color, 1.0);
}
