extends Control

# Menú principal: Jugar, Un jugador, Opciones (volumen) y Salir. "Jugar" arranca
# un torneo para dos con niveles al azar (ver GameSettings.new_tournament); los
# siguientes se juegan desde la pantalla de resultados. "Un jugador" pide la
# dificultad y arranca el mismo torneo contra la computadora (el Jugador 2).
# Abajo, las indicaciones de los botones.
# Se maneja con mouse o con cualquier mando (palanca / D-pad para moverse,
# ✕ / A acepta, ○ / B vuelve).
## Truco para destapar "Elegir nivel (dev)" en el juego exportado:
## △ △ □ ○ R1 R1 (en Xbox: Y Y X B RB RB)
const CHEAT_CODE := [
	JOY_BUTTON_Y, JOY_BUTTON_Y, JOY_BUTTON_X, JOY_BUTTON_B,
	JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
]
## Segundos máximos entre un botón y el siguiente.
const CHEAT_TIMEOUT := 2.0

var _cheat_index := 0
var _cheat_last_msec := 0
## Escena que se abre con "Jugar".
@export_file("*.tscn") var character_select_scene: String = "res://menus/character_select.tscn"
## Muestra "Elegir nivel (dev)" para arrancar directo en cualquier nivel. Solo
## aparece corriendo el juego desde el editor de Godot: en el juego exportado
## nunca está.
@export var show_dev_level_select: bool = true

## Cinemática que se ve al apretar "Jugar" (una vez por sesión).
@export_file("*.tscn") var cinematic_scene: String = "res://Cinematicas/mapa_laberinto_cinematica.tscn"

@onready var main_panel: Control = %MainPanel
@onready var options_panel: Control = %OptionsPanel
# Oscurece la imagen de fondo en Opciones para que se lean los textos
@onready var dim: Control = %Dim
@onready var play_button: Button = %PlayButton
@onready var options_button: Button = %OptionsButton
@onready var quit_button: Button = %QuitButton
@onready var back_button: Button = %BackButton
@onready var master_slider: HSlider = %MasterSlider
@onready var music_slider: HSlider = %MusicSlider
@onready var sfx_slider: HSlider = %SfxSlider
@onready var master_value: Label = %MasterValue
@onready var music_value: Label = %MusicValue
@onready var sfx_value: Label = %SfxValue
## Jugador 1 con teclado y mouse: el (único) mando queda para el Jugador 2.
@onready var keyboard_check: CheckButton = %KeyboardCheck
## Indicaciones de los botones del mando (abajo al centro).
@onready var indicaciones: HBoxContainer = %Indicaciones

# Selector de niveles para desarrollo (se arma por código con GameSettings.level_names)
var level_panel: VBoxContainer
var level_button: Button
# Modo un jugador: el botón del menú y el panel para elegir la dificultad de
# la CPU (se arman por código con GameSettings.CPU_DIFFICULTIES)
var cpu_panel: VBoxContainer
var single_button: Button


func _ready() -> void:
	Audio.play_music(Audio.music_menu)

	play_button.pressed.connect(_on_play_pressed)
	options_button.pressed.connect(_show_panel.bind(options_panel))
	quit_button.pressed.connect(get_tree().quit)
	back_button.pressed.connect(_show_panel.bind(main_panel))

	var buttons: Array[BaseButton] = [play_button, options_button, quit_button, keyboard_check, back_button]
	buttons.append_array(_build_single_player())
	if show_dev_level_select and OS.has_feature("editor"):
		buttons.append_array(_build_level_select())

	master_slider.value = GameSettings.master_volume * 100.0
	music_slider.value = GameSettings.music_volume * 100.0
	sfx_slider.value = GameSettings.sfx_volume * 100.0
	_refresh_values()
	for slider in [master_slider, music_slider, sfx_slider]:
		slider.value_changed.connect(_on_volume_changed)
		slider.drag_ended.connect(func(_changed: bool) -> void: Audio.play_sfx(Audio.ui_click))

	keyboard_check.button_pressed = GameSettings.keyboard_mouse_p1
	keyboard_check.toggled.connect(GameSettings.set_keyboard_mouse_p1)

	_show_panel(main_panel)

	# Sonidos después del foco inicial, para que no suenen al entrar
	for button in buttons:
		_connect_button_sounds(button)


