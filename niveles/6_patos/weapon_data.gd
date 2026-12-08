class_name WeaponData
extends Resource

# Un arma del nivel de los patos (pistola, metralleta, sniper, palo). Los
# valores se ajustan desde el inspector, en los .tres de "armas/".

enum Kind { MELEE, GUN }
## Figura provisoria (mientras no haya "Model Scene").
enum Shape { STICK, PISTOL, SMG, SNIPER, BOX }

## Nombre que se ve en el HUD y en las ayudas.
@export var display_name: String = "Arma"
@export var kind: Kind = Kind.GUN
## Modelo del arma en la mano. Vacío = una figura simple armada por código
## (ver HuntWeaponModel) con "placeholder_color".
@export var model_scene: PackedScene
@export var placeholder_shape: Shape = Shape.BOX
@export var placeholder_color: Color = Color(0.25, 0.25, 0.28)
## Orden en el inventario (al cambiar de arma con △ se recorren en este orden).
@export_range(0, 10) var slot: int = 0

@export_group("Disparo")
## Tiempo mínimo entre un disparo (o una ráfaga) y el siguiente.
@export_range(0.05, 5.0, 0.05, "suffix:s") var cooldown: float = 0.4
## Balas por cada vez que se aprieta (3 = ráfaga de 3).
@export_range(1, 10) var burst_count: int = 1
## Tiempo entre las balas de una ráfaga.
@export_range(0.01, 1.0, 0.01, "suffix:s") var burst_interval: float = 0.08
## Desvío máximo de cada bala disparando desde la cadera.
@export_range(0.0, 20.0, 0.1, "suffix:°") var spread: float = 3.0
## Desvío máximo apuntando (L2).
@export_range(0.0, 20.0, 0.1, "suffix:°") var aim_spread: float = 1.0
## Alcance de las balas (o del golpe, si es cuerpo a cuerpo).
@export_range(1.0, 500.0, 1.0, "suffix:u") var weapon_range: float = 90.0
## Patos que puede bajar una misma bala (el sniper atraviesa).
@export_range(1, 5) var pierce: int = 1

@export_group("Munición")
## Balas que trae al agarrarla del piso (0 = infinita, como el palo).
@export_range(0, 200) var ammo_per_pickup: int = 12
## Máximo de balas que se pueden llevar.
@export_range(0, 400) var max_ammo: int = 24

@export_group("Apuntar (L2)")
## Campo de visión apuntando. Más chico = más zoom.
@export_range(5.0, 90.0, 1.0, "suffix:°") var aim_fov: float = 55.0
## Apuntando se ve en primera persona, con mira (el sniper).
@export var first_person_aim: bool = false
## Velocidad de la cámara apuntando (1 = la normal).
@export_range(0.05, 1.0, 0.05) var aim_turn_factor: float = 0.6

@export_group("Contra el rival")
## Segundos que queda aturdido el rival al recibir el golpe o la bala.
@export_range(0.0, 10.0, 0.1, "suffix:s") var stun_time: float = 1.5
## Empujón al rival (el palo).
@export_range(0.0, 20.0, 0.5, "suffix:u/s") var push: float = 0.0
## Ancho del golpe, si es cuerpo a cuerpo.
@export_range(10.0, 360.0, 5.0, "suffix:°") var melee_angle: float = 100.0


func is_melee() -> bool:
	return kind == Kind.MELEE


## Munición infinita (el palo).
func is_infinite() -> bool:
	return ammo_per_pickup == 0
