class_name CpuBrain
extends Node

# Cerebro de la computadora en un nivel (modo un jugador). Cada nivel tiene el
# suyo, que hereda de este. Todos hacen lo mismo en cada cuadro:
#   1. Mirar: el estado del nivel (clavos, piezas, pista, rival...).
#   2. Decidir: qué conviene hacer ahora.
#   3. Actuar: mover la palanca y apretar botones de su CpuInput, igual que
#      una persona con el mando. Nunca toca al jugador directo.
# Qué tan bien juega lo dice "difficulty" (ver CpuDifficulty).
#
# Lo crea el nivel con CpuBrain.start() solo si ese jugador es de la
# computadora. En el online va a correr solo en la compu del anfitrión.

## El "mando" que maneja (es el "input" del jugador).
var input: CpuInput
var difficulty: CpuDifficulty
var rng := RandomNumberGenerator.new()

# Segundos hasta poder volver a decidir (simula el tiempo de reacción)
var _wait: float = 0.0

# Caminar (ver walk_to y steer): puntos del camino y adónde va
var _route: Array[Vector3] = []
var _route_goal: Vector3
# Trabado: cada tanto mira cuánto avanzó; si no avanzó, se corre a un costado
var _stuck_timer: float = 0.0
var _stuck_from: Vector3
var _unstick_left: float = 0.0
var _unstick_dir: Vector3


## Si "player" lo maneja la computadora, prepara "brain" para manejarlo y lo
## agrega a "level". Devuelve false (y no hace nada) si es una persona.
static func start(brain: CpuBrain, level: Node, player: Node) -> bool:
	var cpu_input := player.get("input") as CpuInput
	if cpu_input == null:
		brain.free()
		return false
	brain.input = cpu_input
	brain.difficulty = GameSettings.get_cpu_difficulty()
	brain.name = "Cpu%d" % player.player_id
	level.add_child(brain)
	return true


func _ready() -> void:
	rng.randomize()


## true con probabilidad "probability" (0 a 1).
func chance(probability: float) -> bool:
	return rng.randf() < probability


## Un tiempo de reacción (varía un poco cada vez).
func reaction() -> float:
	return difficulty.reaction_time * rng.randf_range(0.7, 1.3)


## Espera "seconds" antes de la próxima decisión (ver is_waiting).
func wait(seconds: float) -> void:
	_wait = maxf(_wait, seconds)


## Descuenta la espera; true mientras todavía no puede decidir.
func is_waiting(delta: float) -> bool:
	_wait -= delta
	return _wait > 0.0


## Arma (una vez por nivel) una malla de navegación con todo lo fijo que hay
## debajo de "root" (paredes, muebles, cercas), para saber por dónde se puede
## caminar. "skip" = cuerpos fijos que no cuentan porque se mueven (ej: las
## cortadoras). "ground" = piso plano a la altura 0 (X, Z), para los niveles
## donde se camina sin piso con colisión (el patio). "bounds" = solo esa
## zona (para mapas grandes: no se arma malla donde no se puede llegar).
## Tarda unos cuadros en estar lista: hasta entonces find_path devuelve un
## camino vacío.
static func bake_navigation(root: Node3D, agent_radius: float = 0.5, skip: Array[CollisionObject3D] = [],
		ground: Rect2 = Rect2(), bounds: AABB = AABB()) -> void:
	if root.has_node("CpuNavigation"):
		return
	var navmesh := NavigationMesh.new()
	navmesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	navmesh.geometry_collision_mask = 1
	navmesh.cell_size = 0.25
	navmesh.cell_height = 0.25
	navmesh.agent_radius = agent_radius
	navmesh.agent_height = 1.75
	navmesh.agent_max_climb = 0.25
	if bounds.has_volume():
		navmesh.filter_baking_aabb = bounds
	# Lo que se mueve no se cuenta: se lo saca de la capa un momento
	var layers: Array[int] = []
	for body in skip:
		layers.append(body.collision_layer)
		body.collision_layer = 0
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(navmesh, source, root)
	for i in skip.size():
		skip[i].collision_layer = layers[i]
	if ground.has_area():
		var a := Vector3(ground.position.x, 0.0, ground.position.y)
		var b := Vector3(ground.end.x, 0.0, ground.position.y)
		var c := Vector3(ground.end.x, 0.0, ground.end.y)
		var d := Vector3(ground.position.x, 0.0, ground.end.y)
		source.add_faces(PackedVector3Array([a, b, c, a, c, d]), Transform3D.IDENTITY)
	NavigationServer3D.bake_from_source_geometry_data(navmesh, source)
	var region := NavigationRegion3D.new()
	region.name = "CpuNavigation"
	region.navigation_mesh = navmesh
	root.add_child(region)


