class_name HuntCpu
extends CpuBrain

# La computadora en el nivel de los patos. Como una persona, solo mueve las
# palancas y aprieta botones de su CpuInput:
#   - Sin armas (solo el palo) va a buscar la más cercana; con pocas balas,
#     también. Si no, recorre los claros (donde aparecen las armas).
#   - Elige un pato que pueda ver (sin árboles en el medio), prefiere los
#     dorados y los que le quedan cerca de la mira, y mueve la palanca derecha
#     hasta tenerlo en la mira. Apunta con L2 y dispara cuando lo tiene.
#     La precisión y la velocidad de la mano dependen de la dificultad.
#   - A veces (según su agresividad) le dispara al rival, y si lo tiene cerca
#     y no tiene armas, le da un palazo.
#   - Elige el arma según la distancia: sniper de lejos, metralleta de cerca.

## Jugador que maneja, el bosque y los patos (los pone el nivel).
var player: HuntPlayer
var forest: HuntForest
var ducks: HuntDuckSpawner

const AGENT_RADIUS := 0.5
## Cada cuánto vuelve a decidir (segundos).
const THINK_TIME := 0.35

var _clock: float = 0.0
var _think_timer: float = 0.0
# Lo que tiene en la mira (un pato o el rival) y hasta cuándo insiste
var _target: Node3D
var _target_until: float = 0.0
# Error de puntería (yaw, pitch en radianes); se sortea de nuevo cada tanto
var _aim_error: Vector2 = Vector2.ZERO
var _aim_error_timer: float = 0.0
# Hacia dónde quería apuntar el cuadro anterior (para seguir al que se mueve)
var _last_desired: Vector2 = Vector2.ZERO
var _last_target: Node3D
# Desde cuándo la mira está quieta sobre el objetivo
var _on_target_time: float = 0.0
var _fire_wait: float = 0.0
var _switch_wait: float = 0.0
var _grab_wait: float = 0.0
# Adónde camina
var _goal: Vector3
var _has_goal: bool = false
var _goal_is_pickup: bool = false
var _goal_since: float = 0.0
# Lugares de armas que dejó de lado (no llegaba): lugar -> hasta cuándo
var _ignored: Dictionary = {}


func _physics_process(delta: float) -> void:
	if player == null or forest == null or ducks == null:
		return
	if _clock == 0.0:
		var half := forest.area_half_size
		CpuBrain.bake_navigation(forest, AGENT_RADIUS, [], Rect2(),
				AABB(Vector3(-half, -2.0, -half), Vector3(half * 2.0, 6.0, half * 2.0)))
	_clock += delta
	_fire_wait = maxf(_fire_wait - delta, 0.0)
	_switch_wait = maxf(_switch_wait - delta, 0.0)
	_grab_wait = maxf(_grab_wait - delta, 0.0)
	if not player.controls_enabled or player.is_stunned():
		input.release_all()
		stop_walking()
		_target = null
		return
	_think_timer -= delta
	if _think_timer <= 0.0:
		_think_timer = THINK_TIME
		_think()
	_choose_weapon()
	_walk(delta)
	_aim(delta)
	_try_grab()


# --- Decidir --------------------------------------------------------------------

func _think() -> void:
	var rival := _get_rival()
	# Objetivo: el que tiene, mientras siga valiendo la pena (y lo siga viendo)
	if not _target_is_valid(_target) or _clock > _target_until or not _can_see(_target_point(), _target):
		_target = null
	if _target == null:
		_target = _pick_target(rival)
	# Adónde caminar
	var needs_gun := _gun_ammo() == 0
	var low_ammo := _gun_ammo() < 6
	if _target == rival and _target != null and player.current and player.current.is_melee():
		_set_goal(rival.global_position, false)
	elif needs_gun or (low_ammo and _nearest_pickup(25.0) != null):
		var pickup := _nearest_pickup(INF)
		if pickup:
			_set_goal(pickup.global_position, true)
	elif not _has_goal or CpuBrain.flat_distance(player.global_position, _goal) < 2.0 or _clock - _goal_since > 20.0:
		_wander()
	# No llega a un arma: la deja un rato
	if _goal_is_pickup and _has_goal and _clock - _goal_since > 25.0:
		for pickup in get_tree().get_nodes_in_group("weapon_pickup"):
			if (pickup as Node3D).global_position.is_equal_approx(_goal):
				_ignored[pickup] = _clock + 20.0
		_has_goal = false


func _set_goal(point: Vector3, is_pickup: bool) -> void:
	if _has_goal and point.distance_to(_goal) < 1.0:
		return
	_goal = point
	_has_goal = true
	_goal_is_pickup = is_pickup
	_goal_since = _clock
	walk_to(player.global_position, point)


# Pasea: hacia otro lugar de armas (son los claros), a veces uno cualquiera
func _wander() -> void:
	var spots := forest.get_pickup_spots()
	if spots.is_empty():
		return
	var options: Array[Vector3] = []
	for s in spots:
		var d := CpuBrain.flat_distance(player.global_position, s)
		if d > 6.0 and d < 40.0:
			options.append(s)
	if options.is_empty():
		options = spots
	_set_goal(options[rng.randi_range(0, options.size() - 1)], false)


