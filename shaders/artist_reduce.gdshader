shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Final data of a frame: five tiles side by side, read by ArtistFrame.decode().
// 0: part, zone, coverage | 1: depth (16 bit), thin | 2: shade (16 bit), relief
// 3: mark, fold, gloss (signature in the first pixel) | 4: mean unlit color

const int MAX_REACH = 24;
const int MAX_ZONES = 25;
const int MAX_SAMPLES = 64;
const float LEVELS = 191.0;
const vec3 KEY_DIRECTION = vec3(-0.5498, 0.6198, 0.5598); // view space: top left, towards the viewer
const vec3 MIRROR_DIRECTION = vec3(-0.3113, 0.3509, 0.8832); // halfway between the light and the viewer
const float MIRRORED = 0.985; // cosine from which a glossy surface mirrors the light
const float GLOW_SHADE = 0.55; // glowing surfaces are never darker than this
const float SHADE_RANGE = 2.0;
const float RELIEF_RANGE = 0.2;
const float MARK_RANGE = 0.25;
const float FOLD_RANGE = 1.5;
const float SIGNATURE = 170.0 / 255.0; // proves that this shader ran, see ArtistFrame.is_valid()

uniform sampler2D color_tex : filter_nearest, repeat_disable;
uniform sampler2D normal_tex : filter_nearest, repeat_disable;
uniform sampler2D data_tex : filter_nearest, repeat_disable;
uniform sampler2D class_tex : filter_nearest, repeat_disable;
uniform sampler2D parts_tex : filter_nearest, repeat_disable;
uniform vec3 zones[MAX_ZONES];
uniform int zone_count = 1;
uniform int frame_size = 64;
uniform int cell = 8;
uniform float vote_sigma = 2.0; // all sigmas in texels
uniform float shade_sigma = 4.0;
uniform float relief_sigma = 3.2;
uniform float occlusion = 0.35;
uniform float occlusion_depth = 0.01; // depth (stored range 0..1) that gives full occlusion

// Same as in artist_parts.
float box_weight(float distance_to_center, float sigma) {
	float half_cell = float(cell) * 0.5;
	float scale = 1.7 / max(sigma, 0.01);
	return 1.0 / (1.0 + exp(-scale * (distance_to_center + half_cell))) - 1.0 / (1.0 + exp(-scale * (distance_to_center - half_cell)));
}

// Bell curve, not normalized.
float bell(float d, float sigma) {
	return exp(-0.5 * d * d / (sigma * sigma));
}

// True for a texel inside the buffer and covered by the model.
bool is_covered(ivec2 at) {
	int limit = frame_size * cell;
	return at.x >= 0 && at.y >= 0 && at.x < limit && at.y < limit && texelFetch(class_tex, at, 0).a > 0.5;
}

// Depth of a texel, 0..1 over the stored range.
float depth_at(ivec2 at) {
	vec2 d = texelFetch(data_tex, at, 0).rg * 255.0 - 64.0;
	return (round(d.x) + d.y / LEVELS) / LEVELS;
}

// View-space normal of a texel.
vec3 normal_at(ivec2 at) {
	return normalize((texelFetch(normal_tex, at, 0).rgb - 0.625) / 0.375);
}

// Surface flags of a texel: 1 = glossy, 2 = glowing.
int flags_at(ivec2 at) {
	return (int(round(texelFetch(data_tex, at, 0).b * 255.0)) - 64) % 8;
}

// Share of the pixel in which a glossy surface mirrors the light.
float gloss(ivec2 middle) {
	float found = 0.0;
	int half_cell = cell / 2;
	for (int y = -half_cell; y < half_cell; y++) {
		for (int x = -half_cell; x < half_cell; x++) {
			ivec2 at = middle + ivec2(x, y);
			if (is_covered(at) && flags_at(at) % 2 == 1 && dot(normal_at(at), MIRROR_DIRECTION) > MIRRORED) {
				found += 1.0;
			}
		}
	}
	return found / float(cell * cell);
}

// 0..1 value as two bytes.
vec2 two_bytes(float v) {
	float n = floor(clamp(v, 0.0, 1.0) * 65535.0 + 0.5);
	return vec2(floor(n / 256.0), mod(n, 256.0)) / 255.0;
}

// Signed value as a byte where 128 is zero.
float signed_byte(float v, float range) {
	return (128.0 + clamp(v / range, -1.0, 1.0) * 127.0) / 255.0;
}

// Lightness of the texture at a covered texel.
float lightness(vec4 c) {
	return zones[clamp(int(round(c.r * 255.0)), 0, MAX_ZONES - 1)].x + c.b - 0.5;
}

