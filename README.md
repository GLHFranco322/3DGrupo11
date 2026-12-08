# Se busca Gerente

Juego de fiesta en Godot 4.6 para 2 jugadores con pantalla dividida (o 1 contra la CPU: "Un jugador" en el menú).

## Carpetas

Cada nivel tiene su carpeta con todo lo suyo junto: escenas (`.tscn`), scripts (`.gd`), shaders y recursos.

```
sistema/          Autoloads: Audio, GameSettings, Controls, MatchResult, SceneLoader
				  y la entrada de los jugadores (PlayerInput: mando o CPU)
menus/            Menú principal, selección de personaje, resultados
personajes/       Carlos y Triángulo (.tres), CharacterData, nombres de animaciones, script de importación
				  (los modelos .glb van en assets/personajes/<personaje>/)
lugares/          Habitaciones que aparecen en el laberinto (MazeRoom) y el taller del nivel 4
niveles/
  comun/          Lo que usan varios niveles: cámara en tercera persona, ItemTimer, ModelUtils
	cpu/          La computadora del modo un jugador: CpuBrain y las dificultades (.tres)
  1_patio/        El patio (patio.tscn)
	cortadora/    La cortadora de pasto y sus partículas
	items/        Piedra, pozo y bota
	jugador/      Player y su máquina de estados
  2_ferreteria/   El laberinto de la ferretería (store_level.tscn)
	kit/          Piezas sacadas del mapa de Fabricio (paredes, muebles, zona de atención)
	mapa_fabricio/ El mapa hecho a mano de Fabricio (de ahí sale el kit)
	herramientas/ Las herramientas que se piden (.tres de ItemData)
	trampas/      Banana y hielo
  3_carrera/      La carrera de carretillas (race_level.tscn)
	items/        Piedra, pozo, caña y el spawner
	pista/        Rampas de turbo, rejas eléctricas, huecos, barro, conos
	shaders/
	materiales/
  4_rompecabezas/ Los rompecabezas (puzzle_level.tscn)
  5_clavos/       Los clavos (nail_level.tscn): martillar con el botón justo
  6_patos/        Los patos (hunt_level.tscn): shooter en un bosque
	armas/        Pistola, metralleta, sniper y palo (.tres de WeaponData)
	patos/        El pato en 2D (pato.svg: hoja de 4 cuadros), su escena y el spawner
mesh_libraries/   MeshLibrary y las escenas con las que se arma
assets/           Modelos, texturas y packs de terceros (compartidos entre niveles)
  personajes/     Un .glb por personaje y los de animaciones extra (Versiones viejas = sin usar)
sonidos/
  musica/         Música de los menús y de cada nivel
  efectos/        Efectos de sonido (cuál va dónde: sistema/audio.tscn)
```

Para mover un archivo, conviene hacerlo desde el panel Sistema de archivos del editor de Godot, que actualiza solo las referencias.