func _unhandled_input(event: InputEvent) -> void:
	if not main_panel.visible and event.is_action_pressed("ui_cancel"):
		_show_panel(main_panel)
		get_viewport().set_input_as_handled()


func _show_panel(panel: Control) -> void:
	var previous: Control = null
	for p in [main_panel, options_panel, level_panel, cpu_panel]:
		if p == null:
			continue
		if p.visible:
			previous = p
		p.visible = p == panel
	dim.visible = panel != main_panel
	if panel == main_panel:
		Botones.llenar(indicaciones, [["X", "Seleccionar"]])
	else:
		Botones.llenar(indicaciones, [["X", "Seleccionar"], ["O", "Volver"]])

	if previous == options_panel:
		GameSettings.save_settings()

	if panel == options_panel:
		master_slider.grab_focus()
	elif panel == level_panel:
		level_panel.get_child(1).grab_focus()
	elif panel == cpu_panel:
		# Arranca sobre la última dificultad que se eligió
		cpu_panel.get_child(1 + GameSettings.cpu_difficulty).grab_focus()
	elif previous == options_panel:
		options_button.grab_focus()
	elif previous == cpu_panel and previous != null:
		single_button.grab_focus()
	elif previous == level_panel and previous != null:
		level_button.grab_focus()
	else:
		play_button.grab_focus()


func _on_play_pressed() -> void:
	GameSettings.vs_cpu = false
	# Por si en un jugador se usó el mando en vez del teclado (ver la selección de personaje)
	GameSettings.apply_controls()
	_start_tournament()


# Un jugador: el Jugador 2 lo maneja la computadora con la dificultad elegida
func _on_single_player(difficulty: int) -> void:
	GameSettings.vs_cpu = true
	GameSettings.cpu_difficulty = difficulty
	GameSettings.save_settings()
	GameSettings.apply_controls()
	_start_tournament()


func _start_tournament() -> void:
	MatchResult.reset_tournament()
	GameSettings.new_tournament()
	if cinematic_scene != "":
		SceneLoader.change_scene(cinematic_scene)
	else:
		SceneLoader.change_scene(character_select_scene)


# Agrega el botón "Un jugador" (debajo de "Jugar") y el panel para elegir la
# dificultad de la computadora. Devuelve los botones nuevos (para los sonidos).
func _build_single_player() -> Array[BaseButton]:
	var created: Array[BaseButton] = []
	single_button = _make_menu_button("Un jugador")
	main_panel.add_child(single_button)
	main_panel.move_child(single_button, play_button.get_index() + 1)
	single_button.pressed.connect(func() -> void: _show_panel(cpu_panel))
	created.append(single_button)

	cpu_panel = VBoxContainer.new()
	cpu_panel.visible = false
	cpu_panel.add_theme_constant_override("separation", 12)
	options_panel.get_parent().add_child(cpu_panel)
	var title := Label.new()
	title.text = "Contra la CPU"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.theme_type_variation = &"Titulo"
	cpu_panel.add_child(title)
	for i in GameSettings.CPU_DIFFICULTIES.size():
		var button := _make_menu_button(GameSettings.CPU_DIFFICULTIES[i].display_name)
		button.pressed.connect(_on_single_player.bind(i))
		cpu_panel.add_child(button)
		created.append(button)
	var back := _make_menu_button("Volver")
	back.pressed.connect(_show_panel.bind(main_panel))
	cpu_panel.add_child(back)
	created.append(back)
	return created


