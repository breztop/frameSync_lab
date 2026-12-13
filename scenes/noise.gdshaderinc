// SPDX-License-Identifier: GPL-3.0-only
uniform float seed_value = 20260905.0;

float hash(vec2 p) {
	// Integer mixing avoids amplifying GPU-specific trigonometric rounding.
	uvec2 cell = uvec2(ivec2(p));
	uint n = cell.x * 1597334677u ^ cell.y * 3812015801u ^ uint(seed_value);
	n = (n ^ (n >> 16u)) * 2246822519u;
	n = (n ^ (n >> 13u)) * 3266489917u;
	return float((n ^ (n >> 16u)) & 16777215u) / 16777216.0;
}

vec3 high_noise(vec2 p, float t, float density_scale) {
	vec2 a = floor((p + vec2(t * 51.0, -t * 33.0)) * density_scale / 4.0);
	vec2 b = floor((p + vec2(-t * 29.0, t * 47.0)) * density_scale / 6.0);
	return vec3(hash(a), hash(b), hash(a + b)) * 0.65;
}
