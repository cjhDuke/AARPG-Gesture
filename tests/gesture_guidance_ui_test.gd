extends Node
## Run with isolated APPDATA under .stage3_checks and --no-gesture-autostart.

var _checks := 0
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(condition: bool, scenario: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("GESTURE GUIDANCE: " + scenario)


func _frames() -> void:
	for i in 3:
		await get_tree().process_frame


func _wait_for(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return predicate.call()


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _frame() -> void:
	# A synthetic view with a visible region boundary, independent of a real camera.
	var image := Image.create_empty(96, 72, false, Image.FORMAT_RGB8)
	image.fill(Color("#2A303B"))
	image.fill_rect(Rect2i(32, 3, 36, 66), Color("#657B6B"))
	image.fill_rect(Rect2i(33, 4, 34, 64), Color("#343C47"))
	image.fill_rect(Rect2i(43, 31, 17, 16), Color("#AD876B"))
	image.fill_rect(Rect2i(48, 46, 8, 22), Color("#9C795F"))
	for i in 4:
		image.fill_rect(Rect2i(44 + i * 4, 19 + absi(1 - i) * 3, 3, 15), Color("#AD876B"))
	GestureInput.frame_updated.emit(ImageTexture.create_from_image(image))


func _capture(name: String) -> void:
	var folder := OS.get_environment("AARPG_UI_PREVIEW_DIR")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(folder)
	_check(get_viewport().get_texture().get_image().save_png(folder.path_join(name + ".png")) == OK, "Capture " + name)


func _run() -> void:
	if not OS.get_environment("APPDATA").replace("\\", "/").contains("/.stage3_checks/"):
		push_error("Use an isolated APPDATA in .stage3_checks")
		get_tree().quit(2)
		return
	AudioServer.set_bus_mute(0, true)
	GestureInput.set_process(false)
	AuthManager.set_process(false)
	AuthManager.startup_prompt_handled = true
	var preview = GestureInput._preview
	var toast = GestureInput._toast
	get_tree().current_scene = null
	get_tree().change_scene_to_file("res://ui/title/title_scene.tscn")
	if not await _wait_for(func() -> bool: return get_tree().current_scene != null):
		get_tree().quit(1)
		return
	var title = get_tree().current_scene
	title.logo.skip_intro()
	if not await _wait_for(func() -> bool: return title._menu_ready):
		get_tree().quit(1)
		return
	GestureInput._on_state({"calibrating": true})
	_frame()
	await _frames()
	_check(not preview._root.visible and not toast._plate.visible, "Connected camera never overlays the title")
	GestureInput._set_connected(false)
	title.start_game()
	if not await _wait_for(func() -> bool: return GestureInput.is_training_overlay() and GestureInput.is_play_overlay()):
		get_tree().quit(1)
		return
	await _frames()
	_check(not preview._root.visible and not toast._plate.visible, "Keyboard training opens without camera status")
	GestureInput._on_state({"calibrating": true})
	_frame()
	await _frames()
	_check(preview._root.visible and toast._label.text == "KEEP HAND OUT", "Training pairs its preview with one calibration instruction")
	_check(toast._plate.position.y >= GestureInput.preview_bottom(), "Calibration instruction is below the frame")
	await _capture("training-calibration")
	GestureInput._on_state({"calibrated": true})
	await _frames()
	_check(toast._plate.visible and toast._label.text == "READY - HAND IN", "Calibration completion prompts the player to put a hand back")
	await get_tree().create_timer(1.6).timeout
	_check(toast._plate.visible and toast._label.text == "RETURN HAND TO FRAME", "Training prompts recovery after calibration")
	await _capture("training-hand-out")
	GestureInput._on_state({"calibrated": true, "hand": true, "gesture": "open", "px": 0.5, "py": 0.5})
	await _frames()
	_check(not toast._plate.visible and GestureInput.used_hand_recently(), "Recognized hand clears recovery and is used by the actual controller")
	GestureInput._set_connected(false)
	await _frames()
	_check(not preview._root.visible and toast._plate.visible and toast._label.text == "CAMERA DISCONNECTED", "Real use followed by disconnect gives recovery feedback")
	get_tree().paused = true
	await _frames()
	_check(not preview._root.visible and not toast._plate.visible, "Paused modals have no camera overlay")
	get_tree().paused = false
	LevelManager.finish_tutorial("skipped")
	if not await _wait_for(func() -> bool: return get_tree().current_scene is SurvivalArena and GestureInput.is_play_overlay()):
		get_tree().quit(1)
		return
	await _frames()
	_check(not toast._plate.visible and not GestureInput.used_hand_recently(), "New keyboard run forgets the training disconnect")
	GestureInput._on_state({"calibrated": true, "hand": true, "gesture": "open", "px": 0.5, "py": 0.5})
	_frame()
	await _frames()
	_check(preview._root.visible and preview._image.size == Vector2(48, 36), "Battle shows the smaller 48×36 preview during hand use")
	await _capture("battle-camera-compact")
	_key(KEY_F1)
	await _frames()
	_check(preview._root.visible and preview._line_stage.visible, "F1 expands the debugging view")
	await _capture("battle-camera-full")
	_key(KEY_F1)
	await _frames()
	_check(not preview._root.visible, "F1 hidden mode removes the camera frame")
	_key(KEY_F1)
	await _frames()
	_check(preview._root.visible, "F1 returns to the compact view")
	GestureInput._set_connected(false)
	await _frames()
	_check(toast._plate.visible, "Camera loss during battle gets recovery feedback")
	Input.action_press("right")
	await _frames()
	Input.action_release("right")
	_check(not toast._plate.visible, "Using the keyboard after loss clears the recovery prompt")
	GestureInput._on_state({"calibrated": true, "hand": true, "gesture": "open", "px": 0.5, "py": 0.5})
	_frame()
	await _frames()
	_check(GestureInput.set_gesture_guidance(false) == OK, "Keyboard guidance preference saves")
	await _frames()
	var config := ConfigFile.new()
	_check(config.load(GestureInput.GUIDANCE_PATH) == OK and config.get_value("controls", "gesture_guidance", true) == false, "Restart can recover keyboard guidance preference")
	var arena := get_tree().current_scene as SurvivalArena
	_check(not preview._root.visible and arena.controller.uses_hand_controls(), "Keyboard guidance hides camera prompts while the input mapping stays live")
	GestureInput._set_connected(false)
	await _frames()
	_check(not toast._plate.visible, "Keyboard guidance does not show disconnection copy")
	GestureInput.flash_toast("PSI LOW")
	await _frames()
	_check(toast._plate.visible and toast._label.text == "PSI LOW", "Low energy feedback remains available in keyboard play")
	await _capture("battle-low-psi")
	print("GESTURE GUIDANCE checks=%d failures=%d" % [_checks, _failures])
	get_tree().quit(int(_failures != 0))
