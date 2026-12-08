class_name HuntPlayer
extends CharacterBody3D

# Jugador del nivel de los patos (shooter en tercera persona). Camina relativo
# a su cámara y dispara hacia la mira del centro de su pantalla.
#
# Botones:
#   R2 / □ (throw)   disparar / pegar con el palo
#   L2 (aim)         apuntar (zoom; con el sniper, primera persona con mira)
#   △ (place)        cambiar de arma
#   ✕ (grab)         agarrar el arma del piso
#   R1 (run)         correr
#
# Arranca solo con el palo; las demás armas se juntan en el bosque. Al
# quedarse sin balas, el arma se pierde. Si le pegan (bala o palo) queda
# aturdido un rato sin poder moverse ni disparar; después tiene unos segundos
# en los que no lo pueden volver a aturdir.

signal weapons_changed(player: HuntPlayer)
## Le pegó al rival.
signal hit_rival(player: HuntPlayer, weapon: WeaponData)

## Capa de render del modelo del Jugador 1 (el 2 usa la siguiente).
const RENDER_LAYER_BASE := 10
## Capas de física que frenan las balas: mundo (1), patos y copas.
const BULLET_MASK := 1 | (1 << (HuntDuck.LAYER - 1)) | (1 << (HuntProp.CANOPY_LAYER - 1))

@export_group("Jugador")
@export_range(1, 2) var player_id: int = 1
@export var color: Color = Color.WHITE
@export var camera_rig: HuntCamera

@export_group("Movimiento")
@export_range(0.0, 20.0, 0.1, "suffix:u/s") var walk_speed: float = 5.0
@export_range(0.0, 30.0, 0.1, "suffix:u/s") var run_speed: float = 8.0
## Velocidad caminando mientras apunta.
@export_range(0.0, 20.0, 0.1, "suffix:u/s") var aim_walk_speed: float = 3.0
@export_range(1.0, 100.0, 0.5) var acceleration: float = 40.0
@export_range(1.0, 30.0, 0.5) var turn_speed: float = 12.0
@export_range(0.0, 50.0, 0.5) var gravity: float = 20.0

@export_group("Armas")
## Con qué arranca (el palo).
@export var starting_weapons: Array[WeaponData] = []
## Segundos que sigue mirando hacia la mira después de disparar.
@export_range(0.0, 3.0, 0.05, "suffix:s") var face_aim_time: float = 0.8
## Dónde lleva el arma (respecto a los pies, mirando hacia -Z).
@export var hold_offset: Vector3 = Vector3(0.32, 1.3, -0.35)
@export var tracer_color: Color = Color(1.0, 0.9, 0.4, 0.5)
## Grosor de la línea de la bala.
@export_range(0.005, 0.5, 0.005, "suffix:u") var tracer_width: float = 0.04
## Segundos que se ve la línea de la bala.
@export_range(0.01, 2.0, 0.01, "suffix:s") var tracer_time: float = 0.12
## Segundos de la animación del palazo.
@export_range(0.05, 3.0, 0.05, "suffix:s") var swing_time: float = 0.4
## Altura del pecho (de ahí salen las balas y ahí apunta el rival).
@export_range(0.1, 3.0, 0.05, "suffix:u") var chest_height: float = 1.2

@export_group("Aturdido")
## Segundos sin poder ser aturdido de nuevo después de recuperarse.
@export_range(0.0, 10.0, 0.1, "suffix:s") var stun_immunity: float = 1.5

@export_group("Skin")
@export var default_character: CharacterData
@export_range(0.1, 5.0, 0.05) var size_multiplier: float = 1.5

## Puntos (patos cazados; el dorado vale más).
var score: int = 0
## Patos bajados (sin contar cuánto valía cada uno).
var ducks: int = 0
## Sin esto, no responde a los botones (cuenta regresiva y final).
var controls_enabled: bool = false
var input: PlayerInput
## Armas que tiene, ordenadas por "slot".
var weapons: Array[WeaponData] = []
## Arma -> balas que le quedan.
var ammo: Dictionary = {}
var current: WeaponData

var _character: CharacterData
var _anim: AnimationPlayer
var _hold: Node3D
var _held_model: Node3D
var _cooldown_left: float = 0.0
var _burst_left: int = 0
var _burst_timer: float = 0.0
var _stun_left: float = 0.0
var _immune_left: float = 0.0
var _face_aim_left: float = 0.0
var _swing_anim_left: float = 0.0
var _aiming: bool = false
var _rng := RandomNumberGenerator.new()

@onready var model_root: Node3D = $ModelRoot


