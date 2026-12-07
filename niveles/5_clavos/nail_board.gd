class_name NailBoard
extends Node3D

# La parte de la mesa de un jugador en el nivel de los clavos: una columna por
# botón (como en Guitar Hero), siempre en el mismo orden ("Column Order").
# Cada columna tiene su aro en la mesa y su botón dibujado adelante; las de
# botones que todavía no salen se ven apagadas.
#
# El nivel le dice qué clavo cae y cuándo (spawn) y le pasa el reloj de la
# partida (update); el jugador le avisa qué botón apretó (press). Todo lo que
# pasa sale por la señal "judged" (acierto, error o clavo perdido).
#
# El jugador está del lado -Z local, mirando a +Z (hacia la cámara).

enum Result { PERFECT, GOOD, MISS, MISTAKE }

## "button" = botón del clavo (-1 si fue un error sin clavo cerca).
signal judged(result: Result, button: int)

@export_group("Columnas")
## Botón de cada columna, de izquierda a derecha (vistas desde la cámara).
## 0 = ✕, 1 = ○, 2 = □, 3 = △, 4 = R1, 5 = L1.
@export var column_order: Array[int] = [
	NailButtons.Id.L1, NailButtons.Id.TRIANGLE, NailButtons.Id.CIRCLE,
	NailButtons.Id.SQUARE, NailButtons.Id.CROSS, NailButtons.Id.R1,
]
## Distancia entre una columna y la siguiente.
@export_range(0.1, 1.0, 0.01, "suffix:u") var column_spacing: float = 0.29
## Dónde está la fila de aros (Z local; negativo = hacia el jugador).
@export_range(-1.0, 1.0, 0.01, "suffix:u") var spot_depth: float = -0.05
## Opacidad de las columnas de botones que todavía no salen.
@export_range(0.0, 1.0, 0.01) var inactive_alpha: float = 0.15
## Color del aro de la columna cuando es el momento justo de martillar.
@export var perfect_color: Color = Color(0.25, 1.0, 0.35)

@export_group("Tiempos")
## Margen (antes o después de que llegue) para un "¡Perfecto!".
@export_range(0.01, 0.5, 0.005, "suffix:s") var perfect_window: float = 0.08
## Margen para un "¡Bien!". Más tarde que esto, el clavo se dobla.
@export_range(0.02, 1.0, 0.005, "suffix:s") var good_window: float = 0.2
## Con un error se dobla el clavo que está por llegar si le falta menos que esto.
@export_range(0.0, 2.0, 0.05, "suffix:s") var mistake_reach: float = 0.4
## Segundos que queda el clavo martillado o doblado antes de desaparecer.
@export_range(0.0, 3.0, 0.05, "suffix:s") var linger_time: float = 0.45

@export_group("Caída")
## Desde qué altura sobre la mesa caen los clavos (más alto que la pantalla:
## entran desde arriba).
@export_range(0.3, 5.0, 0.05, "suffix:u") var drop_height: float = 1.9
## Tamaño del aro que se cierra al aparecer el clavo (1 = el de la columna).
@export_range(1.0, 8.0, 0.1) var approach_scale: float = 3.0
@export var nail_color: Color = Color(0.78, 0.8, 0.84)

@export_group("Martillo")
## Segundos que tarda el martillo en bajar.
@export_range(0.02, 0.5, 0.01, "suffix:s") var hammer_strike_time: float = 0.06
@export var hammer_handle_color: Color = Color(0.62, 0.4, 0.2)
@export var hammer_head_color: Color = Color(0.25, 0.26, 0.3)

## Reloj de la partida (lo pone el nivel con update).
var clock: float = 0.0
## Botones que valen ahora (máscara, ver NailButtons). Los demás se ignoran y
## sus columnas se ven apagadas.
var active_buttons: int = 0:
	set(value):
		active_buttons = value
		_refresh_columns()

var _nails: Array[Nail] = []
# Columna -> { ring: MeshInstance3D, material: StandardMaterial3D, icon: Sprite3D }
var _columns: Array[Dictionary] = []
var _metal: StandardMaterial3D
var _ring_materials: Dictionary = {}
var _hammer: Node3D
var _hammer_tween: Tween

const HAMMER_LENGTH := 0.36


func _ready() -> void:
	_metal = MazeRoom.flat_material(nail_color, 0.35, 0.4)
	_build_columns()
	_build_hammer()


## Columna del botón "button" (-1 si no tiene).
func column_of(button: int) -> int:
	return column_order.find(button)


