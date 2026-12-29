// Water, glass and the placement preview.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, blend_mix, depth_draw_never;

uniform sampler2DArray tiles : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec3 day : source_color = vec3(1.0);
uniform vec3 fog_color : source_color = vec3(0.62, 0.83, 0.95);
uniform float fog_end = 110.0;
uniform float water_layer = -1.0;
uniform bool fancy = false; // moving glints on water, with Detailed textures
uniform vec4 ghost = vec4(1.0, 1.0, 1.0, 0.0); // rgb tint, a > 0 overrides alpha

varying flat float layer;
varying vec3 light;
varying float fog;
varying vec3 world_pos;

void vertex() {
	layer = UV2.x;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	light = COLOR.rgb * (UV2.y > 1.5 ? vec3(1.15) : max(day, vec3(1.0, 0.78, 0.48) * UV2.y));
	fog = smoothstep(0.55, 0.97, length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) / fog_end);
	if (abs(layer - water_layer) < 0.5) {
		UV += vec2(TIME * 0.04, TIME * 0.025);
	}
}

void fragment() {
	vec4 t = texture(tiles, vec3(UV, layer));
	if (fancy && abs(layer - water_layer) < 0.5) {
		float a = sin(world_pos.x * 1.7 + TIME * 1.3) + sin(world_pos.z * 2.1 - TIME * 1.1);
		float b = sin((world_pos.x + world_pos.z) * 1.1 + TIME * 0.7);
		t.rgb += vec3(0.16, 0.2, 0.22) * smoothstep(1.3, 2.7, a + b) + vec3(0.025) * a;
	}
	ALBEDO = mix(t.rgb * light * ghost.rgb, fog_color, fog);
	ALPHA = ghost.a > 0.0 ? ghost.a : mix(t.a, 1.0, fog);
}
