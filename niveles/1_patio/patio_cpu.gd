class_name PatioCpu
extends CpuBrain

# La computadora en el patio. Como una persona, la mayor parte del tiempo corta
# pasto: agarra su cortadora y va hacia donde hay más pasto crecido. Cuando le
# cae cerca algo para molestar al rival, a veces suelta la cortadora y lo
# agarra (más seguido cuanto más "agresiva" es la dificultad):
#   - Piedra: se acerca al rival, apunta con la palanca derecha (calculando
#     dónde va a estar, con algo de error) y la tira.
#   - Bota: lo persigue corriendo (con la bota va el doble de rápido) y lo patea.
#   - Pozo: mueve la marca con la palanca derecha hasta donde va a pasar el
#     rival y lo coloca.
# Esquiva los pozos que hay en el piso. Si le rompen la cortadora, la sostiene
# quieta hasta que se arregla.

enum Plan { MOW, GET_MOWER, GET_ITEM, THROW_ROCK, KICK, PLACE_PIT, REPAIR }

## Jugador que maneja (lo pone el nivel).
var player: Player
## Dónde se puede cortar (el pasto) y dónde aparecen los items.
var grass: GrassGrid
var spawner: ItemSpawner

var _plan: Plan = Plan.GET_MOWER
var _think_timer: float = 0.0
var _clock: float = 0.0
# Cortando: hacia dónde va y hasta cuándo sigue con ese punto
var _mow_target: Vector3
var _mow_until: float = 0.0
# Item que va a buscar y desde cuándo
var _item: Node3D
var _item_since: float = 0.0
# Items que ya decidió no ir a buscar (para no volver a tirar la moneda)
var _declined: Dictionary = {}
# Desde cuándo tiene en la mano lo que tiene (piedra, bota, pozo)
var _holding_since: float = -1.0
# Hasta cuándo no busca items (después de usar uno)
var _next_item_time: float = 0.0
# Apuntando la piedra: cuándo la va a tirar
var _throw_at: float = -1.0
var _aim_error: float = 0.0

# Medio ancho del jugador (el cilindro mide 1 de radio, con la escala)
const AGENT_RADIUS := 1.0
# A qué distancia se fija en un item para ir a buscarlo
const ITEM_RANGE_WITH_MOWER := 6.0
const ITEM_RANGE_FREE := 10.0
const ROCK_SPEED := 14.0


func _physics_process(delta: float) -> void:
	if player == null or grass == null or spawner == null:
		return
	if _clock == 0.0:
		_bake()
	_clock += delta
	if not player.controls_enabled or player.is_disabled():
		input.release_all()
		stop_walking()
		_throw_at = -1.0
		return
	_think_timer -= delta
	if _think_timer <= 0.0:
		_think_timer = 0.3
		_think()
	match _plan:
		Plan.MOW:
			_mow(delta)
		Plan.GET_MOWER:
			_get_mower(delta)
		Plan.GET_ITEM:
			_get_item(delta)
		Plan.THROW_ROCK:
			_throw_rock(delta)
		Plan.KICK:
			_kick(delta)
		Plan.PLACE_PIT:
			_place_pit(delta)
		Plan.REPAIR:
			_move(Vector3.ZERO)


# Malla de navegación del patio: sin las cortadoras (se mueven) y con un
# piso donde está el pasto (los jugadores caminan sin piso con colisión)
func _bake() -> void:
	var skip: Array[CollisionObject3D] = []
	for node in get_tree().get_nodes_in_group("player"):
		if node is Player and node.mower:
			skip.append(node.mower)
	CpuBrain.bake_navigation(player.get_parent(), AGENT_RADIUS, skip, grass.get_field_rect().grow(1.0))


# --- Decidir ------------------------------------------------------------------