func _pick_target(rival: HuntPlayer) -> Node3D:
	var weapon := _best_gun()
	# El rival: según la agresividad, si se lo ve y está a tiro
	if rival and not rival.is_stunned():
		var distance := player.global_position.distance_to(rival.global_position)
		var melee_ok := distance < 7.0 and weapon == null
		var gun_ok := weapon != null and distance < weapon.weapon_range * 0.7 and _can_see(rival.get_chest(), rival)
		if (melee_ok or gun_ok) and chance(difficulty.aggression * 0.3):
			_target_until = _clock + 3.0
			return rival
	if weapon == null:
		return null
	# El pato que conviene: cerca de la mira, a tiro y a la vista
	var eye := _eye()
	var forward := _view_forward()
	var best: HuntDuck = null
	var best_score := INF
	for duck in ducks.get_flying_ducks():
		var to_duck := duck.global_position - eye
		var distance := to_duck.length()
		if distance > _max_range():
			continue
		var angle := forward.angle_to(to_duck / distance)
		var score := angle * 2.0 + distance * 0.02 - (1.0 if duck.golden else 0.0)
		if score < best_score and _can_see(duck.global_position, duck):
			best = duck
			best_score = score
	if best:
		_target_until = _clock + 6.0
		_on_target_time = 0.0
	return best


func _target_is_valid(target: Node3D) -> bool:
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return false
	if target is HuntDuck:
		return (target as HuntDuck).is_flying() and _eye().distance_to(target.global_position) < _max_range() * 1.1
	if target is HuntPlayer:
		return not (target as HuntPlayer).is_stunned()
	return false


# --- Armas ----------------------------------------------------------------------

func _gun_ammo() -> int:
	var total := 0
	for w in player.weapons:
		if not w.is_melee():
			total += player.get_ammo(w)
	return total


# El arma de fuego que conviene para el objetivo (null si no tiene)
func _best_gun() -> WeaponData:
	var distance := 25.0
	if _target_is_valid(_target):
		distance = _eye().distance_to(_target.global_position)
	var best: WeaponData = null
	var best_score := -INF
	for w in player.weapons:
		if w.is_melee() or player.get_ammo(w) <= 0:
			continue
		var score := 0.0
		match w.display_name:
			"Sniper":
				score = 3.0 if distance > 35.0 else 0.5
			"Metralleta":
				score = 2.5 if distance < 30.0 else 1.0
			_:
				score = 1.5
		if score > best_score:
			best = w
			best_score = score
	return best


func _max_range() -> float:
	var best := 0.0
	for w in player.weapons:
		if not w.is_melee() and player.get_ammo(w) > 0:
			best = maxf(best, w.weapon_range)
	return best * 0.8


# △ hasta tener el arma que quiere (como una persona: de a una)
func _choose_weapon() -> void:
	if _switch_wait > 0.0 or not player.can_fire():
		return
	var wanted := _best_gun()
	if _target is HuntPlayer and wanted == null:
		wanted = player.weapons[0] if not player.weapons.is_empty() else null
	if wanted == null or wanted == player.current:
		return
	input.tap("place")
	_switch_wait = 0.25 + reaction() * 0.5


# ✕ al pasar por un arma (siempre conviene: suma balas)
func _try_grab() -> void:
	if _grab_wait > 0.0 or player.get_reachable_pickup() == null:
		return
	input.tap("grab")
	_grab_wait = 0.5 + reaction()
	_has_goal = false


func _nearest_pickup(max_distance: float) -> WeaponPickup:
	var best: WeaponPickup = null
	var best_distance := max_distance
	for node in get_tree().get_nodes_in_group("weapon_pickup"):
		var pickup := node as WeaponPickup
		if pickup == null or not pickup.is_available() or _ignored.get(pickup, 0.0) > _clock:
			continue
		var distance := CpuBrain.flat_distance(player.global_position, pickup.global_position)
		if distance < best_distance:
			best = pickup
			best_distance = distance
	return best


# --- Moverse y apuntar ----------------------------------------------------------

func _walk(delta: float) -> void:
	var yaw := player.camera_rig.yaw if player.camera_rig else 0.0
	# Apuntando a un pato se queda quieta (apunta mejor)
	if player.is_aiming() and _target is HuntDuck:
		input.set_stick(Vector2.ZERO)
		input.hold("run", false)
		return
	if not has_route():
		input.set_stick(Vector2.ZERO)
		return
	var direction := steer(player.global_position, player.get_facing(), delta, 0.6)
	if direction == Vector3.ZERO:
		_has_goal = false
	input.set_stick(CpuBrain.world_to_stick(direction, yaw) * lerpf(0.8, 1.0, difficulty.speed))
	input.hold("run", difficulty.speed >= 0.8 and _target == null and route_length(player.global_position) > 8.0)


