extends Node
## Run from an isolated .stage1_checks APPDATA with --no-gesture-autostart.

var _checks := 0
var _failures := 0
var _preview_dir := OS.get_environment("AARPG_UI_PREVIEW_DIR")


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("MENU FLOW: " + message)


func _until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await get_tree().process_frame
	return false


func _key(code: Key, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	event.echo = echo
	get_viewport().push_input(event, true)
	event = event.duplicate() as InputEventKey
	event.pressed = false
	event.echo = false
	get_viewport().push_input(event, true)


func _click(control: Control) -> void:
	var location := control.get_global_transform_with_canvas() * (control.size * 0.5)
	var motion := InputEventMouseMotion.new()
	motion.position = location
	motion.global_position = location
	get_viewport().push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = location
	event.global_position = event.position
	event.pressed = true
	get_viewport().push_input(event, true)
	event = event.duplicate() as InputEventMouseButton
	event.pressed = false
	get_viewport().push_input(event, true)


func _capture(name: String) -> void:
	if _preview_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := _preview_dir.path_join(name + ".png")
	_check(get_viewport().get_texture().get_image().save_png(path) == OK, "Capture " + name)


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func _run() -> void:
	if not OS.get_environment("APPDATA").replace("\\", "/").contains("/.stage1_checks/"):
		push_error("Use an isolated APPDATA under .stage1_checks")
		get_tree().quit(2)
		return
	AudioServer.set_bus_mute(0, true)
	if OS.get_cmdline_user_args().has("--menu-volume-restart"):
		_finish(absf(AudioManager.get_bus_volume(&"Music") - 0.37) < 0.001, "Music volume persists across process restarts")
		return
	if OS.get_cmdline_user_args().has("--menu-skin"):
		_check_pixel_skin()
		_finish(true, "Completed theme checks")
		return
	GestureInput.set_process(false)
	AuthManager.set_process(false)
	AuthManager.startup_prompt_handled = true
	get_tree().current_scene = null
	var tutorial := ConfigFile.new()
	tutorial.set_value("tutorial", "state", "skipped")
	_check(tutorial.save("user://tutorial.cfg") == OK, "Seed the tutorial state in the isolated guest profile")
	get_tree().change_scene_to_file("res://ui/title/title_scene.tscn")
	if not await _until(func() -> bool: return get_tree().current_scene != null):
		_finish(false, "Title scene instantiated")
		return
	var title = get_tree().current_scene
	title.logo.skip_intro()
	if not await _until(func() -> bool: return title._menu_ready):
		_finish(false, "Title menu ready")
		return
	var baseline := OS.get_cmdline_user_args().has("--menu-baseline")
	if not baseline:
		_check_pixel_skin()
		title.button_settings.grab_focus()
		_key(KEY_ENTER)
		await get_tree().process_frame
		_check(PauseMenu.is_paused and get_tree().paused, "Title opens the shared settings")
		_key(KEY_ESCAPE)
		await get_tree().process_frame
		_check(not PauseMenu.is_paused and get_tree().paused and _focus() == title.button_settings, "Title settings restores its entry and pause")
		title.button_saved.grab_focus()
		_key(KEY_ENTER)
		await get_tree().process_frame
		_check(SavedGames.is_open and SavedGames.entries.is_empty() and SavedGames.load_button.disabled, "Empty guest list cannot load")
		_key(KEY_ESCAPE)
		await get_tree().process_frame
		_check(not SavedGames.is_open and _focus() == title.button_saved, "Empty save list returns to title entry")
	title.button_start.grab_focus()
	_key(KEY_ENTER)
	if not await _until(func() -> bool:
		return get_tree().current_scene is SurvivalArena and not LevelManager.is_loading_level and not get_tree().paused):
		_finish(false, "START enters the formal arena")
		return
	var arena := get_tree().current_scene as SurvivalArena
	PlayerManager.player.god_mode = true
	if OS.get_cmdline_user_args().has("--menu-practice"):
		_check(LevelManager.practice_mode and not arena.can_save_checkpoint(), "Practice rejects checkpoints")
		_key(KEY_ESCAPE)
		PauseMenu._saved_games.grab_focus()
		_key(KEY_ENTER)
		_check(SavedGames.is_open and SavedGames.load_button.disabled and not SavedGames.create_button.is_visible_in_tree(), "Practice opens Saved Games without Load or New Save")
		_key(KEY_ESCAPE)
		_check(PauseMenu.is_paused and _focus() == PauseMenu._saved_games, "Practice retains its Pause after browsing")
		_key(KEY_ESCAPE)
		_finish(not get_tree().paused, "Practice resumes after browsing")
		return
	if not await _until(func() -> bool: return arena.can_save_checkpoint() and not SaveManager.list_saves().is_empty()):
		_finish(false, "First formal checkpoint available")
		return
	var manual_id := SaveManager.create_save(arena.get_checkpoint(), "遗迹存档 测试长名称 Checkpoint")
	_check(not manual_id.is_empty(), "Seed a named manual save and retain the real autosave")
	var damaged_id := "f".repeat(32)
	var legacy_auto_id := "e".repeat(32)
	if not baseline:
		var legacy_checkpoint := arena.get_checkpoint().duplicate(true)
		legacy_checkpoint.erase("campaign_version")
		legacy_checkpoint["stage"] = 1
		legacy_checkpoint["stage_name"] = "GRASSLAND"
		legacy_checkpoint["wave"] = 1
		var legacy_record := {
			"version": 2, "id": legacy_auto_id, "name": "Old automatic save",
			"created_at": "2026-12-01 11:13:57", "saved_at": "2026-12-01 11:13:57",
			"saved_unix": 1796123637, "checkpoint": legacy_checkpoint, "save_kind": "auto",
		}
		_check(SaveManager.apply_cloud_record(legacy_auto_id, JSON.stringify(legacy_record), ""), "Seed an older campaign autosave")
		var damaged := FileAccess.open(SaveManager.SAVE_DIR.path_join(damaged_id + ".json"), FileAccess.WRITE)
		_check(damaged != null, "Seed a damaged save alongside the valid files")
		if damaged != null:
			damaged.store_string("{}")
			damaged.close()
		arena.loot.bag_apples = 1
		arena.loot.bag_potions = 1
		PlayerManager.player.hp = PlayerManager.player.max_hp - 1
	_key(KEY_ESCAPE)
	_check(PauseMenu.is_paused and get_tree().paused and _focus() == PauseMenu._resume, "Pause opens on Resume")
	await get_tree().process_frame
	await _capture("01-pause")
	if baseline:
		PauseMenu._saved_games.grab_focus()
	else:
		_key(KEY_DOWN)
		var inventory = PauseMenu.get("_inventory_button")
		_check(is_instance_valid(inventory) and _focus() == inventory, "Down from Resume selects Inventory")
		if is_instance_valid(inventory):
			var resume_marker := PauseMenu._resume.get_node_or_null("FocusMarker") as TextureRect
			var inventory_marker := inventory.get_node_or_null("FocusMarker") as TextureRect
			_check(resume_marker != null and not resume_marker.visible and inventory_marker != null and inventory_marker.visible, "Pixel chevron follows the actual focus")
			_key(KEY_ENTER)
			await get_tree().process_frame
			await _capture("02-inventory")
			var use_apple: Button = PauseMenu._bag_use_buttons.get(Pickup.Kind.APPLE)
			_check(use_apple != null and not use_apple.disabled, "Inventory offers the usable apple")
			if use_apple != null:
				_click(use_apple)
				_check(arena.loot.bag_apples == 0 and PlayerManager.player.hp == PlayerManager.player.max_hp and get_tree().paused, "Use consumes one apple and heals while paused")
				_check(_focus() == PauseMenu._close, "Inventory keeps a visible focus when no item can be used")
			_key(KEY_ESCAPE)
			_check(get_tree().paused and _focus() == inventory, "Inventory returns to its entry while paused")
			await get_tree().process_frame
			_key(KEY_DOWN)
	_check(_focus() == PauseMenu._saved_games, "Saved Games is adjacent to Inventory")
	if baseline or _focus() == PauseMenu._saved_games:
		_key(KEY_ENTER)
	_check(SavedGames.is_open and get_tree().paused and not PauseMenu.visible, "Saved Games owns the visible modal")
	if not SavedGames.is_open:
		_finish(false, "Storage flow continues")
		return
	if not baseline:
		_check(_focus() != SavedGames.back and not SavedGames.selected_id.is_empty(), "Saved Games prioritizes the selected save")
		await get_tree().process_frame
		_key(KEY_RIGHT)
	else:
		SavedGames.load_button.grab_focus()
	_check(_focus() == SavedGames.load_button, "Right reaches the selected save's Load action")
	var target := SavedGames.selected_id
	await _capture("05-saved-games")
	_key(KEY_ENTER)
	_check(SavedGames.modal.visible and _focus() == SavedGames.cancel_button, "Load opens confirmation with Cancel focused")
	if not baseline:
		_key(KEY_ENTER, true)
		_check(SavedGames.modal.visible and _focus() == SavedGames.cancel_button, "Held Enter cannot activate the new modal")
	await _capture("06-load-confirmation")
	_key(KEY_ESCAPE)
	_check(SavedGames.is_open and not SavedGames.modal.visible and SavedGames.selected_id == target and _focus() == SavedGames.load_button and get_tree().paused, "Cancel restores Load and the same save")
	_key(KEY_ESCAPE, true)
	if not baseline:
		_check(SavedGames.is_open and get_tree().paused, "Held Escape cannot close the underlying save page")
		_key(KEY_LEFT)
		_check(_focus() == SavedGames._list_row(target) and SavedGames.selected_id == target, "Left returns to the same checkpoint row")
		await _exercise_save_detail(manual_id, damaged_id, legacy_auto_id)
	if SavedGames.is_open:
		_key(KEY_ESCAPE)
	_check(not SavedGames.is_open and PauseMenu.visible and get_tree().paused and _focus() == PauseMenu._saved_games, "Back restores Saved Games in Pause")
	if not baseline:
		await get_tree().process_frame
		await _exercise_settings()
		await _exercise_pause_confirmation()
	_key(KEY_ESCAPE)
	_check(not PauseMenu.is_paused and not get_tree().paused, "Last Escape resumes combat")
	if not baseline:
		await _exercise_mouse_load(arena)
	_finish(true, "Completed scenario")


func _exercise_save_detail(manual_id: String, damaged_id: String, legacy_auto_id: String) -> void:
	var manual_row: Button = SavedGames._list_row(manual_id)
	var damaged_row: Button = SavedGames._list_row(damaged_id)
	_check(manual_row != null and damaged_row != null, "Long Chinese and damaged filenames appear in the same list")
	if manual_row == null or damaged_row == null:
		return
	var legacy_row: Button = SavedGames._list_row(legacy_auto_id)
	var auto_row: Button
	for entry in SavedGames.entries:
		if bool(entry.get("automatic", false)) and entry.get("campaign_version") == StageData.CURRENT_VERSION:
			auto_row = SavedGames._list_row(str(entry["id"]))
			break
	_check(legacy_row != null and auto_row != null, "Both generations of autosaves have cards")
	if legacy_row != null and auto_row != null:
		_check(legacy_row.get_node("SaveName").text == "Legacy Autosave" and auto_row.get_node("SaveName").text == "Autosave", "Autosave names identify the campaign without a repeated prefix")
		_check(legacy_row.get_node("Metadata/SavedTime").text == "12-01 11:13", "Legacy time appears in its dedicated short column")
		_click(legacy_row)
		await get_tree().process_frame
		var detail_copy := "\n".join(SavedGames.details.get_children().filter(func(control): return control is Label).map(func(label): return label.text))
		_check(SavedGames.selected_id == legacy_auto_id and detail_copy.contains("2026-12-01 11:13:57") and detail_copy.contains("LOCAL"), "Legacy detail retains the seconds and storage source")
		await _capture("05b-legacy-autosave")
	_click(manual_row)
	_check(SavedGames.selected_id == manual_id and not SavedGames.load_button.disabled, "Manual save remains loadable beside damaged save")
	_check(manual_row.theme_type_variation == &"SelectedSaveRow" and _focus() == manual_row, "Clicking the card moves selection and actual focus")
	var card_title: Label = manual_row.get_node("SaveName")
	var natural_width := card_title.get_theme_font("font").get_string_size(card_title.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, card_title.get_theme_font_size("font_size")).x
	_check(natural_width > card_title.size.x and card_title.clip_text and card_title.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS, "Long mixed-script name exercises ellipsis without widening its card")
	_check(SavedGames.details.get_child(0).text == card_title.text, "Right details retain the complete manual name")
	for row: Button in [manual_row, auto_row, legacy_row, damaged_row]:
		if row != null:
			_check_card_geometry(row)
	await _capture("05c-selected-save")
	var manage: Button = SavedGames.get("manage_button") as Button
	_check(is_instance_valid(manage) and manage.visible and not SavedGames.rename_button.is_visible_in_tree(), "Manage keeps Rename out of the primary actions")
	if not is_instance_valid(manage):
		return
	_click(manage)
	await get_tree().process_frame
	_check(SavedGames.rename_button.is_visible_in_tree() and SavedGames.delete_button.is_visible_in_tree(), "Manage reveals Rename and Delete for a manual save")
	_key(KEY_ESCAPE)
	_check(SavedGames.is_open and not SavedGames.rename_button.is_visible_in_tree() and _focus() == manage, "Escape closes Manage and returns to its trigger")
	var scroll := SavedGames.list.get_parent() as ScrollContainer
	scroll.ensure_control_visible(damaged_row)
	await get_tree().process_frame
	_click(damaged_row)
	_check(SavedGames.selected_id == damaged_id and SavedGames.load_button.disabled, "Damaged save cannot be loaded")
	scroll.ensure_control_visible(manual_row)
	await get_tree().process_frame
	_click(manual_row)
	_check(SavedGames.selected_id == manual_id and not SavedGames.load_button.disabled, "Returning to a valid row restores Load")


func _check_card_geometry(row: Button) -> void:
	var title: Label = row.get_node("SaveName")
	var progress: Label = row.get_node("Metadata/Progress")
	var saved_time: Label = row.get_node("Metadata/SavedTime")
	var interior := row.get_global_rect().grow(-5)
	_check(interior.encloses(title.get_global_rect()) and interior.encloses(progress.get_global_rect())
		and interior.encloses(saved_time.get_global_rect()), "Both lines fit inside the visible save card border")
	_check(title.get_global_rect().end.y <= progress.global_position.y
		and progress.get_global_rect().end.x <= saved_time.global_position.x, "Name, progress and date occupy separate areas")


func _exercise_settings() -> void:
	_key(KEY_DOWN)
	var settings: Button = PauseMenu.get("_settings_button") as Button
	_check(is_instance_valid(settings) and _focus() == settings, "Settings follows Saved Games")
	if not is_instance_valid(settings):
		return
	_key(KEY_ENTER)
	await get_tree().process_frame
	await _capture("03-controls")
	_check(PauseMenu._calibrate.disabled and PauseMenu._preview_placeholder.visible, "Offline camera shows the placeholder and disables calibration")
	_click(PauseMenu._guidance_button)
	_check(not GestureInput.gesture_guidance and PauseMenu._guidance_button.text.ends_with("KEYBOARD"), "Controls switch to keyboard guidance with a real click")
	_click(PauseMenu._guidance_button)
	_check(GestureInput.gesture_guidance and PauseMenu._guidance_button.text.ends_with("GESTURE"), "Controls restore gesture guidance without closing Settings")
	GestureInput._on_state({"calibrating": true})
	_check(not PauseMenu._calibrate.disabled and PauseMenu._camera_status.text.contains("CALIBRATING"), "Calibration state updates without a preview image")
	GestureInput._on_state({"calibrated": true, "hand": true, "gesture": "fist"})
	if DisplayServer.get_name() != "headless":
		var frame := ImageTexture.create_from_image(Image.create_empty(8, 6, false, Image.FORMAT_RGB8))
		GestureInput.frame_updated.emit(frame)
		_check(PauseMenu._camera_preview.texture == frame and not PauseMenu._preview_placeholder.visible, "Camera frames reach the settings preview")
	_check(PauseMenu._camera_status.text.contains("READY") and PauseMenu._gesture_status.text.contains("FIST"), "Recognized hand updates the camera and gesture labels")
	GestureInput._set_connected(false)
	_check(PauseMenu._camera_preview.texture == null and PauseMenu._preview_placeholder.visible and PauseMenu._calibrate.disabled, "Disconnect clears the frame and resets camera controls")
	var audio_tab: Button = PauseMenu.get("_audio_tab") as Button
	var sliders: Dictionary = PauseMenu.get("_sliders")
	var music: HSlider = sliders.get(&"Music") as HSlider
	_check(is_instance_valid(audio_tab) and is_instance_valid(music) and sliders.size() == 3, "Audio exposes the three volume controls")
	if is_instance_valid(audio_tab) and is_instance_valid(music):
		_click(audio_tab)
		await get_tree().process_frame
		_check(music.is_visible_in_tree(), "Mouse selects the Audio tab")
		music.grab_focus()
		music.value = 0.37
		_check(absf(AudioManager.get_bus_volume(&"Music") - 0.37) < 0.001, "Volume change reaches AudioManager immediately")
		await _capture("04-audio")
		_check(AudioManager.flush_settings() == OK, "Volume saves while the game is paused")
	_key(KEY_ESCAPE)
	_check(PauseMenu.visible and get_tree().paused and _focus() == settings, "Settings returns to its entry while paused")


func _exercise_mouse_load(arena: SurvivalArena) -> void:
	_key(KEY_ESCAPE)
	await get_tree().process_frame
	_click(PauseMenu._saved_games)
	_check(SavedGames.is_open, "Mouse opens Saved Games")
	if not SavedGames.is_open:
		return
	await get_tree().process_frame
	_click(SavedGames.load_button)
	_check(SavedGames.modal.visible, "Mouse opens Load confirmation")
	await get_tree().process_frame
	_click(SavedGames.load_button)
	_check(SavedGames.modal.visible and get_tree().current_scene == arena, "Modal prevents click-through to Load")
	await get_tree().process_frame
	_click(SavedGames.cancel_button)
	_check(not SavedGames.modal.visible and _focus() == SavedGames.load_button, "Mouse cancel restores Load")
	_click(SavedGames.load_button)
	_click(SavedGames.accept_button)
	var arena_id := arena.get_instance_id()
	var loaded := await _until(func() -> bool:
		var current := get_tree().current_scene
		return current is SurvivalArena and current.get_instance_id() != arena_id and not LevelManager.is_loading_level and not get_tree().paused)
	_check(loaded and not SavedGames.is_open and not PauseMenu.is_paused, "Confirmed load clears both old modals and starts the saved wave")
	if loaded:
		_check((get_tree().current_scene as SurvivalArena).wave == 1, "Loaded checkpoint is at the saved wave")
		_key(KEY_ESCAPE)
		_check(PauseMenu.is_paused and _focus() == PauseMenu._resume, "Pause can reopen after loading")
		_key(KEY_ESCAPE)


func _exercise_pause_confirmation() -> void:
	await get_tree().process_frame
	_click(PauseMenu._restart)
	_check(PauseMenu._confirm.visible and _focus() == PauseMenu._cancel, "Restart defaults to Cancel")
	_key(KEY_ESCAPE)
	_check(not PauseMenu._confirm.visible and _focus() == PauseMenu._restart and get_tree().paused, "Canceling Restart restores its button and keeps combat paused")


func _check_pixel_skin() -> void:
	var panel := PauseMenu._panel.get_theme_stylebox("panel") as StyleBoxTexture
	var button := PauseMenu._resume.get_theme_stylebox("normal") as StyleBoxTexture
	_check(panel != null and button != null, "Panels and button faces use nine-slice textures")
	if panel == null or button == null:
		return
	_check(panel.get_texture_margin(SIDE_LEFT) >= 8 and button.get_texture_margin(SIDE_LEFT) >= 6, "Fixed border slices preserve the stepped profiles as the panels stretch")
	_check(PauseMenu.root.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and SavedGames.root.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "Menus use nearest-neighbor texture filtering")
	if DisplayServer.get_name() == "headless":
		return
	var corner := panel.texture.get_image()
	var plate := button.texture.get_image()
	_check(corner.get_pixel(0, 0).a == 0 and corner.get_pixel(8, 1).a == 0 and corner.get_pixel(8, 2).a == 1 and corner.get_pixel(12, 0).a == 1, "Frame has an actual transparent stair-step corner")
	_check(plate.get_pixel(0, 0).a == 0 and plate.get_pixel(0, 3).a == 0 and plate.get_pixel(0, 4).a == 1, "Button has a cut pixel corner")
	var knob := PauseMenu._sliders[&"Music"].get_theme_icon("grabber") as ImageTexture
	_check(knob != null and knob.get_image().get_pixel(0, 0).a == 0, "Audio thumb is a hard-edged pixel sprite")


func _finish(ok: bool, message: String) -> void:
	_check(ok, message)
	print("UI_MENU_FLOW checks=%d failures=%d" % [_checks, _failures])
	get_tree().quit(int(_failures > 0))
