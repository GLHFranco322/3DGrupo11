extends Node3D

# Nivel 6, los patos: shooter en tercera persona en un bosque. Gana el que
# caza más patos en 4 minutos. Los patos (dibujos en 2D) cruzan el cielo; los
# jugadores arrancan cada uno en una punta del bosque, solo con un palo, y
# juntan armas del piso: pistola, metralleta (ráfaga de 3) y sniper (con mira
# en primera persona). También se pueden disparar o dar palazos entre ellos:
# el que recibe queda aturdido un rato.
#
# Arranca de día y a lo largo de la partida va anocheciendo (DayNightCycle).

@export_group("Partida")
## Duración de la partida.
@export_range(10.0, 900.0, 5.0, "suffix:s") var match_duration: float = 240.0
## Segundos de la cuenta regresiva antes de empezar.
@export_range(0, 10) var countdown: int = 3
## Patos que ya están volando al empezar.
@export_range(0, 20) var ducks_at_countdown: int = 3
## Tiempo que se muestra el cartel final antes de los resultados.
@export_range(0.0, 10.0, 0.1, "suffix:s") var end_delay: float = 2.5
@export_file("*.tscn") var results_scene: String = "res://menus/results.tscn"
## Segundos que tarda en subir la música al empezar.
@export_range(0.0, 10.0, 0.1, "suffix:s") var music_fade_in: float = 1.5
## Ayuda abajo mientras un jugador solo tiene el palo.
@export var no_weapon_hint: String = "Buscá un arma en el bosque"
## Ayuda al lado de un arma ({X} = el botón; %s = el nombre del arma).
@export var pickup_hint: String = "{X} Agarrar %s"

@export_group("Avisos")
## Color del "+1" al bajar un pato.
@export var duck_flash_color: Color = Color(1.0, 1.0, 1.0, 0.85)
## Color del aviso del pato dorado.
@export var golden_flash_color: Color = Color(1.0, 0.85, 0.3, 0.75)
## Color de "¡Le diste!" (al que le pegó al rival).
@export var hit_rival_color: Color = Color(1.0, 0.6, 0.3, 0.75)
## Color de "¡Te dieron!" (al que recibió).
@export var got_hit_color: Color = Color(1.0, 0.35, 0.3, 0.75)

@export_group("Armas del piso")
@export var pickup_scene: PackedScene = preload("res://niveles/6_patos/weapon_pickup.tscn")
## Armas que aparecen en el bosque.
@export var pickup_weapons: Array[WeaponData] = []
## Probabilidad relativa de cada una (mismo orden).
@export var pickup_weights: PackedFloat32Array = [3.0, 2.0, 1.0]
## Cuántos lugares arrancan con un arma (el resto aparece al rato).
@export_range(0.0, 1.0, 0.05) var pickups_full_at_start: float = 0.75
## Semilla de las armas. 0 = distinta cada partida.
@export var pickup_seed: int = 0

@export_group("Referencias")
@export var forest: HuntForest
@export var ducks: HuntDuckSpawner
@export var day_night: DayNightCycle
@export var player1: HuntPlayer
@export var player2: HuntPlayer
@export var hud: HuntHud

var time_left: float
var _playing: bool = false
var _finished: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if pickup_seed == 0:
		_rng.randomize()
	else:
		_rng.seed = pickup_seed
	forest.build()
	_place_players()
	_spawn_pickups()
	ducks.area_half_size = forest.area_half_size
	ducks.duck_shot.connect(_on_duck_shot)
	for i in ducks_at_countdown:
		ducks.spawn_duck(true)
	for p in _players():
		p.hit_rival.connect(_on_hit_rival)
		# Modo un jugador: la computadora maneja a este jugador
		var cpu := HuntCpu.new()
		cpu.player = p
		cpu.forest = forest
		cpu.ducks = ducks
		CpuBrain.start(cpu, self, p)

	Metrics.start_match("Nivel 6 - Patos")
	for p in _players():
		Metrics.set_value(p.player_id, "personaje", Metrics.character_name(p.player_id))
		for key in ["puntos", "patos", "dorados", "disparos", "palazos", "golpes_al_rival", "aturdido", "armas_agarradas"]:
			Metrics.set_value(p.player_id, key, 0)
	time_left = match_duration
	hud.setup(_players())
	hud.set_time(time_left)
	day_night.set_progress(0.0)
	Audio.play_level_music(Audio.music_ducks, music_fade_in)
	_start_countdown()


