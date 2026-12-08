@tool
class_name HuntForest
extends Node3D

# El bosque del nivel de los patos. Todo lo que hay se edita en el editor:
# - "Arboles", "ArbolesDeAfuera", "Rocas" y "Arbustos": un nodo HuntProp por
#   cosa (mover, rotar, escalar, duplicar o borrar como cualquier nodo).
# - "Salida1" y "Salida2": dónde arranca cada jugador (mira hacia su -Z, la
#   flecha azul del gizmo al revés).
# - "LugaresDeArmas": un Marker3D por lugar donde aparecen armas.
#
# El botón "Generar bosque nuevo" (grupo "Generar") arma uno al azar con los
# valores de ese grupo, reemplazando el actual: sirve para arrancar y
# después retocarlo a mano.
#
# Al jugar, además, pone el piso, las paredes invisibles del borde y el pasto
# (al azar, con su semilla), y junta los modelos iguales en un MultiMesh para
# que se dibujen rápido.

const MODELS := "res://assets/escenario/naturaleza/árboles - piedras - pasto/Assets/gltf/"
const TREES := "Arboles"
const OUTER_TREES := "ArbolesDeAfuera"
const ROCKS := "Rocas"
const BUSHES := "Arbustos"
const PICKUPS := "LugaresDeArmas"

@export_group("Área")
## Mitad del lado del área de juego (las paredes invisibles van en el borde).
@export_range(10.0, 200.0, 1.0, "suffix:u") var area_half_size: float = 45.0:
	set(value):
		area_half_size = value
		if Engine.is_editor_hint() and is_inside_tree():
			_build_ground()
## Cuánto sigue el piso afuera del área (donde están los árboles de decoración).
@export_range(0.0, 100.0, 1.0, "suffix:u") var outer_depth: float = 22.0
## Alto de las paredes invisibles del borde.
@export_range(1.0, 100.0, 1.0, "suffix:u") var wall_height: float = 40.0

@export_group("Piso")
@export var ground_color: Color = Color(0.36, 0.52, 0.24):
	set(value):
		ground_color = value
		if Engine.is_editor_hint() and is_inside_tree():
			_build_ground()
@export var ground_color_variation: Color = Color(0.3, 0.42, 0.2):
	set(value):
		ground_color_variation = value
		if Engine.is_editor_hint() and is_inside_tree():
			_build_ground()
## Tamaño de las manchas del piso (más grande = manchas más grandes).
@export_range(1.0, 200.0, 1.0, "suffix:u") var ground_patch_size: float = 24.0

@export_group("Pasto")
## Matas de pasto (decoración, se reparten al azar al jugar).
@export_range(0, 20000) var grass_count: int = 3000
## Tamaño de cada mata (mínimo y máximo).
@export var grass_scale: Vector2 = Vector2(0.6, 1.1)
@export var grass_seed: int = 1
@export var grass_models: Array[PackedScene] = []

@export_group("Dibujo")
## Junta los modelos iguales en un MultiMesh al jugar (mucho más rápido).
@export var batch_props: bool = true

@export_group("Generar")
@export_tool_button("Generar bosque nuevo (reemplaza el actual)", "RandomNumberGenerator") var generate_button: Callable = generate
@export_tool_button("Borrar bosque", "Remove") var clear_button: Callable = clear_forest
## Semilla del bosque que se genera. Otra semilla = otro bosque.
@export var map_seed: int = 6
@export_range(0, 600) var tree_count: int = 120
## Distancia mínima entre árboles.
@export_range(1.0, 20.0, 0.5, "suffix:u") var tree_spacing: float = 5.0
## Altura de los árboles (mínima y máxima).
@export var tree_height: Vector2 = Vector2(8.0, 15.0)
## Radio del tronco que choca, para un árbol de 10 de alto.
@export_range(0.1, 2.0, 0.05, "suffix:u") var trunk_radius: float = 0.45
## Árboles de decoración afuera del área (no se puede llegar).
@export_range(0, 1000) var outer_tree_count: int = 170
@export_range(0, 20) var clearing_count: int = 5
## Radio de los claros sin árboles (mínimo y máximo).
@export var clearing_radius: Vector2 = Vector2(7.0, 11.0)
## Radio sin árboles alrededor de donde sale cada jugador.
@export_range(0.0, 30.0, 0.5, "suffix:u") var spawn_clearing: float = 9.0
## Distancia de cada salida a su rincón.
@export_range(1.0, 30.0, 0.5, "suffix:u") var spawn_inset: float = 6.0
@export_range(0, 300) var rock_count: int = 36
@export_range(0, 600) var bush_count: int = 110
## Lugares donde aparecen armas.
@export_range(0, 40) var pickup_spot_count: int = 12
## Distancia mínima entre lugares de armas.
@export_range(1.0, 50.0, 0.5, "suffix:u") var pickup_spacing: float = 13.0
@export var tree_models: Array[PackedScene] = []
@export var rock_models: Array[PackedScene] = []
## Rocas grandes (chocan y sirven para cubrirse).
@export var big_rock_models: Array[PackedScene] = []
@export var bush_models: Array[PackedScene] = []

