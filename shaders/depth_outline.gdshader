shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never;
// Full-screen post-process: draws a 1 px line on the FAR side of every depth step
// (arm in front of torso, figure in front of background). Smooth slopes are
// ignored because the opposite neighbour must be at about the same depth.

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 line_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float threshold = 0.02;
uniform bool compat_depth = false; // Compatibility renderer: NDC z = depth * 2 - 1

// View-space distance (positive) of the pixel at uv.
float view_depth(vec2 uv, mat4 inv_projection) {
	float d = texture(depth_tex, uv).r;
	float z = compat_depth ? d * 2.0 - 1.0 : d;
	vec4 v = inv_projection * vec4(uv * 2.0 - 1.0, z, 1.0);
	return -v.z / (abs(v.w) < 1e-6 ? 1e-6 : v.w);
}

// True when `near_side` is nearer than c by more than t while `other` is not.
bool step_edge(float c, float near_side, float other, float t) {
	return (c - near_side) > t && abs(other - c) < t * 0.5;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float c = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	float l = view_depth(SCREEN_UV - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float r = view_depth(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float u = view_depth(SCREEN_UV - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float d = view_depth(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	float t = threshold * c;
	bool edge = step_edge(c, l, r, t) || step_edge(c, r, l, t) || step_edge(c, u, d, t) || step_edge(c, d, u, t);
	if (!edge) {
		discard;
	}
	ALBEDO = line_color.rgb;
}
