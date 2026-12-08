class_name DayNightCycle
extends Node

# Ciclo del día del nivel de los patos: arranca de día, a la tarde, y a lo
# largo de la partida el sol baja, el cielo se pone naranja y termina de noche
# (con luz de luna, para que se siga viendo). El nivel llama set_progress(0 a 1).
#
# Cada color se ajusta en el inspector con tres momentos: día (0), atardecer
# ("Sunset At") y noche (1).

@export var sun: DirectionalLight3D
@export var environment: WorldEnvironment

@export_group("Momentos")
## En qué punto de la partida es el atardecer (0 = al empezar, 1 = al final).
@export_range(0.05, 0.95, 0.01) var sunset_at: float = 0.65
## Altura del sol al empezar y al final (grados sobre el horizonte; negativo =
## ya se puso: queda la luz de la luna).
@export var sun_elevation: Vector2 = Vector2(55.0, -15.0)
## Hacia dónde está el sol (grados, alrededor del eje vertical).
@export_range(-180.0, 180.0, 1.0, "suffix:°") var sun_heading: float = -60.0

@export_group("Cielo")
@export var sky_top: PackedColorArray = [Color(0.25, 0.5, 0.9), Color(0.3, 0.3, 0.6), Color(0.05, 0.08, 0.22)]
@export var sky_horizon: PackedColorArray = [Color(0.7, 0.85, 1.0), Color(1.0, 0.55, 0.3), Color(0.16, 0.2, 0.38)]
@export var ground_horizon: PackedColorArray = [Color(0.45, 0.55, 0.45), Color(0.45, 0.3, 0.25), Color(0.1, 0.12, 0.18)]

@export_group("Luz")
@export var sun_color: PackedColorArray = [Color(1.0, 0.97, 0.9), Color(1.0, 0.6, 0.35), Color(0.55, 0.65, 1.0)]
@export var sun_energy: PackedFloat32Array = [1.2, 0.9, 0.55]
@export var ambient_energy: PackedFloat32Array = [0.55, 0.5, 0.75]
## Color de la luz ambiente (la que ilumina lo que está a la sombra).
@export var ambient_color: PackedColorArray = [Color(0.75, 0.8, 0.85), Color(0.85, 0.62, 0.5), Color(0.3, 0.36, 0.6)]
@export var fog_color: PackedColorArray = [Color(0.7, 0.8, 0.9), Color(0.8, 0.5, 0.4), Color(0.1, 0.13, 0.25)]
## Brillo de los patos (son dibujos sin sombra: de noche se oscurecen un poco).
@export var duck_light: PackedFloat32Array = [1.0, 0.92, 0.78]

var progress: float = 0.0
var _sky: ProceduralSkyMaterial


func _ready() -> void:
	var env := environment.environment if environment else null
	if env and env.sky and env.sky.sky_material is ProceduralSkyMaterial:
		# Copia: el recurso del .tscn no se toca
		env.sky.sky_material = env.sky.sky_material.duplicate()
		_sky = env.sky.sky_material
	set_progress(0.0)


func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)
	if sun:
		var elevation := lerpf(sun_elevation.x, sun_elevation.y, progress)
		# Bajo el horizonte la luz pasa a ser la luna: del otro lado y arriba
		var light_elevation := elevation if elevation > 4.0 else lerpf(4.0, 35.0, clampf((4.0 - elevation) / 19.0, 0.0, 1.0))
		var heading := sun_heading if elevation > 4.0 else sun_heading + 180.0
		sun.rotation = Vector3(deg_to_rad(-light_elevation), deg_to_rad(heading), 0.0)
		sun.light_color = _color(sun_color)
		sun.light_energy = _float(sun_energy)
	if _sky:
		_sky.sky_top_color = _color(sky_top)
		_sky.sky_horizon_color = _color(sky_horizon)
		_sky.ground_horizon_color = _color(ground_horizon)
		_sky.ground_bottom_color = _color(ground_horizon).darkened(0.5)
	var env := environment.environment if environment else null
	if env:
		env.ambient_light_energy = _float(ambient_energy)
		env.ambient_light_color = _color(ambient_color)
		env.fog_light_color = _color(fog_color)


func get_duck_light() -> float:
	return _float(duck_light)


# Valor de una lista de tres (día, atardecer, noche) para el momento actual
func _color(list: PackedColorArray) -> Color:
	if list.size() < 3:
		return list[0] if not list.is_empty() else Color.WHITE
	if progress <= sunset_at:
		return list[0].lerp(list[1], _ease(progress / sunset_at))
	return list[1].lerp(list[2], _ease((progress - sunset_at) / (1.0 - sunset_at)))


func _float(list: PackedFloat32Array) -> float:
	if list.size() < 3:
		return list[0] if not list.is_empty() else 1.0
	if progress <= sunset_at:
		return lerpf(list[0], list[1], _ease(progress / sunset_at))
	return lerpf(list[1], list[2], _ease((progress - sunset_at) / (1.0 - sunset_at)))


# Los cambios fuertes pasan más cerca del atardecer
func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)