func _on_volume_changed(_value: float) -> void:
	GameSettings.set_volumes(master_slider.value / 100.0, music_slider.value / 100.0, sfx_slider.value / 100.0)
	_refresh_values()


func _refresh_values() -> void:
	master_value.text = "%d%%" % master_slider.value
	music_value.text = "%d%%" % music_slider.value
	sfx_value.text = "%d%%" % sfx_slider.value


# Agrega el botón "Elegir nivel (dev)" al menú y el panel con un botón por
# nivel. Devuelve los botones nuevos (para los sonidos).
func _build_level_select() -> Array[BaseButton]:
	var created: Array[BaseButton] = []
	level_button = _make_menu_button("Elegir nivel (dev)")
	main_panel.add_child(level_button)
	main_panel.move_child(level_button, quit_button.get_index())
	level_button.pressed.connect(func() -> void: _show_panel(level_panel))
	created.append(level_button)

	level_panel = VBoxContainer.new()
	level_panel.visible = false
	level_panel.add_theme_constant_override("separation", 12)
	options_panel.get_parent().add_child(level_panel)
	var title := Label.new()
	title.text = "Elegir nivel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.theme_type_variation = &"Titulo"
	level_panel.add_child(title)
	for i in GameSettings.level_scenes.size():
		var label := GameSettings.level_names[i] if i < GameSettings.level_names.size() else GameSettings.level_scenes[i]
		var button := _make_menu_button(label)
		button.pressed.connect(_on_level_chosen.bind(GameSettings.level_scenes[i]))
		level_panel.add_child(button)
		created.append(button)
	# Para probar la CPU en un nivel (con la dificultad elegida la última vez)
	var cpu_check := CheckButton.new()
	cpu_check.text = "Contra la CPU (%s)" % GameSettings.get_cpu_difficulty().display_name
	cpu_check.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cpu_check.button_pressed = GameSettings.vs_cpu
	cpu_check.toggled.connect(func(on: bool) -> void: GameSettings.vs_cpu = on)
	level_panel.add_child(cpu_check)
	created.append(cpu_check)
	var back := _make_menu_button("Volver")
	back.pressed.connect(_show_panel.bind(main_panel))
	level_panel.add_child(back)
	created.append(back)
	return created


func _make_menu_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(360, 56)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return button


# Torneo nuevo que arranca en el nivel elegido (después siguen otros al azar)
func _on_level_chosen(scene: String) -> void:
	MatchResult.reset_tournament()
	GameSettings.new_tournament(scene)
	SceneLoader.change_scene(character_select_scene)

func _connect_button_sounds(button: BaseButton) -> void:
	button.focus_entered.connect(Audio.play_sfx.bind(Audio.ui_hover))
	button.mouse_entered.connect(Audio.play_sfx.bind(Audio.ui_hover))
	button.pressed.connect(Audio.play_sfx.bind(Audio.ui_click))


func _input(event: InputEvent) -> void:
	# Solo en el menú principal y mientras el selector no esté creado
	if level_panel != null or not main_panel.visible:
		return
	if not (event is InputEventJoypadButton and event.pressed):
		return

	var now := Time.get_ticks_msec()
	if now - _cheat_last_msec > CHEAT_TIMEOUT * 1000.0:
		_cheat_index = 0
	_cheat_last_msec = now

	if event.button_index == CHEAT_CODE[_cheat_index]:
		_cheat_index += 1
		if _cheat_index == CHEAT_CODE.size():
			_cheat_index = 0
			_unlock_level_select()
	else:
		# Si se equivocó pero apretó el primer botón, ya cuenta como arranque
		_cheat_index = 1 if event.button_index == CHEAT_CODE[0] else 0


func _unlock_level_select() -> void:
	for button in _build_level_select():
		_connect_button_sounds(button)
	Audio.play_sfx(Audio.ui_click)
	level_button.grab_focus()