## Posición (local) del aro de la columna "index".
func column_position(index: int) -> Vector3:
	var offset := (index - (column_order.size() - 1) * 0.5) * column_spacing
	return Vector3(offset, 0.0, spot_depth)


## Hace caer un clavo con el botón "button" (en su columna), que llega a la
## mesa en el momento "land_time" del reloj de la partida.
func spawn(button: int, land_time: float, fall_time: float) -> void:
	var column := column_of(button)
	if column < 0:
		push_warning("NailBoard: el botón %d no tiene columna" % button)
		return
	var nail := Nail.new()
	nail.name = "Nail"
	add_child(nail)
	nail.position = column_position(column)
	nail.setup(button, column, land_time, fall_time, drop_height, approach_scale, _metal, _get_ring_material(button))
	nail.update(clock)
	_nails.append(nail)


## Avanza el reloj: los clavos caen y los que nadie martilló a tiempo se doblan.
func update(new_clock: float) -> void:
	clock = new_clock
	# Se olvidan los que ya desaparecieron
	for i in range(_nails.size() - 1, -1, -1):
		if not is_instance_valid(_nails[i]):
			_nails.remove_at(i)
	var perfect_columns := {}
	for nail in _nails:
		if not nail.is_pending():
			continue
		if nail.update(clock):
			Audio.play_sfx(Audio.nail_land, 0.0, -6.0)
		if clock > nail.land_time + good_window:
			nail.bend(linger_time)
			_show_feedback(nail, "Perdido", Color(0.75, 0.75, 0.75))
			Audio.play_sfx(Audio.nail_bend, 0.0, -4.0)
			judged.emit(Result.MISS, nail.button)
		elif absf(clock - nail.land_time) <= perfect_window:
			perfect_columns[nail.spot] = true
	for i in _columns.size():
		var material: StandardMaterial3D = _columns[i].material
		material.albedo_color = perfect_color if perfect_columns.has(i) else _column_color(i)


## El jugador apretó "button". Martilla el clavo de ese botón que esté más cerca
## del momento justo; si no hay ninguno, es un error. Devuelve el resultado
## (o -1 si el botón no vale ahora).
func press(button: int) -> int:
	if not (active_buttons & (1 << button)):
		return -1
	var best: Nail = null
	for nail in _nails:
		if not is_instance_valid(nail) or not nail.is_pending() or nail.button != button:
			continue
		if absf(clock - nail.land_time) > good_window:
			continue
		if best == null or absf(clock - nail.land_time) < absf(clock - best.land_time):
			best = nail
	if best == null:
		_on_mistake()
		return Result.MISTAKE

	var perfect := absf(clock - best.land_time) <= perfect_window
	_swing_hammer(best)
	best.drive(hammer_strike_time, linger_time)
	if perfect:
		_show_feedback(best, "¡Perfecto!", perfect_color)
		Audio.play_sfx(Audio.nail_perfect)
	else:
		_show_feedback(best, "¡Bien!", Color(1.0, 0.85, 0.25))
	Audio.play_sfx(Audio.nail_hit)
	var result := Result.PERFECT if perfect else Result.GOOD
	judged.emit(result, button)
	return result


## Clavos que todavía no se martillaron ni se doblaron.
func pending_count() -> int:
	var count := 0
	for nail in _nails:
		if is_instance_valid(nail) and nail.is_pending():
			count += 1
	return count


## Los clavos que todavía no se martillaron ni se doblaron (los mira la CPU).
func get_pending_nails() -> Array[Nail]:
	var result: Array[Nail] = []
	for nail in _nails:
		if is_instance_valid(nail) and nail.is_pending():
			result.append(nail)
	return result


## Saca todos los clavos que quedan (al cortar la partida).
func clear_all() -> void:
	for nail in _nails:
		if is_instance_valid(nail):
			nail.queue_free()
	_nails.clear()


# Botón equivocado: el clavo que está por llegar queda torcido
func _on_mistake() -> void:
	var closest: Nail = null
	for nail in _nails:
		if not is_instance_valid(nail) or not nail.is_pending():
			continue
		if nail.land_time - clock > mistake_reach:
			continue
		if closest == null or nail.land_time < closest.land_time:
			closest = nail
	Audio.play_sfx(Audio.hammer_jam)
	if closest:
		_swing_hammer(closest)
		closest.bend(linger_time)
		_show_feedback(closest, "¡Uy!", Color(1.0, 0.35, 0.3))
		judged.emit(Result.MISTAKE, closest.button)
	else:
		judged.emit(Result.MISTAKE, -1)


