extends Node3D

# Nivel 5, los clavos: los dos jugadores están del mismo lado de la mesa del
# taller, cada uno con su parte. Como en Guitar Hero, cada botón tiene su
# columna: caen clavos con un botón encima y hay que apretar ese botón justo
# cuando el clavo llega a la mesa (cuando se cierra su aro).
#
# La partida es una sola tirada (2 minutos) dividida en dificultades (ver
# "Rounds") que se suceden sin pausa: cada una puede sumar botones, y la
# velocidad sube de a poco todo el tiempo. Gana el que hizo más puntos.
#
# Los dos reciben exactamente los mismos clavos (botón y momento): se sortean
# todos al empezar, con una sola semilla.

@export_group("Partida")
## Dificultades, en orden. La partida dura la suma de sus duraciones.
@export var rounds: Array[NailRound] = []
## Segundos de la cuenta regresiva antes de empezar.
@export_range(0, 10) var countdown: int = 3
## Cuando una dificultad suma botones, segundos (después de que empieza) hasta
## que aparece el primer clavo nuevo, para que se vea el cartel primero.
@export_range(0.0, 5.0, 0.1, "suffix:s") var new_buttons_delay: float = 0.6
## Segundos que se ve el cartel de cada dificultad.
@export_range(0.0, 10.0, 0.1, "suffix:s") var banner_time: float = 2.5
## Puntos por un "¡Perfecto!".
@export_range(0, 1000) var perfect_points: int = 100
## Puntos por un "¡Bien!".
@export_range(0, 1000) var good_points: int = 50
## Semilla de los clavos. 0 = distinta cada partida.
@export var nail_seed: int = 0
## Tiempo que se muestra el cartel final antes de los resultados.
@export_range(0.0, 10.0, 0.1, "suffix:s") var end_delay: float = 2.5
@export_file("*.tscn") var results_scene: String = "res://menus/results.tscn"
## Segundos que tarda en subir la música al empezar.
@export_range(0.0, 10.0, 0.1, "suffix:s") var music_fade_in: float = 1.5

@export_group("Mesa")
## Distancia del centro de la mesa al centro de la parte de cada jugador.
@export_range(0.2, 3.0, 0.05, "suffix:u") var board_offset: float = 1.05

@export_group("Referencias")
@export var room: WorkshopRoom
@export var player1: NailPlayer
@export var player2: NailPlayer
@export var hud: NailHud

var _rng := RandomNumberGenerator.new()
var _round_index: int = -1
var _clock: float = 0.0
var _total_time: float = 0.0
var _playing: bool = false
var _finished: bool = false
# Todos los clavos de la partida: { time, fall, button, round }, ordenados por
# el momento en que aparecen (time - fall)
var _events: Array[Dictionary] = []
var _next_event: int = 0


func _ready() -> void:
	if nail_seed == 0:
		_rng.randomize()
	else:
		_rng.seed = nail_seed
	if rounds.is_empty():
		push_warning("NailLevel: no hay dificultades en \"Rounds\"")
	for r in rounds:
		_total_time += r.duration
	_place_players()
	Metrics.start_match("Nivel 5 - Clavos")
	for p in _players():
		Metrics.set_value(p.player_id, "personaje", Metrics.character_name(p.player_id))
		for key in ["puntos", "perfectos", "bien", "perdidos", "errores"]:
			Metrics.set_value(p.player_id, key, 0)
	hud.setup(_players())
	hud.set_round(0, rounds.size())
	hud.set_time(_total_time)
	Audio.play_level_music(Audio.music_nails, music_fade_in)
	_start_countdown()


func _players() -> Array[NailPlayer]:
	return [player1, player2]


# Jugador 1 a la izquierda (-X) y 2 a la derecha, los dos detrás de la mesa
# (lado -Z) mirando a la cámara (+Z)
func _place_players() -> void:
	var anchor := room.get_puzzle_anchor()
	for p in _players():
		var side := -1.0 if p.player_id == 1 else 1.0
		var board := NailBoard.new()
		board.name = "Board%d" % p.player_id
		add_child(board)
		board.global_transform = Transform3D(anchor.global_basis, anchor.to_global(Vector3(side * board_offset, 0.0, 0.0)))
		p.setup(board, hud.get_camera(p.player_id), room.main_table_size.y, room.main_table_height)
		board.judged.connect(_on_judged.bind(p))
		# Modo un jugador: la computadora maneja a este jugador
		var cpu := NailCpu.new()
		cpu.player = p
		CpuBrain.start(cpu, self, p)


func _start_countdown() -> void:
	# Se ven las columnas de la primera dificultad mientras cuenta
	if not rounds.is_empty():
		for p in _players():
			p.board.active_buttons = rounds[0].buttons
			hud.set_buttons(p.player_id, rounds[0].buttons, p.board.column_order)
	for i in range(countdown, 0, -1):
		hud.show_message(str(i))
		Audio.play_sfx(Audio.race_count)
		await create_tween().tween_interval(1.0).finished
	hud.show_message("¡YA!", 0.8)
	Audio.play_sfx(Audio.race_go)
	_events = _make_schedule()
	_next_event = 0
	_clock = 0.0
	_playing = true
	for p in _players():
		p.board.update(_clock)
		p.controls_enabled = true
	_enter_round(0)