var _rng := RandomNumberGenerator.new()
var _ground_preview: MeshInstance3D
var _built := false


func _ready() -> void:
	if Engine.is_editor_hint():
		_build_ground()
		return
	build()


## Arma lo que se agrega al jugar (piso, paredes, pasto) y junta los modelos.
func build() -> void:
	if _built or Engine.is_editor_hint():
		return
	_built = true
	_fill_default_models()
	_build_ground()
	_build_walls()
	_build_grass()
	if batch_props:
		_batch_props()


## Dónde sale cada jugador (el marcador "Salida1" o "Salida2").
func get_spawn_transform(player_id: int) -> Transform3D:
	var marker := get_node_or_null("Salida%d" % player_id) as Node3D
	if marker:
		return Transform3D(marker.global_basis.orthonormalized(), marker.global_position)
	# Sin marcador: en rincones opuestos, mirando al centro
	var corner := area_half_size - spawn_inset
	var side := -1.0 if player_id == 1 else 1.0
	var spot := Vector3(corner * side, 0.0, corner * side)
	return Transform3D(Basis(Vector3.UP, atan2(spot.x, spot.z)), spot)


## Lugares donde aparecen las armas (los marcadores de "LugaresDeArmas").
func get_pickup_spots() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	var holder := get_node_or_null(PICKUPS)
	if holder:
		for child in holder.get_children():
			if child is Node3D:
				spots.append((child as Node3D).global_position)
	return spots


## Rectángulo del área de juego.
func get_area_rect() -> Rect2:
	return Rect2(-area_half_size, -area_half_size, area_half_size * 2.0, area_half_size * 2.0)


# --- Al jugar -------------------------------------------------------------------

func _build_ground() -> void:
	if _ground_preview:
		_ground_preview.queue_free()
		_ground_preview = null
	var size := (area_half_size + outer_depth + 10.0) * 2.0
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.02
	var ramp := Gradient.new()
	ramp.set_color(0, ground_color_variation)
	ramp.set_color(1, ground_color)
	var texture := NoiseTexture2D.new()
	texture.noise = noise
	texture.seamless = true
	texture.color_ramp = ramp
	texture.width = 256
	texture.height = 256
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.uv1_scale = Vector3(size / ground_patch_size, size / ground_patch_size, 1.0)
	material.roughness = 1.0
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	plane.material = material
	var mesh := MeshInstance3D.new()
	mesh.mesh = plane
	if Engine.is_editor_hint():
		# En el editor solo se ve (no se guarda en la escena)
		_ground_preview = mesh
		add_child(mesh, false, Node.INTERNAL_MODE_FRONT)
		return
	var body := StaticBody3D.new()
	body.name = "Ground"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size, 2.0, size)
	shape.shape = box
	shape.position = Vector3.DOWN
	body.add_child(shape)
	body.add_child(mesh)
	add_child(body)


# Paredes invisibles en el borde del área
func _build_walls() -> void:
	var body := StaticBody3D.new()
	body.name = "Walls"
	var length := area_half_size * 2.0 + 2.0
	for i in 4:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(length, wall_height, 1.0)
		shape.shape = box
		var turn := Basis(Vector3.UP, i * PI * 0.5)
		shape.transform = Transform3D(turn, turn * Vector3(0.0, wall_height * 0.5, area_half_size + 0.5))
		body.add_child(shape)
	add_child(body)


func _build_grass() -> void:
	if grass_models.is_empty() or grass_count <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = grass_seed
	var transforms: Dictionary = {}
	var half := area_half_size + outer_depth * 0.5
	for i in grass_count:
		var scene: PackedScene = grass_models[rng.randi_range(0, grass_models.size() - 1)]
		var spot := Vector3(rng.randf_range(-half, half), 0.0, rng.randf_range(-half, half))
		var rotated := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(grass_scale.x, grass_scale.y))
		if not transforms.has(scene):
			transforms[scene] = []
		transforms[scene].append(Transform3D(rotated, spot))
	for scene in transforms:
		_add_multimesh(scene, transforms[scene], false)


# Todos los HuntProp con el mismo modelo se dibujan juntos
func _batch_props() -> void:
	var groups: Dictionary = {}
	var to_local := global_transform.affine_inverse()
	for prop in _find_props(self):
		if prop.model == null:
			continue
		var key := [prop.model, prop.cast_shadow]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(to_local * prop.global_transform)
		prop.remove_model()
	for key in groups:
		_add_multimesh(key[0], groups[key], key[1])


