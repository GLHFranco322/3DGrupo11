class_name HuntHud
extends CanvasLayer

# HUD del nivel de los patos. Pantalla dividida (una cámara por jugador) y,
# dentro de la mitad de cada uno, la mira del centro (o la del sniper en
# primera persona) y la marca de acierto. Arriba: patos de cada uno y el
# tiempo. Abajo: arma, balas y ayudas. Casi todo se arma por código.

## Cuando quedan menos de estos segundos, el tiempo se muestra en rojo.
@export_range(0.0, 60.0, 1.0, "suffix:s") var warning_time: float = 15.0
@export var warning_color: Color = Color(1.0, 0.3, 0.3, 0.85)
## Tiempo que se ven los avisos de cada jugador ("+1", "¡Te dieron!").
@export_range(0.2, 5.0, 0.1, "suffix:s") var flash_time: float = 1.2
@export var crosshair_color: Color = Color(1.0, 1.0, 1.0, 0.9)
@export var hit_color: Color = Color(1.0, 0.35, 0.3, 0.7)

@onready var time_label: Label = %TimeLabel
@onready var message_label: Label = %MessageLabel
@onready var cameras := {1: %CameraRig1 as HuntCamera, 2: %CameraRig2 as HuntCamera}
@onready var viewports := {1: %Viewport1 as SubViewport, 2: %Viewport2 as SubViewport}

var _players: Array[HuntPlayer] = []
# player_id -> nodos del HUD de ese jugador
var _score_labels: Dictionary = {}
var _weapon_labels: Dictionary = {}
var _ammo_labels: Dictionary = {}
var _list_labels: Dictionary = {}
var _hints: Dictionary = {}
var _flashes: Dictionary = {}
var _crosshairs: Dictionary = {}
var _scopes: Dictionary = {}
var _stun_labels: Dictionary = {}
var _message_left: float = 0.0


func get_camera(player_id: int) -> HuntCamera:
	return cameras[player_id]


func setup(players: Array[HuntPlayer]) -> void:
	_players = players
	message_label.visible = false
	for p in players:
		_build_player_hud(p)
		p.weapons_changed.connect(update_weapons)
		update_weapons(p)
		set_score(p)


func _process(delta: float) -> void:
	if _message_left > 0.0:
		_message_left -= delta
		if _message_left <= 0.0:
			message_label.visible = false
	for p in _players:
		var id := p.player_id
		var camera: HuntCamera = cameras[id]
		var scoped := camera.is_scoped()
		_scopes[id].visible = scoped
		var crosshair: HuntCrosshair = _crosshairs[id]
		crosshair.visible = not scoped and p.current != null
		if p.current:
			crosshair.melee = p.current.is_melee()
			crosshair.spread = p.current.aim_spread if p.is_aiming() else p.current.spread
		_stun_labels[id].visible = p.is_stunned()


func set_time(seconds: float) -> void:
	var total := int(ceil(seconds))
	@warning_ignore("integer_division")
	var minutes := total / 60
	time_label.text = "%d:%02d" % [minutes, total % 60]
	time_label.modulate = warning_color if seconds <= warning_time else Color.WHITE


func set_score(player: HuntPlayer) -> void:
	var label: Label = _score_labels.get(player.player_id)
	if label:
		label.text = "Patos: %d" % player.score


func update_weapons(player: HuntPlayer) -> void:
	var id := player.player_id
	if not _weapon_labels.has(id):
		return
	var weapon := player.current
	_weapon_labels[id].text = weapon.display_name if weapon else "—"
	if weapon == null or weapon.is_infinite():
		_ammo_labels[id].text = ""
	else:
		_ammo_labels[id].text = "%d balas" % player.get_ammo(weapon)
	var others: PackedStringArray = []
	for w in player.weapons:
		if w != weapon:
			others.append(w.display_name)
	_list_labels[id].texto = "{TRIANGULO} " + ", ".join(others) if not others.is_empty() else ""


## Ayuda abajo de la mitad del jugador (ej: "{X} Agarrar Sniper").
func set_hint(player: HuntPlayer, text: String) -> void:
	var hint: TextoConBotones = _hints[player.player_id]
	if hint.texto != text:
		hint.texto = text


## Aviso corto sobre la mira del jugador ("+1", "¡Te aturdieron!").
func flash(player: HuntPlayer, text: String, color: Color = Color.WHITE) -> void:
	var label: Label = _flashes[player.player_id]
	label.text = text
	label.modulate = color
	label.visible = true
	label.scale = Vector2.ONE * 1.4
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector2.ONE, 0.15)
	tween.tween_interval(flash_time)
	tween.tween_property(label, "modulate:a", 0.0, 0.25)


## La mira se pone roja un instante (le dio a algo).
func hit_marker(player: HuntPlayer) -> void:
	(_crosshairs[player.player_id] as HuntCrosshair).show_hit(hit_color)


func show_message(text: String, duration: float = 0.0) -> void:
	message_label.text = text
	message_label.visible = true
	_message_left = duration


# --- Armado ---------------------------------------------------------------------