# --- Columnas -----------------------------------------------------------------

# Un aro del color del botón en la mesa y, adelante, el botón dibujado
func _build_columns() -> void:
	for i in column_order.size():
		var button := column_order[i]
		var ring := MeshInstance3D.new()
		ring.name = "Column%d" % i
		var torus := TorusMesh.new()
		torus.inner_radius = 0.075
		torus.outer_radius = 0.09
		torus.rings = 32
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		torus.material = material
		ring.mesh = torus
		ring.position = column_position(i) + Vector3.UP * 0.003
		add_child(ring)

		var icon := Sprite3D.new()
		icon.name = "Icon%d" % i
		icon.texture = NailButtons.icon(button)
		icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		icon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		if icon.texture:
			icon.pixel_size = 0.085 / icon.texture.get_height()
		icon.position = column_position(i) + Vector3(0.0, 0.05, 0.24)
		add_child(icon)
		_columns.append({"ring": ring, "material": material, "icon": icon})
	_refresh_columns()


func _column_color(index: int) -> Color:
	var button := column_order[index]
	var color := NailButtons.color(button)
	color.a = 0.85 if active_buttons & (1 << button) else inactive_alpha
	return color


func _refresh_columns() -> void:
	for i in _columns.size():
		var button := column_order[i]
		var active := (active_buttons & (1 << button)) != 0
		(_columns[i].material as StandardMaterial3D).albedo_color = _column_color(i)
		(_columns[i].icon as Sprite3D).modulate = Color(1.0, 1.0, 1.0, 1.0 if active else inactive_alpha)


func _get_ring_material(button: int) -> Material:
	if not _ring_materials.has(button):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = NailButtons.color(button)
		_ring_materials[button] = material
	return _ring_materials[button]


# --- Martillo -----------------------------------------------------------------

# Martillo de caricatura que aparece sobre el clavo y le pega. El pivote es la
# punta del mango (del lado del jugador); la cabeza queda en +Z.
func _build_hammer() -> void:
	_hammer = Node3D.new()
	_hammer.name = "Hammer"
	_hammer.visible = false
	add_child(_hammer)
	var handle := MeshInstance3D.new()
	var stick := CylinderMesh.new()
	stick.top_radius = 0.018
	stick.bottom_radius = 0.022
	stick.height = HAMMER_LENGTH
	stick.material = MazeRoom.flat_material(hammer_handle_color, 0.7)
	handle.mesh = stick
	handle.rotation.x = PI * 0.5
	handle.position = Vector3(0.0, 0.0, HAMMER_LENGTH * 0.5)
	_hammer.add_child(handle)
	var head := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.07, 0.17, 0.07)
	box.material = MazeRoom.flat_material(hammer_head_color, 0.4, 0.5)
	head.mesh = box
	head.position = Vector3(0.0, 0.0, HAMMER_LENGTH)
	_hammer.add_child(head)


func _swing_hammer(nail: Nail) -> void:
	if _hammer_tween and _hammer_tween.is_valid():
		_hammer_tween.kill()
	# La cara de abajo de la cabeza apoya sobre la cabeza del clavo ya hundido
	var target := nail.position + Vector3.UP * (Nail.DRIVEN_Y + Nail.TIP + Nail.SHAFT + Nail.HEAD + 0.085)
	_hammer.position = target - Vector3(0.0, 0.0, HAMMER_LENGTH)
	_hammer.rotation.x = -1.1
	_hammer.visible = true
	_hammer_tween = create_tween()
	_hammer_tween.tween_property(_hammer, "rotation:x", 0.0, hammer_strike_time).set_ease(Tween.EASE_IN)
	_hammer_tween.tween_interval(0.1)
	_hammer_tween.tween_property(_hammer, "rotation:x", -0.9, 0.15).set_ease(Tween.EASE_OUT)
	_hammer_tween.tween_callback(_hammer.hide)


# --- Carteles -----------------------------------------------------------------

# Texto que sube y se desvanece sobre el clavo
func _show_feedback(nail: Nail, text: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.modulate = color
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	label.font_size = 72
	label.outline_size = 18
	label.pixel_size = 0.0018
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 4
	add_child(label)
	label.position = nail.position + Vector3.UP * 0.45
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y + 0.25, 0.7).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.35).set_delay(0.35)
	tween.chain().tween_callback(label.queue_free)
