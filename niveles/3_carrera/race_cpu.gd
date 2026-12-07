class_name RaceCpu
extends CpuBrain

# La computadora en la carrera de carretillas. Maneja con la palanca y los
# botones, como una persona:
#   - Sigue la pista mirando un punto adelante (más lejos cuanto más rápido va).
#   - Elige por qué parte de la calle ir: esquiva los huecos, las rejas y los
#     pozos, y se tira para el lado de los items y las rampas de turbo. Con
#     menos precisión mira menos lejos, así que a veces esquiva tarde.
#   - Afloja en las curvas cerradas y, si se traba contra algo, sale marcha atrás.
#   - Usa los items cuando sirven (la cortadora si el rival va adelante, el pozo
#     si viene atrás, la caña si está a tiro) y agarra al rival si lo tiene al lado.
#   - Si la agarran, aprieta □ rápido para soltarse; si se cae, vuelve
#     caminando a la carretilla y se sube.

## Corredor que maneja y pista (los pone el nivel).
var racer: Racer
var track: Path3D

# Distancia al centro de la calle por donde quiere ir (+ = derecha)
var _lateral: float = 0.0
var _plan_timer: float = 0.0
var _stuck_time: float = 0.0
var _reverse_left: float = 0.0
var _reverse_steer: float = 0.0
var _mash_timer: float = 0.0
var _item_time: float = 0.0
var _wobble: float = 0.0
# Lo que hay en la pista (se busca cada tanto, no en cada cuadro)
var _pickups: Array[Node3D] = []
var _pits: Array[Node3D] = []

const LANES := [-5.0, -3.5, -2.0, 0.0, 2.0, 3.5, 5.0]
# Medio ancho de la carretilla más un margen, para esquivar
const BODY_MARGIN := 1.6


func _physics_process(delta: float) -> void:
	if racer == null or track == null or not racer.controls_enabled:
		input.release_all()
		return
	_wobble += delta
	if racer.grabbed_by:
		_struggle(delta)
		return
	match racer.state:
		Racer.Mode.RIDING:
			_plan_timer -= delta
			if _plan_timer <= 0.0:
				_plan_timer = 0.25
				_scan()
				_lateral = _choose_lateral()
			_drive(delta)
			_use_item(delta)
			_try_grab()
		Racer.Mode.ON_FOOT:
			_walk_back()
		_:
			input.release_all()


# --- Manejar ------------------------------------------------------------------

func _drive(delta: float) -> void:
	var pos := racer.barrow.global_position
	var offset := _offset_of(pos)
	var speed := racer.get_speed()
	var look := 5.0 + maxf(speed, 0.0) * 0.45
	var target := _point(offset + look, _lateral)
	var forward := racer.get_forward()
	var to_target := CpuBrain.flat_to(pos, target)
	var angle := forward.signed_angle_to(to_target, Vector3.UP)

	# Trabado (contra una pared, un cono) o mirando para atrás: marcha atrás
	if _reverse_left > 0.0:
		_reverse_left -= delta
		input.hold("accelerate", false)
		input.hold("reverse", true)
		input.set_stick(Vector2(_reverse_steer, 0.0))
		return
	if absf(speed) < 1.0:
		_stuck_time += delta
	else:
		_stuck_time = 0.0
	if _stuck_time > 1.2 or (absf(angle) > 2.4 and speed < 4.0):
		_stuck_time = 0.0
		_reverse_left = 0.9
		# Marcha atrás dobla al revés: así queda mirando para el lado bueno
		_reverse_steer = 1.0 if angle > 0.0 else -1.0
		return

	# Un poco de zigzag cuanto menos preciso es (como una persona)
	var sway := sin(_wobble * 1.7) * (1.0 - difficulty.precision) * 0.25
	var steer := clampf(-angle * 2.5 + sway, -1.0, 1.0)
	input.set_stick(Vector2(steer, 0.0))

	# Afloja en las curvas cerradas yendo rápido; frena si se pasa mucho
	var limit := racer.max_speed * lerpf(0.6, 1.0, difficulty.speed)
	var sharp := absf(angle)
	var throttle := speed < limit and not (sharp > 0.7 and speed > racer.max_speed * 0.55)
	var brake := sharp > 1.2 and speed > 7.0
	input.hold("reverse", brake)
	input.hold("accelerate", throttle and not brake)


