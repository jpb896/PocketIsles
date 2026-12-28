// Opaque blocks and furniture. No lights, no shadows: shading and ambient
// occlusion are baked into vertex colours when a chunk is built.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform sampler2DArray tiles : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec3 day : source_color = vec3(1.0);
uniform vec3 fog_color : source_color = vec3(0.62, 0.83, 0.95);
uniform float fog_end = 110.0;

varying flat float layer;
varying vec3 light;
varying float fog;

void vertex() {
	layer = UV2.x;
	// UV2.y: 0..1 = light received from nearby lamps, 2 = the surface itself glows
	light = COLOR.rgb * (UV2.y > 1.5 ? vec3(1.15) : max(day, vec3(1.0, 0.78, 0.48) * UV2.y));
	fog = smoothstep(0.55, 0.97, length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) / fog_end);
}

void fragment() {
	ALBEDO = mix(texture(tiles, vec3(UV, layer)).rgb * light, fog_color, fog);
}