func _find_props(node: Node) -> Array[HuntProp]:
	var result: Array[HuntProp] = []
	for child in node.get_children():
		if child is HuntProp:
			result.append(child)
		result.append_array(_find_props(child))
	return result


func _add_multimesh(scene: PackedScene, transforms: Array, shadows: bool) -> void:
	for entry in HuntProp.get_meshes(scene):
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = entry[0]
		multimesh.instance_count = transforms.size()
		for i in transforms.size():
			multimesh.set_instance_transform(i, transforms[i] * entry[1])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)


# --- Generar (botón del inspector) ----------------------------------------------

## Saca los árboles, rocas, arbustos, salidas y lugares de armas.
func clear_forest() -> void:
	for child_name in [TREES, OUTER_TREES, ROCKS, BUSHES, PICKUPS, "Salida1", "Salida2"]:
		var child := get_node_or_null(child_name)
		if child:
			remove_child(child)
			child.free()


## Arma un bosque nuevo al azar (con "Map Seed") y lo deja en la escena.
func generate() -> void:
	clear_forest()
	_fill_default_models()
	if map_seed == 0:
		_rng.randomize()
	else:
		_rng.seed = map_seed
	var scene_owner: Node = owner if owner else self
	if Engine.is_editor_hint() and is_inside_tree() and get_tree().edited_scene_root:
		scene_owner = get_tree().edited_scene_root

	# Salidas en rincones opuestos, mirando al centro
	var spawns: Array[Vector3] = []
	for id in [1, 2]:
		var side := -1.0 if id == 1 else 1.0
		var corner := area_half_size - spawn_inset
		var marker := Marker3D.new()
		marker.name = "Salida%d" % id
		marker.position = Vector3(corner * side, 0.0, corner * side)
		marker.rotation.y = atan2(marker.position.x, marker.position.z)
		marker.gizmo_extents = 1.5
		_add(self, marker, scene_owner)
		spawns.append(marker.position)

	# Claros
	var clearings: Array[Vector3] = spawns.duplicate()
	var clearing_radii: Array[float] = [spawn_clearing, spawn_clearing]
	for i in clearing_count:
		for attempt in 30:
			var spot := _random_point(area_half_size * 0.75)
			if _distance_to_any(spot, clearings) > clearing_radius.y * 1.2:
				clearings.append(spot)
				clearing_radii.append(_rng.randf_range(clearing_radius.x, clearing_radius.y))
				break

	# Lugares de armas: primero uno en cada claro, después sueltos
	var pickups: Array[Vector3] = []
	var candidates: Array[Vector3] = clearings.slice(2)
	for attempt in 400:
		if pickups.size() >= pickup_spot_count:
			break
		var spot: Vector3 = candidates.pop_front() if not candidates.is_empty() else _random_point(area_half_size - 4.0)
		if _distance_to_any(spot, pickups) < pickup_spacing or _distance_to_any(spot, spawns) < spawn_clearing + 4.0:
			continue
		pickups.append(spot)
	var pickup_holder := _container(PICKUPS, scene_owner)
	for i in pickups.size():
		var marker := Marker3D.new()
		marker.name = "Lugar%02d" % (i + 1)
		marker.position = pickups[i]
		marker.gizmo_extents = 1.0
		_add(pickup_holder, marker, scene_owner)

	# Árboles
	var trees: Array[Vector3] = []
	var tree_holder := _container(TREES, scene_owner)
	var tries := 0
	while trees.size() < tree_count and tries < tree_count * 40 and not tree_models.is_empty():
		tries += 1
		var spot := _random_point(area_half_size - 1.0)
		var in_clearing := false
		for c in clearings.size():
			if spot.distance_to(clearings[c]) < clearing_radii[c]:
				in_clearing = true
				break
		if in_clearing or _distance_to_any(spot, trees) < tree_spacing or _distance_to_any(spot, pickups) < 3.5:
			continue
		trees.append(spot)
		var model := _pick(tree_models)
		var height := _rng.randf_range(tree_height.x, tree_height.y)
		var prop := _make_prop("Arbol%03d" % trees.size(), model, spot, height / maxf(HuntProp.get_bounds(model).end.y, 0.1))
		prop.collision = HuntProp.Collision.TRUNK
		prop.trunk_radius = snappedf(trunk_radius * height / 10.0, 0.01)
		_add(tree_holder, prop, scene_owner)

	# Árboles de afuera (decoración)
	var outer_holder := _container(OUTER_TREES, scene_owner)
	for i in outer_tree_count:
		if tree_models.is_empty():
			break
		var along := _rng.randf_range(-area_half_size - outer_depth, area_half_size + outer_depth)
		var out := area_half_size + _rng.randf_range(2.0, outer_depth)
		var spot := Basis(Vector3.UP, _rng.randi_range(0, 3) * PI * 0.5) * Vector3(along, 0.0, out)
		var model := _pick(tree_models)
		var height := _rng.randf_range(tree_height.x, tree_height.y * 1.2)
		var prop := _make_prop("Afuera%03d" % (i + 1), model, spot, height / maxf(HuntProp.get_bounds(model).end.y, 0.1))
		prop.canopy = false
		_add(outer_holder, prop, scene_owner)

	# Rocas (una de cada tres, grande y sólida)
	var rock_holder := _container(ROCKS, scene_owner)
	for i in rock_count:
		var big := i % 3 == 0 and not big_rock_models.is_empty()
		var list := big_rock_models if big else rock_models
		if list.is_empty():
			continue
		for attempt in 20:
			var spot := _random_point(area_half_size - 2.0)
			if _distance_to_any(spot, trees) < 2.5 or _distance_to_any(spot, pickups) < 3.5 or _distance_to_any(spot, spawns) < 5.0:
				continue
			var model := _pick(list)
			var factor := _rng.randf_range(1.0, 1.6) if big else _rng.randf_range(1.5, 3.5)
			var prop := _make_prop("Roca%03d" % (i + 1), model, spot, factor)
			if HuntProp.get_bounds(model).size.y * factor > 0.7:
				prop.collision = HuntProp.Collision.BOX
			_add(rock_holder, prop, scene_owner)
			break

	# Arbustos: la mitad al pie de algún árbol
	var bush_holder := _container(BUSHES, scene_owner)
	for i in bush_count:
		if bush_models.is_empty():
			break
		var spot: Vector3
		if i % 2 == 0 and not trees.is_empty():
			spot = trees[_rng.randi_range(0, trees.size() - 1)] + Basis(Vector3.UP, _rng.randf() * TAU) * Vector3(0.0, 0.0, _rng.randf_range(1.8, 3.5))
		else:
			spot = _random_point(area_half_size - 1.0)
		if _distance_to_any(spot, pickups) < 2.5 or _distance_to_any(spot, spawns) < 4.0:
			continue
		_add(bush_holder, _make_prop("Arbusto%03d" % (i + 1), _pick(bush_models), spot, _rng.randf_range(1.2, 2.2)), scene_owner)