# Por qué parte de la calle conviene ir en los próximos metros
func _choose_lateral() -> float:
	var length := track.curve.get_baked_length()
	var offset := _offset_of(racer.barrow.global_position)
	var current := _lateral_of(racer.barrow.global_position, offset)
	# Con poca precisión ve los peligros más tarde
	var horizon := lerpf(14.0, 32.0, difficulty.precision)
	var best := current
	var best_cost := INF
	for lane in LANES:
		var cost := absf(lane - current) * 0.15 + absf(lane) * 0.05
		for node in get_tree().get_nodes_in_group("track_piece"):
			var piece := node as TrackPiece
			if piece == null:
				continue
			var ahead := wrapf(piece.track_offset - offset, -length * 0.5, length * 0.5)
			if ahead < -piece.length * 0.5 - 1.0 or ahead > horizon:
				continue
			if absf(lane - piece.lateral) >= piece.width * 0.5 + BODY_MARGIN:
				continue
			if piece is TrackHole:
				cost += 100.0
			elif piece is ElectroGrate:
				cost += 40.0
			elif piece is BoostPad:
				cost -= 4.0
		for pit in _pits:
			var at := _offset_of(pit.global_position)
			var ahead := wrapf(at - offset, -length * 0.5, length * 0.5)
			if ahead > 0.0 and ahead < horizon and absf(lane - _lateral_of(pit.global_position, at)) < 2.2:
				cost += 60.0
		if racer.item == Racer.Item.NONE:
			for pickup in _pickups:
				var at := _offset_of(pickup.global_position)
				var ahead := wrapf(at - offset, -length * 0.5, length * 0.5)
				if ahead > 3.0 and ahead < 30.0 and absf(lane - _lateral_of(pickup.global_position, at)) < 1.2:
					cost -= 5.0
		if cost < best_cost:
			best_cost = cost
			best = lane
	return best


# --- Items y rival ------------------------------------------------------------

func _use_item(delta: float) -> void:
	if racer.item == Racer.Item.NONE:
		_item_time = 0.0
		return
	_item_time += delta
	if _item_time < reaction():
		return
	var rival := _rival()
	var useful := false
	match racer.item:
		Racer.Item.MOWER:
			# Si el rival va adelante, la cortadora lo persigue
			useful = rival != null and rival.progress > racer.progress or _item_time > 12.0
		Racer.Item.PIT:
			# El pozo queda atrás: sirve si el rival viene cerca
			useful = rival != null and racer.progress - rival.progress > 3.0 and racer.progress - rival.progress < 25.0 \
					or _item_time > 15.0
		Racer.Item.ROD:
			useful = rival != null and rival.state == Racer.Mode.RIDING \
					and CpuBrain.flat_distance(rival.barrow.global_position, racer.barrow.global_position) < racer.rod_range * 0.9
	if useful and chance(difficulty.aggression * 3.0 * delta + 0.02):
		input.tap("grab")


func _try_grab() -> void:
	var rival := _rival()
	if rival == null or rival.state != Racer.Mode.RIDING or racer.is_in_grab():
		return
	var distance := CpuBrain.flat_distance(rival.barrow.global_position, racer.barrow.global_position)
	if distance < racer.grab_range * 0.9 and chance(difficulty.aggression * 1.5 * get_physics_process_delta_time()):
		input.tap("grab_rival")


# Agarrado: aprieta □ rápido (más rápido cuanto mejor juega)
func _struggle(delta: float) -> void:
	input.release_all()
	_mash_timer -= delta
	if _mash_timer > 0.0:
		return
	var per_second := lerpf(1.5, 7.0, difficulty.precision)
	_mash_timer = rng.randf_range(0.7, 1.3) / per_second
	input.tap("grab_rival")


# Se cayó: camina hasta la carretilla y se sube
func _walk_back() -> void:
	input.hold("accelerate", false)
	input.hold("reverse", false)
	if racer.can_climb():
		input.set_stick(Vector2.ZERO)
		if chance(0.15):
			input.tap("grab")
		return
	var to_barrow := CpuBrain.flat_to(racer.rider.global_position, racer.barrow.global_position)
	var yaw: float = racer.camera_rig.yaw if racer.camera_rig else 0.0
	input.set_stick(CpuBrain.world_to_stick(to_barrow.normalized(), yaw))


func _rival() -> Racer:
	for node in get_tree().get_nodes_in_group("racer"):
		if node != racer and node is Racer:
			return node
	return null


# --- Pista --------------------------------------------------------------------

# Items y pozos que hay ahora en la pista
func _scan() -> void:
	_pickups.clear()
	_pits.clear()
	for node in racer.get_parent().get_children():
		if node is RaceTrap and node.placed_by != racer:
			_pits.append(node)
		elif node is RaceItemSpawner:
			_collect_pickups(node)


func _collect_pickups(node: Node) -> void:
	for child in node.get_children():
		if child is RacePickup and not child.is_queued_for_deletion():
			_pickups.append(child)
		else:
			_collect_pickups(child)


func _offset_of(point: Vector3) -> float:
	return track.curve.get_closest_offset(track.global_transform.affine_inverse() * point)


# Punto de la pista a "offset" metros de la meta y "lateral" metros al costado
func _point(offset: float, lateral: float) -> Vector3:
	var length := track.curve.get_baked_length()
	var at := track.global_transform * track.curve.sample_baked_with_rotation(fposmod(offset, length))
	var forward := -at.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	return at.origin + Vector3(-forward.z, 0.0, forward.x) * lateral


# Distancia (con signo, + = derecha) de "point" al centro de la pista
func _lateral_of(point: Vector3, offset: float) -> float:
	var center := _point(offset, 0.0)
	var right := _point(offset, 1.0) - center
	return CpuBrain.flat_to(center, point).dot(right)
