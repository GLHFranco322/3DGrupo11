class_name HuntCamera
extends ThirdPersonCamera

# Cámara del nivel de los patos: la de tercera persona de siempre, pero por
# encima del hombro (así la mira del centro no tapa al jugador). Apuntando (L2)
# se acerca y hace zoom; con un arma de "primera persona" (el sniper) pasa a
# verse desde los ojos, sin el propio jugador, y el HUD pone la mira.

## Corrimiento a la derecha (por encima del hombro).
@export_range(-3.0, 3.0, 0.05, "suffix:u") var shoulder_offset: float = 0.85
## Distancia al jugador apuntando.
@export_range(0.5, 10.0, 0.1, "suffix:u") var aim_distance: float = 2.2
## Corrimiento a la derecha apuntando.
@export_range(-3.0, 3.0, 0.05, "suffix:u") var aim_shoulder_offset: float = 0.75
## Qué tan rápido entra y sale de apuntar.
@export_range(1.0, 40.0, 0.5) var aim_speed: float = 10.0
## Capa de render del modelo del jugador (la primera persona no la dibuja).
@export_range(1, 20) var own_layer: int = 11

var _aiming: bool = false
var _first_person: bool = false
var _aim_fov: float = 55.0
var _aim_turn_factor: float = 1.0
var _blend: float = 0.0
var _fp_blend: float = 0.0
var _normal_fov: float = 70.0
var _normal_turn_speed: float = 2.8


func _ready() -> void:
	super._ready()
	_normal_fov = camera.fov
	_normal_turn_speed = turn_speed
	camera.h_offset = shoulder_offset


## Apuntar (o dejar de apuntar) con el arma "weapon".
func set_aim(on: bool, weapon: WeaponData) -> void:
	_aiming = on and weapon != null
	if weapon:
		_aim_fov = weapon.aim_fov
		_aim_turn_factor = weapon.aim_turn_factor
		_first_person = weapon.first_person_aim
	if not _aiming:
		_first_person = false


## En primera persona con la mira puesta (el HUD dibuja la mira del sniper).
func is_scoped() -> bool:
	return _fp_blend > 0.9


func is_aiming() -> bool:
	return _aiming


## Rayo del centro de la pantalla: desde dónde sale (con el corrimiento al
## hombro, que mueve la cámara de verdad) y hacia dónde va.
func get_aim_ray() -> Array[Vector3]:
	var view := camera.global_transform
	var origin := view.origin + view.basis.x * camera.h_offset + view.basis.y * camera.v_offset
	return [origin, -view.basis.z]


## Inclinación actual de la cámara (radianes; positivo = mirando hacia arriba).
func get_pitch() -> float:
	return pitch_pivot.rotation.x


func _process(delta: float) -> void:
	turn_speed = _normal_turn_speed * lerpf(1.0, _aim_turn_factor, _blend)
	super._process(delta)
	_blend = move_toward(_blend, 1.0 if _aiming else 0.0, aim_speed * delta)
	_fp_blend = move_toward(_fp_blend, 1.0 if _aiming and _first_person else 0.0, aim_speed * delta)
	var eased := ease(_blend, -2.0)
	var length := lerpf(distance, aim_distance, eased)
	spring_arm.spring_length = lerpf(length, 0.0, _fp_blend)
	camera.h_offset = lerpf(lerpf(shoulder_offset, aim_shoulder_offset, eased), 0.0, _fp_blend)
	camera.fov = lerpf(_normal_fov, _aim_fov, eased)
	# En primera persona: sin demora al seguir y sin dibujar al propio jugador
	var own_bit := 1 << (own_layer - 1)
	if _fp_blend > 0.5:
		global_position = _get_focus() + Vector3.UP * look_height
		camera.cull_mask &= ~own_bit
	else:
		camera.cull_mask |= own_bit
