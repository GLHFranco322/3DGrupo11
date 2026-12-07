extends Node3D

# Nivel 3, carrera de carretillas en un circuito cerrado: gana el primero que
# completa todas las vueltas. Si se acaba el tiempo, gana el más adelantado.
# El recorrido es el Path3D "Track" (curva cerrada): al mover sus puntos en el
# editor, el camino, los cordones, la ciudad y el minimapa lo siguen solos. La
# largada y la meta están en el primer punto de la curva.

@export_group("Partida")
## Duración máxima de la carrera.
@export_range(10.0, 900.0, 5.0, "suffix:s") var match_duration: float = 240.0
## Vueltas al circuito para ganar.
@export_range(1, 20) var laps: int = 3
## Segundos de la cuenta regresiva antes de largar.
@export_range(0, 10) var countdown: int = 3
## Tiempo que se muestra el cartel final antes de los resultados.
@export_range(0.0, 10.0, 0.1, "suffix:s") var end_delay: float = 2.5
@export_file("*.tscn") var results_scene: String = "res://menus/results.tscn"
## Segundos que tarda en subir la música al empezar.
@export_range(0.0, 10.0, 0.1, "suffix:s") var music_fade_in: float = 2.0

@export_group("Progreso")
## Si el punto más cercano del recorrido salta más que esto de golpe (por
## ejemplo en una curva cerrada que pasa cerca de otra parte de la pista), se
## ignora. Evita que alguien "avance" cortando camino.
@export_range(1.0, 100.0, 1.0, "suffix:u") var max_progress_jump: float = 15.0

@export_group("Contramano")
## Segundos mirando para el lado contrario hasta que aparece el cartel.
@export_range(0.0, 5.0, 0.1, "suffix:s") var wrong_way_time: float = 0.6
## Qué tan de frente al revés tiene que ir (0 = de costado ya cuenta, 1 = exactamente al revés).
@export_range(0.0, 1.0, 0.05) var wrong_way_dot: float = 0.4

@export_group("Referencias")
@export var track: Path3D
@export var racer1: Racer
@export var racer2: Racer
@export var spawner: RaceItemSpawner
@export var hud: RaceHud
## Línea de largada y llegada (se acomoda sola en el primer punto del recorrido).
@export var finish_line: Node3D

var time_left: float
var _racing: bool = false
var _finished: bool = false
var _length: float = 0.0
# Racer -> true cuando ya se le calculó el progreso por primera vez
var _tracked: Dictionary = {}
# Contramano: segundos que lleva cada uno mirando para atrás / para adelante
var _backwards_time: Dictionary = {}
var _forwards_time: Dictionary = {}
# Racer -> true mientras se le muestra el cartel de contramano
var _wrong_way_shown: Dictionary = {}
var _last_lap_shown: bool = false

# Lo que se cuenta de cada jugador para las métricas (empiezan en 0)
const METRIC_COUNTERS := ["cortadoras", "cortadoras_acertadas", "pozos", "pozos_acertados", "canas",
		"canas_acertadas", "cayo_en_pozos", "huecos", "rejas", "barro", "agarres", "agarres_acertados",
		"turbos", "items_agarrados", "contramano", "caidas_carretilla"]
# Tiempos de cada jugador (segundos, empiezan en 0)
const METRIC_TIMERS := ["seg_contramano", "seg_a_pie"]
# Cada item que se tira: [usos, aciertos, fallos]
const METRIC_ITEMS := [["cortadoras", "cortadoras_acertadas", "cortadoras_fallidas"],
		["pozos", "pozos_acertados", "pozos_fallidos"], ["canas", "canas_acertadas", "canas_fallidas"]]


