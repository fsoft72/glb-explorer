shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Full-size pass: zone of every texel (R), its part (G), its lightness relative to the zone
// (B, 0.5 = same), covered or not (A).

const int MAX_ZONES = 25;

uniform sampler2D color_tex : filter_nearest, repeat_disable;
uniform sampler2D data_tex : filter_nearest, repeat_disable;
uniform vec3 zones[MAX_ZONES]; // Oklab
uniform int zone_count = 1;

// sRGB to Oklab.
vec3 to_oklab(vec3 c) {
	vec3 l = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	vec3 lms = vec3(
		dot(l, vec3(0.4122214708, 0.5363325363, 0.0514459929)),
		dot(l, vec3(0.2119034982, 0.6806995451, 0.1073969566)),
		dot(l, vec3(0.0883024619, 0.2817188376, 0.6299787005)));
	lms = pow(max(lms, vec3(0.0)), vec3(1.0 / 3.0));
	return vec3(
		dot(lms, vec3(0.2104542553, 0.7936177850, -0.0040720468)),
		dot(lms, vec3(1.9779984951, -2.4285922050, 0.4505937099)),
		dot(lms, vec3(0.0259040371, 0.7827717662, -0.8086757660)));
}

void fragment() {
	vec4 color = textureLod(color_tex, UV, 0.0);
	if (color.a < 0.5) {
		COLOR = vec4(0.0);
	} else {
		vec3 lab = to_oklab(clamp((color.rgb * 255.0 - 64.0) / 191.0, 0.0, 1.0));
		int best = 0;
		float best_distance = 1e9;
		for (int i = 0; i < zone_count; i++) {
			vec3 d = (lab - zones[i]) * vec3(0.75, 2.2, 2.2);
			float distance_squared = dot(d, d);
			if (distance_squared < best_distance) {
				best_distance = distance_squared;
				best = i;
			}
		}
		float part = floor((round(textureLod(data_tex, UV, 0.0).b * 255.0) - 64.0) / 8.0);
		COLOR = vec4(float(best) / 255.0, part / 255.0, clamp(lab.x - zones[best].x + 0.5, 0.0, 1.0), 1.0);
	}
}
