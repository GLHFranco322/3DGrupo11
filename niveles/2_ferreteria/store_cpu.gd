class_name StoreCpu
extends CpuBrain

# La computadora en la ferretería. Igual que una persona, busca las
# herramientas de su lista y las lleva al tablero:
#   - Elige la herramienta de su lista que le queda más cerca caminando (sabe
#     dónde están; para compensar, a veces se distrae y da una vuelta de más).
#   - Camina por donde se puede pasar (una malla de navegación que se arma al
#     empezar con las paredes y los muebles), gira su cámara hacia donde va y
#     corre.
#   - Si queda trabada contra algo, se corre para un costado y recalcula; si
#     igual no llega a algo, lo deja por un rato y busca otra cosa.
#   - Le pega una piña al rival si lo tiene adelante (más seguro si él lleva
#     una herramienta), agarra las bananas y el hielo que le quedan cerca y
#     los deja cuando el rival viene detrás.

## Jugador que maneja, el laberinto y el tablero (los pone el nivel).
var player: StorePlayer
var maze: MazeBuilder
var board: ToolBoard

var _target_item: Collectible
var _think_timer: float = 0.0
# Desvío: celda a la que va antes de seguir (se distrajo)
var _detour_left: float = 0.0
var _detour_cell: Vector2i
var _punch_wait: float = 0.0
var _trap_time: float = 0.0
# Cosas que dejó de lado un rato (herramientas que agarró sin querer, o a las
# que no llegaba): cosa -> hasta cuándo (reloj de la CPU)
var _ignored: Dictionary = {}
# Lo que está persiguiendo (herramienta o trampa) y desde cuándo
var _chasing: Node
var _chasing_since: float = 0.0
# Segundos de juego desde que empezó
var _clock: float = 0.0

# Medio ancho con el que camina (la cápsula del jugador mide 0.4 de radio)
const AGENT_RADIUS := 0.5


func _physics_process(delta: float) -> void:
	if player == null or maze == null or board == null:
		return
	if _clock == 0.0:
		# Primer cuadro: el laberinto ya está armado
		CpuBrain.bake_navigation(player.get_parent(), AGENT_RADIUS)
	_clock += delta
	_punch_wait = maxf(_punch_wait - delta, 0.0)
	_detour_left = maxf(_detour_left - delta, 0.0)
	if player.is_disabled():
		input.set_stick(Vector2.ZERO)
		stop_walking()
		return
	_think_timer -= delta
	if _think_timer <= 0.0 or not has_route():
		_think_timer = 0.5
		_think()
	_follow_path(delta)
	_interact()
	_fight(delta)


# --- Decidir ------------------------------------------------------------------

func _think() -> void:
	for thing in _ignored.keys():
		if not is_instance_valid(thing) or _clock > _ignored[thing]:
			_ignored.erase(thing)
	var carried := player.carried
	if carried and not player.needs(carried.data):
		# La agarró sin querer: la suelta (lejos del tablero: ahí ✕ no la
		# suelta) y no la vuelve a agarrar por un rato
		if board.is_in_range(player):
			_set_goal(maze.get_cell_center(maze.get_entrance_cells()[0]))
			return
		_ignored[carried] = _clock + 8.0
		input.tap("grab")
		return
	if carried:
		_target_item = null
		_set_goal(_delivery_point())
		return
	# Se distrae: da una vuelta por otra parte antes de seguir
	if _detour_left > 0.0:
		_set_goal(maze.get_cell_center(_detour_cell))
		return
	var trap := _nearby_trap_pickup()
	if trap and not _give_up_if_slow(trap, 5.0):
		_set_goal(trap.global_position)
		return
	var previous := _target_item
	_target_item = _choose_item()
	if _target_item == null:
		# No queda ninguna libre (las tiene el rival o están volando): espera cerca del tablero
		_set_goal(_delivery_point())
		return
	if _give_up_if_slow(_target_item, 30.0):
		_target_item = null
		return
	# Al elegir una nueva, a veces se distrae (más cuanto peor juega)
	if _target_item != previous and chance(difficulty.mistake_chance * 3.0):
		var cells := maze.get_free_cells()
		_detour_cell = cells[rng.randi_range(0, cells.size() - 1)]
		_detour_left = rng.randf_range(3.0, 7.0) * (1.0 - difficulty.precision) * 2.0
	_set_goal(_target_item.global_position)