func _ready() -> void:
	add_to_group("player")
	_rng.randomize()
	input = PlayerInput.attach(self, player_id)
	input.pressed.connect(_on_input_pressed)
	_character = GameSettings.get_character(player_id)
	if _character == null:
		_character = default_character
	_load_model()
	_hold = Node3D.new()
	_hold.name = "Hold"
	_hold.position = hold_offset
	model_root.add_child(_hold)
	for data in starting_weapons:
		_add_weapon(data, false)
	if not weapons.is_empty():
		equip(weapons[0])
	if camera_rig:
		camera_rig.own_layer = get_render_layer()


func _physics_process(delta: float) -> void:
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	_face_aim_left = maxf(_face_aim_left - delta, 0.0)
	_swing_anim_left = maxf(_swing_anim_left - delta, 0.0)
	_immune_left = maxf(_immune_left - delta, 0.0)
	var vertical := 0.0 if is_on_floor() else velocity.y - gravity * delta

	if _stun_left > 0.0:
		_stun_left -= delta
		if _stun_left <= 0.0:
			_immune_left = stun_immunity
		_set_aiming(false)
		var slowed := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, 12.0 * delta)
		velocity = slowed + Vector3.UP * vertical
		_play(Player.ANIM_STUNNED)
		move_and_slide()
		return

	_set_aiming(controls_enabled and current != null and not current.is_melee() and input.is_pressed("aim"))
	_update_burst(delta)

	var stick := input.get_vector("left", "right", "up", "down") if controls_enabled else Vector2.ZERO
	var yaw := camera_rig.yaw if camera_rig else 0.0
	var direction := Basis(Vector3.UP, yaw) * Vector3(stick.x, 0.0, stick.y)
	var speed := walk_speed
	if _aiming:
		speed = aim_walk_speed
	elif input.is_pressed("run"):
		speed = run_speed
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(direction * speed, acceleration * delta)
	velocity = horizontal + Vector3.UP * vertical

	# Apuntando (o recién disparado) mira hacia la mira; si no, hacia donde camina
	if _aiming or _face_aim_left > 0.0:
		model_root.rotation.y = lerp_angle(model_root.rotation.y, yaw, minf(turn_speed * 2.0 * delta, 1.0))
		_hold.rotation.x = camera_rig.get_pitch() if camera_rig else 0.0
	else:
		_hold.rotation.x = lerp_angle(_hold.rotation.x, 0.0, minf(8.0 * delta, 1.0))
		if direction.length() > 0.1:
			model_root.rotation.y = lerp_angle(model_root.rotation.y, atan2(-direction.x, -direction.z), turn_speed * delta)

	if _swing_anim_left > 0.0:
		_play(&"golpear" if _has_anim(&"golpear") else Player.ANIM_THROW)
	elif direction.length() > 0.1:
		_play(Player.ANIM_WALK, 1.6 if speed == run_speed else 1.0)
	else:
		_play(Player.ANIM_IDLE)
	move_and_slide()


func _on_input_pressed(action: String) -> void:
	if not controls_enabled or is_stunned():
		return
	match action:
		"throw":
			use_weapon()
		"grab":
			try_pick_up()
		"place":
			next_weapon()


func is_stunned() -> bool:
	return _stun_left > 0.0


func is_aiming() -> bool:
	return _aiming


func get_render_layer() -> int:
	return RENDER_LAYER_BASE + player_id


## Centro del cuerpo (para apuntarle).
func get_chest() -> Vector3:
	return global_position + Vector3.UP * chest_height


## Hacia dónde mira (sin componente vertical).
func get_facing() -> Vector3:
	var forward := -model_root.global_basis.z
	forward.y = 0.0
	return forward.normalized()


## Se puede usar el arma ya (sin esperar entre disparos ni una ráfaga en curso).
func can_fire() -> bool:
	return _cooldown_left <= 0.0 and _burst_left == 0


# --- Armas ----------------------------------------------------------------------

func has_weapon(data: WeaponData) -> bool:
	return weapons.has(data)


func get_ammo(data: WeaponData = null) -> int:
	if data == null:
		data = current
	return ammo.get(data, 0)


func equip(data: WeaponData) -> void:
	if data == null or not weapons.has(data):
		return
	current = data
	_burst_left = 0
	if _held_model:
		_held_model.queue_free()
	_held_model = HuntWeaponModel.build(data)
	_hold.add_child(_held_model)
	HuntWeaponModel.set_render_layer(_held_model, get_render_layer())
	weapons_changed.emit(self)


## △: la siguiente arma del inventario.
func next_weapon() -> void:
	if weapons.size() < 2:
		return
	var index := weapons.find(current)
	equip(weapons[(index + 1) % weapons.size()])
	Audio.play_sfx(Audio.weapon_switch)


