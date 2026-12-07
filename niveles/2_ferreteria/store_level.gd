extends Node3D

# Nivel 2, la ferretería: cada jugador tiene una lista de herramientas que
# tiene que encontrar en el laberinto y colgar en el tablero. Gana el primero
# que completa su lista; si se acaba el tiempo, el que entregó más.

@export_group("Partida")
## Herramientas en la lista de cada jugador.
@export_range(1, 12) var items_per_player: int = 5
## Herramientas extra que no están en ninguna lista (para confundir).
@export_range(0, 20) var decoy_items: int = 3
## Duración máxima de la partida.
@export_range(10.0, 900.0, 5.0, "suffix:s") var match_duration: float = 180.0
## Puntos por herramienta entregada.
@export_range(1, 1000) var points_per_item: int = 100
## Si es true, los dos jugadores reciben la misma lista.
@export var same_list_for_both: bool = false
## Semilla para las listas y dónde aparece cada herramienta. 0 = distinta cada partida.
@export var items_seed: int = 0
## Tiempo que se muestra el cartel final antes de los resultados.
@export_range(0.0, 10.0, 0.1, "suffix:s") var end_delay: float = 2.0
@export_file("*.tscn") var results_scene: String = "res://menus/results.tscn"

@export_group("Herramientas")
## Herramientas que pueden aparecer en las listas.
@export var item_pool: Array[ItemData] = []
@export var collectible_scene: PackedScene

## Distancia mínima entre una herramienta o trampa del piso y cualquier mueble.
@export_range(0.0, 2.0, 0.05, "suffix:u") var spot_clearance: float = 0.5

@export_group("Trampas")
## Banana o hielo que aparece tirado en el laberinto (se agarra pasando por encima).
@export var trap_pickup_scene: PackedScene
## Cuántas trampas puede haber tiradas al mismo tiempo.
@export_range(0, 30) var max_trap_pickups: int = 4
## Cada cuánto aparece una trampa nueva (si hay menos del máximo).
@export_range(0.5, 120.0, 0.5, "suffix:s") var trap_respawn_time: float = 8.0
## No aparecen más cerca que esto de los jugadores.
@export_range(0.0, 50.0, 0.5, "suffix:u") var trap_min_distance_to_players: float = 8.0

@export_group("Mostrador")
## Dónde va el mostrador en la zona de atención: 0 = pegado al laberinto, 1 = al fondo.
@export_range(0.0, 1.0, 0.05) var counter_depth: float = 0.36
## Altura de la parte de arriba del mostrador (ahí se apoya el tablero).
@export_range(0.0, 3.0, 0.05, "suffix:u") var counter_height: float = 1.06

@export_group("Hugo")
## Hugo, el cubo (decoración): parado al lado del tablero, delante del
## mostrador, quieto y anotando. Vacío = no aparece.
@export var hugo_scene: PackedScene = preload("res://niveles/2_ferreteria/hugo/hugo_npc.tscn")
## Distancia al costado del centro del tablero (+ = a la derecha, mirando el
## tablero de frente). El tablero mide 3.2 de ancho y el área donde se entregan
## las herramientas también: con 2.6 o más queda al lado sin estorbar.
@export_range(-5.0, 5.0, 0.05, "suffix:u") var hugo_side: float = 2.6
## Distancia delante del mostrador (hacia el laberinto).
@export_range(0.0, 3.0, 0.05, "suffix:u") var hugo_front_gap: float = 0.75

@export_group("Referencias")
@export var maze: MazeBuilder
@export var board: ToolBoard
## Mostrador de la zona de atención (el tablero va arriba).
@export var counter: Node3D
@export var items_root: Node3D
@export var player1: StorePlayer
@export var player2: StorePlayer
@export var hud: StoreHud

var time_left: float
var _finished: bool = false
var _rng := RandomNumberGenerator.new()
var _trap_timer: float = 0.0


