extends Node3D

const Animator = preload("res://scripts/hunter_animator.gd")
const Controller = preload("res://scripts/hunter_controller.gd")
const HunterCombat = preload("res://scripts/hunter_combat.gd")
const MonsterController = preload("res://scripts/bulldrome_controller.gd")
const MonsterView = preload("res://scripts/bulldrome_view.gd")
const FootTarget = preload("res://scripts/foot_target.gd")
const DanceShow = preload("res://scripts/dance_show.gd")
const DanceTrails = preload("res://scripts/dance_trails.gd")
const DanceStrike = preload("res://scripts/dance_strike.gd")
const DanceView = preload("res://scripts/dance_view.gd")
const DANCE_ORIGIN := Vector3(0, 0, 2.75)
const DANCE_DISTANCE := 8.0
const HunterViewScript = preload("res://scripts/hunter_view.gd")
const SoftSword = preload("res://scripts/soft_sword.gd")
const Session = preload("res://scripts/hunt_session.gd")
const ChargeMeter = preload("res://scripts/charge_meter.gd")
const Aura = preload("res://scripts/charge_aura.gd")
const Impact = preload("res://scripts/impact_feedback.gd")
const UpswingFX = preload("res://scripts/upswing_fx.gd")
const AVATAR_MODES = ["auto", "preview", "original", "mercenary"]

@export_enum("auto", "preview", "original", "mercenary") var avatar_mode: String = "auto"
@export_global_file("*.glb") var avatar_glb_path: String = ""
@export_global_file("*.glb") var foot_glb_path: String = ""
var foot_target: FootTarget
const LEG_OVERVIEW := 17.5
const FOLLOW_ZOOM_MAX := 12.0
const FOLLOW_DISTANCE := 5.4
const FOLLOW_ELEVATION := 0.42
const FOLLOW_HEIGHT := 1.35
const CAMERA_CLEARANCE := 0.4
const LOOK_SPEED := Vector2(2.6, 1.65)

var upswing_fx := UpswingFX.new()
var aura := Aura.new()
var rhythm_toggle := CheckButton.new()
var rhythm_hint := Label.new()
var impact := Impact.new()
var previous_blade := Vector3.ZERO
var special_effect := Node3D.new()
var laser_warning: MeshInstance3D
var laser_beam: MeshInstance3D
var laser_core: MeshInstance3D
var stink_ring: MeshInstance3D
var stink_cloud: MeshInstance3D
var monster_animator = Animator.new()
var monster = MonsterController.new()
var boar_view = MonsterView.new()
var hunt = Session.new()
var hunt_mode: bool = false
var dance_mode := false
var dance_program := "show"
var dance_state := ""
var dance_pose := {}
var dance_tick := 0
var dance_view := DanceView.new()
var dance_trails := DanceTrails.new()
var dance_strike := DanceStrike.new()
var hunt_snapshot: Dictionary = {}
var mode_button := Button.new()
var hunter_hp := ProgressBar.new()
var round_panel := PanelContainer.new()
var round_label := Label.new()
var monster_label := Label3D.new()
var player_flash: int = 0
var monster_flash: int = 0
var skin_updates: int = 0
var input_blocked_until_release: bool = false
var help := Label.new()
var combat_note := Label.new()
var combat: HunterCombat = HunterCombat.new()
var training_volumes: Array[Dictionary] = []
var charge_meter := ChargeMeter.new()
var target_label := Label.new()
var target_hp := ProgressBar.new()
var target_reset_button := Button.new()
var damage_labels: Array[Dictionary] = []
var combat_events: Array[Dictionary] = []
var target_flash: int = 0
const DAMAGE_LABEL_TICKS = 36
const BUTTONS = {"triangle":0x1000,"circle":0x2000,"cross":0x4000,"square":0x8000,"shoulder":0x200,"kick":1}
var animator = Animator.new()
var controller = Controller.new()
var actor := Node3D.new()
var skeleton := Node3D.new()
var sword := Node3D.new()
var hunter_view = null
var skin_toggle := CheckButton.new()
var avatar_picker := OptionButton.new()
var avatar_actual_mode: String = "original"
var soft_toggle := CheckButton.new()
var soft_sword: SoftSword
var back_mount := Transform3D.IDENTITY
const SHEATHED_SWORD_SCALE = 0.55
var camera := Camera3D.new()
var joints: Array[MeshInstance3D] = []
var rods: Array[MeshInstance3D] = []
var actions: Array = []
var hud := Label.new()
var panel := PanelContainer.new()
var action_list := ItemList.new()
var speed := HSlider.new()
var play_button := Button.new()
var reset_button := Button.new()
var hz: float = 30.0
var accumulator: float = 0.0
var orbit: float = PI
var elevation: float = FOLLOW_ELEVATION
var distance: float = FOLLOW_DISTANCE
var lift: float = 0.0
var dragging: bool = false
var preview_ticks: int = -1
var preview_sub: int = 0
var preview_category: int = 0
var snapshots: Array[Dictionary] = []
var last_snapshot: Dictionary = {}
var test_frames: int = -1
var rendered: int = 0
var hotplug_count: int = 0
var danger_toggle := CheckButton.new()
var probe_toggle := CheckButton.new()
var window_skill := OptionButton.new()
var danger_marker := Node3D.new()
var probe_enabled: bool = false
var probe_stats := {"evaded":0,"hits":0,"misses":0,"geometry_checks":0}
var probe_result: Dictionary = {}
var body_spheres: Array[MeshInstance3D] = []
var attack_sphere: MeshInstance3D
const BODY_RADII = [0.30,0.20]
const ATTACK_RADIUS = 0.24

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test-frames="):
			test_frames = int(arg.split("=")[1])
		elif arg.begins_with("--avatar="):
			var requested := arg.trim_prefix("--avatar=")
			if requested in AVATAR_MODES:
				avatar_mode = requested
		elif arg.begins_with("--avatar-glb="):
			avatar_glb_path = arg.trim_prefix("--avatar-glb=")
		elif arg.begins_with("--foot-glb="):
			foot_glb_path = arg.trim_prefix("--foot-glb=")
	configure_inputs()
	if not animator.load_data():
		push_error("hunter_data 无法加载")
		get_tree().quit(1)
		return
	if not animator.data.get("combat") is Dictionary or not combat.configure(animator.data.combat):
		push_error("hunter_combat 配置无法加载")
		get_tree().quit(1)
		return
	controller.configure(animator)
	controller.tick(0,0,0)
	lift = -minf(animator.world_pose[5].origin.y, animator.world_pose[8].origin.y) * 0.01 + 0.055
	build_world()
	build_hunter()
	setup_hunter_view()
	if not monster_animator.load_data("res://assets/bulldrome_data.json") or not monster.configure(monster_animator):
		push_error("猪王原模型/动作配置失败，无法开始狩猎")
		get_tree().quit(1)
		return
	boar_view.name = "Bulldrome"
	add_child(boar_view)
	dance_view.position = DANCE_ORIGIN
	dance_view.add_child(dance_trails)
	dance_view.hide()
	add_child(dance_view)
	# 出生配置交给整局owner；重开时不在视图层补改实体位置。
	hunt.monster_spawn = Vector3(0,0,-250)
	if not boar_view.configure(monster_animator) or not hunt.configure(controller,monster,animator,monster_animator,lift,boar_view.lift):
		push_error("猪王材质/狩猎双Actor配置失败")
		get_tree().quit(1)
		return
	monster_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	monster_label.position.y = 2.6
	monster_label.font_size = 38
	monster_label.outline_size = 10
	boar_view.add_child(monster_label)
	if "--target=boar" not in OS.get_cmdline_user_args():
		var feet := FootTarget.new()
		if feet.configure(foot_glb_path):
			foot_target = feet
			feet.name = "FootTarget"
			boar_view.add_child(feet)
		else:
			feet.free()
	for side in [-1,1]:
		box(self,Vector3(20,0.08,0.08),Vector3(0,0.04,side*Session.ARENA_HALF*0.01),Color("b8ba79"))
		box(self,Vector3(0.08,0.08,20),Vector3(side*Session.ARENA_HALF*0.01,0.04,0),Color("b8ba79"))
	monster.sandbox_specials_enabled = true
	build_special_effects()
	add_child(impact)
	add_child(aura)
	upswing_fx.name = "UpswingFX"
	add_child(upswing_fx)
	charge_meter.tier_up.connect(_charge_tier)
	build_ui()
	reset_training()
	if "--dance-boss" in OS.get_cmdline_user_args():
		reset_dance()
	Input.joy_connection_changed.connect(_joy_changed)
	update_visuals()

