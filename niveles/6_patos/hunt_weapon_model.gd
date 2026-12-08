class_name HuntWeaponModel

# Modelo de un arma: el de WeaponData.model_scene o, mientras no haya uno, una
# figura simple hecha con cajas y cilindros. Las armas apuntan hacia -Z (hacia
# adelante del jugador). El nodo "Muzzle" marca la boca del caño.


static func build(data: WeaponData) -> Node3D:
	if data.model_scene:
		var model := data.model_scene.instantiate() as Node3D
		if model.get_node_or_null("Muzzle") == null:
			var muzzle := Marker3D.new()
			muzzle.name = "Muzzle"
			muzzle.position = Vector3(0.0, 0.0, -0.5)
			model.add_child(muzzle)
		return model
	var root := Node3D.new()
	root.name = data.display_name
	var material := StandardMaterial3D.new()
	material.albedo_color = data.placeholder_color
	material.roughness = 0.6
	var dark := StandardMaterial3D.new()
	dark.albedo_color = data.placeholder_color.darkened(0.5)
	var length := 0.3
	match data.placeholder_shape:
		WeaponData.Shape.STICK:
			_cylinder(root, Vector3(0.0, 0.0, -0.45), 0.045, 1.1, material, true)
			length = 1.0
		WeaponData.Shape.PISTOL:
			_box(root, Vector3(0.0, 0.03, -0.12), Vector3(0.07, 0.09, 0.3), material)
			_box(root, Vector3(0.0, -0.07, -0.02), Vector3(0.06, 0.16, 0.08), dark)
			length = 0.27
		WeaponData.Shape.SMG:
			_box(root, Vector3(0.0, 0.03, -0.2), Vector3(0.09, 0.12, 0.5), material)
			_box(root, Vector3(0.0, -0.1, -0.22), Vector3(0.06, 0.18, 0.07), dark)
			_box(root, Vector3(0.0, -0.06, 0.04), Vector3(0.06, 0.13, 0.07), dark)
			_cylinder(root, Vector3(0.0, 0.04, -0.5), 0.02, 0.15, dark, true)
			length = 0.58
		WeaponData.Shape.SNIPER:
			_box(root, Vector3(0.0, 0.0, -0.1), Vector3(0.08, 0.1, 0.6), material)
			_cylinder(root, Vector3(0.0, 0.02, -0.65), 0.02, 0.6, dark, true)
			_cylinder(root, Vector3(0.0, 0.1, -0.15), 0.035, 0.3, dark, true)
			_box(root, Vector3(0.0, -0.06, 0.2), Vector3(0.07, 0.14, 0.18), material)
			length = 0.95
		_:
			_box(root, Vector3(0.0, 0.0, -0.15), Vector3(0.08, 0.1, 0.35), material)
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.03, -length)
	root.add_child(muzzle)
	return root


static func _box(parent: Node3D, center: Vector3, size: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = center
	parent.add_child(instance)


# Cilindro acostado a lo largo de Z si "along_z"
static func _cylinder(parent: Node3D, center: Vector3, radius: float, height: float, material: Material, along_z: bool) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 1
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = center
	if along_z:
		instance.rotation.x = PI * 0.5
	parent.add_child(instance)


## Pone todas las partes visibles de "root" en la capa de render "layer"
## (1 a 20). Sirve para que la cámara en primera persona no vea al propio jugador.
static func set_render_layer(root: Node, layer: int) -> void:
	if root is VisualInstance3D:
		(root as VisualInstance3D).layers = 1 << (layer - 1)
	for child in root.get_children():
		set_render_layer(child, layer)
