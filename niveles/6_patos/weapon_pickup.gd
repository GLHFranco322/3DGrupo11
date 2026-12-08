class_name WeaponPickup
extends Node3D

# Un lugar del bosque donde aparece un arma: flota girando sobre un aro de
# luz. Se agarra con ✕ estando cerca (ver HuntPlayer). Después de agarrarla,
# al rato aparece otra (al azar entre "Weapons", con su peso).

signal taken(pickup: WeaponPickup, player_id: int)

## Armas que pueden aparecer.
@export var weapons: Array[WeaponData] = []
## Probabilidad relativa de cada arma (mismo orden que "Weapons").
@export var weights: PackedFloat32Array = []
## Segundos hasta que aparece otra arma después de agarrarla.
@export var respawn_time: Vector2 = Vector2(12.0, 20.0)
## Distancia para agarrarla.
@export_range(0.5, 5.0, 0.1, "suffix:u") var pickup_distance: float = 2.0
@export_group("Cómo se ve")
@export var ring_color: Color = Color(1.0, 0.85, 0.3, 0.45)
## Radio del aro de luz del piso.
@export_range(0.1, 5.0, 0.05, "suffix:u") var ring_radius: float = 0.9
## Altura a la que flota el arma.
@export_range(0.0, 5.0, 0.05, "suffix:u") var float_height: float = 0.9
## Cuánto sube y baja.
@export_range(0.0, 2.0, 0.01, "suffix:u") var bob_height: float = 0.12
## Vueltas por segundo (en radianes).
@export_range(0.0, 10.0, 0.1) var spin_speed: float = 1.6
## Tamaño del arma respecto a la de la mano (más grande se ve de lejos).
@export_range(0.1, 5.0, 0.05) var model_scale: float = 1.8

## Arma que hay ahora (null = vacío, esperando la próxima).
var weapon: WeaponData = null
var rng: RandomNumberGenerator

var _wait: float = 0.0
var _model: Node3D
var _holder: Node3D
var _ring: MeshInstance3D
var _time: float = 0.0


func _ready() -> void:
	add_to_group("weapon_pickup")
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	_holder = Node3D.new()
	add_child(_holder)
	_build_ring()


func _process(delta: float) -> void:
	_time += delta
	if weapon == null:
		_wait -= delta
		if _wait <= 0.0:
			spawn()
		return
	_holder.position.y = float_height + sin(_time * 2.5) * bob_height
	_holder.rotation.y += spin_speed * delta
	_ring.scale = Vector3.ONE * (1.0 + sin(_time * 4.0) * 0.06)


## Pone un arma (la que se pase o una al azar).
func spawn(data: WeaponData = null) -> void:
	if data == null:
		data = _pick_random()
	if data == null:
		return
	weapon = data
	if _model:
		_model.queue_free()
	_model = HuntWeaponModel.build(data)
	# Más grande que en la mano, para verla de lejos
	_model.scale = Vector3.ONE * model_scale
	_model.rotation.x = deg_to_rad(-20.0)
	_holder.add_child(_model)
	_holder.scale = Vector3.ONE * 0.01
	create_tween().tween_property(_holder, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_ring.visible = true


## Arranca vacío: el arma aparece al rato.
func start_empty() -> void:
	weapon = null
	_wait = rng.randf_range(respawn_time.x, respawn_time.y)


func is_available() -> bool:
	return weapon != null


## La agarra el jugador: devuelve el arma y deja el lugar vacío por un rato.
func take(player_id: int) -> WeaponData:
	var data := weapon
	if data == null:
		return null
	weapon = null
	if _model:
		_model.queue_free()
		_model = null
	_ring.visible = false
	_wait = rng.randf_range(respawn_time.x, respawn_time.y)
	taken.emit(self, player_id)
	return data


func _pick_random() -> WeaponData:
	if weapons.is_empty():
		return null
	var total := 0.0
	for i in weapons.size():
		total += weights[i] if i < weights.size() else 1.0
	var roll := rng.randf() * total
	for i in weapons.size():
		roll -= weights[i] if i < weights.size() else 1.0
		if roll <= 0.0:
			return weapons[i]
	return weapons.back()


func _build_ring() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = ring_radius * 0.83
	torus.outer_radius = ring_radius
	torus.rings = 24
	torus.ring_segments = 6
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = ring_color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = material
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.position.y = 0.05
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