// Most voted zone among the texels of the pixel's part.
float best_zone(ivec2 middle, int part) {
	int reach = min(int(ceil(float(cell) * 0.5 + 2.5 * vote_sigma)), MAX_REACH);
	float votes[MAX_ZONES];
	for (int i = 0; i < MAX_ZONES; i++) {
		votes[i] = 0.0;
	}
	for (int y = -reach; y < reach; y++) {
		float wy = box_weight(float(y) + 0.5, vote_sigma);
		for (int x = -reach; x < reach; x++) {
			ivec2 at = middle + ivec2(x, y);
			if (!is_covered(at)) {
				continue;
			}
			vec4 c = texelFetch(class_tex, at, 0);
			if (int(round(c.g * 255.0)) == part) {
				votes[clamp(int(round(c.r * 255.0)), 0, MAX_ZONES - 1)] += wy * box_weight(float(x) + 0.5, vote_sigma);
			}
		}
	}
	int best = 0;
	for (int i = 1; i < zone_count; i++) {
		if (votes[i] > votes[best]) {
			best = i;
		}
	}
	return float(best);
}

// Median depth of the covered texels of the pixel, or of the nearest ones around it.
float median_depth(ivec2 middle) {
	float found[MAX_SAMPLES];
	int count = 0;
	int half_cell = cell / 2;
	for (int ring = 0; ring < 2 && count == 0; ring++) {
		int reach = half_cell * (1 + ring);
		int stride = 1 + ring;
		for (int y = -reach; y < reach; y += stride) {
			for (int x = -reach; x < reach; x += stride) {
				ivec2 at = middle + ivec2(x, y);
				if (count >= MAX_SAMPLES || !is_covered(at)) {
					continue;
				}
				float d = depth_at(at);
				int i = count;
				while (i > 0 && found[i - 1] > d) {
					found[i] = found[i - 1];
					i--;
				}
				found[i] = d;
				count++;
			}
		}
	}
	return count == 0 ? 1.0 : found[count / 2];
}

// Light from the normals minus occlusion (x) and texture relief (y), smoothed inside the part.
vec2 shade_and_relief(ivec2 middle, int part) {
	int reach = min(int(ceil(float(cell) * 0.5 + 2.5 * max(shade_sigma, relief_sigma))), MAX_REACH);
	float light = 0.0;
	float light_w = 0.0;
	float relief = 0.0;
	float relief_w = 0.0;
	float glowing = 0.0;
	float here = 0.0;
	float here_w = 0.0;
	for (int y = -reach; y < reach; y++) {
		float sy = box_weight(float(y) + 0.5, shade_sigma);
		float ry = box_weight(float(y) + 0.5, relief_sigma);
		for (int x = -reach; x < reach; x++) {
			ivec2 at = middle + ivec2(x, y);
			if (!is_covered(at)) {
				continue;
			}
			vec4 c = texelFetch(class_tex, at, 0);
			if (int(round(c.g * 255.0)) != part) {
				continue;
			}
			float w = sy * box_weight(float(x) + 0.5, shade_sigma);
			light += w * dot(normal_at(at), KEY_DIRECTION);
			light_w += w;
			glowing += flags_at(at) >= 2 ? w : 0.0;
			here += w * depth_at(at);
			here_w += w;
			w = ry * box_weight(float(x) + 0.5, relief_sigma);
			relief += w * clamp(c.b - 0.5, -0.15, 0.15);
			relief_w += w;
		}
	}
	if (light_w <= 0.0) {
		return vec2(0.0);
	}
	// Occlusion: how much deeper the pixel is than its wide surroundings.
	float sigma = float(frame_size) * 0.022;
	int wide = int(ceil(sigma * 2.5));
	float around = 0.0;
	float around_w = 0.0;
	for (int y = -wide; y <= wide; y++) {
		for (int x = -wide; x <= wide; x++) {
			ivec2 at = middle + ivec2(x, y) * cell;
			if (!is_covered(at)) {
				continue;
			}
			float w = bell(length(vec2(float(x), float(y))), sigma);
			around += w * depth_at(at);
			around_w += w;
		}
	}
	float deeper = around_w > 0.0 ? here / here_w - around / around_w : 0.0;
	float shade = light / light_w - occlusion * clamp(deeper / occlusion_depth, 0.0, 1.0);
	shade = mix(shade, max(shade, GLOW_SHADE), glowing / light_w);
	return vec2(shade, relief / max(relief_w, 1e-5));
}

