// SPDX-License-Identifier: GPL-3.0-only
shader_type canvas_item;
render_mode unshaded;

uniform vec2 extent;
uniform int pattern;
uniform float offset_px;
uniform float brightness = 1.0;

// Quantize in sRGB code values. Dither stays fixed in screen space.
float ramp(vec2 p, float x, int band, bool dither) {
	float value = x * 255.0;
	if (band == 1) value = x * 32.0;
	if (band == 2) value = 224.0 + x * 31.0;
	float threshold = dither ? fract(0.5 + dot(p, vec2(0.75487767, 0.56984029))) : 0.5;
	return floor(value + threshold) / 255.0;
}

float target(vec2 p, vec2 dimensions, int kind, float period) {
	vec2 c = p + 0.5 - dimensions * 0.5;
	if (kind == 0) return mod(floor(p.x / period) + floor(p.y / period), 2.0);
	if (kind == 1) return mod(floor(p.x / period), 2.0);
	if (kind == 2) return mod(floor(p.y / period), 2.0);
	if (kind == 3) return step(0.0, sin(72.0 * atan(c.y, c.x + 0.00001)));
	if (kind == 4) return mod(floor((p.x + p.y) / period), 2.0);
	return mod(floor(length(c) / period), 2.0);
}

void fragment() {
	vec2 p = floor(UV * extent);
	float x = p.x / max(1.0, extent.x - 1.0);
	vec3 color = vec3(0.0);
	if (pattern == 0) {
		vec2 cell = floor(UV * vec2(3.0, 2.0));
		vec2 dimensions = extent / vec2(3.0, 2.0);
		vec2 q = p - floor(cell * dimensions);
		int kind = int(cell.y * 3.0 + cell.x);
		float period = kind < 3 ? 1.0 + floor(q.y * 4.0 / dimensions.y) : 1.0;
		color = vec3(target(q, dimensions, kind, period));
	} else if (pattern <= 6) {
		color = vec3(target(p, extent, pattern - 1, 1.0));
	} else if (pattern <= 12) {
		color = vec3(ramp(p, x, (pattern - 7) / 2, pattern % 2 == 0));
	} else if (pattern == 13) {
		int band = int(UV.y * 4.0);
		color = vec3(band == 3 ? floor(UV.x * 16.0) / 15.0 : ramp(p, x, band, false));
	} else if (pattern == 14 || pattern == 15) {
		float pos = pattern == 14 ? p.x : p.y;
		color = vec3(1.0 - step(0.5, abs(pos - offset_px)));
	} else if (pattern == 16) {
		color = vec3(brightness);
	} else {
		color = vec3(brightness * x);
	}
	COLOR = vec4(color, 1.0);
}
