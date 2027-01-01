shader_type canvas_item;
render_mode unshaded, blend_disabled;
// One output pixel per frame pixel: the part that covers it most (R), the smoothed coverage (G),
// the share covered by hands and arms (B).

const int MAX_REACH = 24;
const int MAX_PARTS = 24;

uniform sampler2D class_tex : filter_nearest, repeat_disable;
uniform int frame_size = 64;
uniform int cell = 8; // texels per pixel side
uniform float vote_sigma = 2.0; // texels
uniform float cover_sigma = 2.0;
uniform bool humanoid = false;
uniform bool split_fingers = false; // keeps the gaps between fingers open

// Share of a pixel-wide box, blurred by sigma, at a distance from its center.
float box_weight(float distance_to_center, float sigma) {
	float half_cell = float(cell) * 0.5;
	float scale = 1.7 / max(sigma, 0.01); // logistic curve close to the error function
	return 1.0 / (1.0 + exp(-scale * (distance_to_center + half_cell))) - 1.0 / (1.0 + exp(-scale * (distance_to_center - half_cell)));
}

void fragment() {
	ivec2 pixel = ivec2(UV * float(frame_size));
	vec2 center = (vec2(pixel) + 0.5) * float(cell);
	int reach = min(int(ceil(float(cell) * 0.5 + 2.5 * max(vote_sigma, cover_sigma))), MAX_REACH);
	float vote_w[2 * MAX_REACH];
	float cover_w[2 * MAX_REACH];
	for (int i = 0; i < 2 * reach; i++) {
		float d = float(i - reach) + 0.5;
		vote_w[i] = box_weight(d, vote_sigma);
		cover_w[i] = box_weight(d, cover_sigma);
	}
	float votes[MAX_PARTS];
	for (int i = 0; i < MAX_PARTS; i++) {
		votes[i] = 0.0;
	}
	float covered = 0.0;
	float total = 0.0;
	float thin = 0.0;
	float hand = 0.0; // smoothed share of hands
	float inside_count = 0.0;
	int limit = frame_size * cell;
	for (int y = 0; y < 2 * reach; y++) {
		for (int x = 0; x < 2 * reach; x++) {
			ivec2 at = ivec2(center) + ivec2(x, y) - reach;
			float w = cover_w[x] * cover_w[y];
			total += w;
			if (at.x < 0 || at.y < 0 || at.x >= limit || at.y >= limit) {
				continue;
			}
			vec4 c = texelFetch(class_tex, at, 0);
			if (c.a < 0.5) {
				continue;
			}
			covered += w;
			int part = clamp(int(round(c.g * 255.0)), 0, MAX_PARTS - 1);
			votes[part] += vote_w[x] * vote_w[y];
			bool is_finger = part >= 12 && part <= 21;
			if (is_finger || part == 3 || part == 4) {
				hand += w;
			}
			ivec2 inside = abs(at * 2 + 1 - ivec2(center) * 2);
			if (inside.x < cell && inside.y < cell) {
				inside_count += 1.0;
				if (humanoid && (is_finger || (part >= 3 && part <= 6))) {
					thin += 1.0;
				}
			}
		}
	}
	int best = 0;
	for (int i = 1; i < MAX_PARTS; i++) {
		if (votes[i] > votes[best]) {
			best = i;
		}
	}
	float coverage = covered / total;
	if (humanoid && split_fingers && hand / total > 0.15) {
		coverage = inside_count / float(cell * cell);
	}
	COLOR = vec4(float(best) / 255.0, coverage, thin / float(cell * cell), 1.0);
}