## Camino caminando de "from" a "to" (puntos del mundo, sin el de partida).
## Vacío si la malla de navegación todavía no está lista o no hay camino.
func find_path(from: Vector3, to: Vector3) -> Array[Vector3]:
	var map := get_viewport().find_world_3d().navigation_map
	var points := NavigationServer3D.map_get_path(map, from, to, true)
	var path: Array[Vector3] = []
	for i in range(1, points.size()):
		path.append(points[i])
	return path


## Arma el camino caminando desde "from" hasta "point" (después, steer dice
## para dónde ir en cada cuadro).
func walk_to(from: Vector3, point: Vector3) -> void:
	_route_goal = point
	_route = find_path(from, point)
	# Si el camino no llega hasta el objetivo (queda un poco afuera de la
	# malla, o la malla todavía no está lista), el último tramo va derecho
	if _route.is_empty() or CpuBrain.flat_distance(_route.back(), point) > 0.4:
		_route.append(point)


func stop_walking() -> void:
	_route.clear()
	_unstick_left = 0.0


func has_route() -> bool:
	return not _route.is_empty()


## Lo que le falta caminar desde "from".
func route_length(from: Vector3) -> float:
	return CpuBrain.path_length(from, _route)


## Hacia dónde caminar ahora (dirección del mundo, largo 1) para seguir el
## camino de walk_to, o cero si ya llegó. "from" y "facing" = dónde está y
## hacia dónde mira el que camina. Si se traba contra algo, se corre un ratito
## para un costado y recalcula el camino.
func steer(from: Vector3, facing: Vector3, delta: float, arrive_distance: float = 0.4) -> Vector3:
	if _unstick_left > 0.0:
		_unstick_left -= delta
		if _unstick_left <= 0.0:
			walk_to(from, _route_goal)
		return _unstick_dir
	while _route.size() > 1 and CpuBrain.flat_distance(from, _route[0]) < 0.6:
		_route.remove_at(0)
	if _route.is_empty() or (_route.size() == 1 and CpuBrain.flat_distance(from, _route[0]) < arrive_distance):
		_stuck_timer = 0.0
		return Vector3.ZERO
	_stuck_timer += delta
	if _stuck_timer >= 1.0:
		if CpuBrain.flat_distance(from, _stuck_from) < 0.5:
			var side := Vector3(-facing.z, 0.0, facing.x) * (1.0 if chance(0.5) else -1.0)
			_unstick_dir = (side - facing * 0.5).normalized()
			_unstick_left = 0.6
		_stuck_timer = 0.0
		_stuck_from = from
	return CpuBrain.flat_to(from, _route[0]).normalized()


## Largo de un camino que arranca en "from".
static func path_length(from: Vector3, path: Array[Vector3]) -> float:
	var length := 0.0
	var previous := from
	for point in path:
		length += CpuBrain.flat_distance(previous, point)
		previous = point
	return length


## Palanca hacia una dirección del mundo (X, Z), vista desde una cámara que
## gira "camera_yaw" (0 = la palanca va derecho en el mundo, como en el patio).
static func world_to_stick(direction: Vector3, camera_yaw: float = 0.0) -> Vector2:
	var local := Basis(Vector3.UP, -camera_yaw) * Vector3(direction.x, 0.0, direction.z)
	return Vector2(local.x, local.z).limit_length(1.0)


## Distancia en el piso (sin la altura).
static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Vector en el piso de "from" a "to" (sin la altura).
static func flat_to(from: Vector3, to: Vector3) -> Vector3:
	return Vector3(to.x - from.x, 0.0, to.z - from.z)