func _ready() -> void:
	_length = track.curve.get_baked_length()
	_place_finish_line()
	Metrics.start_match("Nivel 3 - Carrera")
	for r in _racers():
		Metrics.set_value(r.player_id, "personaje", Metrics.character_name(r.player_id))
		for key in METRIC_COUNTERS:
			Metrics.set_value(r.player_id, key, 0)
		for key in METRIC_TIMERS:
			Metrics.set_value(r.player_id, key, 0.0)
	spawner.spawn_initial_items()
	# Modo un jugador: la computadora maneja a uno de los corredores
	for r in _racers():
		var cpu := RaceCpu.new()
		cpu.racer = r
		cpu.track = track
		CpuBrain.start(cpu, self, r)
	time_left = match_duration
	hud.setup(_racers(), track)
	hud.set_time(time_left)
	_update_progress()
	Audio.play_level_music(Audio.music_race, music_fade_in)
	_start_countdown()


func _racers() -> Array[Racer]:
	return [racer1, racer2]


## Metros totales de la carrera (todas las vueltas).
func get_race_distance() -> float:
	return _length * laps


## Vuelta en la que va (1 a "laps").
func get_lap(r: Racer) -> int:
	return clampi(floori(r.progress / _length) + 1, 1, laps)


func _place_finish_line() -> void:
	if finish_line == null:
		return
	var at := track.global_transform * track.curve.sample_baked_with_rotation(0.0)
	finish_line.global_transform = Transform3D(at.basis.orthonormalized(), at.origin)


func _start_countdown() -> void:
	for i in range(countdown, 0, -1):
		hud.show_message(str(i))
		Audio.play_sfx(Audio.race_count)
		await create_tween().tween_interval(1.0).finished
	hud.show_message("¡YA!", 0.8)
	Audio.play_sfx(Audio.race_go)
	_racing = true
	spawner.active = true
	for r in _racers():
		r.controls_enabled = true


func _process(delta: float) -> void:
	_update_progress()
	if not _racing or _finished:
		return

	time_left = maxf(time_left - delta, 0.0)
	hud.set_time(time_left)
	for r in _racers():
		hud.set_hint(r, _get_hint(r))
		# Tiempo fuera de la carretilla (tirado o caminando hasta ella)
		if r.state == Racer.Mode.KNOCKED or r.state == Racer.Mode.ON_FOOT:
			Metrics.start_timer(r.player_id, "seg_a_pie")
		else:
			Metrics.stop_timer(r.player_id, "seg_a_pie")

	for r in _racers():
		if r.progress >= get_race_distance() and r.state != Racer.Mode.SINKING:
			_finish(r, "¡%s ganó la carrera!" % GameSettings.get_player_name(r.player_id))
			return
	if time_left <= 0.0:
		var leader := _get_leader()
		_finish(leader, "¡Tiempo! Gana " + GameSettings.get_player_name(leader.player_id, true), true)


# Metros recorridos en total: se sigue el punto del recorrido más cercano a la
# carretilla y se suma lo que avanzó desde el cuadro anterior. Al cruzar la meta
# el punto vuelve a 0 pero el total sigue sumando (así se cuentan las vueltas);
# cruzarla marcha atrás resta.
func _update_progress() -> void:
	var to_track := track.global_transform.affine_inverse()
	for r in _racers():
		var offset := track.curve.get_closest_offset(to_track * r.barrow.global_position)
		if not _tracked.has(r):
			# En la largada están detrás de la meta: progreso negativo
			_tracked[r] = true
			r.progress = offset - _length if offset > _length * 0.5 else offset
			continue
		var moved := wrapf(offset - fposmod(r.progress, _length), -_length * 0.5, _length * 0.5)
		if absf(moved) <= max_progress_jump:
			r.progress += moved
		_check_wrong_way(r, offset)
	var leader := _get_leader()
	spawner.leader_progress = leader.progress
	hud.set_progress(_racers(), get_race_distance(), leader)
	for r in _racers():
		hud.set_lap(r, get_lap(r), laps)
	if _racing and laps > 1 and not _last_lap_shown and get_lap(leader) == laps:
		_last_lap_shown = true
		hud.show_message("¡ÚLTIMA VUELTA!", 1.5)


