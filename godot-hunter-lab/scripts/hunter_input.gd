class_name HunterInput
extends RefCounted

const BUTTONS = {"triangle":HunterController.TRIANGLE,"circle":HunterController.CIRCLE,"cross":HunterController.CROSS,"square":HunterController.SQUARE,"shoulder":HunterController.R,"kick":HunterController.SELECT}

static func configure() -> void:
	var keys = {"left":KEY_A,"right":KEY_D,"forward":KEY_W,"back":KEY_S,"triangle":KEY_J,"circle":KEY_K,"cross":KEY_SPACE,"square":KEY_U,"shoulder":KEY_SHIFT,"kick":KEY_F,"weapon":KEY_Q,"menu":KEY_ESCAPE,"previous":KEY_BRACKETLEFT,"next":KEY_BRACKETRIGHT,"play":KEY_ENTER,"danger":KEY_T,"probe":KEY_H,"target_reset":KEY_R,"mode":KEY_M,"llm":KEY_L}
	var buttons = {"triangle":JOY_BUTTON_Y,"circle":JOY_BUTTON_B,"cross":JOY_BUTTON_A,"square":JOY_BUTTON_X,"shoulder":JOY_BUTTON_RIGHT_SHOULDER,"kick":JOY_BUTTON_BACK,"menu":JOY_BUTTON_START,"previous":JOY_BUTTON_DPAD_LEFT,"next":JOY_BUTTON_DPAD_RIGHT,"danger":JOY_BUTTON_LEFT_SHOULDER,"target_reset":JOY_BUTTON_DPAD_UP,"mode":JOY_BUTTON_DPAD_DOWN}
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

static func snapshot(yaw: int, orbit: float) -> Dictionary:
	var held := 0
	for action in BUTTONS:
		if Input.is_action_pressed("lab_"+action):
			held |= BUTTONS[action]
	var motion := Input.get_vector("lab_left","lab_right","lab_forward","lab_back",0.18)
	var world := Vector3(motion.x,0,motion.y).rotated(Vector3.UP,orbit)
	var direction := yaw
	if world.length_squared() > 0.00001:
		direction = int(round(atan2(world.x,world.z)*65536.0/TAU)) & 65535
	var bits := 0
	if motion.x < -0.18: bits |= 0x800000
	if motion.x > 0.18: bits |= 0x200000
	if motion.y < -0.18: bits |= 0x100000
	if motion.y > 0.18: bits |= 0x400000
	return {"held":held,"mag":int(round(127*motion.length())),"direction":direction,"bits":bits}