# Cambio de dificultad (sin pausa): se prenden sus columnas y aparece el cartel
func _enter_round(index: int) -> void:
	_round_index = index
	var current := rounds[index]
	hud.set_round(index, rounds.size())
	for p in _players():
		p.board.active_buttons = current.buttons
		hud.set_buttons(p.player_id, current.buttons, p.board.column_order)
	var title := current.title if current.title != "" else "Dificultad %d" % (index + 1)
	if index == 0:
		hud.show_banner(title, NailButtons.marks(current.buttons, player1.board.column_order), banner_time)
		return
	var previous := rounds[index - 1]
	var parts: PackedStringArray = []
	var added := current.buttons & ~previous.buttons
	if added != 0:
		parts.append("Se suma " + NailButtons.marks(added, player1.board.column_order))
	if current.double_chance > 0.0 and previous.double_chance <= 0.0:
		parts.append("¡Combinados!")
	if parts.is_empty():
		parts.append("¡Más rápido!")
	hud.show_banner(title, "   ".join(parts), banner_time)


# Sortea todos los clavos de la partida. En cada dificultad la caída y el
# tiempo entre clavos van de "Start" a "End"; un mismo botón no se repite tan
# seguido que se pisen en su columna
func _make_schedule() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var board := player1.board
	var column_gap := board.good_window + board.linger_time + 0.25
	var last_land := {}
	var start := 0.0
	# Momento del próximo clavo (sigue de una dificultad a la otra)
	var time := 0.0
	for index in rounds.size():
		var current := rounds[index]
		var buttons := current.get_buttons()
		var previous := rounds[index - 1].buttons if index > 0 else 0
		var end := start + current.duration
		time = maxf(time, start)
		# Botones nuevos (o el arranque): el primero llega recién cuando ya se
		# vio el cartel, así no aparece nada antes de prenderse su columna
		if current.buttons & ~previous:
			time = maxf(time, start + new_buttons_delay + current.fall_time_start)
		var last_allowed := end - board.good_window - 0.2 if index == rounds.size() - 1 else end
		while time < last_allowed and not buttons.is_empty():
			var progress := (time - start) / current.duration
			var fall := current.fall_time_at(progress)
			var count := 2 if _rng.randf() < current.double_chance and buttons.size() > 1 else 1
			var choices := buttons.filter(func(b: int) -> bool: return time - last_land.get(b, -INF) >= column_gap)
			for k in mini(count, choices.size()):
				var pick: int = _rng.randi_range(0, choices.size() - 1)
				var button: int = choices[pick]
				choices.remove_at(pick)
				last_land[button] = time
				events.append({"time": time, "fall": fall, "button": button, "round": index})
			var interval := current.interval_at(progress)
			time += interval * _rng.randf_range(1.0 - current.interval_jitter, 1.0 + current.interval_jitter)
		start = end
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time - a.fall < b.time - b.fall)
	return events


func _process(delta: float) -> void:
	if not _playing or _finished:
		return
	_clock += delta
	# Dificultad según el reloj
	var index := _round_index
	var limit := 0.0
	for i in rounds.size():
		limit += rounds[i].duration
		if _clock < limit or i == rounds.size() - 1:
			index = i
			break
	if index > _round_index:
		_enter_round(index)
	while _next_event < _events.size() and _events[_next_event].time - _events[_next_event].fall <= _clock:
		var event := _events[_next_event]
		for p in _players():
			p.board.spawn(event.button, event.time, event.fall)
		_next_event += 1
	for p in _players():
		p.board.update(_clock)
	hud.set_time(maxf(_total_time - _clock, 0.0))
	if _clock >= _total_time and _next_event >= _events.size() \
			and player1.board.pending_count() == 0 and player2.board.pending_count() == 0:
		_finish()


func _on_judged(result: NailBoard.Result, _button: int, p: NailPlayer) -> void:
	if _finished:
		return
	match result:
		NailBoard.Result.PERFECT:
			p.perfects += 1
			p.score += perfect_points
			Metrics.add(p.player_id, "perfectos")
		NailBoard.Result.GOOD:
			p.goods += 1
			p.score += good_points
			Metrics.add(p.player_id, "bien")
		NailBoard.Result.MISS:
			p.misses += 1
			Metrics.add(p.player_id, "perdidos")
		NailBoard.Result.MISTAKE:
			p.mistakes += 1
			Metrics.add(p.player_id, "errores")
			hud.flash(p, "¡Uy!", Color(1.0, 0.35, 0.3))
	hud.set_score(p)


func _finish() -> void:
	_finished = true
	_playing = false
	for p in _players():
		p.controls_enabled = false
	var message := "¡Empate!"
	if player1.score != player2.score:
		var winner := player1 if player1.score > player2.score else player2
		message = "¡Terminó! Gana " + GameSettings.get_player_name(winner.player_id, true)
		winner.play_animation(Player.ANIM_EMOTE)
	MatchResult.save_from(_players())
	MatchResult.last_level_scene = scene_file_path
	_save_metrics()
	hud.show_message(message)
	Audio.play_match_end()
	get_tree().paused = true
	await get_tree().create_timer(end_delay, true).timeout
	SceneLoader.change_scene(results_scene)


func _save_metrics() -> void:
	Metrics.set_info("ganador", MatchResult.winners[0].id if MatchResult.winners.size() == 1 else "empate")
	for p in _players():
		Metrics.set_value(p.player_id, "puntos", p.score)
	Metrics.end_match()
