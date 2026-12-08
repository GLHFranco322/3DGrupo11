class_name HuntCrosshair
extends Control

# Mira del centro de la pantalla de un jugador: cuatro rayitas que se abren
# según el desvío del arma (más cerradas apuntando) y un punto. Con el palo,
# solo un circulito. Se pone de color un instante cuando la bala le da a algo.

var color: Color = Color.WHITE
## Desvío del arma (grados): separa las rayitas.
var spread: float = 2.0:
	set(value):
		if not is_equal_approx(spread, value):
			spread = value
			queue_redraw()
var melee: bool = false:
	set(value):
		if melee != value:
			melee = value
			queue_redraw()

var _gap: float = 10.0
var _hit_left: float = 0.0
var _hit_color: Color = Color.RED


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	var target_gap := 6.0 + spread * 5.0
	if absf(_gap - target_gap) > 0.1:
		_gap = lerpf(_gap, target_gap, minf(12.0 * delta, 1.0))
		queue_redraw()
	if _hit_left > 0.0:
		_hit_left -= delta
		if _hit_left <= 0.0:
			queue_redraw()


func show_hit(hit_color: Color) -> void:
	_hit_color = hit_color
	_hit_left = 0.25
	queue_redraw()


func _draw() -> void:
	var c := _hit_color if _hit_left > 0.0 else color
	var shadow := Color(0.0, 0.0, 0.0, 0.5)
	if melee:
		draw_arc(Vector2.ZERO, 9.0, 0.0, TAU, 24, shadow, 5.0)
		draw_arc(Vector2.ZERO, 9.0, 0.0, TAU, 24, c, 2.5)
		return
	var length := 14.0
	for dir in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(dir * _gap, dir * (_gap + length), shadow, 6.0)
		draw_line(dir * _gap, dir * (_gap + length), c, 3.0)
	draw_circle(Vector2.ZERO, 3.5, shadow)
	draw_circle(Vector2.ZERO, 2.0, c)
	if _hit_left > 0.0:
		# Cruz de acierto
		for dir in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(dir.normalized() * 8.0, dir.normalized() * 20.0, c, 3.0)