func _aim(delta: float) -> void:
	var camera := player.camera_rig
	if camera == null:
		return
	_aim_error_timer -= delta
	if _aim_error_timer <= 0.0:
		_aim_error_timer = rng.randf_range(0.4, 0.9)
		var spread := (1.0 - difficulty.precision) * 0.09
		_aim_error = Vector2(rng.randfn(0.0, spread), rng.randfn(0.0, spread))

	var desired_yaw := camera.yaw
	var desired_pitch := deg_to_rad(18.0)
	var target_point := Vector3.ZERO
	var has_target := _target_is_valid(_target)
	if has_target:
		target_point = _target_point()
		var to := target_point - _eye()
		desired_yaw = atan2(-to.x, -to.z)
		desired_pitch = atan2(to.y, Vector2(to.x, to.z).length())
	elif player.velocity.length() > 1.0:
		# Sin objetivo: mira hacia donde camina, un poco hacia arriba (buscando patos)
		desired_yaw = atan2(-player.velocity.x, -player.velocity.z)

	# Cuánto se mueve el objetivo por segundo (para acompañarlo, no ir detrás)
	var follow := Vector2.ZERO
	if has_target and _target == _last_target and delta > 0.0:
		follow = Vector2(wrapf(desired_yaw - _last_desired.x, -PI, PI), desired_pitch - _last_desired.y) / delta
	_last_target = _target if has_target else null
	_last_desired = Vector2(desired_yaw, desired_pitch)
	# El error de puntería (a propósito, según la precisión)
	if has_target:
		desired_yaw += _aim_error.x
		desired_pitch += _aim_error.y
	var error_yaw := wrapf(desired_yaw - camera.yaw, -PI, PI)
	var error_pitch := desired_pitch - camera.get_pitch()
	# Mano más rápida o más lenta según la dificultad
	var turn := maxf(camera.turn_speed, 0.01)
	var response := turn * lerpf(0.3, 0.12, difficulty.speed)
	var look := Vector2(clampf(-error_yaw / response - follow.x / turn, -1.0, 1.0),
			clampf(-error_pitch / response - follow.y / turn, -1.0, 1.0))
	input.set_stick(look, "aim_")

	if not has_target:
		input.hold("aim", false)
		_on_target_time = 0.0
		return
	var distance := _eye().distance_to(target_point)
	var melee := player.current != null and player.current.is_melee()
	if melee:
		input.hold("aim", false)
		if _target is HuntPlayer and CpuBrain.flat_distance(player.global_position, _target.global_position) < player.current.weapon_range \
				and absf(error_yaw) < 0.5 and _fire_wait <= 0.0:
			input.tap("throw")
			_fire_wait = reaction() + 0.3
		return
	input.hold("aim", true)
	# Tamaño del objetivo visto desde acá. La mira tiene que estar quieta sobre
	# donde quiere apuntar (que incluye su error de puntería, a propósito);
	# con un "apurón" (equivocarse) dispara apenas se acerca.
	var size := 0.8 if _target is HuntDuck else 0.5
	var tolerance := atan2(size, distance)
	var settled := absf(error_yaw) < tolerance * 0.4 and absf(error_pitch) < tolerance * 0.4
	var close := absf(error_yaw) < tolerance * 3.0 and absf(error_pitch) < tolerance * 3.0
	_on_target_time = _on_target_time + delta if settled else 0.0
	var ready_to_shoot := camera.is_aiming() and (not player.current.first_person_aim or camera.is_scoped())
	var hurried := close and chance(difficulty.mistake_chance * delta * 10.0)
	if ready_to_shoot and _fire_wait <= 0.0 and player.can_fire() and (_on_target_time > reaction() * 0.3 or hurried) \
			and _can_see(target_point, _target):
		input.tap("throw")
		_fire_wait = reaction() * 0.8
		_on_target_time = 0.0
		# Después de un disparo, sortea de nuevo el error (cada tiro es distinto)
		_aim_error_timer = 0.0


# --- Ayudas ---------------------------------------------------------------------

func _get_rival() -> HuntPlayer:
	for node in get_tree().get_nodes_in_group("player"):
		if node is HuntPlayer and node != player:
			return node
	return null


func _eye() -> Vector3:
	return player.camera_rig.get_aim_ray()[0] if player.camera_rig else player.get_chest()


func _view_forward() -> Vector3:
	return -player.camera_rig.camera.global_basis.z if player.camera_rig else player.get_facing()


# Hay línea de tiro desde la cámara hasta "point" (sin árboles ni rocas en el medio)
func _can_see(point: Vector3, target: Node3D) -> bool:
	var mask := 1 | (1 << (HuntProp.CANOPY_LAYER - 1))
	var query := PhysicsRayQueryParameters3D.create(_eye(), point, mask, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider == target


# Adónde apuntarle al objetivo (al pato, al pecho del rival)
func _target_point() -> Vector3:
	if _target is HuntPlayer:
		return (_target as HuntPlayer).get_chest()
	return _target.global_position if _target else Vector3.ZERO
