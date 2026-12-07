class_name NailCpu
extends CpuBrain

# La computadora en el nivel de los clavos. Cuando ve caer un clavo decide en
# qué momento lo va a martillar: el momento justo más un error que depende de
# la precisión (con mucha precisión casi siempre es "¡Perfecto!"; con poca hay
# "¡Bien!" y alguno perdido). A veces se equivoca de botón y se le traba el
# martillo, como a una persona.

## Jugador que maneja (lo pone el nivel).
var player: NailPlayer

# Clavo -> momento (reloj del tablero) en que lo va a martillar
var _plan: Dictionary = {}


func _process(_delta: float) -> void:
	if player == null or player.board == null or not player.controls_enabled:
		return
	var board := player.board
	var pending := board.get_pending_nails()
	# Los que ya no están (martillados, doblados) se olvidan
	for nail in _plan.keys():
		if not is_instance_valid(nail) or not pending.has(nail):
			_plan.erase(nail)
	for nail in pending:
		if not _plan.has(nail):
			_plan[nail] = nail.land_time + rng.randfn(0.0, _timing_spread())
		if board.clock < _plan[nail] or player.is_jammed():
			continue
		_plan[nail] = INF
		input.tap(NailButtons.ACTIONS[_choose_button(nail.button)])


# Cuánto se desvía del momento justo (segundos): ~0.11 en Fácil,
# ~0.04 en Difícil. "¡Perfecto!" es a menos de 0.08 y "¡Bien!" a menos de 0.2.
func _timing_spread() -> float:
	return lerpf(0.2, 0.025, difficulty.precision)


# El botón del clavo, o (a veces) otro de los que están en juego
func _choose_button(right: int) -> int:
	if not chance(difficulty.mistake_chance):
		return right
	var others := NailButtons.from_mask(player.board.active_buttons)
	others.erase(right)
	return others[rng.randi_range(0, others.size() - 1)] if not others.is_empty() else right
