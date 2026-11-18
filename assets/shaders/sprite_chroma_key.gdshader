shader_type canvas_item;

uniform vec4 key_color : source_color = vec4(1.0, 0.0, 1.0, 1.0); // Magenta puro (#FF00FF)
uniform float similarity : hint_range(0.0, 1.0) = 0.35;           // Aumentado para alcançar os magentas borrados
uniform float smoothness : hint_range(0.0, 0.5) = 0.02;           // Reduzido para deixar o corte bem firme/seco
uniform float border_erosion : hint_range(0.0, 1.0) = 0.0;        // Se necessário, ajusta para aparar a borda (0.1 a 0.25)

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	
	// Calcula a distância de cor
	float dist = distance(tex.rgb, key_color.rgb);
	
	// Mascara o chroma de forma mais agressiva e seca
	float alpha = smoothstep(similarity, similarity + smoothness, dist);
	
	// Se a cor estiver muito próxima do magenta, força transparência total (0) de vez
	if (dist < similarity) {
		discard;
	}
	
	// Filtra resíduos de magenta escuro/misto nas bordas
	if (tex.r > 0.6 && tex.g < 0.25 && tex.b > 0.6) {
		discard;
	}
	
	COLOR = vec4(tex.rgb, tex.a * alpha);
}