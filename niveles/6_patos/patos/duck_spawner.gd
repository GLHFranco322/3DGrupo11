class_name HuntDuckSpawner
extends Node3D

# Larga patos desde afuera del bosque: cada uno entra por un borde y cruza el
# cielo hacia otro (pasando cerca del centro). Mantiene una cantidad de patos
# volando que va subiendo a medida que avanza la partida. A veces sale uno
# dorado, más rápido, que vale más.
#
# Usa su propio generador de números al azar (con semilla): cuando sea online,
# el que hostea manda la semilla y los dos ven los mismos patos.

signal duck_shot(duck: HuntDuck, player_id: int)

@export var duck_scene: PackedScene = preload("res://niveles/6_patos/patos/duck.tscn")
## Mitad del lado del bosque (el área donde se juega).
@export_range(10.0, 300.0, 1.0, "suffix:u") var area_half_size: float = 45.0
## Distancia afuera del borde desde donde salen.
@export_range(0.0, 100.0, 1.0, "suffix:u") var spawn_margin: float = 20.0

@export_group("Cantidad")
## Patos volando a la vez al empezar.
@export_range(1, 30) var ducks_at_start: int = 4
## Patos volando a la vez al final (sube de a poco).
@export_range(1, 30) var ducks_at_end: int = 8
## Tiempo entre un pato nuevo y el siguiente (si faltan).
@export var spawn_interval: Vector2 = Vector2(0.8, 2.2)

@export_group("Vuelo")
## Altura del vuelo (mínima y máxima).
@export var flight_height: Vector2 = Vector2(12.0, 30.0)
## Velocidad (mínima y máxima).
@export var flight_speed: Vector2 = Vector2(5.0, 9.0)
## Qué tanto se desvían del centro (0 = todos pasan por el medio).
@export_range(0.0, 1.0, 0.05) var path_spread: float = 0.6

@export_group("Pato dorado")
## Probabilidad de que un pato nuevo sea dorado.
@export_range(0.0, 1.0, 0.01) var golden_chance: float = 0.08
## Cuánto vale el dorado.
@export_range(1, 20) var golden_points: int = 3
## Cuánto más rápido vuela.
@export_range(1.0, 4.0, 0.05) var golden_speed_multiplier: float = 1.6
## Color del pato dorado (multiplica el dibujo).
@export var golden_tint: Color = Color(1.0, 0.82, 0.25)

## Semilla de los patos. 0 = distinta cada partida.
@export var duck_seed: int = 0

var _rng := RandomNumberGenerator.new()
var _wait: float = 0.0
var _progress: float = 0.0
var _light: float = 1.0
var running: bool = false


func _ready() -> void:
	if duck_seed == 0:
		_rng.randomize()
	else:
		_rng.seed = duck_seed


## Avance de la partida (0 a 1): define cuántos patos vuelan a la vez.
func set_progress(value: float) -> void:
	_progress = clampf(value, 0.0, 1.0)


## Brillo de los patos según la hora.
func set_light(value: float) -> void:
	_light = value
	for duck in get_ducks():
		duck.set_light(value)


func get_ducks() -> Array[HuntDuck]:
	var result: Array[HuntDuck] = []
	for child in get_children():
		if child is HuntDuck and not child.is_queued_for_deletion():
			result.append(child)
	return result


## Patos que todavía vuelan (los que se pueden cazar).
func get_flying_ducks() -> Array[HuntDuck]:
	var result: Array[HuntDuck] = []
	for duck in get_ducks():
		if duck.is_flying():
			result.append(duck)
	return result


func _process(delta: float) -> void:
	if not running:
		return
	_wait -= delta
	var wanted := roundi(lerpf(ducks_at_start, ducks_at_end, _progress))
	if _wait <= 0.0 and get_flying_ducks().size() < wanted:
		spawn_duck()
		_wait = _rng.randf_range(spawn_interval.x, spawn_interval.y)


## Larga un pato ya (también sirve para llenar el cielo al empezar: con
## "inside" sale de algún lugar adentro del bosque en vez de desde el borde).
func spawn_duck(inside: bool = false) -> HuntDuck:
	var radius := area_half_size * sqrt(2.0) + spawn_margin
	var angle := _rng.randf() * TAU
	var start := Vector3(cos(angle), 0.0, sin(angle)) * radius
	# Hacia el otro lado, pasando más o menos cerca del centro
	var through := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * area_half_size * path_spread
	var direction := (through - start).normalized()
	if inside:
		start = through - direction * _rng.randf_range(0.0, area_half_size * 0.8)
	var duck := duck_scene.instantiate() as HuntDuck
	duck.golden = _rng.randf() < golden_chance
	duck.golden_tint = golden_tint
	duck.points = golden_points if duck.golden else 1
	var speed := _rng.randf_range(flight_speed.x, flight_speed.y)
	if duck.golden:
		speed *= golden_speed_multiplier
	duck.velocity = direction * speed
	duck.despawn_radius = radius + 5.0
	duck.ground_height = global_position.y
	duck.position = start + Vector3.UP * _rng.randf_range(flight_height.x, flight_height.y)
	add_child(duck)
	duck.set_light(_light)
	duck.shot.connect(func(d: HuntDuck, id: int) -> void: duck_shot.emit(d, id))
	return duck
