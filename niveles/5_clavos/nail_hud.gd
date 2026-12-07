class_name NailHud
extends CanvasLayer

# HUD del nivel de los clavos. Arma por código la pantalla dividida (jugador 1
# a la izquierda, jugador 2 a la derecha), con una cámara en cada mitad. En la
# esquina de cada mitad: puntos y perfectos; abajo, los botones que valen en
# la ronda; arriba al medio, la ronda y el tiempo; carteles en el centro.

## Cuando quedan menos de estos segundos de partida, el tiempo se muestra en rojo.
@export_range(0.0, 60.0, 1.0, "suffix:s") var warning_time: float = 10.0
@export var warning_color: Color = Color(1.0, 0.3, 0.3)

var _cameras: Dictionary = {}
var _views: Dictionary = {}
var _titles: Dictionary = {}
var _points: Dictionary = {}
var _perfects: Dictionary = {}
var _buttons: Dictionary = {}
var _round_label: Label
var _time_label: Label
var _message_label: Label
var _sub_message: TextoConBotones
var _message_token: int = 0
var _banner: PanelContainer
var _banner_title: Label
var _banner_sub: TextoConBotones
var _banner_tween: Tween


func _ready() -> void:
	var split := HBoxContainer.new()
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	split.add_theme_constant_override("separation", 4)
	split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(split)
	for id in [1, 2]:
		# Cada mitad: la imagen de su cámara y, encima, sus textos
		var half := Control.new()
		half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		half.mouse_filter = Control.MOUSE_FILTER_IGNORE
		split.add_child(half)
		var container := SubViewportContainer.new()
		container.stretch = true
		container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		container.mouse_filter = Control.MOUSE_FILTER_IGNORE
		half.add_child(container)
		var viewport := SubViewport.new()
		viewport.handle_input_locally = false
		container.add_child(viewport)
		var camera := Camera3D.new()
		camera.name = "Camera%d" % id
		viewport.add_child(camera)
		_cameras[id] = camera
		_views[id] = half
		_build_corner(id, half)

	var top := PanelContainer.new()
	top.theme_type_variation = &"PanelHUD"
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.position.y += 20.0
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(column)
	_round_label = _make_label(&"")
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_round_label)
	_time_label = _make_label(&"Encabezado")
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_time_label)

	# Cartel del centro y, debajo, una línea con botones (ej: "Se suma {TRIANGULO}")
	var center := VBoxContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_message_label = _make_label(&"Cartel")
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.visible = false
	center.add_child(_message_label)
	_sub_message = _make_buttons_text(70)
	_sub_message.visible = false
	center.add_child(_sub_message)

	# Cartel de cada dificultad, arriba al medio debajo del reloj
	var banner_row := HBoxContainer.new()
	banner_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	banner_row.alignment = BoxContainer.ALIGNMENT_CENTER
	banner_row.position.y = 150.0
	banner_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(banner_row)
	_banner = PanelContainer.new()
	_banner.theme_type_variation = &"PanelHUD"
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false
	banner_row.add_child(_banner)
	var banner_column := VBoxContainer.new()
	banner_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner.add_child(banner_column)
	_banner_title = _make_label(&"Encabezado")
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_column.add_child(_banner_title)
	_banner_sub = _make_buttons_text(48)
	_banner_sub.custom_minimum_size.x = 520.0
	banner_column.add_child(_banner_sub)


## Cámara de la mitad de la pantalla del jugador "id".
func get_camera(id: int) -> Camera3D:
	return _cameras[id]


func setup(players: Array) -> void:
	for p in players:
		_titles[p.player_id].text = GameSettings.get_player_name(p.player_id).to_upper()
		_titles[p.player_id].modulate = p.color
		set_score(p)
		set_buttons(p.player_id, 0)


## Puntos y perfectos del jugador.
func set_score(player) -> void:
	_points[player.player_id].text = "Puntos: %d" % player.score
	_perfects[player.player_id].text = "Perfectos: %d" % player.perfects


## Botones que valen en la ronda (máscara, ver NailButtons), abajo de cada mitad.
func set_buttons(id: int, mask: int, order: Array[int] = []) -> void:
	var text := NailButtons.marks(mask, order)
	if _buttons[id].texto != text:
		_buttons[id].texto = text


func set_round(index: int, total: int) -> void:
	_round_label.text = "Dificultad %d de %d" % [index + 1, total]


## Cartel de una dificultad nueva, arriba (debajo del reloj) para no tapar los
## clavos: un título y una línea que acepta botones ({TRIANGULO}...).
func show_banner(title: String, sub_text: String, duration: float) -> void:
	_banner_title.text = title
	_banner_sub.texto = sub_text
	_banner_sub.visible = sub_text != ""
	_banner.visible = true
	_banner.modulate.a = 1.0
	_banner.pivot_offset = _banner.size * 0.5
	_banner.scale = Vector2.ONE * 0.4
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(maxf(duration - 0.6, 0.0))
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.3)
	_banner_tween.tween_callback(_banner.hide)


func set_time(seconds: float) -> void:
	var total := int(ceil(seconds))
	@warning_ignore("integer_division")
	var minutes := total / 60
	_time_label.text = "%d:%02d" % [minutes, total % 60]
	_time_label.modulate = warning_color if seconds <= warning_time else Color.WHITE


## Muestra un cartel en el centro (y abajo, una línea opcional con botones).
## "duration" > 0 = se oculta solo.
func show_message(text: String, duration: float = 0.0, sub_text: String = "") -> void:
	_message_label.text = text
	_message_label.visible = true
	_sub_message.texto = sub_text
	_sub_message.visible = sub_text != ""
	_message_token += 1
	if duration > 0.0:
		var token := _message_token
		await create_tween().tween_interval(duration).finished
		if token == _message_token:
			_message_label.visible = false
			_sub_message.visible = false


## Cartel chico sobre la mitad de un jugador (ej: "¡Uy!").
func flash(player, text: String, color: Color, duration: float = 0.5) -> void:
	var label := _make_label(&"Cartel")
	label.text = text
	label.modulate = color
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.pivot_offset = _views[player.player_id].size * 0.5
	_views[player.player_id].add_child(label)
	label.scale = Vector2.ONE * 0.3
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(duration)
	tween.tween_property(label, "modulate:a", 0.0, 0.25)
	tween.tween_callback(label.queue_free)


# Esquina de afuera de cada mitad (arriba a la izquierda el 1, a la derecha el
# 2, así no pisan la ronda del medio), y los botones de la ronda abajo
func _build_corner(id: int, container: Control) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"PanelHUD"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(panel)
	if id == 1:
		panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		panel.position = Vector2(24.0, 20.0)
	else:
		panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		panel.offset_left = -24.0
		panel.offset_right = -24.0
		panel.offset_top = 20.0
	var column := VBoxContainer.new()
	panel.add_child(column)
	_titles[id] = _make_label(&"Encabezado")
	_points[id] = _make_label(&"")
	_perfects[id] = _make_label(&"")
	for label in [_titles[id], _points[id], _perfects[id]]:
		column.add_child(label)
		if id == 2:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	var buttons := _make_buttons_text(56)
	buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	buttons.position.y -= 24.0
	_buttons[id] = buttons
	container.add_child(buttons)


func _make_buttons_text(height: int) -> TextoConBotones:
	var text := TextoConBotones.new()
	text.theme_type_variation = &"IndicacionTexto"
	text.fit_content = true
	text.scroll_active = false
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	text.button_height = height
	text.alineacion = HORIZONTAL_ALIGNMENT_CENTER
	return text


func _make_label(variation: StringName) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
