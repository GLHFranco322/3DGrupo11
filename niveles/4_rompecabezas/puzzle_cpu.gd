class_name PuzzleCpu
extends CpuBrain

# La computadora en el nivel de los rompecabezas. Hace lo mismo que una
# persona: lleva el cursor hasta una pieza suelta (la más cercana), la agarra,
# la lleva hasta su lugar y la suelta. Entre una cosa y otra "piensa" un
# momento (tiempo de reacción). A veces se equivoca y la suelta lejos de su
# lugar, y tiene que volver a agarrarla.

enum Step { PICK, CARRY }

## Jugador que maneja (lo pone el nivel).
var player: PuzzlePlayer

var _step: Step = Step.PICK
var _target: PuzzlePiece
# Dónde la va a soltar (con un errorcito, o lejos si se equivoca)
var _drop_at: Vector3


func _process(delta: float) -> void:
	if player == null or player.board == null or not player.controls_enabled or player.board.is_done():
		input.set_stick(Vector2.ZERO)
		_target = null
		_step = Step.PICK
		return
	if player.held == null and _step == Step.CARRY:
		_step = Step.PICK
	match _step:
		Step.PICK:
			_pick(delta)
		Step.CARRY:
			_carry(delta)


func _pick(delta: float) -> void:
	if _target == null or not is_instance_valid(_target) or _target.placed:
		_target = player.board.nearest_loose_piece(player.get_cursor_position())
		if _target == null:
			input.set_stick(Vector2.ZERO)
			return
	var arrived := _move_cursor(_target.position, delta)
	if not arrived or is_waiting(delta):
		return
	# Justo encima: la agarra (si hay otra arriba, agarra esa, como una persona)
	input.tap("grab")
	if player.held:
		_target = player.held
		_step = Step.CARRY
		_drop_at = _choose_drop_spot(_target)
		wait(reaction())


func _carry(delta: float) -> void:
	var arrived := _move_cursor(_drop_at, delta)
	if not arrived or is_waiting(delta):
		return
	# Espera que la pieza alcance al cursor antes de soltarla
	if CpuBrain.flat_distance(player.held.position, _drop_at) > player.board.get_piece_size() * 0.1:
		return
	input.tap("grab")
	_target = null
	_step = Step.PICK
	wait(reaction())


# Su lugar, con un error chico según la precisión. Si se equivoca, un lugar
# cualquiera cerca (no encastra y la tiene que volver a agarrar).
func _choose_drop_spot(piece: PuzzlePiece) -> Vector3:
	var size := player.board.get_piece_size()
	if chance(difficulty.mistake_chance * 2.0):
		var away := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()
		return player.board.clamp_to_area(piece.target + away * size * rng.randf_range(0.8, 1.5))
	var error := (1.0 - difficulty.precision) * 0.3 * size
	return piece.target + Vector3(rng.randf_range(-error, error), 0.0, rng.randf_range(-error, error))


# Mueve el cursor hacia "point" (espacio del tablero), frenando al llegar.
# Devuelve true cuando ya está encima.
func _move_cursor(point: Vector3, _delta: float) -> bool:
	var offset := CpuBrain.flat_to(player.get_cursor_position(), point)
	var distance := offset.length()
	if distance < 0.01:
		input.set_stick(Vector2.ZERO)
		return true
	# A fondo de lejos y despacito al llegar, para no pasarse
	var strength := clampf(distance / 0.15, 0.2, 1.0) * difficulty.speed
	input.set_stick(Vector2(offset.x, offset.z).normalized() * strength)
	return false