func _build_player_hud(p: HuntPlayer) -> void:
	var id := p.player_id
	var right := id == 2
	var align := HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT

	# Arriba, en su costado: nombre y patos
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"PanelHUD"
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var title := Label.new()
	title.theme_type_variation = &"Encabezado"
	title.text = GameSettings.get_player_name(id).to_upper()
	title.modulate = p.color
	title.horizontal_alignment = align
	box.add_child(title)
	var score := Label.new()
	score.theme_type_variation = &"Encabezado"
	score.horizontal_alignment = align
	box.add_child(score)
	_score_labels[id] = score
	_anchor_corner(panel, right, false)

	# Abajo, en su costado: arma, balas y las otras armas
	var weapon_panel := PanelContainer.new()
	weapon_panel.theme_type_variation = &"PanelHUD"
	add_child(weapon_panel)
	var weapon_box := VBoxContainer.new()
	weapon_box.add_theme_constant_override("separation", 0)
	weapon_panel.add_child(weapon_box)
	var weapon_label := Label.new()
	weapon_label.theme_type_variation = &"Encabezado"
	weapon_label.horizontal_alignment = align
	weapon_box.add_child(weapon_label)
	_weapon_labels[id] = weapon_label
	var ammo_label := Label.new()
	ammo_label.horizontal_alignment = align
	weapon_box.add_child(ammo_label)
	_ammo_labels[id] = ammo_label
	var list := _make_button_text(align)
	list.button_height = 28
	weapon_box.add_child(list)
	_list_labels[id] = list
	_anchor_corner(weapon_panel, right, true)

	# Ayuda abajo al centro de su mitad
	var hint := _make_button_text(HORIZONTAL_ALIGNMENT_CENTER)
	hint.theme_type_variation = &"IndicacionTexto"
	hint.button_height = 34
	add_child(hint)
	hint.anchor_left = 0.5 if right else 0.0
	hint.anchor_right = 1.0 if right else 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_top = -84.0
	hint.offset_bottom = -40.0
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints[id] = hint

	# Dentro de su mitad: mira, mira del sniper, avisos
	var layer := CanvasLayer.new()
	layer.layer = 2
	viewports[id].add_child(layer)
	var scope := _make_scope()
	layer.add_child(scope)
	_scopes[id] = scope
	var crosshair := HuntCrosshair.new()
	crosshair.color = crosshair_color
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	layer.add_child(crosshair)
	_crosshairs[id] = crosshair
	var flash_label := Label.new()
	flash_label.theme_type_variation = &"Encabezado"
	flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flash_label.set_anchors_preset(Control.PRESET_CENTER)
	flash_label.offset_left = -300.0
	flash_label.offset_right = 300.0
	flash_label.offset_top = -120.0
	flash_label.offset_bottom = -70.0
	flash_label.pivot_offset = Vector2(300.0, 25.0)
	flash_label.visible = false
	layer.add_child(flash_label)
	_flashes[id] = flash_label
	var stun := Label.new()
	stun.theme_type_variation = &"Cartel"
	stun.text = "¡Aturdido!"
	stun.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stun.set_anchors_preset(Control.PRESET_CENTER)
	stun.offset_left = -400.0
	stun.offset_right = 400.0
	stun.offset_top = 60.0
	stun.offset_bottom = 160.0
	stun.modulate = hit_color
	stun.visible = false
	layer.add_child(stun)
	_stun_labels[id] = stun
	# El cartel del centro y el tiempo quedan arriba de todo
	move_child(message_label, -1)


func _make_button_text(align: HorizontalAlignment) -> TextoConBotones:
	var label := TextoConBotones.new()
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	label.alineacion = align
	return label


func _anchor_corner(control: Control, right: bool, bottom: bool) -> void:
	control.anchor_left = 1.0 if right else 0.0
	control.anchor_right = control.anchor_left
	control.anchor_top = 1.0 if bottom else 0.0
	control.anchor_bottom = control.anchor_top
	control.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	var margin := 24.0
	control.offset_left = -margin if right else margin
	control.offset_right = control.offset_left
	control.offset_top = -margin if bottom else margin
	control.offset_bottom = control.offset_top


# Mira del sniper: negro alrededor de un círculo, con una cruz fina
func _make_scope() -> ColorRect:
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform float aspect = 1.0;
void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float r = length(p);
	float outside = smoothstep(0.44, 0.45, r);
	float ring = smoothstep(0.425, 0.44, r) * (1.0 - outside);
	float line = (1.0 - smoothstep(0.0012, 0.0025, abs(p.x))) + (1.0 - smoothstep(0.0012, 0.0025, abs(p.y)));
	float gap = step(0.02, r);
	float cross_lines = clamp(line, 0.0, 1.0) * gap * (1.0 - outside);
	float dark = max(max(outside, ring * 0.8), cross_lines * 0.9);
	COLOR = vec4(0.0, 0.0, 0.0, dark);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	rect.material = material
	rect.visible = false
	rect.resized.connect(func() -> void:
		material.set_shader_parameter("aspect", rect.size.x / maxf(rect.size.y, 1.0)))
	return rect
