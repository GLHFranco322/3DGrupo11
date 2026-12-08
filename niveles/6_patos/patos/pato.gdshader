shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

// Pato en 2D: siempre de frente a la cámara que lo mira (cada jugador lo ve de
// frente en su mitad de la pantalla) y dado vuelta según para dónde vuela
// visto desde ESA cámara. La hoja tiene "frames" cuadros en fila, con el pato
// mirando a la derecha.

uniform sampler2D sheet : source_color, filter_linear_mipmap, repeat_disable;
uniform int frames = 4;
uniform int frame = 0;
// Hacia dónde vuela (en el mundo)
uniform vec3 fly_direction = vec3(1.0, 0.0, 0.0);
// Giro en el plano de la pantalla (cuando cae dando vueltas)
uniform float spin = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
// Brillo según la hora (de noche se oscurece un poco, sin dejar de verse)
uniform float light = 1.0;

void vertex() {
	float c = cos(spin);
	float s = sin(spin);
	VERTEX.xy = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xy;
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(scale.x, 0.0, 0.0, 0.0), vec4(0.0, scale.y, 0.0, 0.0), vec4(0.0, 0.0, scale.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	vec3 view_direction = (VIEW_MATRIX * vec4(fly_direction, 0.0)).xyz;
	vec2 uv = UV;
	if (view_direction.x < 0.0) {
		uv.x = 1.0 - uv.x;
	}
	UV = vec2((float(frame) + uv.x) / float(frames), uv.y);
}

void fragment() {
	vec4 color = texture(sheet, UV) * tint;
	ALBEDO = color.rgb * light;
	ALPHA = color.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
