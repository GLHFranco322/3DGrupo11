class_name CpuDifficulty
extends Resource

# Qué tan bien juega la computadora (modo un jugador). Cada nivel usa estos
# valores a su manera (ver el CpuBrain de cada nivel). Hay uno por dificultad
# en esta carpeta: facil.tres, normal.tres y dificil.tres.

## Nombre que se ve en el menú.
@export var display_name: String = "Normal"
## Segundos que tarda en reaccionar (desde que ve algo hasta que aprieta).
@export_range(0.0, 2.0, 0.01, "suffix:s") var reaction_time: float = 0.3
## Qué tan preciso es, de 0 a 1 (1 = perfecto): el momento justo en los
## clavos, la puntería de las piedras, el recorrido en la carrera.
@export_range(0.0, 1.0, 0.01) var precision: float = 0.75
## Probabilidad de equivocarse en cada decisión (botón equivocado, soltar la
## pieza lejos, ir para otro lado).
@export_range(0.0, 1.0, 0.01) var mistake_chance: float = 0.06
## Qué tan a fondo mueve la palanca (1 = como un jugador a fondo).
@export_range(0.1, 1.0, 0.01) var speed: float = 0.85
## Ganas de molestar al rival, de 0 a 1 (piedras, trampas, piñas, items).
@export_range(0.0, 1.0, 0.01) var aggression: float = 0.6
