shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;
// Line Play 2.0 leverage bar (#523): a billboard quad over an engaged pair. A dark rounded
// panel with a centre notch; `value` in [-1, 1] fills from the centre toward the leading end
// in that end's team colour. Each end carries a dim cap in its team's colour so you can tell
// whose end is whose at a glance. Uniforms are pushed only when they change (line_hud.gd).
uniform float value = 0.0;          // + fills toward the right end, - toward the left
uniform vec4 left_color : source_color = vec4(0.3, 0.8, 0.95, 1.0);
uniform vec4 right_color : source_color = vec4(0.95, 0.75, 0.15, 1.0);
uniform float aspect = 0.18;        // quad height / width

void vertex() {
	// Face the camera, stay upright on screen (same as kick_meter.gdshader).
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

float rounded_box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 uv = UV;
	// Panel: dark, pill-shaped, with a thin light rim.
	vec2 p = (uv - 0.5) * vec2(1.0, aspect);   // work in x-normalised units
	vec2 half_size = vec2(0.5, 0.5 * aspect) - 0.004;
	float d = rounded_box(p, half_size, half_size.y);
	float aa = fwidth(d) + 0.0005;
	float panel = 1.0 - smoothstep(-aa, aa, d);
	float rim = panel * smoothstep(-0.012 - aa, -0.012 + aa, d);
	vec3 col = mix(vec3(0.04, 0.05, 0.08), vec3(0.85, 0.9, 1.0), rim * 0.8);
	float alpha = panel * mix(0.72, 0.95, rim);
	// Track inside the rim.
	float inner = 1.0 - smoothstep(-aa, aa, d + 0.022);
	float x = uv.x - 0.5;   // -0.5 .. 0.5
	// End caps: a dim stripe of each team's colour.
	float cap = 0.06;
	float left_cap = inner * (1.0 - smoothstep(-0.5 + cap - 0.004, -0.5 + cap + 0.004, x));
	float right_cap = inner * smoothstep(0.5 - cap - 0.004, 0.5 - cap + 0.004, x);
	col = mix(col, left_color.rgb * 0.55, left_cap);
	col = mix(col, right_color.rgb * 0.55, right_cap);
	// Fill from the centre toward the leader.
	float v = clamp(value, -1.0, 1.0);
	float reach = abs(v) * 0.5;
	float fx = fwidth(uv.x) + 0.0005;
	float side = v >= 0.0 ? x : -x;
	float fill = inner * smoothstep(-fx, fx, side) * (1.0 - smoothstep(reach - fx, reach + fx, side));
	vec3 lead = v >= 0.0 ? right_color.rgb : left_color.rgb;
	// Brighter toward the tip, so the bar reads as pushing outward.
	float tip = clamp(side / max(reach, 0.001), 0.0, 1.0);
	col = mix(col, mix(lead * 0.8, min(lead * 1.25, vec3(1.0)), tip), fill);
	// Centre notch.
	float notch = inner * (1.0 - smoothstep(0.004, 0.004 + fx, abs(x)));
	col = mix(col, vec3(1.0), notch * 0.9);
	ALBEDO = col;
	ALPHA = alpha;
}