func _think() -> void:
	var holding := player.held_rock != null or player.held_boot != null or player.held_pit != null
	if holding and _holding_since < 0.0:
		_holding_since = _clock
	elif not holding and _holding_since >= 0.0:
		# Lo acaba de usar: un rato sin buscar otro (menos cuanto más agresiva)
		_holding_since = -1.0
		_next_item_time = _clock + lerpf(14.0, 5.0, difficulty.aggression)
	if player.held_rock:
		_set_plan(Plan.THROW_ROCK)
	elif player.held_boot:
		_set_plan(Plan.KICK)
	elif player.held_pit:
		_set_plan(Plan.PLACE_PIT)
	elif player.has_mower:
		if player.mower.is_broken:
			_set_plan(Plan.REPAIR)
		elif _want_item(ITEM_RANGE_WITH_MOWER):
			# Suelta la cortadora para ir a buscarlo
			input.tap("grab")
			_set_plan(Plan.GET_ITEM)
		else:
			_set_plan(Plan.MOW)
	elif _plan == Plan.GET_ITEM and _item_still_good():
		pass
	elif _want_item(ITEM_RANGE_FREE):
		_set_plan(Plan.GET_ITEM)
	else:
		_set_plan(Plan.GET_MOWER)


func _set_plan(plan: Plan) -> void:
	if plan == _plan:
		return
	_plan = plan
	stop_walking()
	input.set_stick(Vector2.ZERO, "aim_")
	_throw_at = -1.0
	_mow_until = 0.0


# Un item cerca que valga la pena ir a buscar (cada item se decide una sola vez)
func _want_item(item_range: float) -> bool:
	var rival := _rival()
	if rival == null or _clock < _next_item_time:
		return false
	for item in _items():
		if _declined.has(item):
			continue
		if CpuBrain.flat_distance(item.global_position, player.global_position) > item_range:
			continue
		# Una piedra o un pozo sirven más si el rival está cortando
		var want := difficulty.aggression * (0.6 if rival.has_mower else 0.3)
		if not chance(want):
			_declined[item] = true
			continue
		_item = item
		_item_since = _clock
		return true
	return false


func _item_still_good() -> bool:
	if _item == null or not is_instance_valid(_item) or _clock - _item_since > 6.0:
		return false
	if _item is Pit:
		return (_item as Pit).state == Pit.State.LANDED
	return _item.get("is_available") == true


# Piedras, botas y pozos que están en el piso para agarrar
func _items() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for group in ["rock", "boot"]:
		for node in get_tree().get_nodes_in_group(group):
			if node.is_available:
				result.append(node)
	for pit in _pits():
		if pit.state == Pit.State.LANDED:
			result.append(pit)
	return result


# Pozos del piso (los que alguien tiene en la mano no son hijos del spawner)
func _pits() -> Array[Pit]:
	var result: Array[Pit] = []
	for node in spawner.get_children():
		if node is Pit:
			result.append(node)
	return result


# --- Hacer --------------------------------------------------------------------

func _mow(delta: float) -> void:
	var mower_position := player.mower.global_position
	if _clock >= _mow_until or CpuBrain.flat_distance(mower_position, _mow_target) < 1.0:
		_mow_target = _choose_mow_target()
		_mow_until = _clock + 3.0
		walk_to(player.global_position, _mow_target)
	_move(steer(player.global_position, player.get_facing_direction(), delta, 1.0))


# El lugar con más pasto crecido, sin ir muy lejos (con más precisión mira más lugares)
func _choose_mow_target() -> Vector3:
	var field := grass.get_field_rect().grow(-1.5)
	var samples := roundi(lerpf(3.0, 12.0, difficulty.precision))
	var best := player.global_position
	var best_score := -INF
	for i in samples:
		var point := Vector3(rng.randf_range(field.position.x, field.end.x), 0.0, rng.randf_range(field.position.y, field.end.y))
		var score := grass.count_grown(point, 1.5) - CpuBrain.flat_distance(point, player.global_position) * 0.6
		if score > best_score:
			best_score = score
			best = point
	return best


func _get_mower(delta: float) -> void:
	var mower := player.mower
	if mower == null:
		return
	var distance := CpuBrain.flat_distance(player.global_position, mower.global_position)
	if distance < player.mower_pickup_distance * 0.8:
		_move(Vector3.ZERO)
		if not is_waiting(delta):
			input.tap("grab")
			wait(reaction())
		return
	if not has_route() or _clock >= _mow_until:
		_mow_until = _clock + 1.0
		walk_to(player.global_position, mower.global_position)
	_move(steer(player.global_position, player.get_facing_direction(), delta, 0.5))


