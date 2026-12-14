// SPDX-License-Identifier: GPL-3.0-only
shader_type canvas_item;
render_mode unshaded;
#include "res://scenes/noise.gdshaderinc"

uniform vec2 extent;
uniform int pattern;
uniform float offset_px;

// Blade silhouettes on a jittered grid, layered from dark to light.
vec3 grass(vec2 p) {
	vec3 col = vec3(0.055, 0.14, 0.08);
	for (int i = 0; i < 5; i++) {
		vec2 q = p + vec2(float(i) * 37.0, float(i) * 13.0);
		vec2 tile = floor(q / vec2(12.0, 48.0));
		float n = hash(tile);
		vec2 uv = fract(q / vec2(12.0, 48.0));
		float h = uv.y - n * 0.35;
		float d = abs(uv.x - 0.5 - (n - 0.5) * (1.0 - h) * (1.0 - h));
		if (d < h * 0.17) col = mix(vec3(0.08,0.29,0.11), vec3(0.84,0.89,0.32), n * (1.0 - h * 0.6));
	}
	return col;
}

void fragment() {
	vec2 p = floor(UV * extent) + vec2(offset_px, 0.0);
	int kind = pattern;
	if (kind == 0) kind = 1 + int(UV.x * 2.0) + 2 * int(UV.y * 2.0);
	vec3 color;
	if (kind == 1) {
		color = grass(p);
	} else if (kind == 2) {
		float y = p.y + 16.0 * sin(p.x * 0.026 + p.y * 0.009) + 5.0 * sin(p.x * 0.061);
		float strand = hash(vec2(floor(y), 0.0));
		color = mix(vec3(0.055,0.025,0.035), vec3(0.95,0.73,0.49), strand * strand)
			* (0.7 + 0.3 * cos(p.x * 0.041 + y * 0.018));
	} else if (kind == 3) {
		vec2 q = p * vec2(0.26, 1.0);
		float rings = length(q - vec2(64.0, 120.0)) + 3.0 * sin(q.x * 0.1);
		float grain = fract(rings * 0.095 + 0.04 * hash(p));
		color = mix(vec3(0.36,0.15,0.06), vec3(0.94,0.74,0.46), sqrt(grain));
	} else if (kind == 4) {
		vec2 thread = mod(p, 5.0);
		bool warp = mod(floor(p.x/5.0) + floor(p.y/5.0), 2.0) == 0.0;
		color = (warp ? vec3(0.94,0.86,0.72) : vec3(0.14,0.36,0.52))
			* (0.9 - 0.21 * abs((warp ? thread.x : thread.y) - 2.0) + 0.1 * hash(p));
	} else {
		float scale = kind == 5 ? exp2(floor(UV.x * 4.0)) : 4.0;
		color = high_noise(p, 0.0, 4.0 / scale);
	}
	COLOR = vec4(color, 1.0);
}
