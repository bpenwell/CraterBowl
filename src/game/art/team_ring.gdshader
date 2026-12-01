shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// Team ground ring (#503): a thin solid outline under every athlete, drawn for all of them in
// one MultiMesh. The team color comes per instance (MultiMesh use_colors -> COLOR). Dimmer,
// smaller and without the dashes of the controlled-player ring (ring.gdshader), so "you" stands out.
uniform float strength = 0.6;
varying vec4 tint;
void vertex() {
	tint = COLOR;
}
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float d = length(p);
	float fw = fwidth(d) + 0.002;
	float ring = 1.0 - smoothstep(0.07 - fw, 0.07 + fw, abs(d - 0.8));
	float glow = exp(-pow((d - 0.8) * 7.0, 2.0)) * 0.25;
	ALBEDO = tint.rgb;
	ALPHA = clamp((ring + glow) * tint.a * strength, 0.0, 1.0);
}