func _get_item(delta: float) -> void:
	if not _item_still_good():
		_set_plan(Plan.GET_MOWER)
		return
	var distance := CpuBrain.flat_distance(player.global_position, _item.global_position)
	# El pozo se agarra pasando por encima; la piedra y la bota, con ✕
	if not _item is Pit and distance < player.rock_pickup_distance * 0.8:
		_move(Vector3.ZERO)
		if not is_waiting(delta):
			input.tap("grab")
			wait(reaction())
		return
	if not has_route():
		walk_to(player.global_position, _item.global_position)
	_move(steer(player.global_position, player.get_facing_direction(), delta, 0.0), distance > 4.0)


func _throw_rock(delta: float) -> void:
	var rival := _rival()
	if rival == null:
		return
	var distance := CpuBrain.flat_distance(player.global_position, rival.global_position)
	if distance > 12.0 or rival.is_invincible():
		# Lejos: se acerca
		_throw_at = -1.0
		input.set_stick(Vector2.ZERO, "aim_")
		if not has_route() or _clock >= _mow_until:
			_mow_until = _clock + 0.8
			walk_to(player.global_position, rival.global_position)
		_move(steer(player.global_position, player.get_facing_direction(), delta, 4.0), true)
		return
	# Cerca: se para, apunta adonde va a estar y tira
	_move(Vector3.ZERO)
	var lead := rival.velocity * (distance / ROCK_SPEED)
	var aim := CpuBrain.flat_to(player.global_position, rival.global_position + lead).normalized()
	if _throw_at < 0.0:
		_throw_at = _clock + reaction() + 0.15
		_aim_error = rng.randfn(0.0, (1.0 - difficulty.precision) * 0.35)
	aim = aim.rotated(Vector3.UP, _aim_error)
	input.set_stick(Vector2(aim.x, aim.z), "aim_")
	if _clock >= _throw_at:
		input.tap("throw")
		_throw_at = -1.0
		input.set_stick(Vector2.ZERO, "aim_")


func _kick(delta: float) -> void:
	var rival := _rival()
	if rival == null:
		return
	var distance := CpuBrain.flat_distance(player.global_position, rival.global_position)
	# (los dos miden 2 de ancho: más cerca que eso no se puede estar)
	if distance < player.kick_range - 0.1 and not rival.is_invincible() and not rival.is_disabled():
		if not is_waiting(delta):
			input.tap("throw")
			wait(reaction())
	if not has_route() or _clock >= _mow_until:
		_mow_until = _clock + 0.5
		walk_to(player.global_position, rival.global_position)
	_move(steer(player.global_position, player.get_facing_direction(), delta, 0.5), true)


func _place_pit(_delta: float) -> void:
	_move(Vector3.ZERO)
	var rival := _rival()
	if rival == null or player.reticle == null:
		return
	# Adonde va a estar el rival en un ratito (si corta pasto, va despacio)
	var target := rival.global_position + rival.velocity * 1.2
	var to_target := CpuBrain.flat_to(player.reticle.global_position, target)
	var distance := to_target.length()
	var close_enough := lerpf(2.0, 0.6, difficulty.precision)
	var too_close_to_me := CpuBrain.flat_distance(target, player.global_position) < 3.5
	if (distance < close_enough and not too_close_to_me) or _clock - _holding_since > 8.0:
		input.set_stick(Vector2.ZERO, "aim_")
		input.tap("throw")
		return
	var strength := clampf(distance / 3.0, 0.3, 1.0)
	input.set_stick(Vector2(to_target.x, to_target.z).normalized() * strength, "aim_")


# Mueve la palanca izquierda hacia "direction" (el patio se ve desde arriba:
# la palanca va derecho en el mundo), esquivando los pozos colocados
func _move(direction: Vector3, run: bool = false) -> void:
	if direction != Vector3.ZERO:
		for pit in _pits():
			if pit.state != Pit.State.PLACED and pit.state != Pit.State.TRIGGERED:
				continue
			var away := CpuBrain.flat_to(pit.global_position, player.global_position)
			var gap := away.length()
			if gap < pit.fall_radius + 2.5:
				direction += away.normalized() * (pit.fall_radius + 2.5 - gap)
		direction = direction.normalized()
	input.set_stick(Vector2(direction.x, direction.z) * difficulty.speed)
	input.hold("run", run and not player.has_mower)


func _rival() -> Player:
	for node in get_tree().get_nodes_in_group("player"):
		if node != player and node is Player:
			return node
	return null