## ✕: agarra el arma del piso más cercana (si hay una al alcance).
func try_pick_up() -> bool:
	var pickup := get_reachable_pickup()
	if pickup == null:
		return false
	var data := pickup.take(player_id)
	if data == null:
		return false
	_add_weapon(data, true)
	Audio.play_sfx(Audio.weapon_pickup)
	Metrics.add(player_id, "armas_agarradas")
	return true


## El arma del piso que agarraría con ✕ (null si no hay ninguna cerca).
func get_reachable_pickup() -> WeaponPickup:
	var best: WeaponPickup = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group("weapon_pickup"):
		var pickup := node as WeaponPickup
		if pickup == null or not pickup.is_available():
			continue
		var distance := Vector2(pickup.global_position.x - global_position.x, pickup.global_position.z - global_position.z).length()
		if distance <= pickup.pickup_distance and distance < best_distance:
			best = pickup
			best_distance = distance
	return best


func _add_weapon(data: WeaponData, auto_equip: bool) -> void:
	if not weapons.has(data):
		weapons.append(data)
		weapons.sort_custom(func(a: WeaponData, b: WeaponData) -> bool: return a.slot < b.slot)
		ammo[data] = 0
	if not data.is_infinite():
		ammo[data] = mini(ammo[data] + data.ammo_per_pickup, maxi(data.max_ammo, data.ammo_per_pickup))
	if auto_equip:
		equip(data)
	else:
		weapons_changed.emit(self)


# Se quedó sin balas: el arma se pierde y vuelve a la anterior
func _drop_empty(data: WeaponData) -> void:
	var index := weapons.find(data)
	weapons.erase(data)
	ammo.erase(data)
	if current == data and not weapons.is_empty():
		equip(weapons[clampi(index - 1, 0, weapons.size() - 1)])
	else:
		weapons_changed.emit(self)


## R2: dispara (o pega con el palo).
func use_weapon() -> void:
	if current == null or not can_fire():
		return
	_cooldown_left = current.cooldown
	_face_aim_left = face_aim_time
	if camera_rig:
		model_root.rotation.y = camera_rig.yaw
	if current.is_melee():
		_swing()
		return
	if get_ammo() <= 0:
		Audio.play_sfx(Audio.gun_empty)
		return
	_burst_left = current.burst_count
	_burst_timer = 0.0
	_update_burst(0.0)


func _update_burst(delta: float) -> void:
	if _burst_left <= 0:
		return
	_burst_timer -= delta
	while _burst_left > 0 and _burst_timer <= 0.0:
		_fire_bullet()
		_burst_left -= 1
		_burst_timer += current.burst_interval


func _fire_bullet() -> void:
	var weapon := current
	if get_ammo(weapon) <= 0:
		_burst_left = 0
		return
	ammo[weapon] -= 1
	Metrics.add(player_id, "disparos")
	_play_gun_sound(weapon)

	var origin := get_chest()
	var direction := get_facing()
	if camera_rig:
		var ray := camera_rig.get_aim_ray()
		origin = ray[0]
		direction = ray[1]
	# Desvío al azar dentro de un cono
	var spread := deg_to_rad(weapon.aim_spread if _aiming else weapon.spread)
	if spread > 0.0:
		var side := direction.cross(Vector3.UP)
		if side.length() < 0.01:
			side = Vector3.RIGHT
		side = side.normalized()
		var up := side.cross(direction).normalized()
		var angle := _rng.randf() * TAU
		var amount := sqrt(_rng.randf()) * spread
		direction = (direction + (side * cos(angle) + up * sin(angle)) * tan(amount)).normalized()
	# Empieza a la altura del jugador (no choca con lo que haya entre él y la cámara)
	origin += direction * maxf(direction.dot(get_chest() - origin), 0.0)
	var end := _trace_bullet(origin, direction, weapon)
	_spawn_tracer(_get_muzzle_position(), end)
	if get_ammo(weapon) <= 0 and weapon == current:
		_burst_left = 0
		_drop_empty.call_deferred(weapon)


# Sigue la bala: baja patos (hasta "pierce"), aturde al rival o se frena en
# un árbol, una roca o el piso. Devuelve dónde terminó.
func _trace_bullet(origin: Vector3, direction: Vector3, weapon: WeaponData) -> Vector3:
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = [get_rid()]
	var from := origin
	var to := origin + direction * weapon.weapon_range
	var ducks_left := weapon.pierce
	for i in 8:
		var query := PhysicsRayQueryParameters3D.create(from, to, BULLET_MASK, exclude)
		query.collide_with_areas = true
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return to
		var collider: Object = hit.collider
		var duck: HuntDuck = null
		if collider is Area3D:
			duck = (collider as Node).get_parent() as HuntDuck
		if duck:
			if duck.hit(player_id, direction):
				ducks_left -= 1
			if ducks_left <= 0:
				return hit.position
			exclude.append(hit.rid)
			from = hit.position
			continue
		var rival := collider as HuntPlayer
		if rival and rival != self:
			if rival.get_hit(weapon, direction, self):
				Audio.play_sfx(Audio.bullet_hit_player)
				_on_hit_rival(weapon)
		return hit.position
	return to