func _container(container_name: String, scene_owner: Node) -> Node3D:
	var holder := Node3D.new()
	holder.name = container_name
	_add(self, holder, scene_owner)
	return holder


func _add(parent: Node, node: Node, scene_owner: Node) -> void:
	parent.add_child(node)
	node.owner = scene_owner


func _make_prop(prop_name: String, model: PackedScene, spot: Vector3, factor: float) -> HuntProp:
	var prop := HuntProp.new()
	prop.name = prop_name
	prop.model = model
	prop.transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * snappedf(factor, 0.01)), spot)
	return prop


func _pick(list: Array[PackedScene]) -> PackedScene:
	return list[_rng.randi_range(0, list.size() - 1)]


func _random_point(half: float) -> Vector3:
	return Vector3(snappedf(_rng.randf_range(-half, half), 0.01), 0.0, snappedf(_rng.randf_range(-half, half), 0.01))


func _distance_to_any(spot: Vector3, points: Array[Vector3]) -> float:
	var best := INF
	for p in points:
		best = minf(best, p.distance_to(spot))
	return best


# Si las listas de modelos están vacías, usa los del pack de KayKit
func _fill_default_models() -> void:
	if tree_models.is_empty():
		tree_models = _models(["Tree_1_A", "Tree_1_B", "Tree_1_C", "Tree_2_A", "Tree_2_C", "Tree_2_E", "Tree_3_A",
				"Tree_3_B", "Tree_3_C", "Tree_4_A", "Tree_4_B", "Tree_4_C", "Tree_Bare_1_B", "Tree_Bare_2_B"])
	if rock_models.is_empty():
		rock_models = _models(["Rock_1_A", "Rock_1_D", "Rock_1_H", "Rock_2_A", "Rock_2_D", "Rock_3_A", "Rock_3_D"])
	if big_rock_models.is_empty():
		big_rock_models = _models(["Rock_3_K", "Rock_3_M", "Rock_3_Q"])
	if bush_models.is_empty():
		bush_models = _models(["Bush_1_C", "Bush_2_A", "Bush_2_C", "Bush_2_E", "Bush_4_A", "Bush_4_C", "Bush_4_E"])
	if grass_models.is_empty():
		grass_models = _models(["Grass_1_A", "Grass_1_C", "Grass_2_A", "Grass_2_B", "Grass_2_D"])


func _models(names: Array) -> Array[PackedScene]:
	var list: Array[PackedScene] = []
	for n in names:
		var path: String = MODELS + n + "_Color1.gltf"
		if ResourceLoader.exists(path):
			list.append(load(path))
	return list