func _ready() -> void:
	if items_seed == 0:
		_rng.randomize()
	else:
		_rng.seed = items_seed

	_place_board_and_players()
	_place_hugo()
	_assign_lists()
	_spawn_items()
	for i in max_trap_pickups:
		_spawn_trap_pickup()
	_trap_timer = trap_respawn_time

	for p in _players():
		p.deliver_requested.connect(_on_deliver_requested)
		# Modo un jugador: la computadora maneja a este jugador
		var cpu := StoreCpu.new()
		cpu.player = p
		cpu.maze = maze
		cpu.board = board
		CpuBrain.start(cpu, self, p)
	Metrics.start_match("Nivel 2 - Laberinto")
	# Que las columnas salgan en este orden aunque alguien no use nada
	for p in _players():
		Metrics.set_value(p.player_id, "personaje", Metrics.character_name(p.player_id))
		for key in ["puntos", "items_entregados", "pinas", "pinas_acertadas", "bananas", "hielos", "trampas_total"]:
			Metrics.set_value(p.player_id, key, 0)
	time_left = match_duration
	hud.setup(player1, player2)
	hud.set_time(time_left)
	Audio.play_level_music(Audio.music_store)


func _process(delta: float) -> void:
	if _finished:
		return
	time_left = maxf(time_left - delta, 0.0)
	hud.set_time(time_left)
	for p in _players():
		hud.set_hint(p, _get_hint(p))
		hud.set_trap(p, p.get_trap_name())
	_update_trap_pickups(delta)
	if time_left <= 0.0:
		_finish("¡Tiempo!")


func _players() -> Array[StorePlayer]:
	return [player1, player2]


# Hugo, parado al lado del tablero, delante del mostrador, mirando hacia el
# laberinto (de donde vienen los jugadores). Se ubica en el espacio del
# tablero: su +Z es el frente (hacia el laberinto) y está centrado sobre el
# mostrador. Va después de _place_board_and_players.
func _place_hugo() -> void:
	if hugo_scene == null:
		return
	var counter_half_depth := 0.55
	var spot := board.global_transform * Vector3(hugo_side, 0.0, counter_half_depth + hugo_front_gap)
	var hugo := hugo_scene.instantiate() as HugoNPC
	# El frente de Hugo también es su +Z: mira para el mismo lado que el tablero
	hugo.rotation.y = board.global_rotation.y
	add_child(hugo)
	hugo.global_position = Vector3(spot.x, counter.global_position.y, spot.z)


# Mostrador en la zona de atención (al frente del laberinto) con el tablero
# arriba, mirando hacia las góndolas. Los jugadores arrancan entre el
# mostrador y el laberinto, mirando hacia las góndolas.
func _place_board_and_players() -> void:
	var front := maze.get_front_center()
	var depth := maze.front_rows * maze.cell_size
	var counter_position := front + Vector3(0.0, 0.0, (counter_depth - 0.5) * depth)
	counter.global_position = counter_position
	# El frente del tablero es su +Z: se lo gira para que mire al laberinto (-Z)
	board.global_transform = Transform3D(Basis(Vector3.UP, PI), counter_position + Vector3(0.0, counter_height + 1.0, 0.0))
	var start := front - Vector3(0.0, 0.0, depth * 0.25)
	player1.global_position = start + Vector3(-1.5, 0.1, 0.0)
	player2.global_position = start + Vector3(1.5, 0.1, 0.0)
	# Flechas en el piso que llevan hacia el mostrador desde cualquier parte
	maze.build_path_arrows()


func _assign_lists() -> void:
	var pool := item_pool.duplicate()
	_shuffle(pool)
	var count := mini(items_per_player, pool.size())
	player1.remaining.assign(pool.slice(0, count))
	if same_list_for_both:
		player2.remaining.assign(player1.remaining)
	else:
		_shuffle(pool)
		player2.remaining.assign(pool.slice(0, count))


# Una herramienta por cada pedido de cada lista, más las de relleno, cada una
# en una celda distinta del laberinto
func _spawn_items() -> void:
	var to_spawn: Array[ItemData] = []
	to_spawn.append_array(player1.remaining)
	to_spawn.append_array(player2.remaining)
	for i in decoy_items:
		to_spawn.append(item_pool[_rng.randi_range(0, item_pool.size() - 1)])

	var cells := maze.get_free_cells()
	_shuffle(cells)

	var next := 0
	for i in to_spawn.size():
		# La próxima celda que tenga lugar sin muebles (si no queda ninguna, da la vuelta)
		var spot = null
		for tries in cells.size():
			spot = _free_spot(cells[next % cells.size()])
			next += 1
			if spot != null:
				break
		if spot == null:
			spot = maze.get_cell_center(cells[i % cells.size()])
		var item := collectible_scene.instantiate() as Collectible
		item.data = to_spawn[i]
		item.position = items_root.to_local(spot)
		items_root.add_child(item)