# Va para el lado contrario si, arriba de la carretilla, mira en contra del
# recorrido un rato ("Wrong Way Time"). Para que el cartel no titile, se va
# recién cuando mira para adelante un momento.
func _check_wrong_way(r: Racer, offset: float) -> void:
	var delta := get_process_delta_time()
	var here := track.curve.sample_baked(offset)
	var ahead := track.curve.sample_baked(fposmod(offset + 3.0, _length))
	var along := track.global_basis * (ahead - here)
	along.y = 0.0
	var backwards := _racing and r.state == Racer.Mode.RIDING and along.length() > 0.01 \
			and r.get_forward().dot(along.normalized()) < -wrong_way_dot
	if backwards:
		_backwards_time[r] = _backwards_time.get(r, 0.0) + delta
		_forwards_time[r] = 0.0
	else:
		_forwards_time[r] = _forwards_time.get(r, 0.0) + delta
		_backwards_time[r] = 0.0
	if _backwards_time[r] >= wrong_way_time:
		_show_wrong_way(r, true)
	elif _forwards_time[r] >= 0.3 or not _racing:
		_show_wrong_way(r, false)


# Muestra o saca el cartel, y cuenta para las métricas cuántas veces apareció
# y cuánto tiempo estuvo
func _show_wrong_way(r: Racer, on: bool) -> void:
	hud.set_wrong_way(r, on)
	if _wrong_way_shown.get(r, false) == on:
		return
	_wrong_way_shown[r] = on
	if on:
		Metrics.add(r.player_id, "contramano")
		Metrics.start_timer(r.player_id, "seg_contramano")
	else:
		Metrics.stop_timer(r.player_id, "seg_contramano")


func _get_leader() -> Racer:
	return racer1 if racer1.progress >= racer2.progress else racer2


func _get_hint(r: Racer) -> String:
	if r.grabbed_by:
		return "¡Te agarraron! Soltate: {CUADRADO} × %d" % r.escape_left
	if r.grabbing:
		return "¡Lo tenés agarrado!"
	match r.state:
		Racer.Mode.ON_FOOT:
			return "{X} Subite a la carretilla" if r.can_climb() else "¡Volvé a la carretilla!"
		Racer.Mode.KNOCKED:
			return "¡Te caíste!"
	return ""


func _finish(winner: Racer, message: String, by_time: bool = false) -> void:
	_finished = true
	_racing = false
	spawner.active = false
	# Puntaje = metros recorridos; el ganador suma un extra para que no haya empate
	for r in _racers():
		r.controls_enabled = false
		r.score = maxi(int(r.progress), 0)
	winner.score += 100
	MatchResult.save_from(_racers())
	MatchResult.last_level_scene = scene_file_path
	_save_metrics(winner, by_time)
	hud.show_message(message)
	Audio.play_match_end()
	get_tree().paused = true
	await get_tree().create_timer(end_delay, true).timeout
	SceneLoader.change_scene(results_scene)


func _save_metrics(winner: Racer, by_time: bool) -> void:
	Metrics.set_info("fin", "tiempo" if by_time else "meta")
	Metrics.set_info("ganador", winner.player_id)
	for r in _racers():
		var id := r.player_id
		Metrics.set_value(id, "puntos", r.score)
		Metrics.set_value(id, "metros", maxi(int(r.progress), 0))
		Metrics.set_value(id, "vueltas", clampi(floori(r.progress / _length), 0, laps))
		var used := 0
		var hits := 0
		for keys in METRIC_ITEMS:
			var count: int = Metrics.get_value(id, keys[0])
			var hit: int = Metrics.get_value(id, keys[1])
			Metrics.set_value(id, keys[2], count - hit)
			used += count
			hits += hit
		Metrics.set_value(id, "trampas_total", used)
		Metrics.set_value(id, "trampas_acertadas", hits)
		Metrics.set_value(id, "caidas_mapa", Metrics.get_value(id, "huecos") + Metrics.get_value(id, "rejas"))
		# Agarres (no son trampas: van aparte)
		Metrics.set_value(id, "agarres_fallidos", Metrics.get_value(id, "agarres") - Metrics.get_value(id, "agarres_acertados"))
	Metrics.end_match()
