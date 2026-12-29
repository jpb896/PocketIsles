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
	// emotes (players only): z picks which, w is seconds since it started
	int emote = int(INSTANCE_CUSTOM.z + 0.5);
	float t = INSTANCE_CUSTOM.w;
	bool arm = UV.y != 0.0 && UV.x > 1.0;
	float height = VERTEX.y;
	if (emote == 1 && arm && UV.y > 0.0) {
		a = 2.9;
		VERTEX.x += sin(t * 10.0) * 0.4 * (UV.x - height);
	} else if (emote == 2 && arm) {
		a = 2.9;
	} else if (emote == 3 && arm) {
		a = 1.6 + sin(t * 7.0) * 1.3 * UV.y;
	}
	float c = cos(a);
	float s = sin(a);
	float y = VERTEX.y - UV.x;
	float z = VERTEX.z - UV2.x;
	VERTEX.y = UV.x + y * c - z * s;
	VERTEX.z = UV2.x + y * s + z * c;
	if (emote == 2) {
		VERTEX.y += abs(sin(t * 7.0)) * 0.25;
	} else if (emote == 3) {
		VERTEX.x += sin(t * 7.0) * 0.12 * height;
		VERTEX.y += abs(sin(t * 7.0)) * 0.1;
	} else if (emote == 4 && (height > 0.63 || arm)) {
		float lean = sin(clamp(t / 1.8, 0.0, 1.0) * PI) * 0.9;
		float up = VERTEX.y - 0.625;
		float fwd = VERTEX.z;
		VERTEX.y = 0.625 + up * cos(lean) - fwd * sin(lean);
		VERTEX.z = up * sin(lean) + fwd * cos(lean);
	}
	col = COLOR.rgb * day;
	fog = smoothstep(0.55, 0.97, length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) / fog_end);
}

void fragment() {
	ALBEDO = mix(col, fog_color, fog);
}