func configure_inputs() -> void:
	var keys = {"left":KEY_A,"right":KEY_D,"forward":KEY_W,"back":KEY_S,"triangle":KEY_J,"circle":KEY_K,"cross":KEY_SPACE,"square":KEY_U,"shoulder":KEY_SHIFT,"kick":KEY_F,"weapon":KEY_Q,"menu":KEY_ESCAPE,"previous":KEY_BRACKETLEFT,"next":KEY_BRACKETRIGHT,"play":KEY_ENTER,"danger":KEY_T,"probe":KEY_H,"target_reset":KEY_R,"mode":KEY_M}
	var buttons = {"triangle":JOY_BUTTON_Y,"circle":JOY_BUTTON_B,"cross":JOY_BUTTON_A,"square":JOY_BUTTON_X,"shoulder":JOY_BUTTON_RIGHT_SHOULDER,"kick":JOY_BUTTON_BACK,"menu":JOY_BUTTON_START,"previous":JOY_BUTTON_DPAD_LEFT,"next":JOY_BUTTON_DPAD_RIGHT,"danger":JOY_BUTTON_LEFT_SHOULDER,"target_reset":JOY_BUTTON_DPAD_UP,"mode":JOY_BUTTON_DPAD_DOWN}
	keys.rhythm = KEY_V
	keys.dance = KEY_B
	buttons.dance = JOY_BUTTON_RIGHT_STICK
	keys.target_motion = KEY_N
	keys.target_pause = KEY_P
	keys.target_camera = KEY_C
	keys.pan_left = KEY_LEFT
	keys.pan_right = KEY_RIGHT
	keys.pan_up = KEY_UP
	keys.pan_down = KEY_DOWN
	buttons.rhythm = JOY_BUTTON_LEFT_STICK
	for action in keys:
		var name: String = "lab_" + action
		if not InputMap.has_action(name):
			InputMap.add_action(name,0.18)
		var event := InputEventKey.new()
		event.physical_keycode = keys[action]
		if not InputMap.action_has_event(name,event):
			InputMap.action_add_event(name,event)
	for action in buttons:
		var event := InputEventJoypadButton.new()
		event.button_index = buttons[action]
		if not InputMap.action_has_event("lab_"+action,event):
			InputMap.action_add_event("lab_"+action,event)
	var axes = {"left":[JOY_AXIS_LEFT_X,-1.0],"right":[JOY_AXIS_LEFT_X,1.0],"forward":[JOY_AXIS_LEFT_Y,-1.0],"back":[JOY_AXIS_LEFT_Y,1.0],"look_left":[JOY_AXIS_RIGHT_X,-1.0],"look_right":[JOY_AXIS_RIGHT_X,1.0],"look_up":[JOY_AXIS_RIGHT_Y,-1.0],"look_down":[JOY_AXIS_RIGHT_Y,1.0]}
	for action in axes:
		var name: String = "lab_"+action
		if not InputMap.has_action(name):
			InputMap.add_action(name,0.18)
		var event := InputEventJoypadMotion.new()
		event.axis = axes[action][0]
		event.axis_value = axes[action][1]
		if not InputMap.action_has_event(name,event):
			InputMap.action_add_event(name,event)

func material(color: Color, metal: float = 0.0) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = metal
	result.roughness = 0.55
	return result

func mesh_node(mesh: Mesh, parent: Node3D, color: Color, metal: float = 0.0) -> MeshInstance3D:
	var result := MeshInstance3D.new()
	result.mesh = mesh
	result.material_override = material(color,metal)
	parent.add_child(result)
	return result

func box(parent: Node3D, size: Vector3, at: Vector3, color: Color, metal: float = 0.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var result := mesh_node(mesh,parent,color,metal)
	result.position = at
	return result

func build_world() -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("152335")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("c8dfff")
	settings.ambient_light_energy = 0.7
	environment.environment = settings
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55,-35,0)
	light.light_energy = 1.5
	light.shadow_enabled = true
	add_child(light)
	var floor_body := StaticBody3D.new()
	floor_body.name = "Ground"
	add_child(floor_body)
	box(floor_body,Vector3(200,0.2,200),Vector3(0,-0.1,0),Color("263c48"))
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200,0.2,200)
	collision.shape = shape
	collision.position.y = -0.1
	floor_body.add_child(collision)
	var grid_mesh := PlaneMesh.new()
	grid_mesh.size = Vector2(200,200)
	var grid := mesh_node(grid_mesh,self,Color("263c48"))
	grid.position.y = 0.015
	grid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shader := Shader.new()
	shader.code = """shader_type spatial;
varying vec3 world_position;
void vertex() { world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
 vec2 cell = abs(fract(world_position.xz - 0.5) - 0.5);
 vec2 width = max(fwidth(world_position.xz), vec2(0.001));
 float line = 1.0 - min(min(cell.x / width.x, cell.y / width.y), 1.0);
 float fade = 1.0 - smoothstep(12.0, 35.0, distance(world_position, CAMERA_POSITION_WORLD));
 ALBEDO = mix(vec3(0.10, 0.17, 0.21), vec3(0.22, 0.31, 0.36), line * fade);
 ROUGHNESS = 0.85;
}"""
	var grid_material := ShaderMaterial.new()
	grid_material.shader = shader
	grid.material_override = grid_material
	box(self,Vector3(0.035,0.008,12),Vector3(0,0.025,0),Color("4ecfc2"))
	box(self,Vector3(12,0.008,0.035),Vector3(0,0.025,0),Color("ef9c52"))
	for info in [["+Z 前",Vector3(0,0.03,4),Color("4ecfc2")],["+X",Vector3(4,0.03,0),Color("ef9c52")]]:
		var label := Label3D.new()
		label.text = info[0]
		label.position = info[1]
		label.modulate = info[2]
		label.rotation_degrees.x = -90
		label.font_size = 64
		label.pixel_size = 0.008
		add_child(label)
	add_child(camera)
	camera.current = true
	camera.fov = Impact.BASE_FOV
	camera.near = 0.1
	camera.far = 100
	danger_marker.name = "DangerFixture"
	add_child(danger_marker)
	danger_marker.position = Vector3(0,0,-4)
	box(danger_marker,Vector3(0.6,0.6,0.6),Vector3(0,0.3,0),Color("f2b654"))
	var marker_label := Label3D.new()
	marker_label.text = "危险条件标记 · 非怪物"
	marker_label.position.y = 1.0
	marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker_label.font_size = 36
	danger_marker.add_child(marker_label)
	for radius in BODY_RADII:
		body_spheres.append(probe_mesh(float(radius),Color("46c9d9")))
	attack_sphere = probe_mesh(ATTACK_RADIUS,Color("f28045"))

func probe_mesh(radius: float, color: Color) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius*2
	var node := mesh_node(mesh,self,color)
	var mat: StandardMaterial3D = node.material_override
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.35
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

func sync_configuration() -> void:
	if not hunt_mode and not dance_mode:
		controller.danger_enabled = danger_toggle.button_pressed
	controller.evasion_skill_a1 = window_skill.selected == 1
	controller.evasion_skill_a2 = window_skill.selected == 2
	probe_enabled = probe_toggle.button_pressed

func update_danger_fixture() -> void:
	sync_configuration()
	if controller.danger_enabled:
		var delta: Vector3 = danger_marker.position-controller.state.position*0.01
		controller.danger_yaw = int(round(atan2(delta.x,delta.z)*65536.0/TAU)) & 65535

# 直接取模拟姿态，不依赖上一帧 actor 或骨架的渲染变换。
func body_probe_centers() -> Array[Vector3]:
	var centers: Array[Vector3] = []
	var yaw: float = int(controller.state.yaw)*TAU/65536.0
	for bone in [10,20]:
		var local: Vector3 = animator.world_pose[bone].origin*0.01+Vector3(0,lift,0)
		centers.append(controller.state.position*0.01+local.rotated(Vector3.UP,yaw))
	return centers

# 每次调用都是独立攻击，无 HP、待处理事件或攻击历史。
func probe_attack(center: Vector3, radius: float) -> Dictionary:
	if not center.is_finite() or not is_finite(radius) or radius < 0:
		return {"status":"invalid"}
	if not controller.attack_collision_allowed():
		probe_stats.evaded += 1
		probe_result = {"status":"evaded","center":center,"radius":radius}
		return probe_result
	probe_stats.geometry_checks += 1
	var centers := body_probe_centers()
	var overlap: bool = false
	for i in range(centers.size()):
		overlap = overlap or center.distance_squared_to(centers[i]) <= pow(radius+BODY_RADII[i],2)
	probe_stats["hits" if overlap else "misses"] += 1
	probe_result = {"status":"accepted" if overlap else "miss","center":center,"radius":radius}
	return probe_result

