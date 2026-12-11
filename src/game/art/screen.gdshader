shader_type spatial;
render_mode unshaded;
// A shared scoreboard texture with the stadium's scanline and edge treatment.
uniform sampler2D board : source_color, filter_linear;

void fragment() {
	float scan = 0.9 + 0.1 * sin(UV.y * 400.0);
	vec2 e = min(UV, 1.0 - UV);
	float edge = 1.0 - smoothstep(0.0, 0.03, min(e.x, e.y * 2.4));
	vec3 col = texture(board, UV).rgb * scan + vec3(0.36, 0.88, 1.0) * edge * 1.6;
	ALBEDO = col;
}
