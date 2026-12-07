class_name Nail
extends Node3D

# Un clavo del nivel de los clavos. Lo crea NailBoard: cae del cielo hasta su
# lugar en la mesa con el ícono de su botón encima, mientras un aro del color
# del botón se cierra sobre el lugar. Llega justo cuando el aro se cerró
# ("land_time"). Si lo martillan se hunde hasta la cabeza; si no, se dobla.
# El origen del nodo es el punto de la mesa donde entra la punta.

enum Phase { FALLING, STANDING, DRIVEN, BENT }

# Medidas del clavo (grande, de caricatura). El origen del cuerpo es la punta.
const TIP := 0.045
const SHAFT := 0.22
const RADIUS := 0.017
const HEAD_RADIUS := 0.042
const HEAD := 0.022
## Altura del cuerpo apoyado: la punta entró un poco en la mesa.
const LANDED_Y := -0.035
## Altura del cuerpo martillado: solo queda la cabeza.
const DRIVEN_Y := -(TIP + SHAFT) + 0.004

var button: int = 0
var spot: int = 0
## Momento (reloj de la ronda) en que llega a la mesa.
var land_time: float = 0.0
var fall_time: float = 1.0
var state: Phase = Phase.FALLING

var _drop_height: float = 1.4
var _approach_scale: float = 3.0
var _pivot: Node3D
var _body: Node3D
var _badge: Sprite3D
var _ring: MeshInstance3D
var _metal: StandardMaterial3D


## Arma el clavo. "metal" se copia (al doblarse se oscurece solo este).
func setup(nail_button: int, nail_spot: int, nail_land_time: float, nail_fall_time: float,
		drop_height: float, approach_scale: float, metal: StandardMaterial3D, ring_material: Material) -> void:
	button = nail_button
	spot = nail_spot
	land_time = nail_land_time
	fall_time = maxf(nail_fall_time, 0.05)
	_drop_height = drop_height
	_approach_scale = approach_scale
	_metal = metal.duplicate() as StandardMaterial3D

	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	_body = Node3D.new()
	_body.name = "Body"
	_pivot.add_child(_body)
	_body.position.y = _drop_height

	var tip := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = RADIUS
	cone.bottom_radius = 0.0
	cone.height = TIP
	cone.radial_segments = 12
	cone.material = _metal
	tip.mesh = cone
	tip.position.y = TIP * 0.5
	_body.add_child(tip)

	var shaft := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = RADIUS
	cylinder.bottom_radius = RADIUS
	cylinder.height = SHAFT
	cylinder.radial_segments = 12
	cylinder.material = _metal
	shaft.mesh = cylinder
	shaft.position.y = TIP + SHAFT * 0.5
	_body.add_child(shaft)

	var head := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = HEAD_RADIUS
	disc.bottom_radius = HEAD_RADIUS
	disc.height = HEAD
	disc.radial_segments = 16
	disc.material = _metal
	head.mesh = disc
	head.position.y = TIP + SHAFT + HEAD * 0.5
	_body.add_child(head)

	# El botón que hay que apretar, siempre mirando a la cámara
	_badge = Sprite3D.new()
	_badge.name = "Badge"
	_badge.texture = NailButtons.icon(button)
	_badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_badge.no_depth_test = true
	_badge.render_priority = 3
	_badge.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if _badge.texture:
		_badge.pixel_size = 0.13 / _badge.texture.get_height()
	_badge.position.y = TIP + SHAFT + HEAD + 0.1
	_body.add_child(_badge)

	# Aro que se cierra sobre el lugar donde va a caer
	_ring = MeshInstance3D.new()
	_ring.name = "Approach"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.075
	torus.outer_radius = 0.092
	torus.rings = 32
	torus.material = ring_material
	_ring.mesh = torus
	_ring.position.y = 0.006
	add_child(_ring)


## Sigue la caída según el reloj de la partida. Devuelve true el cuadro en que
## llega a la mesa.
func update(clock: float) -> bool:
	if state != Phase.FALLING:
		return false
	var progress := clampf((clock - (land_time - fall_time)) / fall_time, 0.0, 1.0)
	# Baja a velocidad pareja (como en Guitar Hero), así se calcula el momento
	_body.position.y = lerpf(_drop_height, LANDED_Y, progress)
	_ring.scale = Vector3.ONE * lerpf(_approach_scale, 1.0, progress)
	if clock < land_time:
		return false
	state = Phase.STANDING
	_body.position.y = LANDED_Y
	_ring.visible = false
	# Tiembla un poquito al clavarse de punta
	var tween := create_tween()
	tween.tween_property(_pivot, "rotation:z", 0.12, 0.05)
	tween.tween_property(_pivot, "rotation:z", -0.07, 0.07)
	tween.tween_property(_pivot, "rotation:z", 0.0, 0.08)
	return true


## Todavía se puede martillar (no lo martillaron ni se dobló).
func is_pending() -> bool:
	return state == Phase.FALLING or state == Phase.STANDING


## Lo martillaron: se hunde hasta la cabeza. "delay" = lo que tarda en bajar el martillo.
func drive(delay: float, linger: float) -> void:
	state = Phase.DRIVEN
	_ring.visible = false
	_badge.visible = false
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_property(_pivot, "rotation:z", 0.0, 0.01)
	tween.tween_property(_body, "position:y", DRIVEN_Y, 0.05).set_ease(Tween.EASE_IN)
	tween.tween_property(_body, "scale", Vector3(1.25, 0.8, 1.25), 0.05)
	tween.tween_property(_body, "scale", Vector3.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(linger)
	tween.tween_callback(_pop_out)


## No lo martillaron a tiempo (o le erraron): se dobla y se cae de costado.
func bend(linger: float) -> void:
	state = Phase.BENT
	_ring.visible = false
	_badge.visible = false
	_metal.albedo_color = _metal.albedo_color.darkened(0.45)
	# Si todavía estaba cayendo, se termina de clavar de punta
	_body.position.y = LANDED_Y
	var side := 1.0 if spot % 2 == 0 else -1.0
	var tween := create_tween()
	tween.tween_property(_pivot, "rotation:z", side * 1.25, 0.25).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_interval(linger)
	tween.tween_callback(_pop_out)


## Altura de la cabeza del clavo ahora (para ubicar el martillo y los carteles).
func get_head_height() -> float:
	return _body.position.y + TIP + SHAFT + HEAD


# Se achica con un pop y se borra
func _pop_out() -> void:
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ONE * 1.2, 0.08)
	tween.tween_property(self, "scale", Vector3.ONE * 0.001, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)
