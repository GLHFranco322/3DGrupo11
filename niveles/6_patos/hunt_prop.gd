@tool
class_name HuntProp
extends Node3D

# Un árbol, una roca o un arbusto del bosque de los patos. Se ve en el editor:
# moverlo, rotarlo, escalarlo (gizmo de escala), duplicarlo o borrarlo como
# cualquier nodo. Cambiar "Model" cambia el modelo.
#
# Al jugar arma sus colisiones según "Collision":
# - TRUNK (árboles): un tronco que choca y, con "Canopy", una copa que frena
#   las balas (los jugadores la atraviesan);
# - BOX (rocas grandes): una caja del tamaño del modelo;
# - NONE (arbustos, piedritas): nada.
# El bosque (HuntForest) después junta todos los modelos iguales en un solo
# MultiMesh para que se dibujen rápido.

enum Collision { NONE, TRUNK, BOX }

## Capa de física de las copas: frenan balas, pero los jugadores las atraviesan.
const CANOPY_LAYER := 11

## Modelo (.gltf / .glb / .tscn).
@export var model: PackedScene:
	set(value):
		model = value
		if is_inside_tree():
			_build_model()
@export var collision: Collision = Collision.NONE
## Radio del tronco que choca (en metros, ya con la escala del nodo).
@export_range(0.05, 3.0, 0.05, "suffix:u") var trunk_radius: float = 0.5
## La copa frena las balas (solo árboles).
@export var canopy: bool = true
## Tamaño de la copa respecto al ancho del modelo.
@export_range(0.05, 1.0, 0.01) var canopy_size: float = 0.33
## Altura del centro de la copa respecto al alto del modelo.
@export_range(0.0, 1.0, 0.01) var canopy_height: float = 0.68
## Tamaño de la caja que choca respecto al modelo (rocas).
@export_range(0.1, 1.5, 0.05) var box_size: float = 0.8
## Proyecta sombra.
@export var cast_shadow: bool = true


var _model_node: Node3D


func _ready() -> void:
	_build_model()
	if not Engine.is_editor_hint():
		_build_collision()


## Mallas del modelo con su transformación dentro del modelo.
static func get_meshes(scene: PackedScene) -> Array:
	if scene == null:
		return []
	# Se guardan en el mismo modelo (metadato), así se calculan una sola vez
	if not scene.has_meta(&"_hunt_meshes"):
		var list := []
		var instance := scene.instantiate()
		_collect_meshes(instance, Transform3D.IDENTITY, list)
		instance.free()
		scene.set_meta(&"_hunt_meshes", list)
	return scene.get_meta(&"_hunt_meshes")


## Caja que ocupa el modelo (sin la escala del nodo).
static func get_bounds(scene: PackedScene) -> AABB:
	var bounds := AABB()
	var first := true
	for entry in get_meshes(scene):
		var box: AABB = entry[1] * (entry[0] as Mesh).get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds


static func _collect_meshes(node: Node, parent: Transform3D, list: Array) -> void:
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		list.append([(node as MeshInstance3D).mesh, xf])
	for child in node.get_children():
		_collect_meshes(child, xf, list)


## Saca el modelo visible (el bosque lo dibuja con MultiMesh).
func remove_model() -> void:
	if _model_node:
		_model_node.queue_free()
		_model_node = null


# El modelo va como hijo interno: se ve, pero no se guarda en la escena
func _build_model() -> void:
	if _model_node:
		_model_node.queue_free()
		_model_node = null
	if model == null:
		return
	_model_node = model.instantiate() as Node3D
	add_child(_model_node, false, Node.INTERNAL_MODE_FRONT)
	if not cast_shadow:
		for node in _model_node.find_children("*", "GeometryInstance3D", true, false):
			(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_collision() -> void:
	if model == null or collision == Collision.NONE:
		return
	var bounds := get_bounds(model)
	var node_scale := global_basis.get_scale()
	var body := StaticBody3D.new()
	body.name = "Collision"
	# Hijos comunes (sin dueño: no se guardan): la malla de navegación de la CPU los ve
	add_child(body)
	match collision:
		Collision.TRUNK:
			var height := bounds.end.y * node_scale.y
			var trunk := CollisionShape3D.new()
			var cylinder := CylinderShape3D.new()
			cylinder.radius = trunk_radius
			cylinder.height = height
			trunk.shape = cylinder
			_place_unscaled(body, trunk, Vector3.UP * height * 0.5)
			if canopy:
				var top_body := StaticBody3D.new()
				top_body.name = "Canopy"
				top_body.collision_layer = 1 << (CANOPY_LAYER - 1)
				top_body.collision_mask = 0
				add_child(top_body)
				var top := CollisionShape3D.new()
				var sphere := SphereShape3D.new()
				sphere.radius = maxf(bounds.size.x * node_scale.x, bounds.size.z * node_scale.z) * canopy_size
				top.shape = sphere
				_place_unscaled(top_body, top, Vector3.UP * height * canopy_height)
		Collision.BOX:
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = bounds.size * node_scale * Vector3(box_size, 1.0, box_size)
			shape.shape = box
			var center := bounds.get_center() * node_scale
			_place_unscaled(body, shape, center)


# Las formas de colisión no se llevan bien con escalas: el cuerpo queda sin
# escala (misma posición y giro que el nodo) y la forma ya viene medida
func _place_unscaled(body: StaticBody3D, shape: CollisionShape3D, local_offset: Vector3) -> void:
	body.top_level = true
	body.global_transform = Transform3D(global_basis.orthonormalized(), global_position)
	shape.position = local_offset
	body.add_child(shape)
