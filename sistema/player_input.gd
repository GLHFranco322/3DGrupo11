class_name PlayerInput
extends Node

# Lo que "aprieta" un jugador, venga de donde venga: el mando o el teclado
# (HumanInput) o la computadora (CpuInput). Más adelante, en el online, va a
# haber otra que traiga lo que apretó el otro jugador por la red.
#
# Los jugadores leen todo por acá (y no con Input directo), así no saben ni les
# importa quién los está manejando.
#
# Las acciones van sin el "p1_" / "p2_": "left", "grab", "btn_cross"...

## Se apretó una acción (un toque: como is_action_pressed de un evento).
signal pressed(action: String)

var player_id: int = 1


## Crea la entrada del jugador "id" (mando o computadora, según
## GameSettings.is_cpu) como hija de "owner" y la devuelve.
static func attach(owner: Node, id: int) -> PlayerInput:
	var input: PlayerInput = CpuInput.new() if GameSettings.is_cpu(id) else HumanInput.new()
	input.player_id = id
	input.name = "Input"
	owner.add_child(input)
	return input


## Lo maneja la computadora.
func is_cpu() -> bool:
	return false


## Eje entre dos acciones, de -1 a 1 (como Input.get_axis).
func get_axis(_negative: String, _positive: String) -> float:
	return 0.0


## Palanca entre cuatro acciones (como Input.get_vector).
func get_vector(negative_x: String, positive_x: String, negative_y: String, positive_y: String) -> Vector2:
	return Vector2(get_axis(negative_x, positive_x), get_axis(negative_y, positive_y)).limit_length(1.0)


## Si la acción está apretada ahora (como Input.is_action_pressed).
func is_pressed(_action: String) -> bool:
	return false