func build_hunter() -> void:
	actor.name = "Actor"
	add_child(actor)
	actor.add_child(skeleton)
	skeleton.position.y = lift
	# 9 骨盆、10 躯干、12/16 肩、19 颈、20 头；站姿肩线/脊柱定义背平面。
	var spine: Transform3D = animator.world_pose[10]
	var reference := Transform3D(spine.basis.orthonormalized(),spine.origin*0.01)
	var shoulders: Vector3 = (animator.world_pose[12].origin+animator.world_pose[16].origin)*0.005
	var up: Vector3 = (shoulders-animator.world_pose[9].origin*0.01).normalized()
	var shoulder_line: Vector3 = animator.world_pose[12].origin-animator.world_pose[16].origin
	var right := (shoulder_line-up*shoulder_line.dot(up)).normalized()
	var back := up.cross(right).normalized()
	# 柄在右肩上，刀身沿背斜向左胯；厚度轴朝背，不向身体旁伸出。
	var direction := (-up-right*0.38).normalized()
	var standing_mount := Transform3D(Basis(back.cross(direction),back,direction),shoulders+up*0.16+right*0.15+back*0.14)
	# 收刀显示约 1.27 m 长、0.22 m 宽（原几何的 .55）；非原武器资产尺寸。
	standing_mount.basis = standing_mount.basis.scaled(Vector3.ONE*SHEATHED_SWORD_SCALE)
	back_mount = reference.inverse()*standing_mount
	for i in range(animator.data.bones.size()):
		var sphere := SphereMesh.new()
		sphere.radius = 0.14 if i == 20 else 0.052
		sphere.height = sphere.radius * 2
		var joint := mesh_node(sphere,skeleton,Color("edbc74") if i == 20 else Color("f0d7a0"))
		joint.name = "Bone%d" % i
		joints.append(joint)
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.085 if i in [3,6,10,11,12,16,19] else 0.06
		cylinder.bottom_radius = cylinder.top_radius
		cylinder.height = 1.0
		var rod := mesh_node(cylinder,skeleton,Color("64b8cf") if i < 10 else Color("e3a55b"),0.2)
		rods.append(rod)
	skeleton.add_child(sword)
	sword.name = "ApproximateGreatsword"
	box(sword,Vector3(0.09,0.09,0.5),Vector3(0,0,0.23),Color("493b39"))
	box(sword,Vector3(0.62,0.12,0.10),Vector3(0,0,0.53),Color("f2b654"),0.65)
	box(sword,Vector3(0.40,0.095,1.46),Vector3(0,0,1.30),Color("dce6e9"),0.7)
	box(sword,Vector3(0.065,0.105,1.46),Vector3(0,0,1.30),Color("4f99b5"),0.55)
	var tip := PrismMesh.new()
	tip.size = Vector3(0.40,0.27,0.095)
	var tip_node := mesh_node(tip,sword,Color("dce6e9"),0.7)
	tip_node.rotation.x = PI / 2
	tip_node.position.z = 2.16
	for z in [0.0,0.53,1.3,2.3]:
		var joint := SphereMesh.new()
		joint.radius = 0.01
		joint.height = 0.02
		mesh_node(joint,sword,Color("ffcc66")).position = Vector3(0,0,z)

func setup_hunter_view() -> void:
	# 显示装备与动画骨架分离，配置失败时仍允许查看程序化骨架。
	# HunterView 自算脚底 lift，不要套用程序化骨架的 +0.055/lift=-0.048。
	hunter_view = HunterViewScript.new()
	hunter_view.name = "OriginalHunterView"
	add_child(hunter_view)
	if not hunter_view.configure(animator):
		push_error("HunterView 外观配置失败，回退程序化骨架/盒模大剑")
		hunter_view.queue_free()
		hunter_view = null
		skeleton.visible = true
		return
	_apply_avatar()
	skeleton.visible = false
	soft_sword = SoftSword.new()
	soft_sword.name = "SoftGreatsword"
	hunter_view.add_child(soft_sword)
	hunter_view.sync(controller.state, animator, false)

func _apply_avatar() -> void:
	avatar_actual_mode = hunter_view.set_avatar(avatar_mode, avatar_glb_path)
	var label := "雪山装"
	if avatar_actual_mode == "preview":
		label = "Humanoit 动漫脸 + 剑士装" if hunter_view.avatar.has_portrait else "原生动漫剑士"
	elif avatar_actual_mode == "glb":
		label = "本地 GLB"
	elif avatar_actual_mode == "mercenary":
		label = "沙漠佣兵"
	if avatar_mode == "mercenary" and avatar_actual_mode != "mercenary":
		avatar_mode = avatar_actual_mode
		label += "（沙漠佣兵加载失败）"
	avatar_picker.tooltip_text = "当前模型：%s" % label

func _on_avatar_selected(index: int) -> void:
	avatar_mode = AVATAR_MODES[index]
	_apply_avatar()
	avatar_picker.select(AVATAR_MODES.find(avatar_mode))
	update_visuals()

func _refresh_weapon() -> void:
	soft_toggle.disabled = hunter_view == null or not skin_toggle.button_pressed
	avatar_picker.disabled = soft_toggle.disabled
	if soft_sword != null:
		soft_sword.clear()
		soft_sword.visible = not soft_toggle.disabled and soft_toggle.button_pressed
		if soft_sword.visible:
			var mount: Transform3D = hunter_view.sample_weapon_mount(controller.state, animator)
			soft_sword.step(mount, hunter_view.weapon_in_hand, false)
	update_visuals()

func _step_weapon_feedback() -> void:
	impact.on_pose_sampled()
	var swing := false
	if controller.state.cate == 1:
		for e in controller.last_tick.events:
			if e.event == "attack_spawn" and e.has("upswing_tier"):
				impact.release_upswing(e.upswing_tier, controller.upswing.rules)
		var source: AttackEvents = hunt.hunter_attack_events if hunt_mode else combat.attack_events
		for attack in source.snapshot().attacks:
			# Include the last two wind-up samples, never the kick records (4/5).
			if attack.record in Impact.SWORD_RECORDS and (attack.state == 2 or attack.delay <= 2):
				swing = true
				var damage := combat.damage_for(attack.record, attack.attack_scale, attack.get("upswing_power", 1.0))
				impact.swing(attack.attack_id, damage, attack.has("upswing_tier"))
	if soft_sword != null and soft_sword.visible:
		var mount: Transform3D = hunter_view.sample_weapon_mount(controller.state, animator)
		soft_sword.step(mount, hunter_view.weapon_in_hand, swing, controller.state.hard > 0)
	# Sample the same rigid blade in all views, independent of the spring and camera.
	var socket: Transform3D = animator.world_pose[14]
	var blade := AttackEvents.world_point(socket * Vector3(0,0,220), controller.state, lift)
	var clash := combat_events.find_custom(func(e): return e.event == "offset")
	if clash >= 0:
		impact.clash(combat_events[clash].position)
	for event in combat_events:
		if clash < 0 and event.event in ["hit", "monster_damage"]:
			impact.strike(event, blade - previous_blade, socket.basis.z.normalized().y, controller.upswing.rules)
	previous_blade = blade

func _charge_tier(level: int) -> void:
	var up: Controller.Upswing = controller.upswing
	impact.charge_tier(level, up.rules.rumble_scale if up.holding else 1.0)
	aura.pulse(level, up.rules.tint(level) if up.holding else Color.TRANSPARENT)
	if up.holding:
		upswing_fx.tier(level, up.rules)
	if hunter_view != null:
		hunter_view.charge_tier(level, animator)

func _advance_charge(delta: float) -> void:
	var level := charge_meter.level
	var rhythm: Controller.Rhythm = controller.rhythm
	var up: Controller.Upswing = controller.upswing
	var gather := 0.0
	if charge_meter.visible and level < 3:
		var calls := up.steps_to_tier()
		if not up.holding:
			var count: int = controller.state.charge
			# Only look ahead into the 150 ms lead-in; include the skill's integer truncation.
			var ahead := 1
			while ahead < 20 and controller.charge_level(count + ahead) <= level:
				ahead += 1
			calls = rhythm.calls_to(ahead)
		var seconds: float = calls / hz - accumulator
		gather = clampf(1.0 - seconds / 0.15, 0.0, 1.0)
	aura.advance(delta, controller.state.position * 0.01 + Vector3.UP * 1.15, level + 1, gather,
		up.rules.tint(level + 1) if up.holding else Color.TRANSPARENT)
	if hunter_view != null:
		var t := float(rhythm.shoulder_step) / Controller.Rhythm.RULES.shoulder_ticks
		hunter_view.set_shoulder(sin(PI * t) if rhythm.armored else 0.0)
		hunter_view.set_upswing(up.holding, level, up.rules.tint(level), delta, up.rules)
		hunter_view.advance_charge(delta, level)
	impact.advance(delta, charge_meter.progress / 80.0, level, up.rules if up.holding else null)

