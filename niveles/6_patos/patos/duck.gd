class_name HuntDuck
extends Node3D

# Un pato en 2D que cruza el cielo aleteando. Si le dan, cae dando vueltas
# (suelta plumas), queda un rato en el piso y desaparece. Lo crea y lo mueve
# HuntDuckSpawner; el disparo lo resuelve el jugador (HuntPlayer) con hit().

signal shot(duck: HuntDuck, player_id: int)

## Capa de física de los patos (las balas la miran; nada más choca con ella).
const LAYER := 10

enum FlightState { FLYING, FALLING, DOWN }

## Cuadros por segundo del aleteo.
@export_range(1.0, 30.0, 0.5) var flap_fps: float = 9.0
## Gravedad al caer.
@export_range(1.0, 60.0, 0.5) var fall_gravity: float = 20.0
## Vueltas por segundo mientras cae.
@export_range(0.0, 10.0, 0.1) var fall_spin: float = 2.2
## Segundos que queda en el piso antes de desaparecer.
@export_range(0.0, 20.0, 0.5, "suffix:s") var ground_time: float = 3.0
## Cuánto sube y baja mientras vuela.
@export_range(0.0, 5.0, 0.05, "suffix:u") var bob_height: float = 0.6

## Lo ponen el spawner al crearlo.
var velocity: Vector3 = Vector3.RIGHT * 6.0
var points: int = 1
var golden: bool = false
var golden_tint: Color = Color(1.0, 0.82, 0.25)
## Distancia al centro del mapa a la que se va (ya salió del bosque).
var despawn_radius: float = 120.0
## Altura del piso (donde queda tirado al caer).
var ground_height: float = 0.0

var state: FlightState = FlightState.FLYING

var _time: float = 0.0
var _bob_phase: float = 0.0
var _spin: float = 0.0
var _down_left: float = 0.0
var _material: ShaderMaterial

@onready var sprite: MeshInstance3D = $Sprite
@onready var hitbox: Area3D = $Hitbox
@onready var feathers: CPUParticles3D = $Feathers


func _ready() -> void:
	add_to_group("duck")
	# Material propio: cada pato tiene su cuadro, su dirección y su color
	_material = (sprite.get_surface_override_material(0) as ShaderMaterial).duplicate()
	sprite.set_surface_override_material(0, _material)
	_material.set_shader_parameter("fly_direction", velocity.normalized())
	if golden:
		_material.set_shader_parameter("tint", golden_tint)
	_bob_phase = randf() * TAU
	_time = randf()


func _physics_process(delta: float) -> void:
	_time += delta
	match state:
		FlightState.FLYING:
			var bob := cos(_time * 2.4 + _bob_phase) * bob_height * 2.4 * delta
			global_position += velocity * delta + Vector3.UP * bob
			# 0, 1, 2, 1, 0... (alas arriba, al medio, abajo, al medio)
			var step := int(_time * flap_fps) % 4
			_material.set_shader_parameter("frame", [0, 1, 2, 1][step])
			if Vector2(global_position.x, global_position.z).length() > despawn_radius:
				queue_free()
		FlightState.FALLING:
			velocity.y -= fall_gravity * delta
			velocity.x = move_toward(velocity.x, 0.0, 2.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 2.0 * delta)
			global_position += velocity * delta
			_spin += fall_spin * TAU * delta
			_material.set_shader_parameter("spin", _spin)
			if global_position.y <= ground_height + 0.4:
				global_position.y = ground_height + 0.4
				state = FlightState.DOWN
				_down_left = ground_time
				_material.set_shader_parameter("spin", PI * 0.5)
		FlightState.DOWN:
			_down_left -= delta
			if _down_left <= 0.0:
				var tween := create_tween()
				tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.3)
				tween.tween_callback(queue_free)
				set_physics_process(false)


func is_flying() -> bool:
	return state == FlightState.FLYING


## Le dio una bala del jugador "player_id". Devuelve false si ya estaba cayendo.
func hit(player_id: int, bullet_direction: Vector3) -> bool:
	if state != FlightState.FLYING:
		return false
	state = FlightState.FALLING
	hitbox.set_deferred("monitorable", false)
	hitbox.collision_layer = 0
	velocity = velocity * 0.3 + bullet_direction.normalized() * 3.0 + Vector3.UP * 3.0
	_material.set_shader_parameter("frame", 3)
	feathers.restart()
	feathers.emitting = true
	shot.emit(self, player_id)
	return true


## Brillo según la hora del día (lo pone el ciclo de día y noche).
func set_light(value: float) -> void:
	if _material:
		_material.set_shader_parameter("light", value)
