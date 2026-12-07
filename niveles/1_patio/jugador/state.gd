class_name State
extends Node

# Se emite desde los estados hijos (idle.gd, walk.gd, etc.)
@warning_ignore("unused_signal")
signal transitioned(state_name: String)

var player: Player


func enter() -> void:
	pass


func exit() -> void:
	pass


func physics_update(_delta: float) -> void:
	pass


func get_move_input() -> Vector2:
	if not player.controls_enabled or player.input == null:
		return Vector2.ZERO
	return player.input.get_vector("left", "right", "up", "down")


func is_run_pressed() -> bool:
	if not player.controls_enabled or player.input == null:
		return false
	return player.input.is_pressed("run")
