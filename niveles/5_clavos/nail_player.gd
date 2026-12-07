class_name NailPlayer
extends Node3D

# Jugador del nivel de los clavos. Está parado detrás de su parte de la mesa,
# mirando a la cámara. No se mueve: solo aprieta el botón que tiene cada clavo
# cuando llega a la mesa. Si aprieta uno equivocado, el martillo se le traba
# un ratito.
#
# Botones (se cambian en Proyecto → Configuración → Mapa de entrada):
#   ✕ ○ □ △ R1 L1   (p*_btn_cross, p*_btn_circle, p*_btn_square,
#                    p*_btn_triangle, p*_btn_r1, p*_btn_l1)

@export_group("Jugador")
## Número de jugador. Define qué controles usa (acciones "p1_*" o "p2_*").
@export_range(1, 2) var player_id: int = 1
## Color del jugador (HUD, resultados).
@export var color: Color = Color.WHITE

@export_group("Martillo")
## Segundos que queda trabado el martillo después de un error.
@export_range(0.0, 3.0, 0.05, "suffix:s") var jam_time: float = 0.6

@export_group("Cámara")
## Distancia de la cámara al centro de su parte de la mesa (del lado de enfrente).
@export_range(0.5, 6.0, 0.05, "suffix:u") var camera_distance: float = 2.5
## Altura de la cámara sobre la mesa.
@export_range(0.0, 3.0, 0.05, "suffix:u") var camera_height: float = 0.95
## Altura (sobre la mesa) del punto al que mira.
@export_range(-1.0, 2.0, 0.05, "suffix:u") var look_height: float = 0.4
## Profundidad del punto al que mira (negativo = hacia el personaje).
@export_range(-2.0, 2.0, 0.05, "suffix:u") var look_depth: float = -0.35
## Campo de visión vertical.
@export_range(20.0, 120.0, 1.0, "suffix:°") var camera_fov: float = 50.0

@export_group("Personaje")
## Personaje si no se eligió uno en el menú (al probar la escena directo).
@export var default_character: CharacterData
## Multiplicador de tamaño del personaje en este nivel.
@export_range(0.1, 5.0, 0.05) var size_multiplier: float = 1.0
## Distancia del personaje al borde de la mesa.
@export_range(0.0, 2.0, 0.01, "suffix:u") var stand_distance: float = 0.3

const ANIM_HIT := &"golpear"

## Lo pone el nivel: false durante la cuenta regresiva, entre rondas y al terminar.
var controls_enabled: bool = false
## Puntaje para la pantalla de resultados (lo pone el nivel).
var score: int = 0
## Contadores (los lleva el nivel).
var perfects: int = 0
var goods: int = 0
var misses: int = 0
var mistakes: int = 0
## Su parte de la mesa (lo pone el nivel).
var board: NailBoard
## Lo que aprieta (el mando o la computadora). Se crea en _ready.
var input: PlayerInput

var _character: CharacterData
var _anim: AnimationPlayer
var _jam_left: float = 0.0


func _ready() -> void:
	input = PlayerInput.attach(self, player_id)
	input.pressed.connect(_on_input_pressed)


## Prepara al jugador detrás de su parte de la mesa ("table_depth" = ancho de
## la mesa de adelante hacia atrás; "table_height" = altura de la mesa).
func setup(player_board: NailBoard, camera: Camera3D, table_depth: float, table_height: float) -> void:
	board = player_board
	_character = GameSettings.get_character(player_id)
	if _character == null:
		_character = default_character
	global_transform = board.global_transform
	_load_model(Vector3(0.0, -table_height, -table_depth * 0.5 - stand_distance))
	if camera:
		var eye := board.to_global(Vector3(0.0, camera_height, camera_distance))
		var look := board.to_global(Vector3(0.0, look_height, look_depth))
		camera.fov = camera_fov
		camera.look_at_from_position(eye, look, Vector3.UP)


func is_jammed() -> bool:
	return _jam_left > 0.0


func _process(delta: float) -> void:
	if _jam_left > 0.0:
		_jam_left -= delta
		if _jam_left <= 0.0:
			play_animation(Player.ANIM_IDLE)


func _on_input_pressed(action: String) -> void:
	if not controls_enabled or board == null:
		return
	var button := NailButtons.ACTIONS.find(action)
	if button >= 0:
		press(button)


## Aprieta un botón (lo llama la entrada; en el online lo mandaría la red).
func press(button: int) -> void:
	if is_jammed():
		return
	var result := board.press(button)
	if result == NailBoard.Result.MISTAKE:
		_jam_left = jam_time
		play_animation(Player.ANIM_STUNNED)
	elif result == NailBoard.Result.PERFECT or result == NailBoard.Result.GOOD:
		play_animation(ANIM_HIT, true)


# --- Personaje ----------------------------------------------------------------

func _load_model(local_position: Vector3) -> void:
	if _character == null or _character.model_scene == null:
		return
	var model := _character.model_scene.instantiate() as Node3D
	model.name = "Model"
	add_child(model)
	# Los modelos miran a +Z: el jugador mira hacia la cámara
	model.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _character.model_scale * size_multiplier), local_position)
	ModelUtils.tint(model, GameSettings.get_character_tint(player_id))
	_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	Player.merge_animations(_anim, _character.extra_animations)
	AnimNames.normalize(_anim)
	if _anim:
		_anim.animation_finished.connect(_on_animation_finished)
	play_animation(Player.ANIM_IDLE)


## Reproduce una animación del personaje (si la tiene; si no, "idle").
## "restart" = la vuelve a empezar aunque ya se esté viendo.
func play_animation(anim_name: StringName, restart: bool = false) -> void:
	if _anim == null:
		return
	if not _anim.has_animation(anim_name):
		anim_name = Player.ANIM_IDLE
	if not _anim.has_animation(anim_name):
		return
	if restart and _anim.current_animation == anim_name:
		_anim.seek(0.0, true)
	else:
		_anim.play(anim_name)


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == ANIM_HIT and not is_jammed():
		play_animation(Player.ANIM_IDLE)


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
