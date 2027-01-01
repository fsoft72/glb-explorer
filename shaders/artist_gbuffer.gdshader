shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
// Data buffers of the pixel artist. Three cameras draw the same scene in one frame; the
// visual layer of the camera chooses what is written: unlit color, normal, or depth + part.
// Data uses byte values 64..255 because lower ones are distorted by this renderer.

const uint LAYER_COLOR = 1u;
const uint LAYER_NORMAL = 2u;
const float LEVELS = 191.0;
const float GLOSSY_BELOW = 0.4;
const float GLOWING_FROM = 0.15;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D emission_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec4 albedo : source_color = vec4(1.0);
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 1.0;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform bool use_vertex_color = false;
uniform bool cutout = false;
uniform float cutoff = 0.5;
uniform float roughness = 1.0;
uniform sampler2D roughness_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec4 roughness_channel = vec4(0.0, 1.0, 0.0, 0.0);
uniform bool has_bone_parts = false; // part per vertex in CUSTOM0.x, with fingers in CUSTOM0.y
uniform bool split_fingers = false;
uniform float surface_part = 2.0;
uniform float depth_start = 0.0; // view distance stored as 0
uniform float depth_span = 10.0;

varying flat float part;
varying vec4 tint;

void vertex() {
	part = has_bone_parts ? (split_fingers ? CUSTOM0.y : CUSTOM0.x) : surface_part;
	tint = use_vertex_color ? COLOR : vec4(1.0);
	UV = UV * uv_scale + uv_offset;
}

void fragment() {
	vec4 color = albedo * texture(albedo_tex, UV) * tint;
	if (cutout && color.a < cutoff) {
		discard;
	}
	vec3 glow = emission * emission_energy * texture(emission_tex, UV).rgb;
	float rough = roughness * dot(texture(roughness_tex, UV), roughness_channel);
	if ((CAMERA_VISIBLE_LAYERS & LAYER_COLOR) != 0u) {
		vec3 unlit = clamp(color.rgb + glow, 0.0, 1.0);
		ALBEDO = (64.0 + unlit * LEVELS) / 255.0;
	} else if ((CAMERA_VISIBLE_LAYERS & LAYER_NORMAL) != 0u) {
		ALBEDO = normalize(NORMAL) * 0.375 + 0.625;
	} else {
		float d = clamp((-VERTEX.z - depth_start) / depth_span, 0.0, 0.9999) * LEVELS;
		// The lowest bits of the part byte: 1 = glossy, 2 = glowing.
		float flags = (rough < GLOSSY_BELOW ? 1.0 : 0.0) + (max(glow.r, max(glow.g, glow.b)) > GLOWING_FROM ? 2.0 : 0.0);
		ALBEDO = vec3(64.0 + floor(d), 64.0 + fract(d) * LEVELS, 64.0 + part * 8.0 + flags) / 255.0;
	}
}