// Texture lightness of the pixel minus that of its wide surroundings.
float texture_mark(ivec2 middle) {
	float fine = 0.0;
	float fine_w = 0.0;
	int reach = cell;
	float sigma = float(cell) * 0.35;
	for (int y = -reach; y < reach; y++) {
		for (int x = -reach; x < reach; x++) {
			ivec2 at = middle + ivec2(x, y);
			if (!is_covered(at)) {
				continue;
			}
			float w = box_weight(float(x) + 0.5, sigma) * box_weight(float(y) + 0.5, sigma);
			fine += w * lightness(texelFetch(class_tex, at, 0));
			fine_w += w;
		}
	}
	float wide = 0.0;
	float wide_w = 0.0;
	for (int y = -11; y <= 11; y++) {
		for (int x = -11; x <= 11; x++) {
			ivec2 at = middle + ivec2(x, y) * (cell / 2);
			if (!is_covered(at)) {
				continue;
			}
			float w = bell(length(vec2(float(x), float(y))) * 0.5, 2.2);
			wide += w * lightness(texelFetch(class_tex, at, 0));
			wide_w += w;
		}
	}
	return fine_w > 0.0 && wide_w > 0.0 ? fine / fine_w - wide / wide_w : 0.0;
}

// Mean normal around a point on the border of the pixel.
vec2 edge_normal(ivec2 middle) {
	vec2 sum = vec2(0.0);
	float total = 0.0;
	float sigma = float(cell) * 0.65;
	int reach = cell + cell / 2;
	for (int y = -reach; y < reach; y++) {
		for (int x = -reach; x < reach; x++) {
			ivec2 at = middle + ivec2(x, y);
			if (!is_covered(at)) {
				continue;
			}
			float w = bell(length(vec2(float(x), float(y)) + 0.5), sigma);
			sum += w * normal_at(at).xy;
			total += w;
		}
	}
	return sum / max(total, 1e-5);
}

// How much the normals turn towards each other across the pixel (concave crease).
float fold(ivec2 middle) {
	int near = cell / 2;
	int far = cell + cell / 2;
	ivec2 right = ivec2(1, 0);
	ivec2 down = ivec2(0, 1);
	if (!is_covered(middle + right * far) || !is_covered(middle - right * far) || !is_covered(middle + down * far) || !is_covered(middle - down * far)) {
		return 0.0; // too close to the silhouette
	}
	float across = edge_normal(middle - right * near).x - edge_normal(middle + right * near).x;
	float along = edge_normal(middle + down * near).y - edge_normal(middle - down * near).y;
	return across + along;
}

// Mean unlit color of the covered texels of the pixel.
vec3 mean_color(ivec2 middle) {
	vec3 sum = vec3(0.0);
	float total = 0.0;
	int half_cell = cell / 2;
	for (int y = -half_cell; y < half_cell; y++) {
		for (int x = -half_cell; x < half_cell; x++) {
			ivec2 at = middle + ivec2(x, y);
			if (is_covered(at)) {
				sum += texelFetch(color_tex, at, 0).rgb;
				total += 1.0;
			}
		}
	}
	return clamp((sum / max(total, 1.0) * 255.0 - 64.0) / LEVELS, 0.0, 1.0);
}

void fragment() {
	float column = UV.x * 5.0;
	int tile = int(column);
	ivec2 pixel = ivec2(vec2(fract(column), UV.y) * float(frame_size));
	vec3 voted = texelFetch(parts_tex, pixel, 0).rgb;
	vec3 result = vec3(0.0);
	if (voted.g > 0.2) { // below this no rule can make the pixel part of the figure
		int part = int(round(voted.r * 255.0));
		ivec2 middle = pixel * cell + cell / 2;
		if (tile == 0) {
			result = vec3(voted.r, best_zone(middle, part) / 255.0, voted.g);
		} else if (tile == 1) {
			result = vec3(two_bytes(median_depth(middle)), voted.b);
		} else if (tile == 2) {
			vec2 s = shade_and_relief(middle, part);
			result = vec3(two_bytes(s.x / SHADE_RANGE * 0.5 + 0.5), signed_byte(s.y, RELIEF_RANGE));
		} else if (tile == 3) {
			result = vec3(signed_byte(texture_mark(middle), MARK_RANGE), clamp(fold(middle) / FOLD_RANGE, 0.0, 1.0), gloss(middle));
		} else {
			result = mean_color(middle);
		}
	}
	if (tile == 3 && pixel == ivec2(0)) {
		result.b = SIGNATURE;
	}
	COLOR = vec4(result, 1.0);
}