func _swing() -> void:
	_swing_anim_left = swing_time
	Metrics.add(player_id, "palazos")
	var forward := get_facing()
	var min_dot := cos(deg_to_rad(current.melee_angle * 0.5))
	for node in get_tree().get_nodes_in_group("player"):
		var other := node as HuntPlayer
		if other == null or other == self:
			continue
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		if to_other.length() > current.weapon_range + 0.4:
			continue
		if to_other.length() > 0.01 and to_other.normalized().dot(forward) < min_dot:
			continue
		if other.get_hit(current, forward, self):
			Audio.play_sfx(Audio.stick_hit)
			_on_hit_rival(current)
			return
	Audio.play_sfx(Audio.stick_swing)


func _on_hit_rival(weapon: WeaponData) -> void:
	Metrics.add(player_id, "golpes_al_rival")
	hit_rival.emit(self, weapon)


## Le pegaron (bala o palo). Devuelve false si no le hizo nada (ya estaba
## aturdido o recién se recuperó).
func get_hit(weapon: WeaponData, direction: Vector3, _attacker: HuntPlayer) -> bool:
	if _stun_left > 0.0 or _immune_left > 0.0:
		return false
	_stun_left = weapon.stun_time
	_burst_left = 0
	var push := direction
	push.y = 0.0
	velocity = push.normalized() * weapon.push if push.length() > 0.01 else Vector3.ZERO
	Metrics.add(player_id, "aturdido")
	return true


func _get_muzzle_position() -> Vector3:
	var muzzle := _held_model.get_node_or_null("Muzzle") as Node3D if _held_model else null
	return muzzle.global_position if muzzle else get_chest()


func _play_gun_sound(weapon: WeaponData) -> void:
	match weapon.placeholder_shape:
		WeaponData.Shape.SMG:
			Audio.play_sfx(Audio.gun_smg)
		WeaponData.Shape.SNIPER:
			Audio.play_sfx(Audio.gun_sniper)
		_:
			Audio.play_sfx(Audio.gun_pistol)


# Línea de la bala, de la boca del arma a donde pegó (dura un instante)
func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.1:
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(tracer_width, tracer_width, length)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tracer_color
	mesh.material = material
	var tracer := MeshInstance3D.new()
	tracer.mesh = mesh
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(tracer)
	var middle := (from + to) * 0.5
	var up := Vector3.UP if absf((to - from).normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	tracer.global_transform = Transform3D(Basis.looking_at(to - from, up), middle)
	var tween := tracer.create_tween()
	tween.tween_property(material, "albedo_color:a", 0.0, tracer_time)
	tween.tween_callback(tracer.queue_free)


# --- Modelo ---------------------------------------------------------------------

func _load_model() -> void:
	if _character == null or _character.model_scene == null:
		return
	var model := _character.model_scene.instantiate() as Node3D
	model.name = "Model"
	# Los modelos miran a +Z; el jugador camina hacia -Z
	model.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * _character.model_scale * size_multiplier), Vector3.ZERO)
	model_root.add_child(model)
	ModelUtils.tint(model, GameSettings.get_character_tint(player_id))
	HuntWeaponModel.set_render_layer(model, get_render_layer())
	_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	Player.merge_animations(_anim, _character.extra_animations)
	AnimNames.normalize(_anim)


func play_animation(anim_name: StringName) -> void:
	_play(anim_name)


func _has_anim(anim_name: StringName) -> bool:
	return _anim != null and _anim.has_animation(anim_name)


func _play(anim_name: StringName, speed: float = 1.0) -> void:
	if _anim == null:
		return
	_anim.speed_scale = speed
	if _anim.has_animation(anim_name):
		if _anim.current_animation != anim_name:
			_anim.play(anim_name)
	elif _anim.is_playing():
		_anim.stop()


func _set_aiming(on: bool) -> void:
	_aiming = on
	if camera_rig:
		camera_rig.set_aim(on, current)


## Datos para la pantalla de resultados (mismo formato que Player).
func get_display_info() -> Dictionary:
	return {
		"id": player_id,
		"score": score,
		"color": color,
		"model_scene": _character.model_scene if _character else null,
		"model_scale": (_character.model_scale * size_multiplier) if _character else 1.0,
		"extra_animations": _character.extra_animations if _character else ([] as Array[PackedScene]),
		"tint": GameSettings.get_character_tint(player_id),
	}
