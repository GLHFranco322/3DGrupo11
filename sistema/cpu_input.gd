class_name CpuInput
extends PlayerInput

# Entrada que maneja la computadora. No decide nada: es un "mando de mentira"
# que mueve el cerebro del nivel (un CpuBrain). El jugador la lee igual que a
# un mando de verdad.

# Acción -> cuánto está apretada (0 a 1)
var _strength: Dictionary = {}


func is_cpu() -> bool:
	return true


func get_axis(negative: String, positive: String) -> float:
	return _strength.get(positive, 0.0) - _strength.get(negative, 0.0)


func is_pressed(action: String) -> bool:
	return _strength.get(action, 0.0) > 0.5


## Mueve una palanca: "" = la izquierda (left/right/up/down), "aim_" = la
## derecha. Como en el mando: x = derecha, y = abajo.
func set_stick(value: Vector2, prefix: String = "") -> void:
	value = value.limit_length(1.0)
	_strength[prefix + "left"] = maxf(-value.x, 0.0)
	_strength[prefix + "right"] = maxf(value.x, 0.0)
	_strength[prefix + "up"] = maxf(-value.y, 0.0)
	_strength[prefix + "down"] = maxf(value.y, 0.0)


## Mantiene apretado (o suelta) un botón.
func hold(action: String, on: bool = true) -> void:
	_strength[action] = 1.0 if on else 0.0


## Toca un botón (apretar y soltar).
func tap(action: String) -> void:
	pressed.emit(action)


## Suelta todo.
func release_all() -> void:
	_strength.clear()
