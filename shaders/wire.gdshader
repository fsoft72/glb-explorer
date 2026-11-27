shader_type spatial;
render_mode cull_disabled;
// Solid / wireframe / solid+wire shader. Needs de-indexed meshes: the
// barycentric coordinate is derived from VERTEX_ID % 3.

uniform bool show_solid = true;
uniform bool show_wire = false;
uniform vec4 solid_color : source_color = vec4(0.62, 0.62, 0.64, 1.0);
uniform vec4 wire_color : source_color = vec4(0.05, 0.05, 0.07, 1.0);
uniform float line_width = 1.2;

varying vec3 bary;

void vertex() {
	int corner = VERTEX_ID % 3;
	bary = vec3(float(corner == 0), float(corner == 1), float(corner == 2));
}

void fragment() {
	vec3 d = fwidth(bary) * line_width;
	vec3 a = smoothstep(vec3(0.0), d, bary);
	float edge = show_wire ? 1.0 - min(min(a.x, a.y), a.z) : 0.0;
	if (!show_solid && edge < 0.05) {
		discard;
	}
	// Wire-only mode draws light lines (readable on the dark background).
	vec3 line = show_solid ? wire_color.rgb : vec3(0.85, 0.9, 1.0);
	vec3 base = show_solid ? solid_color.rgb : line;
	ALBEDO = mix(base, line, edge);
	EMISSION = show_solid ? vec3(0.0) : line * edge;
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
}
