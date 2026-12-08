class_name HumanInput
extends PlayerInput

# Entrada de una persona: lee las acciones "p1_*" o "p2_*" del Mapa de entrada
# (mando, o teclado y mouse). Qué mando le toca a cada jugador lo decide el
# autoload Controls.

# Acciones de este jugador (con el prefijo) y su nombre sin prefijo
var _actions: Dictionary = {}
# Acciones de ejes (gatillos R2/L2, palancas) que están apretadas ahora
var _axis_down: Dictionary = {}


func _ready() -> void:
	var prefix := _prefix()
	for action in InputMap.get_actions():
		if String(action).begins_with(prefix):
			_actions[action] = String(action).substr(prefix.length())


func _unhandled_input(event: InputEvent) -> void:
	# Un eje manda muchos eventos mientras se aprieta: cuenta como un solo
	# toque hasta que se suelta (si no, R2 disparaba varias veces de un apretón)
	if event is InputEventJoypadMotion:
		for action in _actions:
			if not event.is_action(action):
				continue
			var down := event.is_action_pressed(action)
			if down and not _axis_down.get(action, false):
				pressed.emit(_actions[action])
			_axis_down[action] = down
		return
	if not event.is_pressed() or event.is_echo():
		return
	for action in _actions:
		if event.is_action_pressed(action):
			pressed.emit(_actions[action])


func get_axis(negative: String, positive: String) -> float:
	return Input.get_axis(_prefix() + negative, _prefix() + positive)


func get_vector(negative_x: String, positive_x: String, negative_y: String, positive_y: String) -> Vector2:
	var prefix := _prefix()
	return Input.get_vector(prefix + negative_x, prefix + positive_x, prefix + negative_y, prefix + positive_y)


func is_pressed(action: String) -> bool:
	return Input.is_action_pressed(_prefix() + action)


func _prefix() -> String:
	return "p%d_" % player_id
