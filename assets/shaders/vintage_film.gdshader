shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform float sepia_strength : hint_range(0.0, 1.0) = 0.45;
uniform float grain_amount : hint_range(0.0, 0.2) = 0.045;
uniform float vignette_intensity : hint_range(0.0, 2.0) = 0.75;
uniform float flicker_strength : hint_range(0.0, 0.1) = 0.02;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 base_col = texture(screen_texture, SCREEN_UV);
	vec3 col = base_col.rgb;
	
	// 1. Conversão para Sépia Quente de 1930
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 sepia = vec3(luma * 1.08, luma * 0.92, luma * 0.72);
	col = mix(col, sepia, sepia_strength);
	
	// 2. Oscilação de Lâmpada de Projetor (Flicker)
	float flicker = sin(TIME * 18.0) * cos(TIME * 7.3) * flicker_strength;
	col += flicker;
	
	// 3. Granulação de Película (Film Grain)
	float noise = (hash(SCREEN_UV * vec2(480.0, 270.0) + TIME * 15.0) - 0.5) * grain_amount;
	col += noise;
	
	// 4. Riscos Verticais de Filme Antigo (Scratches)
	float scratch_time = floor(TIME * 9.0);
	float scratch_x = hash(vec2(scratch_time, 1.0));
	if (abs(SCREEN_UV.x - scratch_x) < 0.0012 && hash(vec2(scratch_time, 2.0)) > 0.65) {
		col += vec3(0.18);
	}
	
	// 5. Vinheta Escura nas Bordas
	vec2 centered_uv = SCREEN_UV * (1.0 - SCREEN_UV.yx);
	float vig = centered_uv.x * centered_uv.y * 15.0;
	vig = clamp(pow(vig, vignette_intensity * 0.45), 0.0, 1.0);
	col *= mix(0.25, 1.0, vig);
	
	COLOR = vec4(col, 1.0);
}