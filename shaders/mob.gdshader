// Animals and people. One draw call per species: the walk cycle runs here.
// UV = (pivot height, swing direction) for legs and arms, swing 0 = body.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

uniform vec3 day : source_color = vec3(1.0);
uniform vec3 fog_color : source_color = vec3(0.62, 0.83, 0.95);
uniform float fog_end = 110.0;

varying vec3 col;
varying float fog;

void vertex() {
	float a = sin(INSTANCE_CUSTOM.x) * INSTANCE_CUSTOM.y * UV.y;
	float c = cos(a);
	float s = sin(a);
	float y = VERTEX.y - UV.x;
	float z = VERTEX.z - UV2.x;
	VERTEX.y = UV.x + y * c - z * s;
	VERTEX.z = UV2.x + y * s + z * c;
	col = COLOR.rgb * day;
	fog = smoothstep(0.55, 0.97, length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) / fog_end);
}

void fragment() {
	ALBEDO = mix(col, fog_color, fog);
}