func _update_upswing_fx() -> void:
	var up: Controller.Upswing = controller.upswing
	var tip := previous_blade
	if up.holding and hunter_view != null and hunter_view.visible:
		if soft_sword.visible:
			tip = soft_sword.body.global_transform * soft_sword.tip_local()
		else:
			tip = hunter_view.global_transform * (hunter_view.display_weapon_mount() * Vector3(0,0,220))
	var center := (actor.global_position + Vector3.UP * 1.15).lerp(tip, 0.32)
	upswing_fx.advance(up.holding, up.level, center, tip, up.rules.tint(up.level), up.rules)

func _set_rhythm(enabled: bool) -> void:
	if controller.state.cate == 1:
		rhythm_toggle.set_pressed_no_signal(controller.rhythm.enabled)
		return
	controller.rhythm.enabled = enabled
	hunt.offset_enabled = enabled
	charge_meter.modulate.a = 0.0 if enabled else 1.0
	help.text = "Q 拔刀    J / Y 蓄力    K / B 横斩    J+K / Y+B 上撩（可长按）\nWASD 移动    空格闪避    U 收刀    方向键 / 右摇杆 / 右键拖动转视角    滚轮缩放\nR / 十字上 重置    M / 十字下 切换狩猎与训练    Esc / Start 动作库\n"
	help.text += "V / L3 节奏    红闪松手提速    蓄力 + 空格 / A 顶肩    上捞相杀后按 J / Y" if enabled else "V / L3 开启节奏玩法    精准松手 · 铁山靠 · 上捞相杀"
	_update_rhythm_hint()

func _update_rhythm_hint() -> void:
	var rhythm: Controller.Rhythm = controller.rhythm
	var cue := ""
	if rhythm.riposte_left > 0:
		cue = "相杀   ·   J / Y 追击"
	elif rhythm.armored:
		cue = "铁山靠"
	elif rhythm.show_reward:
		cue = "精准松手   ·   下一蓄加速"
	elif rhythm.accelerated and charge_meter.visible:
		cue = "加速蓄力"
	rhythm_hint.text = cue
	rhythm_hint.visible = not cue.is_empty() and (not hunt_mode or hunt.round_state == "running") and (not dance_mode or dance_state == "running")

func build_special_effects() -> void:
	add_child(special_effect)
	laser_warning = box(special_effect,Vector3(0.7,0.035,10),Vector3.ZERO,Color("efae35"))
	for z in [-4.0,-1.0,2.0,4.0]:
		for side in [-1,1]:
			var arrow := box(laser_warning,Vector3(0.08,0.04,0.42),Vector3(side*0.13,0.04,z),Color("fff5b2"))
			arrow.rotation.y = -side*PI/4
	var beam := CylinderMesh.new()
	beam.top_radius = 0.35
	beam.bottom_radius = 0.35
	beam.height = 10
	laser_beam = mesh_node(beam,special_effect,Color(1,0.58,0.08,0.38))
	var core := CylinderMesh.new()
	core.top_radius = 0.14
	core.bottom_radius = 0.14
	core.height = 10
	laser_core = mesh_node(core,special_effect,Color("fff5b2"))
	var ring := TorusMesh.new()
	ring.inner_radius = 2.14
	ring.outer_radius = 2.26
	stink_ring = mesh_node(ring,special_effect,Color("c5e654"))
	var cloud := SphereMesh.new()
	cloud.radius = 2.2
	cloud.height = 4.4
	stink_cloud = mesh_node(cloud,special_effect,Color(0.54,0.68,0.15,0.25))
	for node in [laser_warning,laser_beam,laser_core,stink_ring,stink_cloud]:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat: StandardMaterial3D = node.material_override
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission_enabled = true
		mat.emission = mat.albedo_color

func update_special_effects() -> void:
	var special: Dictionary = monster.sandbox_special.snapshot()
	special_effect.visible = hunt_mode and special.kind != ""
	if not special_effect.visible:
		return
	var shape: Dictionary = special.volume
	var laser: bool = special.kind == "laser"
	var active: bool = special.stage == "active"
	laser_warning.visible = laser and special.stage != "recovery"
	laser_beam.visible = laser and active
	laser_core.visible = laser and active
	stink_ring.visible = not laser and special.stage != "recovery"
	stink_cloud.visible = not laser and active
	if laser:
		var center: Vector3 = (shape.a+shape.b)*0.5
		laser_warning.position = Vector3(center.x,0.05,center.z)
		laser_warning.rotation.y = special.yaw*TAU/65536.0
		var direction: Vector3 = (shape.b-shape.a).normalized()
		var right := direction.cross(Vector3.UP).normalized()
		var beam_transform := Transform3D(Basis(right,direction,right.cross(direction)),center)
		laser_beam.transform = beam_transform
		laser_core.transform = beam_transform
	else:
		stink_ring.position = Vector3(shape.a.x,0.08,shape.a.z)
		stink_cloud.position = shape.a

func build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	hud.position = Vector2(20,18)
	for label in [hud, target_label]:
		label.add_theme_font_size_override("font_size",17)
		label.add_theme_constant_override("outline_size",4)
		label.add_theme_color_override("font_outline_color",Color("152335"))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(label)
	target_hp.max_value = combat.target_max_hp
	target_hp.show_percentage = false
	target_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_hp.size = Vector2(300,9)
	for layer_name in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("101d29") if layer_name == "background" else Color("85f1d0")
		target_hp.add_theme_stylebox_override(layer_name,style)
	target_label.add_child(target_hp)
	target_hp.position = Vector2(0,32)
	help.position = Vector2(20,672)
	help.add_theme_font_size_override("font_size",16)
	help.add_theme_constant_override("outline_size",4)
	help.add_theme_color_override("font_outline_color",Color("152335"))
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(help)
	root.add_child(charge_meter)
	rhythm_hint.position = Vector2(445, 42)
	rhythm_hint.size = Vector2(390, 40)
	rhythm_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rhythm_hint.add_theme_font_size_override("font_size", 22)
	rhythm_hint.add_theme_constant_override("outline_size", 6)
	rhythm_hint.modulate = Color("ffda75")
	rhythm_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rhythm_hint)
	panel.position = Vector2(924,18)
	panel.size = Vector2(336,610)
	panel.hide()
	root.add_child(panel)
	hunter_hp.position = Vector2(20,265)
	hunter_hp.size = Vector2(310,22)
	hunter_hp.max_value = 100
	hunter_hp.show_percentage = false
	root.add_child(hunter_hp)
	round_panel.position = Vector2(270,320)
	round_panel.size = Vector2(570,130)
	root.add_child(round_panel)
	round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	round_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	round_label.add_theme_font_size_override("font_size",30)
	round_panel.add_child(round_label)
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_child(mode_button)
	mode_button.pressed.connect(func(): set_hunt_mode(not hunt_mode))
	var title := Label.new()
	title.text = "动作库 · 选定初始姿态展示"
	column.add_child(title)
	actions = controller.get_actions()
	action_list.custom_minimum_size = Vector2(320,154)
	action_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(action_list)
	for action in actions:
		var prefix: String = "额外" if action.category == 1 and action.subaction == 99 else ["普通","大剑","防御"][int(action.category)]
		var only: String = " [仅dispatch]" if action.subaction in Controller.DISPATCH_ONLY and action.category == 1 else ""
		action_list.add_item("%s %02d · %s%s" % [prefix,action.subaction,action.name,only])
		action_list.set_item_tooltip(action_list.item_count-1,str(action.input_reachability))
	action_list.select(0)
	play_button.text = "播放选定动作（展示）"
	column.add_child(play_button)
	play_button.pressed.connect(play_selected)
	action_list.item_activated.connect(func(_index): play_selected())
	reset_button.text = "复位 · 收刀站姿"
	column.add_child(reset_button)
	reset_button.pressed.connect(reset_lab)
	var label := Label.new()
	label.text = "每模拟步一次源采样 · 15–60 Hz"
	column.add_child(label)
	speed.min_value = 15
	speed.max_value = 60
	speed.step = 1
	speed.value = 30
	column.add_child(speed)
	speed.value_changed.connect(func(value): hz = value)
	danger_toggle.text = "危险条件夹具（非怪物）"
	column.add_child(danger_toggle)
	danger_toggle.toggled.connect(func(_value): sync_configuration())
	window_skill.add_item("攻击窗口技能：无")
	window_skill.add_item("攻击窗口技能：回避+1")
	window_skill.add_item("攻击窗口技能：回避+2")
	column.add_child(window_skill)
	window_skill.item_selected.connect(func(_index): sync_configuration())
	probe_toggle.text = "逐调用攻击探针（不扣血）"
	column.add_child(probe_toggle)
	probe_toggle.toggled.connect(func(_value): sync_configuration())
	var skin_row := HBoxContainer.new()
	column.add_child(skin_row)
	skin_toggle.text = "猎人模型"
	skin_toggle.tooltip_text = "关闭看骨架"
	skin_toggle.button_pressed = true
	skin_row.add_child(skin_toggle)
	skin_toggle.toggled.connect(func(_value): _refresh_weapon())
	avatar_picker.add_item("自动（GLB 优先）")
	avatar_picker.add_item("动漫预览")
	avatar_picker.add_item("雪山装")
	avatar_picker.add_item("沙漠佣兵")
	avatar_picker.select(AVATAR_MODES.find(avatar_mode))
	avatar_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skin_row.add_child(avatar_picker)
	avatar_picker.item_selected.connect(_on_avatar_selected)
	soft_toggle.text = "软胶大剑（关闭用原剑）"
	soft_toggle.button_pressed = true
	column.add_child(soft_toggle)
	soft_toggle.toggled.connect(func(_value): _refresh_weapon())
	var camera_toggle := CheckButton.new()
	camera_toggle.text = "蓄力变焦与命中震屏"
	camera_toggle.button_pressed = true
	column.add_child(camera_toggle)
	camera_toggle.toggled.connect(func(value): impact.camera_motion = value)
	rhythm_toggle.text = "节奏玩法 · V / L3（隐藏蓄力条）"
	column.add_child(rhythm_toggle)
	rhythm_toggle.toggled.connect(_set_rhythm)
	_set_rhythm(false)
	target_reset_button.text = "重置训练靶 · R / 十字上"
	column.add_child(target_reset_button)
	target_reset_button.pressed.connect(reset_target)
	combat_note.add_theme_font_size_override("font_size",14)
	column.add_child(combat_note)
	sync_configuration()

