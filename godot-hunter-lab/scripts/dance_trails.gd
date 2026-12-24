extends Node3D

# Stage-local metres. Only simulation ticks drive the silk and drifting pearls.
const LIFE := 18
const HALF_WIDTH := 0.32
const SILK := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform bool spin;
uniform bool attack;

float thread(float d, float width, float aa) {
	float core = 1.0 - smoothstep(width - aa, width + aa, abs(d));
	float haze = 1.0 - smoothstep(0.0, width * 3.4, abs(d));
	return 0.68 * core + 0.32 * haze;
}

void fragment() {
	// Arc length and cross-ribbon distance in metres; age and glide speed.
	float s = UV.x;
	float age = UV2.x;
	float speed = UV2.y;
	float life = 1.0 - smoothstep(0.36, 1.0, age);
	float taper = life * smoothstep(0.0, 0.22, s);
	// Compensate for foreshortening across the ribbon, not along the motion.
	float pixel = length(vec2(dFdx(UV.y), dFdy(UV.y)));
	float aa = clamp(0.58 * pixel, 0.003, 0.047);
	float width = 0.012 + 0.012 * speed + (attack ? 0.020 : 0.0);
	width = max(width, min(0.094, pixel * (attack ? 1.75 : 0.9)));
	width *= (0.40 + 0.60 * taper) * (0.45 + 0.55 * smoothstep(0.0, 0.04, age));
	float split = (0.045 + 0.082 * taper) * (0.86 + 0.14 * cos(3.6 * s));
	split = max(split, 1.65 * width);
	float sea = UV.y - split;
	float snow = UV.y + split * (0.80 + 0.16 * sin(5.0 * s));
	float blue = thread(sea, width, aa);
	float white = thread(snow, width * 0.65, aa) * 0.88;

	// A pearl slides a little further along the path as the print dissolves.
	float along = mod(s - 0.19 * age + 0.12, 0.83) - 0.415;
	vec2 p = vec2(along, snow - 0.031 * sin(s * 7.0));
	float r = length(p / vec2(1.0, 1.0 + 0.9 * smoothstep(0.02, 0.06, pixel)));
	float pearl = 1.0 - smoothstep(0.023, 0.053, r);
	float gleam = 1.0 - smoothstep(0.0, 0.115, r);
	vec3 tide = spin ? vec3(0.49, 0.43, 1.0) : vec3(0.03, 0.77, 1.0);
	vec3 moon = spin ? vec3(0.38, 0.92, 1.0) : vec3(0.58, 0.94, 1.0);
	ALBEDO = mix(mix(tide, moon, white), vec3(0.96, 0.99, 1.0), pearl);
	float strength = attack ? 0.90 : 0.56 + 0.20 * speed;
	float edge = 1.0 - smoothstep(0.25, 0.32, abs(UV.y));
	ALPHA = edge * taper * max(strength * max(blue, white), 0.73 * pearl + 0.18 * gleam);
}
"""

class Knot:
	var at: Vector3
	var tick: int
	var arc := 0.0
	var speed := 0.0

var _left: Array[Knot] = []
var _right: Array[Knot] = []
var _move := ""
var _tick := -1
var _ink := MeshInstance3D.new()
var _mesh := ArrayMesh.new()
var _silk := ShaderMaterial.new()
var _vertices := PackedVector3Array()
var _uv := PackedVector2Array()
var _flow := PackedVector2Array()
var _indices := PackedInt32Array()

func _init() -> void:
	_silk.shader = Shader.new()
	_silk.shader.code = SILK
	_silk.render_priority = 1 # After the translucent warning, still depth-tested against actors.
	_ink.mesh = _mesh
	_ink.material_override = _silk
	_ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ink.hide()
	add_child(_ink)

func reset() -> void:
	_left.clear()
	_right.clear()
	_move = ""
	_tick = -1
	if _ink.visible:
		_ink.hide()
		_mesh.clear_surfaces()

func show_pose(pose: Dictionary) -> void:
	# The terminal pose can replace an already displayed tick.
	var move = pose.get("move")
	if move not in ["moon", "side", "spin"] or pose.get("stage") not in ["windup", "active", "recovery"] \
			or not pose.get("tick") is int or not pose.get("left") is Vector3 or not pose.get("right") is Vector3:
		reset()
		return
	var tick: int = pose.tick
	if tick == _tick and not _move.is_empty():
		return
	if move != _move or tick != _tick + 1:
		reset()
		_move = move
		_silk.set_shader_parameter("spin", move == "spin")
	_tick = tick
	_silk.set_shader_parameter("attack", pose.stage == "active")
	_sample(_left, pose.left, pose.get("left_pitch", 0.0))
	_sample(_right, pose.right, pose.get("right_pitch", 0.0))
	_draw_trails()

func _sample(path: Array[Knot], ball: Vector3, pitch: float) -> void:
	while path.size() > 1 and _tick - path[0].tick > LIFE:
		path.pop_front()
	var at := ball + Vector3.UP * (0.14 + 0.09 * clampf(pitch / 25.0, 0.0, 1.0))
	var distance := 0.0
	if not path.is_empty():
		var last := path[-1]
		# Once the strip expires, the lone anchor belongs to the preceding tick,
		# even if the foot starts moving on this very tick.
		if path.size() == 1:
			last.tick = _tick - 1
			last.arc = 0.0
			last.speed = 0.0
		distance = (ball - last.at).slide(Vector3.UP).length()
		if distance < 0.006:
			if path.size() == 1:
				last.at = at
			return
		if distance > 1.25:
			path.clear()
	var point := Knot.new()
	point.at = at
	point.tick = _tick
	if not path.is_empty():
		point.arc = path[-1].arc + distance
		point.speed = smoothstep(0.015, 0.20, distance)
	path.append(point)

func _draw_trails() -> void:
	if _ink.visible:
		_mesh.clear_surfaces()
	if _left.size() < 2 and _right.size() < 2:
		_ink.hide()
		return
	_vertices.clear()
	_uv.clear()
	_flow.clear()
	_indices.clear()
	_strip(_left, -1.0)
	_strip(_right, 1.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _flow
	arrays[Mesh.ARRAY_INDEX] = _indices
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_ink.show()

func _strip(path: Array[Knot], foot: float) -> void:
	if path.size() < 2:
		return
	for i in path.size():
		var point := path[i]
		var before := path[maxi(0, i - 1)].at
		var after := path[mini(path.size() - 1, i + 1)].at
		var across := Vector3.UP.cross(after - before).normalized()
		var center := point.at
		match _move:
			"moon": center += Vector3(0.60 * foot, 0, -0.36)
			"side": center += Vector3(0, 0, -0.88)
			"spin": center -= across * 0.55
		var age := float(_tick - point.tick) / LIFE
		var j := _vertices.size()
		for side in [-1.0, 1.0]:
			_vertices.append(center + across * HALF_WIDTH * side)
			_uv.append(Vector2(point.arc, HALF_WIDTH * side))
			_flow.append(Vector2(age, point.speed))
		if i > 0:
			_indices.append_array(PackedInt32Array([j - 2, j - 1, j, j, j - 1, j + 1]))
