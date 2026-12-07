class_name NailRound
extends Resource

# Una dificultad del nivel de los clavos: qué botones pueden salir, cuánto
# dura y qué tan rápido caen. La velocidad sube de a poco durante la
# dificultad: empieza con los valores "Start" y termina con los "End". Se
# editan en la lista "Rounds" del nodo NailLevel; se juegan una atrás de la
# otra, sin pausa.

## Nombre que se muestra al empezar.
@export var title: String = "Dificultad"
## Botones que pueden salir.
@export_flags("✕", "○", "□", "△", "R1", "L1") var buttons: int = 7
## Duración.
@export_range(5.0, 120.0, 0.5, "suffix:s") var duration: float = 30.0

@export_group("Velocidad")
## Segundos que tarda un clavo en caer al principio (lo que tarda el aro en
## cerrarse). Más bajo = más rápido.
@export_range(0.3, 6.0, 0.05, "suffix:s") var fall_time_start: float = 2.4
## Segundos que tarda en caer al final.
@export_range(0.3, 6.0, 0.05, "suffix:s") var fall_time_end: float = 2.1
## Tiempo entre un clavo y el siguiente al principio.
@export_range(0.2, 6.0, 0.05, "suffix:s") var interval_start: float = 1.8
## Tiempo entre un clavo y el siguiente al final.
@export_range(0.2, 6.0, 0.05, "suffix:s") var interval_end: float = 1.5
## Cuánto puede variar ese tiempo (0.2 = ±20%).
@export_range(0.0, 0.9, 0.05) var interval_jitter: float = 0.15

@export_group("Combinados")
## Probabilidad de que caigan dos clavos juntos (botones distintos, hay que
## apretar los dos).
@export_range(0.0, 1.0, 0.05) var double_chance: float = 0.0


func get_buttons() -> Array[int]:
	return NailButtons.from_mask(buttons)


## Tiempo de caída a "progress" (0 = empieza, 1 = termina) de la dificultad.
func fall_time_at(progress: float) -> float:
	return lerpf(fall_time_start, fall_time_end, clampf(progress, 0.0, 1.0))


func interval_at(progress: float) -> float:
	return lerpf(interval_start, interval_end, clampf(progress, 0.0, 1.0))
