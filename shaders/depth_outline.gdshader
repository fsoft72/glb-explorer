shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never;
// Full-screen post-process: draws a 1 px INNER line on the FAR side of every depth
// step between two surfaces (arm in front of torso). Background pixels are skipped:
// the outer ring is drawn on the CPU from the alpha channel, which also covers
// alpha-blended parts that write no depth. Smooth slopes are ignored because the
// opposite neighbour must be at about the same depth.

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 line_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float threshold = 0.02;
uniform float near_plane = 0.05; // set by FrameRenderer from the render camera
uniform float far_plane = 100.0;

// View-space distance of the pixel at uv. The depth texture is reversed-Z (far = 0,
// near = 1), measured on both the Compatibility and Forward+ renderers.
float view_depth(vec2 uv) {
	float d = texture(depth_tex, uv).r;
	return near_plane * far_plane / (d * (far_plane - near_plane) + near_plane);
}

// True when `near_side` is nearer than c by more than t while `other` is not.
bool step_edge(float c, float near_side, float other, float t) {
	return (c - near_side) > t && abs(other - c) < t * 0.5;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	if (texture(depth_tex, SCREEN_UV).r <= 1e-7) { // background (far plane)
		discard;
	}
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float c = view_depth(SCREEN_UV);
	float l = view_depth(SCREEN_UV - vec2(px.x, 0.0));
	float r = view_depth(SCREEN_UV + vec2(px.x, 0.0));
	float u = view_depth(SCREEN_UV - vec2(0.0, px.y));
	float d = view_depth(SCREEN_UV + vec2(0.0, px.y));
	float t = threshold * c;
	bool edge = step_edge(c, l, r, t) || step_edge(c, r, l, t) || step_edge(c, u, d, t) || step_edge(c, d, u, t);
	if (!edge) {
		discard;
	}
	ALBEDO = line_color.rgb;
}