# Un lugar de la celda, cerca del centro, que no pise ningún mueble (null si
# los muebles ocupan toda la zona del medio)
func _free_spot(cell: Vector2i) -> Variant:
	var center := maze.get_cell_center(cell)
	for attempt in 8:
		var jitter := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * maze.cell_size * 0.2
		if maze.is_spot_clear(center + jitter, spot_clearance):
			return center + jitter
	return center if maze.is_spot_clear(center, spot_clearance) else null


func _on_deliver_requested(player: StorePlayer) -> void:
	if _finished:
		return
	var item := player.carried
	if not board.is_in_range(player):
		player.drop_carried()
		return
	if not player.needs(item.data):
		hud.flash_message(player, "¡No está en tu lista!")
		return

	player.remaining.erase(item.data)
	player.score += points_per_item
	board.hang(player.take_carried())
	Metrics.add(player.player_id, "items_entregados")
	Audio.play_sfx(Audio.score_ping)
	hud.mark_delivered(player, item.data)
	if player.remaining.is_empty():
		_finish("¡%s completó su lista!" % GameSettings.get_player_name(player.player_id), player)


func _get_hint(player: StorePlayer) -> String:
	if player.carried == null:
		return ""
	if not board.is_in_range(player):
		return "Llevala al mostrador  ·  {X} Soltar"
	if player.needs(player.carried.data):
		return "{X} Colgar en el tablero"
	return "No está en tu lista  ·  alejate y {X} Soltar"


## "completed_by" = quien completó su lista (null si se acabó el tiempo).
func _finish(message: String, completed_by: StorePlayer = null) -> void:
	_finished = true
	MatchResult.save_from(_players())
	_save_metrics(completed_by)
	MatchResult.last_level_scene = scene_file_path
	hud.show_message(message)
	Audio.play_match_end()
	get_tree().paused = true
	await get_tree().create_timer(end_delay, true).timeout
	SceneLoader.change_scene(results_scene)


func _shuffle(array: Array) -> void:
	for i in range(array.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var temp = array[i]
		array[i] = array[j]
		array[j] = temp


# Repone bananas y hielos tirados en el laberinto, de a uno, hasta el máximo
func _update_trap_pickups(delta: float) -> void:
	_trap_timer -= delta
	if _trap_timer > 0.0:
		return
	_trap_timer = trap_respawn_time
	if get_tree().get_nodes_in_group("trap_pickup").size() < max_trap_pickups:
		_spawn_trap_pickup()


func _spawn_trap_pickup() -> void:
	if trap_pickup_scene == null:
		return
	var cells := maze.get_free_cells()
	for attempt in 15:
		var cell: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
		# Corrida a un costado del centro, para no tapar las flechas del piso
		var point := maze.get_cell_center(cell) + Vector3(maze.cell_size * 0.25, 0.0, 0.0)
		var too_close := not maze.is_spot_clear(point, spot_clearance)
		for p in _players():
			if p.global_position.distance_to(point) < trap_min_distance_to_players:
				too_close = true
		for node in get_tree().get_nodes_in_group("trap_pickup"):
			if (node as Node3D).global_position.distance_to(point) < maze.cell_size * 0.5:
				too_close = true
		if too_close:
			continue
		var pickup := trap_pickup_scene.instantiate() as TrapPickup
		pickup.kind = StoreTrap.Kind.BANANA if _rng.randf() < 0.5 else StoreTrap.Kind.ICE
		pickup.add_to_group("trap_pickup")
		items_root.add_child(pickup)
		pickup.global_position = point
		return


# Métricas de testeo: cómo terminó, ganador, puntos y trampas usadas (piña,
# banana y hielo) de cada uno
func _save_metrics(completed_by: StorePlayer) -> void:
	Metrics.set_info("fin", "lista" if completed_by else "tiempo")
	Metrics.set_info("completo_lista", completed_by.player_id if completed_by else "")
	Metrics.set_info("ganador", MatchResult.winners[0].id if MatchResult.winners.size() == 1 else "empate")
	for p in _players():
		var id := p.player_id
		Metrics.set_value(id, "puntos", p.score)
		Metrics.set_value(id, "trampas_total", Metrics.get_value(id, "pinas") + Metrics.get_value(id, "bananas") + Metrics.get_value(id, "hielos"))
	Metrics.end_match()
