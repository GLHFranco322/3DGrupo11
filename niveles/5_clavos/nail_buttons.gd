class_name NailButtons
extends RefCounted

# Los botones del nivel de los clavos: con qué acción se aprietan, qué ícono
# llevan encima y de qué color es su aro. El número de cada uno es el que se
# usa en las rondas (NailRound.buttons) y en los clavos.

enum Id { CROSS, CIRCLE, SQUARE, TRIANGLE, R1, L1 }

const COUNT := 6
# Acción de cada botón, sin el "p1_" / "p2_" (ver Mapa de entrada del proyecto)
const ACTIONS := ["btn_cross", "btn_circle", "btn_square", "btn_triangle", "btn_r1", "btn_l1"]
# Clave del ícono en Botones.ICONOS (y marca para TextoConBotones)
const ICON_KEYS := ["X", "O", "CUADRADO", "TRIANGULO", "R1", "L1"]
# Colores de los símbolos del mando de PlayStation
const COLORS := [
	Color(0.36, 0.55, 1.0),
	Color(1.0, 0.3, 0.3),
	Color(1.0, 0.45, 0.8),
	Color(0.2, 0.85, 0.5),
	Color(0.9, 0.9, 0.92),
	Color(0.9, 0.9, 0.92),
]


## Acción del mapa de entrada del botón "button" para el jugador "player_id".
static func action(player_id: int, button: int) -> String:
	return "p%d_%s" % [player_id, ACTIONS[button]]


static func icon(button: int) -> Texture2D:
	return Botones.ICONOS.get(ICON_KEYS[button])


static func color(button: int) -> Color:
	return COLORS[button]


## Marca para TextoConBotones (ej: "{TRIANGULO}").
static func mark(button: int) -> String:
	return "{%s}" % ICON_KEYS[button]


## Botones prendidos en una máscara de bits (bit 0 = ✕, 1 = ○...).
static func from_mask(mask: int) -> Array[int]:
	var result: Array[int] = []
	for i in COUNT:
		if mask & (1 << i):
			result.append(i)
	return result


## Las marcas de todos los botones de la máscara, separadas por espacios, en
## el orden de "order" (ej: el de las columnas; vacío = por número).
static func marks(mask: int, order: Array[int] = []) -> String:
	var parts: PackedStringArray = []
	var buttons := order if not order.is_empty() else from_mask(mask)
	for button in buttons:
		if mask & (1 << button):
			parts.append(mark(button))
	return " ".join(parts)
