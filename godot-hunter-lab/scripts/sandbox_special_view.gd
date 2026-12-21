class_name SandboxSpecialView
extends Node3D

# The same primitive effects as main.gd, sized from the owning special profile.
var warning := MeshInstance3D.new()
var beam := MeshInstance3D.new()
var core := MeshInstance3D.new()
var ring := MeshInstance3D.new()
var cloud := MeshInstance3D.new()
var tusk := MeshInstance3D.new()
var impact := MeshInstance3D.new()
var shadow := MeshInstance3D.new()
var spin := MeshInstance3D.new()

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material

func configure(special: SandboxSpecial) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(1, 0.035, 1)
	warning.mesh = box
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 1
	cylinder.bottom_radius = 1
	cylinder.height = 1
	beam.mesh = cylinder
	core.mesh = cylinder
	shadow.mesh = cylinder
	var torus := TorusMesh.new()
	torus.inner_radius = 0.97
	torus.outer_radius = 1.03
	ring.mesh = torus
	impact.mesh = torus
	spin.mesh = torus
	var sphere := SphereMesh.new()
	sphere.radius = 1
	sphere.height = 2
	cloud.mesh = sphere
	# Original sandbox curved tooth geometry, one preallocated projectile only.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in range(8):
		for side in range(12):
			for corner in [[row,side],[row+1,side+1],[row+1,side],[row,side],[row,side+1],[row+1,side+1]]:
				var t := float(corner[0])/8.0
				var angle := float(corner[1])*TAU/12.0
				var radius: float = special.moves.tusk.radius*(1.0-t)
				surface.add_vertex(Vector3(sin(angle)*radius+0.06*t*t,cos(angle)*radius+0.16*t*t,(t*2.0-1.0)*special.moves.tusk.half_length))
	surface.generate_normals()
	tusk.mesh = surface.commit()
	var nodes := [warning,beam,core,ring,cloud,tusk,impact,shadow,spin]
	var colors := [Color("efae35"),Color(1,.58,.08,.38),Color("fff5b2"),Color("c5e654"),Color(.54,.68,.15,.25),Color("fff3d6"),Color("ffd275"),Color(.02,.05,.07,.55),Color(.42,.86,1,.55)]
	for i in range(nodes.size()):
		nodes[i].material_override = _material(colors[i])
		nodes[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(nodes[i])

func _line(node: MeshInstance3D, a: Vector3, b: Vector3, radius: float) -> void:
	var direction := (b-a).normalized()
	var right := direction.cross(Vector3.UP).normalized()
	node.transform = Transform3D(Basis(right,direction,right.cross(direction)),(a+b)*0.5)
	node.scale *= Vector3(radius,a.distance_to(b),radius)

func sync(special: SandboxSpecial) -> void:
	for node in [warning,beam,core,ring,cloud,tusk,impact,shadow,spin]:
		node.visible = false
	visible = not special.kind.is_empty()
	if not visible:
		return
	var active := special.stage == "active"
	var shape := special.volume()
	var facing := atan2(special.shot_direction.x, special.shot_direction.z)
	if special.kind == "slam":
		ring.material_override.albedo_color = Color("ff7256")
		shadow.visible = true
		shadow.position = Vector3(special.origin.x,.035,special.origin.z)
		shadow.scale = Vector3(2,.008,2)
		spin.visible = special.airborne()
		spin.position = special.origin + Vector3.UP*1.2
		spin.scale = Vector3.ONE*3
		ring.visible = special.stage in ["windup","ascent","hover","locked","descent"] and not special.cancelled
		ring.position = special.landing_point + Vector3.UP*.08
		ring.scale = Vector3.ONE*special.slam.radius
		impact.visible = active
		impact.position = special.landing_point + Vector3.UP*.12
		impact.scale = Vector3.ONE*special.slam.radius
	elif special.kind == "stink":
		ring.material_override.albedo_color = Color("c5e654")
		ring.visible = special.stage != "recovery"
		ring.position = Vector3(shape.a.x,.08,shape.a.z)
		ring.scale = Vector3.ONE*shape.radius
		cloud.visible = active
		cloud.position = shape.a
		cloud.scale = Vector3.ONE*shape.radius
	elif special.kind == "laser":
		warning.visible = special.stage != "recovery"
		warning.position = Vector3((shape.a.x+shape.b.x)*.5,.06,(shape.a.z+shape.b.z)*.5)
		warning.rotation.y = facing
		warning.scale = Vector3(shape.radius*2,1,Vector2(shape.b.x-shape.a.x,shape.b.z-shape.a.z).length())
		beam.visible = active
		core.visible = active
		_line(beam,shape.a,shape.b,shape.radius)
		_line(core,shape.a,shape.b,shape.radius*.4)
	elif special.kind == "tusk":
		warning.visible = special.stage == "windup"
		warning.position = special.mouth()+special.shot_direction*special.moves.tusk.range*.5
		warning.position.y = .06
		warning.rotation.y = facing
		warning.scale = Vector3(special.moves.tusk.radius*2,1,special.moves.tusk.range*Vector2(special.shot_direction.x,special.shot_direction.z).length())
		tusk.visible = special.stage == "windup" or special.projectile.get("active",false)
		tusk.position = special.projectile.position if special.projectile.get("active",false) else special.mouth()
		tusk.look_at(tusk.position-special.shot_direction)