func _joy_changed(_device: int, _connected: bool) -> void:
	hotplug_count += 1

# 只重置 combat owner 和反馈；保留猎人动作，统计随 combat.reset 清零。
func reset_target() -> void:
	if dance_mode:
		reset_dance()
		return
	if hunt_mode:
		reset_hunt()
		return
	combat.reset()
	impact.clear()
	if _moving_target():
		foot_target.rewind()
		_refresh_leg_zones()
	combat_events.clear()
	target_flash = 0
	for floating in damage_labels:
		floating.label.free()
	damage_labels.clear()
	update_target_visuals()

# 飘字和受击标记只随模拟调用推进；斩光和镜头走渲染时间。
func tick_feedback() -> void:
	target_flash = maxi(0,target_flash-1)
	player_flash = maxi(0,player_flash-1)
	monster_flash = maxi(0,monster_flash-1)
	for index in range(damage_labels.size()-1,-1,-1):
		var floating: Dictionary = damage_labels[index]
		floating.ttl -= 1
		floating.label.position.y += 0.018
		if floating.ttl <= 0:
			floating.label.free()
			damage_labels.remove_at(index)

func show_damage(text: String, at: Vector3, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = at
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 72
	label.outline_size = 12
	label.modulate = color
	label.no_depth_test = true
	add_child(label)
	damage_labels.append({"label":label,"ttl":DAMAGE_LABEL_TICKS})

func tick_combat(snapshot: Dictionary) -> void:
	tick_feedback()
	charge_meter.sample(controller)
	if _moving_target() and combat.target_alive:
		foot_target.advance_motion()
		_refresh_leg_zones()
	combat_events = combat.tick(snapshot,animator,lift,training_volumes)
	_step_weapon_feedback()
	for event in combat_events:
		if event.event == "hit":
			target_flash = 8
			var at: Vector3 = event.position+Vector3(0,0.5,0)
			at.y = maxf(at.y,2.0)
			show_damage(str(event.damage),at,Color("ffd25e"))
	update_target_visuals()

func _moving_target() -> bool:
	return not hunt_mode and not dance_mode and _has_leg_rig()

func _has_leg_rig() -> bool:
	return foot_target != null and foot_target.rig != null

func _refresh_leg_zones() -> void:
	# Recoil is visual only. Render frequency must not alter the next hit test.
	foot_target.position = Vector3.ZERO
	training_volumes = foot_target.volumes()

func reset_dance() -> void:
	var entering := not dance_mode
	if entering:
		dance_program = "show"
		for part in ["background","fill"]:
			hunter_hp.add_theme_stylebox_override(part, target_hp.get_theme_stylebox(part))
		hunter_hp.size = target_hp.size
	hunt_mode = false
	dance_mode = true
	dance_state = "running"
	dance_tick = 0
	dance_strike.reset()
	dance_trails.reset()
	clear_mode_feedback()
	hunt_snapshot.clear()
	monster.ai_enabled = false
	controller.reset()
	controller.danger_enabled = true
	controller.danger_yaw = 0
	controller.tick(0,0,0)
	input_blocked_until_release = true
	combat.reset()
	combat.target_identity = "dance_boss"
	boar_view.transform = Transform3D(Basis.IDENTITY, DANCE_ORIGIN)
	boar_view.show_body(false)
	if foot_target:
		foot_target.visible = _has_leg_rig()
		foot_target.transform = Transform3D.IDENTITY
	dance_view.show()
	_sample_dance()
	if entering:
		_reset_follow_camera()
		distance = DANCE_DISTANCE
	_refresh_weapon()

func _leave_dance() -> void:
	if dance_mode:
		for part in ["background","fill"]:
			hunter_hp.remove_theme_stylebox_override(part)
		hunter_hp.size = Vector2(310,22)
	dance_mode = false
	dance_state = ""
	dance_pose = {}
	dance_view.hide()
	dance_trails.reset()

func _sample_dance() -> void:
	dance_pose = DanceShow.sample(dance_tick, dance_program)
	var rigged := _has_leg_rig()
	dance_view.show_pose(dance_pose, not rigged, target_flash > 0)
	dance_trails.show_pose(dance_pose)
	if rigged:
		foot_target.pose_dance(dance_pose)
		_refresh_leg_zones()
	else:
		training_volumes = dance_view.hurt_volumes()

func tick_dance(input: Dictionary) -> Dictionary:
	if dance_state != "running":
		tick_feedback()
		combat_events.clear()
		var frozen: Dictionary = controller.last_tick.duplicate(true)
		frozen.events = []
		return frozen
	sync_configuration()
	_sample_dance()
	dance_tick += 1
	controller.danger_yaw = Session._yaw(controller.state.position, (DANCE_ORIGIN + dance_pose.center) * 100.0)
	var result: Dictionary = controller.tick(input.held, input.mag, input.direction, input.bits)
	# Pending damage is consumed before the hunter's sword, then the new landing.
	if result.hp > 0:
		tick_combat(result)
	else:
		tick_feedback()
		combat_events.clear()
	for event in result.events:
		if event.event == "player_damage":
			combat_events.append(event)
			_show_player_damage(event)
	if result.hp <= 0 or not combat.target_alive:
		dance_state = "defeat" if result.hp <= 0 else "victory"
		dance_pose.stage = "end"
		dance_trails.reset()
		controller.danger_enabled = false
		_clear_charge()
		dance_view.show_pose(dance_pose, not _has_leg_rig(), false)
	else:
		var contact := dance_strike.resolve(dance_pose, DANCE_ORIGIN, controller)
		if not contact.is_empty():
			combat_events.append(contact)
	return result

func _dance_hud() -> String:
	var p := dance_pose
	var title: String = DanceShow.TITLES[p.move]
	var cue: String = p.get("cue", "避开落点")
	var punish: bool = p.get("punish", false)
	if p.move == "basic":
		title += " · " + ("右" if p.foot == "right" else "左") + "脚" + ["后交叉","侧开","前踏"][p.beat - 1]
		punish = p.beat == 3
	match p.stage:
		"active": cue = "危险！" + cue
		"recovery": cue = "反击窗口" if punish else "换重"
		"end": cue = "终局"
	var mode: String = DanceShow.TITLES.show if dance_program == "show" else "单招练习"
	var shortcuts := "Esc 关闭动作库后切招" if panel.visible else "[ ] / 十字左右 切招    C 全景    R 重开    B / R3 返回训练"
	return "%s   /   %s    %d / %d 拍    ·    %s\n%s\n猎人    %d / 100 HP    耐力 %d    最近伤害 %d" % [
		mode, title, p.beat, DanceShow.BEATS[p.move], cue, shortcuts, controller.state.hp, controller.state.stamina, combat.last_damage]

func _show_player_damage(event: Dictionary) -> void:
	player_flash = 10
	var guarded: bool = event.guarded
	show_damage(("防御 -" if guarded else "-")+str(event.applied_damage), controller.state.position*0.01+Vector3(0,2.2,0), Color("7be6ff") if guarded else Color("ff7666"))

func tick_hunt(input: Dictionary) -> Dictionary:
	tick_feedback()
	sync_configuration()
	hunt_snapshot = hunt.tick(input)
	if hunt_snapshot.has("error") or not hunt_snapshot.get("ready",false):
		push_error("狩猎模拟失败："+str(hunt_snapshot))
		get_tree().quit(1)
		return hunt_snapshot
	combat_events = hunt_snapshot.events
	_step_weapon_feedback()
	charge_meter.sample(controller)
	for event in combat_events:
		if event.event == "monster_damage":
			monster_flash = 8
			show_damage(str(event.damage),event.position+Vector3(0,1,0),Color("ffd25e"))
		elif event.event == "player_damage":
			_show_player_damage(event)
	boar_view.set_hit_flash(monster_flash > 0)
	boar_view.update_pose(monster_animator)
	skin_updates += 1
	return hunt_snapshot

func clear_mode_feedback() -> void:
	impact.clear()
	_clear_charge()
	for floating in damage_labels:
		floating.label.free()
	damage_labels.clear()
	combat_events.clear()
	snapshots.clear()
	last_snapshot.clear()
	preview_ticks = -1
	accumulator = 0
	player_flash = 0
	monster_flash = 0
	target_flash = 0
	probe_stats = {"evaded":0,"hits":0,"misses":0,"geometry_checks":0}
	probe_result.clear()
	boar_view.set_hit_flash(false)
	if foot_target:
		foot_target.set_hit_flash(false)

func _clear_charge() -> void:
	charge_meter.silence()
	aura.clear()
	upswing_fx.clear()
	rhythm_hint.hide()
	if hunter_view != null:
		hunter_view.clear_charge()

func reset_hunt() -> void:
	var entering := not hunt_mode
	_leave_dance()
	hunt_mode = true
	boar_view.show_body(true)
	if foot_target:
		foot_target.hide()
	boar_view.show()
	clear_mode_feedback()
	input_blocked_until_release = true
	monster.ai_enabled = true
	hunt.reset()
	if entering:
		_reset_follow_camera()
	animator.tick(0)
	monster_animator.tick(0)
	combat.reset()
	hunt_snapshot.clear()
	boar_view.update_pose(monster_animator)
	skin_updates += 1
	_refresh_weapon()

func reset_training() -> void:
	_leave_dance()
	hunt_mode = false
	clear_mode_feedback()
	hunt_snapshot.clear()
	monster.ai_enabled = false
	monster.reset(Vector3(0,0,230))
	monster.state.yaw = 0 if foot_target else 16384
	monster_animator.tick(0)
	boar_view.update_pose(monster_animator)
	boar_view.show_body(foot_target == null)
	if foot_target:
		foot_target.show()
		boar_view.transform = Transform3D(Basis.IDENTITY, monster.state.position * 0.01)
		foot_target.position = Vector3.ZERO
		if not foot_target.rig:
			training_volumes = foot_target.volumes()
		combat.target_identity = "training_feet"
	else:
		combat.target_identity = "training_bulldrome"
		training_volumes = hunt.monster_volumes(monster.state)
	reset_lab()
	_reset_follow_camera()

func set_hunt_mode(enabled: bool) -> void:
	if hunt_mode == enabled and not dance_mode:
		return
	if enabled:
		reset_hunt()
	else:
		reset_training()
		input_blocked_until_release = true

func update_target_visuals() -> void:
	boar_view.visible = hunt_mode or combat.target_alive
	monster_label.visible = hunt_mode
	target_label.visible = not hunt_mode
	if hunt_mode:
		return
	if dance_mode:
		boar_view.visible = _has_leg_rig()
		if _has_leg_rig():
			foot_target.set_hit_flash(target_flash > 0)
		target_label.position = Vector2(20, 126)
		target_label.text = "踏星舞者    %d / %d HP" % [combat.target_hp, combat.target_max_hp]
		target_hp.value = combat.target_hp
		target_hp.modulate = Color("ff7850") if target_flash > 0 else Color.WHITE
		return
	if foot_target:
		foot_target.set_hit_flash(target_flash > 0)
	else:
		boar_view.set_hit_flash(target_flash > 0)
	target_label.position = Vector2(20,286 if panel.visible else (114 if _moving_target() else 84))
	target_hp.value = combat.target_hp
	target_hp.modulate = Color("ff7850") if target_flash > 0 else Color.WHITE
	var title := "巨型双足" if foot_target else "大野猪王"
	target_label.text = "%s    %d / %d HP" % [title,combat.target_hp,combat.target_max_hp] if combat.target_alive else "击破！  %d / 90 步后重生" % combat.respawn_remaining
	if _moving_target():
		target_label.text += "    " + foot_target.motion_label()

func reset_lab() -> void:
	if dance_mode:
		reset_dance()
		return
	if hunt_mode:
		reset_hunt()
		return
	sync_configuration()
	controller.reset()
	_clear_charge()
	reset_target()
	update_danger_fixture()
	controller.tick(0,0,0)
	probe_stats = {"evaded":0,"hits":0,"misses":0,"geometry_checks":0}
	probe_result.clear()
	preview_ticks = -1
	accumulator = 0
	snapshots.clear()
	last_snapshot.clear()
	_refresh_weapon()

func play_selected() -> void:
	var selected := action_list.get_selected_items()
	if not selected.is_empty():
		var action: Dictionary = actions[selected[0]]
		preview_action(int(action.category),int(action.subaction))

func preview_action(category: int, sub: int) -> bool:
	set_hunt_mode(false)
	reset_lab()
	if category in [1,2] or category == 0 and sub in [3,5,10,15,49,50]:
		controller.state.flags410 |= 8
	preview_category = category
	preview_sub = sub
	preview_ticks = 0
	return controller.force_action(category,sub)

func input_snapshot() -> Dictionary:
	var held: int = 0
	for action in BUTTONS:
		if Input.is_action_pressed("lab_"+action):
			held |= BUTTONS[action]
	var motion := Input.get_vector("lab_left","lab_right","lab_forward","lab_back",0.18)
	var world := Vector3(motion.x,0,motion.y).rotated(Vector3.UP,orbit)
	var direction: int = int(controller.state.get("yaw",0))
	if world.length_squared() > 0.00001:
		direction = int(round(atan2(world.x,world.z)*65536.0/TAU)) & 65535
	var bits: int = 0
	# 方向位按 FUN_09a86990 原始语义构造：A/左=0x200000(DIR_LEFT)，D/右=0x800000(DIR_RIGHT)。
	# 控制器 _combo/RELEASE 严格按同掩码测试，端到端物理方向与原机一致。
	if motion.x < -0.18:
		bits |= Controller.DIR_LEFT
	if motion.x > 0.18:
		bits |= Controller.DIR_RIGHT
	if motion.y < -0.18:
		bits |= 0x100000
	if motion.y > 0.18:
		bits |= 0x400000
	return {"held":held,"mag":int(round(127*motion.length())),"direction":direction,"bits":bits}

func _input(event: InputEvent) -> void:
	if not is_node_ready() or controller.state.is_empty():
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventKey and event.echo:
			return
		if event.is_action("lab_rhythm"):
			if event.is_action_pressed("lab_rhythm") and controller.state.cate != 1:
				rhythm_toggle.button_pressed = not rhythm_toggle.button_pressed
			return
		if event.is_action("lab_target_reset"):
			if event.is_action_pressed("lab_target_reset"):
				reset_target()
			return
		if event.is_action("lab_mode"):
			if event.is_action_pressed("lab_mode"):
				set_hunt_mode(not hunt_mode)
			return
		if event.is_action("lab_dance"):
			if event.is_action_pressed("lab_dance"):
				if dance_mode:
					set_hunt_mode(false)
				else:
					reset_dance()
			return
		if dance_mode and event.is_action_pressed("lab_target_camera"):
			distance = DANCE_DISTANCE if distance > FOLLOW_ZOOM_MAX else LEG_OVERVIEW
			return
		if _moving_target():
			if event.is_action_pressed("lab_target_motion"):
				foot_target.next_motion()
				_refresh_leg_zones()
				update_target_visuals()
				return
			if event.is_action_pressed("lab_target_pause"):
				foot_target.paused = not foot_target.paused
				update_target_visuals()
				return
			if event.is_action_pressed("lab_target_camera"):
				distance = FOLLOW_DISTANCE if distance > FOLLOW_ZOOM_MAX else LEG_OVERVIEW
				return
		var snapshot := input_snapshot()
		# 只保留按钮边沿；移动/镜头方向不是命令历史，必须在消费tick实时采样。
		if snapshot.held != last_snapshot.get("held",0):
			snapshots.append({"held":snapshot.held})
		last_snapshot = {"held":snapshot.held}
		if snapshot.held != 0 or snapshot.mag > 0:
			preview_ticks = -1
		if not hunt_mode and not dance_mode and event.is_action_pressed("lab_danger"):
			danger_toggle.button_pressed = not danger_toggle.button_pressed
		if not hunt_mode and not dance_mode and event.is_action_pressed("lab_probe"):
			probe_toggle.button_pressed = not probe_toggle.button_pressed
		if event.is_action_pressed("lab_weapon"):
			preview_ticks = -1
			var running: bool = dance_state == "running" if dance_mode else hunt.round_state == "running"
			if not hunt_mode and not dance_mode:
				controller.toggle_weapon()
			elif running and not controller.is_drawn() and not controller.is_recovering() and not input_blocked_until_release:
				snapshots.append({"held":Controller.TRIANGLE})
				snapshots.append({"held":snapshot.held})
		if event.is_action_pressed("lab_menu"):
			panel.visible = not panel.visible
		if event.is_action_pressed("lab_play"):
			play_selected()
		if event.is_action_pressed("lab_previous") or event.is_action_pressed("lab_next"):
			var change := -1 if event.is_action_pressed("lab_previous") else 1
			if dance_mode and not panel.visible:
				var programs := DanceShow.MODES
				dance_program = programs[wrapi(programs.find(dance_program) + change, 0, programs.size())]
				reset_dance()
				return
			var selected := action_list.get_selected_items()
			var index: int = selected[0] if not selected.is_empty() else 0
			index = wrapi(index + change,0,actions.size())
			action_list.select(index)
			action_list.ensure_current_is_visible()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(3.8,distance-0.4)
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(23.0 if _moving_target() or dance_mode else FOLLOW_ZOOM_MAX,distance+0.4)
	if event is InputEventMouseMotion and dragging:
		_rotate_camera(event.relative * Vector2(0.006, 0.004))

func _reset_follow_camera() -> void:
	# The hunter faces local +Z; only align at spawn, never while turning or attacking.
	orbit = int(controller.state.yaw) * TAU / 65536.0 - PI
	elevation = FOLLOW_ELEVATION
	distance = FOLLOW_DISTANCE

func _rotate_camera(angles: Vector2) -> void:
	orbit = wrapf(orbit - angles.x, -PI, PI)
	elevation = clampf(elevation + angles.y, -0.55, 1.15)

func _update_follow_camera() -> void:
	var wide := smoothstep(FOLLOW_ZOOM_MAX, LEG_OVERVIEW, distance) if _moving_target() or dance_mode else 0.0
	var focus := actor.position + Vector3.UP * lerpf(FOLLOW_HEIGHT, 5.6, wide)
	# Recompute the floor limit after zoom as well as rotation, before feedback offsets.
	var floor_angle := asin(clampf((CAMERA_CLEARANCE - focus.y) / distance, -1.0, 1.0))
	elevation = maxf(elevation, floor_angle)
	var offset := Vector3(0, sin(elevation), cos(elevation)).rotated(Vector3.UP, orbit)
	camera.h_offset = 1.5 if hunt_mode and panel.visible else -0.25
	camera.position = focus + offset * distance
	camera.look_at(focus)
	impact.apply_camera(camera, focus)

func simulation_tick() -> Dictionary:
	var input: Dictionary = input_snapshot()
	if not snapshots.is_empty():
		input.held = snapshots.pop_front().held
	if input_blocked_until_release and preview_ticks < 0:
		var current := input_snapshot()
		input_blocked_until_release = current.held != 0 or current.mag > 0
		snapshots.clear()
		input = {"held":0,"mag":0,"direction":int(controller.state.yaw),"bits":0}
	if hunt_mode:
		return tick_hunt(input)
	if dance_mode:
		return tick_dance(input)
	update_danger_fixture()
	var live: bool = preview_ticks < 0
	var fixture_enabled: bool = controller.danger_enabled
	var fixture_yaw: int = controller.danger_yaw
	if preview_ticks >= 0:
		input = {"held":0,"mag":0,"direction":int(controller.state.yaw),"bits":0}
		if preview_category == 0 and preview_sub in [1,3,73,36,31,70,59,61]:
			input.mag = 80 if preview_sub in [73,59] else 127
			if preview_sub in [31,70]:
				input.held = Controller.R
		if preview_category == 0 and preview_sub in [32,68,69]:
			# 仅此展示调用提供背后危险，不永久改写实时夹具参数。
			controller.danger_enabled = true
			controller.danger_yaw = (int(controller.state.yaw)+32768)&65535
			if preview_ticks < 90:
				input.held = Controller.R
				if preview_sub in [32,69]:
					input.mag = 127
		if preview_category == 1 and Controller.CHARGE.has(preview_sub):
			# 按住直到蓄力计数达到 90 个模拟步后释放；各变体的起始阶段不同。
			if controller.state.charge < 90 and controller.state.cate == 1 and Controller.CHARGE.has(controller.state.sub):
				input.held = Controller.TRIANGLE
		if preview_category == 2 and preview_sub in [3,12,38] and preview_ticks < 90:
			input.held = Controller.R
		preview_ticks += 1
	var result: Dictionary = controller.tick(input.held,input.mag,input.direction,input.bits)
	tick_combat(result)
	controller.danger_enabled = fixture_enabled
	controller.danger_yaw = fixture_yaw
	if live and probe_enabled:
		probe_attack(body_probe_centers()[0],ATTACK_RADIUS)
	if not live and result.cate == 0 and result.sub == 0 and preview_ticks > 1:
		preview_ticks = -1
	return result

func _physics_process(delta: float) -> void:
	if not controller.state.get("ready",false):
		return
	# Only this pair's fixed-step simulation changes speed. A strike partway
	# through a long physics frame must slow the rest of that same frame.
	var period := 1.0 / hz
	var left := delta
	var count: int = 0
	while left > 0.0000001 and count < 8:
		var until_tick := maxf(0.0, period - accumulator) / impact.rate
		var slice := minf(left, minf(until_tick, impact.remaining))
		accumulator += slice * impact.rate
		impact.advance_clock(slice)
		left -= slice
		if accumulator >= period - 0.0000001:
			accumulator = maxf(0.0, accumulator - period)
			simulation_tick()
			count += 1

func _process(delta: float) -> void:
	if controller.state.is_empty() or joints.is_empty():
		return
	var look := Input.get_vector("lab_look_left","lab_look_right","lab_look_up","lab_look_down",0.18)
	if not panel.visible:
		look += Input.get_vector("lab_pan_left","lab_pan_right","lab_pan_up","lab_pan_down")
	if not look.is_zero_approx():
		_rotate_camera(look.limit_length() * LOOK_SPEED * delta)
	_advance_charge(delta)
	update_visuals()
	rendered += 1
	if test_frames >= 0 and rendered >= test_frames:
		get_tree().quit()

func update_visuals() -> void:
	_update_rhythm_hint()
	rhythm_toggle.disabled = controller.state.cate == 1
	update_target_visuals()
	update_special_effects()
	var duel := hunt_mode or dance_mode
	danger_marker.visible = not duel and danger_toggle.button_pressed
	hunter_hp.visible = duel
	hunter_hp.position.y = 106 if dance_mode else 265
	hunter_hp.value = controller.state.hp
	hunter_hp.modulate = Color("ff7666") if player_flash > 0 else Color("78dfa6")
	mode_button.text = "狩猎中 · M / 十字下 切换训练" if hunt_mode else "训练中 · M / 十字下 开始狩猎"
	reset_button.text = "重开整局 · 双方复位" if duel else "复位 · 收刀站姿"
	target_reset_button.text = "重开狩猎 · R / 十字上" if hunt_mode else "重置训练靶 · R / 十字上"
	combat_note.text = "中性：基础 raw100 · 肉质100%\n横斩36 / 上捞46 / 纵斩48 · 踢2\n蓄力1/2/3：71 / 96 / 143"
	if controller.rhythm.enabled:
		var scale := roundi(130 * Controller.Rhythm.RULES.power_multiplier)
		combat_note.text += " · 精准%d" % combat.damage_for(93,scale)
	danger_toggle.disabled = duel
	probe_toggle.disabled = duel
	if dance_mode:
		mode_button.text = "舞步战 · M / 十字下 切换狩猎"
		target_reset_button.text = "重开舞步战 · R / 十字上"
		combat_note.text += "\n金色预警 · 红色伤害 · 蓝色足迹\n关闭动作库后用 [ ] 切换练习\n原创舞步战 · B / R3 返回训练"
		round_panel.visible = dance_state != "running"
		round_label.text = ("舞步战胜利" if dance_state == "victory" else "猎人倒下") + "\n猎人 %d / 100 · 踏星舞者 %d / %d\nR / 十字上 重开   B / R3 返回训练" % [controller.state.hp, combat.target_hp, combat.target_max_hp]
	else:
		combat_note.text += "\n原招/激光20，臭屁12；防御分档\n猪王HP0保留尸体；R重开整局\n原模型/动作/形状；选招与受击近似" if hunt_mode else "\n斩味1 / 阶段1 / 目标1 · 无属性会心\n击破90模拟调用重生（非原值）\n原记录几何命中；非完整原游戏系统"
		round_panel.visible = hunt_mode and hunt.round_state != "running"
		round_label.text = ("狩猎成功" if hunt.round_state == "victory" else "猎人倒下")+"\n猎人 %d / 100 · 猪王 %d / 1000\nR / 十字上 / 重开按钮 再来一局" % [controller.state.hp,monster.state.hp]
		boar_view.position = monster.state.position*0.01
		boar_view.rotation.y = int(monster.state.yaw)*TAU/65536.0
		if not hunt_mode and foot_target:
			foot_target.position = impact.recoil
		else:
			boar_view.set_recoil(impact.recoil)
	var special: Dictionary = monster.sandbox_special.snapshot()
	var move_text: String = ("激光波" if special.kind == "laser" else "臭屁")+" · "+{"windup":"范围预警","active":"释放","recovery":"恢复"}.get(special.stage,"") if special.kind != "" else str(monster.state.mode)
	monster_label.text = "大野猪王 %d / 1000 HP\n%s" % [monster.state.hp,move_text]
	actor.position = controller.state.position*0.01
	actor.rotation.y = int(controller.state.yaw)*TAU/65536.0
	# 真实蒙皮视图与程序化杆球骨架二选一；skeleton 内含程序化大剑，隐藏即避免双剑。
	var show_real_skin: bool = hunter_view != null and skin_toggle.button_pressed
	if hunter_view != null:
		hunter_view.visible = show_real_skin
		if show_real_skin:
			hunter_view.sync(controller.state, animator, not soft_toggle.button_pressed)
			hunter_view.set_hit_flash(player_flash > 0)
			if soft_sword.visible:
				soft_sword.body.transform = hunter_view.display_weapon_mount()
				soft_sword.set_feedback(impact.charge, impact.flash, impact.tremor)
	_update_upswing_fx()
	skeleton.visible = not show_real_skin
	for i in range(joints.size()):
		var p: Vector3 = animator.world_pose[i].origin*0.01
		joints[i].position = p
		var parent: int = int(animator.data.bones[i].parent)
		var from: Vector3 = animator.world_pose[parent].origin*0.01 if parent >= 0 else p
		var delta := p-from
		rods[i].visible = delta.length() > 0.015
		# 重合的根节点/辅助节点仍保留为真实节点，但不显示粗大的重叠球体。
		joints[i].visible = i not in [0,1,2,9]
		if rods[i].visible:
			var y := delta.normalized()
			var reference := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
			var x := y.cross(reference).normalized()
			rods[i].transform = Transform3D(Basis(x,y,x.cross(y)),(p+from)*0.5)
			rods[i].scale.y = delta.length()
	if controller.is_drawn():
		var hand: Transform3D = animator.world_pose[14]
		sword.transform = Transform3D(hand.basis.orthonormalized().scaled(Vector3.ONE*0.87),hand.origin*0.01)
	else:
		var spine: Transform3D = animator.world_pose[10]
		var current_spine := Transform3D(spine.basis.orthonormalized(),spine.origin*0.01)
		sword.transform = current_spine*back_mount
	var centers := body_probe_centers()
	for i in range(body_spheres.size()):
		body_spheres[i].position = centers[i]
		body_spheres[i].visible = not duel and probe_enabled
	attack_sphere.visible = not duel and probe_enabled and not probe_result.is_empty()
	if not probe_result.is_empty():
		attack_sphere.position = probe_result.center
		attack_sphere.scale = Vector3.ONE*float(probe_result.radius)/ATTACK_RADIUS
		var mat: StandardMaterial3D = attack_sphere.material_override
		mat.albedo_color = Color(0.15,0.9,0.75,0.45) if probe_result.status == "evaded" else Color(1.0,0.25,0.08,0.45) if probe_result.status == "accepted" else Color(0.65,0.65,0.65,0.35)
	_update_follow_camera()
	if dance_mode:
		hud.text = _dance_hud()
		return
	if not hunt_mode and not panel.visible:
		hud.text = "大剑   /   平地训练场    B / R3 舞步战\n最近伤害  %d     命中  %d     累计伤害  %d" % [combat.last_damage,combat.hits,combat.total_damage]
		if _moving_target():
			hud.text += "\nN 换动作    P 暂停/继续    C 全景/跟随"
		return
	var devices := Input.get_connected_joypads()
	var device_text: String = "物理手柄未连接（键盘可用；测试事件不是硬件实测）"
	if not devices.is_empty():
		device_text = "已连接："+Input.get_joy_name(devices[0])+"（未认证硬件实测）"
	var state: Dictionary = controller.state
	var level: int = charge_meter.level if charge_meter.visible else state.level
	var count: int = controller.upswing.ticks if controller.upswing.holding else state.charge
	hud.text = "MHP2G · 猎人骨架动作实验室\n%s  |  %s\n动作 %d/%d  phase %d  primary %d  frame %.1f / %.1f\n耐力 %d / %d   蓄力 %d · 等级 %d   rate %.2f   模拟 %.0f Hz\n%s" % [({"light":"轻受击","down":"倒地受击","rise":"起身恢复","dead":"猎人死亡"}.get(state.recovery,state.get("name","待机"))),"拔刀" if controller.is_drawn() else "收刀",state.cate,state.sub,state.phase,state.primary,state.frames[0],state.frames[1],state.stamina,state.stamina_max,count,level,state.rate,hz,device_text]
	if hunt_mode:
		hud.text = hud.text.replace("猎人骨架动作实验室","可玩狩猎沙盒")
		hud.text += "\n猎人 HP %d / 100 · %s\n猪王 HP %d / 1000 · %s\n原伤害 %d · 命中 %d · 来袭接触 %d · 模拟步 %d\n竞技场边界 ±10 · 身体半径 0.40 / 0.85（沙盒）" % [state.hp,state.recovery,monster.state.hp,monster.state.mode,hunt.last_monster_damage,hunt.hunter_hits,hunt.monster_hits,hunt.ticks]
		if combat_events.any(func(e): return e.event == "incoming_not_ready"):
			hud.text += "\n来袭来源不足：未知空中路径 not_ready（非成功防御）"
		return
	hud.text += "\n训练靶 HP %d / %d · 最近伤害 %d · 命中 %d · 累计伤害 %d" % [combat.target_hp,combat.target_max_hp,combat.last_damage,combat.hits,combat.total_damage]
	if not combat.target_alive:
		hud.text += "\n击破！重生剩余 %d / 90 模拟调用（沙盒非原值）" % combat.respawn_remaining
	hud.text += "\n窗口 %d · %s（仅攻击碰撞路径）  Y %.2f m\n危险夹具 %s · yaw %d   探针 %s · %s\n拒绝 %d / 重叠通过 %d / 未重叠 %d / 几何查询 %d" % [state.internal_window,"可检测" if controller.attack_collision_allowed() else "拒绝",actor.position.y,"开" if danger_toggle.button_pressed else "关",controller.danger_yaw,"开" if probe_enabled else "关",probe_result.get("status","未调用"),probe_stats.evaded,probe_stats.hits,probe_stats.misses,probe_stats.geometry_checks]