# Si hace más de "seconds" que va hacia "thing" y no la alcanza (algo tapa el
# paso), la deja de lado un rato y devuelve true
func _give_up_if_slow(thing: Node, seconds: float) -> bool:
	if thing != _chasing:
		_chasing = thing
		_chasing_since = _clock
		return false
	if _clock - _chasing_since < seconds:
		return false
	_ignored[thing] = _clock + 15.0
	_chasing = null
	return true


# La herramienta de su lista que le queda más cerca caminando
func _choose_item() -> Collectible:
	var from := player.global_position
	var best: Collectible = null
	var best_length := INF
	for node in get_tree().get_nodes_in_group("collectible"):
		var item := node as Collectible
		if item == null or not item.is_available() or not item.is_inside_tree() or _ignored.has(item):
			continue
		if not player.needs(item.data):
			continue
		var path := find_path(from, item.global_position)
		# Sin camino (la malla todavía no está lista): en línea recta
		var length := CpuBrain.path_length(from, path) if not path.is_empty() \
				else CpuBrain.flat_distance(from, item.global_position) * 2.0
		if length < best_length:
			best = item
			best_length = length
	return best


# Banana o hielo tirado a pocos metros (si no tiene una trampa ya)
func _nearby_trap_pickup() -> Node3D:
	if player.has_trap or difficulty.aggression < 0.4:
		return null
	for node in get_tree().get_nodes_in_group("trap_pickup"):
		var pickup := node as Node3D
		if pickup and not _ignored.has(pickup) and CpuBrain.flat_distance(pickup.global_position, player.global_position) < 5.0:
			return pickup
	return null


# Frente al tablero, del lado del laberinto
func _delivery_point() -> Vector3:
	var spot := board.delivery_area.global_position
	return Vector3(spot.x, player.global_position.y, spot.z)


func _set_goal(point: Vector3) -> void:
	walk_to(player.global_position, point)


# --- Moverse ------------------------------------------------------------------

func _follow_path(delta: float) -> void:
	var direction := steer(player.global_position, player.get_facing(), delta)
	if direction == Vector3.ZERO:
		input.set_stick(Vector2.ZERO)
		input.hold("run", false)
		return
	# En fácil no corre nunca (y así le da tiempo a una persona que recién aprende el laberinto)
	var run := difficulty.speed >= 0.8 and route_length(player.global_position) > 6.0
	_walk(direction, run, delta)


# Camina hacia "direction" (mundo) y gira su cámara para ese lado
func _walk(direction: Vector3, run: bool, delta: float) -> void:
	var rig := player.camera_rig
	var yaw := rig.yaw if rig else 0.0
	if rig and direction.length() > 0.1:
		rig.yaw = lerp_angle(rig.yaw, atan2(-direction.x, -direction.z), minf(3.0 * delta, 1.0))
	input.set_stick(CpuBrain.world_to_stick(direction, yaw) * difficulty.speed)
	input.hold("run", run)


# --- Agarrar, entregar, pelear ------------------------------------------------

func _interact() -> void:
	if is_waiting(get_physics_process_delta_time()):
		return
	if player.carried:
		if board.is_in_range(player) and player.needs(player.carried.data):
			input.tap("grab")
			wait(reaction())
		return
	if _target_item and is_instance_valid(_target_item) and _target_item.is_available() \
			and player.global_position.distance_to(_target_item.global_position) < player.pickup_distance * 0.8:
		input.tap("grab")
		wait(reaction())


func _fight(delta: float) -> void:
	var rival := _rival()
	if rival == null:
		return
	var to_rival := CpuBrain.flat_to(player.global_position, rival.global_position)
	var distance := to_rival.length()
	# Piña: si lo tiene adelante y cerca (seguro si lleva una herramienta)
	if _punch_wait <= 0.0 and not rival.is_disabled() and distance < player.punch_range * 0.9 \
			and player.get_facing().dot(to_rival.normalized()) > 0.6:
		_punch_wait = 1.0
		if rival.carried or chance(difficulty.aggression * 0.7):
			input.tap("throw")
	# Trampa: la deja cuando el rival viene detrás, o si ya la tiene hace rato
	if player.has_trap:
		_trap_time += delta
		var behind := player.get_facing().dot(to_rival.normalized()) < -0.3
		if (behind and distance < 10.0 and chance(difficulty.aggression * 2.0 * delta)) or _trap_time > 25.0:
			input.tap("place")
			_trap_time = 0.0
	else:
		_trap_time = 0.0


func _rival() -> StorePlayer:
	for node in get_tree().get_nodes_in_group("player"):
		if node != player and node is StorePlayer:
			return node
	return null
