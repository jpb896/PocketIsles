// Sky dome with clouds (UV2.x = 1), sun/moon (2) and stars (3) as plain quads.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 sky_top : source_color = vec3(0.25, 0.55, 0.9);
uniform vec3 fog_color : source_color = vec3(0.62, 0.83, 0.95);
uniform vec3 cloud : source_color = vec3(1.0);
uniform vec3 orb : source_color = vec3(1.0, 0.95, 0.7);
uniform float stars = 0.0;

varying vec3 col;

void vertex() {
	float k = UV2.x;
	float up = normalize(VERTEX).y;
	vec3 base = mix(fog_color, sky_top, smoothstep(0.0, 0.6, up));
	col = base;
	if (k > 2.5) {
		VERTEX *= stars > 0.5 ? 1.0 : 0.0;
		col = vec3(0.9);
	} else if (k > 1.5) {
		col = orb;
	} else if (k > 0.5) {
		col = mix(base, cloud, 0.75);
	}
}

void fragment() {
	ALBEDO = col;
}