func _players() -> Array[HuntPlayer]:
	return [player1, player2]


func _place_players() -> void:
	for p in _players():
		var spawn := forest.get_spawn_transform(p.player_id)
		p.global_position = spawn.origin + Vector3.UP * 0.1
		p.model_root.rotation.y = spawn.basis.get_euler().y
		var camera := hud.get_camera(p.player_id)
		camera.yaw = spawn.basis.get_euler().y
		camera.global_position = p.global_position + Vector3.UP * camera.look_height


func _spawn_pickups() -> void:
	var spots := forest.get_pickup_spots()
	for i in spots.size():
		var pickup := pickup_scene.instantiate() as WeaponPickup
		pickup.weapons = pickup_weapons
		pickup.weights = pickup_weights
		pickup.rng = _rng
		pickup.position = spots[i]
		add_child(pickup)
		if _rng.randf() < pickups_full_at_start:
			pickup.spawn()
		else:
			pickup.start_empty()


func _start_countdown() -> void:
	for i in range(countdown, 0, -1):
		hud.show_message(str(i))
		Audio.play_sfx(Audio.race_count)
		await get_tree().create_timer(1.0, false).timeout
	hud.show_message("¡A cazar!", 0.9)
	Audio.play_sfx(Audio.race_go)
	_playing = true
	ducks.running = true
	for p in _players():
		p.controls_enabled = true


func _process(delta: float) -> void:
	if not _playing or _finished:
		return
	time_left = maxf(time_left - delta, 0.0)
	var progress := 1.0 - time_left / match_duration
	hud.set_time(time_left)
	day_night.set_progress(progress)
	ducks.set_progress(progress)
	ducks.set_light(day_night.get_duck_light())
	for p in _players():
		hud.set_hint(p, _get_hint(p))
	if time_left <= 0.0:
		_finish()


func _get_hint(p: HuntPlayer) -> String:
	if p.is_stunned():
		return ""
	var pickup := p.get_reachable_pickup()
	if pickup:
		return pickup_hint % pickup.weapon.display_name if "%s" in pickup_hint else pickup_hint
	if p.current and p.current.is_melee() and p.weapons.size() == 1:
		return no_weapon_hint
	return ""


func _on_duck_shot(duck: HuntDuck, player_id: int) -> void:
	if _finished:
		return
	var p := player1 if player_id == 1 else player2
	p.score += duck.points
	p.ducks += 1
	Metrics.add(p.player_id, "patos")
	if duck.golden:
		Metrics.add(p.player_id, "dorados")
	Audio.play_sfx(Audio.duck_hit)
	hud.set_score(p)
	hud.hit_marker(p)
	if duck.golden:
		hud.flash(p, "¡Dorado! +%d" % duck.points, golden_flash_color)
	else:
		hud.flash(p, "+%d" % duck.points, duck_flash_color)


func _on_hit_rival(p: HuntPlayer, _weapon: WeaponData) -> void:
	var rival := player2 if p == player1 else player1
	hud.hit_marker(p)
	hud.flash(p, "¡Le diste!", hit_rival_color)
	hud.flash(rival, "¡Te dieron!", got_hit_color)


func _finish() -> void:
	_finished = true
	_playing = false
	ducks.running = false
	for p in _players():
		p.controls_enabled = false
	var message := "¡Empate!"
	if player1.score != player2.score:
		var winner := player1 if player1.score > player2.score else player2
		message = "¡Tiempo! Gana " + GameSettings.get_player_name(winner.player_id, true)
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
