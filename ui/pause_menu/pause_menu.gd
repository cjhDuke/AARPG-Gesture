extends CanvasLayer
## Shared gameplay/title settings. Closing restores the state owned by the caller.

signal shown
signal hidden

const TITLE_SCENE := "res://ui/title/title_scene.tscn"
const SKIN = preload("res://ui/settings/settings_theme.gd")
const ITEMS_TEXTURE = preload("res://levels/survival/pickups/items.png")
enum Page { MENU, INVENTORY, SETTINGS }

var bag_provider: Callable
var item_user: Callable
var _bag_use_buttons: Dictionary = {}
var restart_handler: Callable
var is_paused := false
var root: Control
var _panel: Panel
var _inset: Panel
var _bag_scroll: ScrollContainer
var _bag: VBoxContainer
var _game: GridContainer
var _audio: VBoxContainer
var _controls: VBoxContainer
var _menu: VBoxContainer
var _content: Control
var _controls_scroll: ScrollContainer
var _inventory_button: Button
var _settings_button: Button
var _controls_tab: Button
var _resume: Button
var _restart: Button
var _title: Button
var _saved_games: Button
var _audio_tab: Button
var _import_gesture: Button
var _gesture_dialog: FileDialog
var _close: Button
var _feedback: Label
var _confirm: Control
var _confirm_text: Label
var _confirm_note: Label
var _cancel: Button
var _accept: Button
var _pending: Callable
var _confirm_close_before_action := true
var _confirm_keep_open := false
var _action_focus: Control
var _previous_focus: Control
var _previous_pause := false
var _previous_mode := Node.PROCESS_MODE_ALWAYS
var _title_context := false
var _page := Page.MENU
var _camera_preview: TextureRect
var _preview_placeholder: Label
var _calibrate: Button
var _guidance_button: Button
var _camera_status: Label
var _gesture_status: Label
var _tabs: HBoxContainer
var _heading: Label
var _sliders: Dictionary = {}
var _values: Dictionary = {}

func _ready() -> void:
	_build()
	visible = false
	SavedGames.closed.connect(_on_saved_games_closed)
	if AudioManager.has_signal("volume_changed"):
		AudioManager.connect("volume_changed", _on_volume_changed)
	if AudioManager.has_signal("storage_error"):
		AudioManager.connect("storage_error", _on_storage_error)
	if GestureInput.has_signal("frame_updated"):
		GestureInput.frame_updated.connect(_on_camera_frame)
	if GestureInput.has_signal("connection_changed"):
		GestureInput.connection_changed.connect(_on_camera_connection)
	if GestureInput.has_signal("state_updated"):
		GestureInput.state_updated.connect(_on_gesture_state)

func clear_level_hooks() -> void:
	bag_provider = Callable()
	item_user = Callable()
	restart_handler = Callable()

func _input(event: InputEvent) -> void:
	if SavedGames.is_open:
		return
	if is_paused and (event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")):
		if _confirm.visible:
			_cancel_confirmation()
		elif _page == Page.SETTINGS:
			_close_settings()
		elif _page == Page.INVENTORY:
			_show_menu(_inventory_button)
		else:
			hide_pause_menu()
		get_viewport().set_input_as_handled()

	if is_paused:
		_navigate_focus(event)

func _unhandled_input(event: InputEvent) -> void:
	if SavedGames.is_open:
		return
	if is_paused:
		if not _confirm.visible and not _title_context and event is InputEventKey and event.pressed and not event.echo:
			var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
			if key == KEY_Q or key == KEY_E:
				_use_bag_item(Pickup.Kind.APPLE if key == KEY_Q else Pickup.Kind.POTION)
		# Never let an unused key reach the title or another gameplay modal.
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		show_pause_menu()
		get_viewport().set_input_as_handled()

func show_pause_menu() -> void:
	# This guard is also required for direct calls from the HUD gear.
	if is_paused or process_mode == Node.PROCESS_MODE_DISABLED or LevelManager.is_loading_level or get_tree().paused:
		return
	if _gameplay_modal_active():
		return
	_open(false)

func _gameplay_modal_active() -> bool:
	if is_instance_valid(PlayerManager.player) and PlayerManager.player.is_dead:
		return true
	var scene := get_tree().current_scene
	if scene is SurvivalArena:
		return bool(scene.get("_ended")) or bool(scene.get("_stage_changing")) or is_instance_valid(scene.get("_upgrade_menu"))
	return false

func show_title_settings() -> void:
	if is_paused or LevelManager.is_loading_level:
		return
	_open(true)

func _open(from_title: bool) -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	_previous_pause = get_tree().paused
	_previous_mode = process_mode
	_title_context = from_title
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	_refresh()
	is_paused = true
	visible = true
	_show_settings() if from_title else _show_menu(_resume)
	shown.emit()

func hide_pause_menu() -> void:
	if not is_paused:
		return
	_confirm.visible = false
	_pending = Callable()
	visible = false
	is_paused = false
	get_tree().paused = _previous_pause or LevelManager.is_loading_level or _gameplay_modal_active()
	process_mode = _previous_mode
	hidden.emit()
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()

func finish_for_load() -> void:
	if not is_paused:
		return
	is_paused = false
	visible = false
	_confirm.visible = false
	_pending = Callable()
	process_mode = Node.PROCESS_MODE_ALWAYS

func _place(control: Control, parent: Node, rect: Rect2) -> void:
	parent.add_child(control)
	control.position = rect.position
	control.size = rect.size

func _label(text: String, size_px := 12) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size_px)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _button(text: String, parent: Node, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 26
	parent.add_child(button)
	button.pressed.connect(callback)
	return button

func _build_controls() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	_controls.add_child(columns)
	var guide := VBoxContainer.new()
	guide.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide.add_theme_constant_override("separation", 3)
	columns.add_child(guide)
	guide.add_child(_label("KEYBOARD", 12))
	guide.add_child(_label("Move  WASD / Arrow keys\nAttack  Z / J   Ability  L\nItems  Q Apple / E Potion", 10))
	guide.add_child(_label("GESTURE", 12))
	guide.add_child(_label("Open hand to guide\nClose fist to throw", 10))
	var debug := _label("F1 PREVIEW   F2 PHASE   F3 RESCAN\nF4 ROI   F5 RECORD", 8)
	debug.add_theme_color_override("font_color", SKIN.MUTED)
	guide.add_child(debug)

	var camera := VBoxContainer.new()
	camera.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	camera.add_theme_constant_override("separation", 3)
	columns.add_child(camera)
	_guidance_button = _button("GUIDANCE: GESTURE", camera, _toggle_gesture_guidance)
	_guidance_button.custom_minimum_size.y = 21
	_guidance_button.add_theme_font_size_override("font_size", 9)
	SKIN.add_focus_marker(_guidance_button)
	_camera_status = _label("CAMERA: OFFLINE", 9)
	camera.add_child(_camera_status)
	_gesture_status = _label("GESTURE: NO HAND", 9)
	camera.add_child(_gesture_status)
	var preview := Panel.new()
	preview.custom_minimum_size.y = 51
	preview.add_theme_stylebox_override("panel", SKIN.inset())
	camera.add_child(preview)
	_camera_preview = TextureRect.new()
	_camera_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_camera_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_camera_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_camera_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(_camera_preview)
	_camera_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_preview_placeholder = _label("", 9)
	_preview_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_preview_placeholder.add_theme_color_override("font_color", SKIN.MUTED)
	preview.add_child(_preview_placeholder)
	_preview_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_calibrate = _button("CALIBRATE CAMERA", camera, GestureInput.request_calibrate)
	_calibrate.custom_minimum_size.y = 21
	_calibrate.add_theme_font_size_override("font_size", 10)
	SKIN.add_focus_marker(_calibrate)
	_import_gesture = _button("IMPORT GESTURE SETTINGS", camera, _choose_gesture_state)
	_import_gesture.custom_minimum_size.y = 21
	_import_gesture.add_theme_font_size_override("font_size", 9)
	SKIN.add_focus_marker(_import_gesture)
	_import_gesture.hide()

func _on_camera_frame(texture: ImageTexture) -> void:
	_camera_preview.texture = texture if GestureInput.connected else null
	_update_preview_placeholder()

func _on_camera_connection(connected: bool) -> void:
	if not connected:
		_camera_preview.texture = null
	_update_preview_placeholder()
	_update_camera_status()
	if is_paused and _page == Page.SETTINGS:
		_update_focus()

func _update_preview_placeholder() -> void:
	_preview_placeholder.visible = _camera_preview.texture == null
	_preview_placeholder.text = "WAITING FOR PREVIEW" if GestureInput.connected else ""

func _update_camera_status() -> void:
	_guidance_button.text = "GUIDANCE: GESTURE" if GestureInput.gesture_guidance else "GUIDANCE: KEYBOARD"
	_calibrate.disabled = not GestureInput.connected
	if GestureInput.calibrating:
		_camera_status.text = "CAMERA: CALIBRATING / KEEP HAND OUT"
	elif GestureInput.calibrated:
		_camera_status.text = "CAMERA: READY"
	else:
		_camera_status.text = "CAMERA: CALIBRATION NEEDED" if GestureInput.connected else "CAMERA: OFFLINE"
	var gesture := str(GestureInput.last_state.get("gesture", "none")).to_upper()
	_gesture_status.text = "GESTURE: %s" % (gesture if GestureInput.hand_present else "NO HAND")
	_gesture_status.visible = GestureInput.connected and GestureInput.calibrated

func _toggle_gesture_guidance() -> void:
	if GestureInput.set_gesture_guidance(not GestureInput.gesture_guidance) != OK:
		_feedback.text = "Could not save guidance preference."
		return
	_feedback.text = ""
	_update_camera_status()

func _on_gesture_state(_state: Dictionary) -> void:
	_update_camera_status()

func _on_close_pressed() -> void:
	if _title_context:
		hide_pause_menu()
	elif _page == Page.SETTINGS:
		_close_settings()
	elif _page == Page.INVENTORY:
		_show_menu(_inventory_button)
	else:
		hide_pause_menu()

func _show_menu(focus: Control = null) -> void:
	_page = Page.MENU
	_set_panel_size(272, 178)
	_heading.text = "PAUSED"
	_inset.visible = false
	_menu.visible = true
	_game.visible = not _title_context
	_content.position = Vector2(20, 34)
	_content.size = Vector2(232, 128)
	_menu.position = Vector2.ZERO
	_menu.size = Vector2(232, 84)
	_game.position = Vector2(0, 88)
	_game.size = Vector2(232, 28)
	_controls.visible = false
	_controls_scroll.visible = false
	_audio.visible = false
	_tabs.visible = false
	_close.text = "X"
	_update_focus()
	var target: Control = focus if is_instance_valid(focus) else _resume
	target.grab_focus()

func _show_inventory() -> void:
	_page = Page.INVENTORY
	_set_panel_size(340, 240)
	_heading.text = "INVENTORY"
	_inset.visible = true
	_inset.position = Vector2(16, 42)
	_inset.size = Vector2(308, 166)
	_bag_scroll.size = Vector2(294, 154)
	_menu.visible = false
	_game.visible = false
	_controls.visible = false
	_controls_scroll.visible = false
	_audio.visible = false
	_tabs.visible = false
	_close.text = "BACK"
	_update_focus()
	_focus_inventory()

func _focus_inventory() -> void:
	var inventory_controls := _focusables(_inset)
	if not inventory_controls.is_empty():
		inventory_controls[0].grab_focus()
	else:
		_close.grab_focus()

func _show_settings() -> void:
	_page = Page.SETTINGS
	_set_panel_size(440, 240)
	_inset.visible = false
	_menu.visible = false
	_game.visible = false
	_controls.visible = true
	_controls_scroll.visible = true
	_audio.visible = false
	_tabs.visible = true
	_tabs.position = Vector2(18, 42)
	_tabs.size = Vector2(404, 26)
	_content.position = Vector2(18, 76)
	_content.size = Vector2(404, 145)
	_controls_scroll.position = Vector2.ZERO
	_controls_scroll.size = _content.size
	_audio.position = Vector2.ZERO
	_audio.size = _content.size
	_heading.text = "SETTINGS"
	_close.text = "BACK"
	_set_settings_page(false)

func _close_settings() -> void:
	if _title_context:
		hide_pause_menu()
	else:
		_show_menu(_settings_button)

func _set_settings_page(audio_page: bool) -> void:
	_controls.visible = not audio_page
	_controls_scroll.visible = not audio_page
	_audio.visible = audio_page
	_import_gesture.visible = _can_import_gesture() and not audio_page
	_controls_tab.set_pressed_no_signal(not audio_page)
	_audio_tab.set_pressed_no_signal(audio_page)
	if not audio_page:
		_update_camera_status()
	_update_focus()
	if audio_page:
		_sliders[&"Master"].grab_focus()
	else:
		_controls_tab.grab_focus()

func _set_panel_size(width: float, height: float) -> void:
	_panel.offset_left = -width * 0.5
	_panel.offset_right = width * 0.5
	_panel.offset_top = -height * 0.5
	_panel.offset_bottom = height * 0.5
	var close_width := 28.0 if _page == Page.MENU else 51.0
	_close.size = Vector2(close_width, 24)
	_close.position = Vector2(width - 16 - _close.size.x, 8)
	_heading.size.x = width - 72
	_feedback.size.x = width - 36
	_feedback.position.y = height - 14

func _build() -> void:
	root = Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = SKIN.make_theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var dim := ColorRect.new()
	dim.color = Color(SKIN.SURFACE, 0.78)
	root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = Panel.new()
	root.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -220
	_panel.offset_right = 220
	_panel.offset_top = -120
	_panel.offset_bottom = 120
	_panel.add_theme_stylebox_override("panel", SKIN.panel())
	_heading = _label("PAUSED", 24)
	_heading.add_theme_font_override("font", SKIN.HEADING_FONT)
	_place(_heading, _panel, Rect2(18, 9, 350, 28))
	_close = _button("X", _panel, _on_close_pressed)
	_close.tooltip_text = "Back (Esc)"
	_close.custom_minimum_size.y = 24
	_close.position = Vector2(396, 9)
	_close.size = Vector2(28, 28)
	_inset = Panel.new()
	_inset.add_theme_stylebox_override("panel", SKIN.inset())
	_place(_inset, _panel, Rect2(16, 42, 164, 166))
	_bag_scroll = ScrollContainer.new()
	_place(_bag_scroll, _inset, Rect2(7, 5, 150, 154))
	_bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_bag = VBoxContainer.new()
	_bag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag.add_theme_constant_override("separation", 4)
	_bag_scroll.add_child(_bag)
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 4)
	_place(_tabs, _panel, Rect2(18, 42, 404, 26))
	_controls_tab = _button("CONTROLS", _tabs, _set_settings_page.bind(false))
	SKIN.add_focus_marker(_controls_tab)
	_audio_tab = _button("AUDIO", _tabs, _set_settings_page.bind(true))
	SKIN.add_focus_marker(_audio_tab)
	_controls_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_audio_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tab in [_controls_tab, _audio_tab]:
		tab.toggle_mode = true
		tab.theme_type_variation = &"SettingsTab"
	_content = Control.new()
	_place(_content, _panel, Rect2(18, 76, 404, 132))
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 2)
	_place(_menu, _content, Rect2(0, 0, 300, 84))
	_resume = _button("RESUME", _menu, hide_pause_menu)
	_resume.theme_type_variation = &"PrimaryAction"
	SKIN.add_focus_marker(_resume)
	_inventory_button = _button("INVENTORY", _menu, _show_inventory)
	SKIN.add_focus_marker(_inventory_button)
	_saved_games = _button("SAVED GAMES", _menu, _open_saved_games)
	SKIN.add_focus_marker(_saved_games)
	_settings_button = _button("SETTINGS", _menu, _show_settings)
	SKIN.add_focus_marker(_settings_button)
	for button in [_resume, _inventory_button, _saved_games, _settings_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 19
		button.add_theme_font_size_override("font_size", 10)
	_game = GridContainer.new()
	_game.columns = 3
	_game.add_theme_constant_override("h_separation", 4)
	_game.add_theme_constant_override("v_separation", 2)
	_place(_game, _content, Rect2(0, 88, 300, 28))
	_restart = _button("RESTART RUN", _game, _ask.bind("Restart this run?", _restart_run))
	_title = _button("BACK TO TITLE", _game, _ask.bind("Leave this run?", _return_title))
	_title.tooltip_text = "Return to title screen"
	var quit_button := _button("EXIT GAME", _game, _ask.bind("Exit the game?", _quit_game))
	for child in _game.get_children():
		if child is Button:
			child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			child.custom_minimum_size.y = 22
			child.add_theme_font_size_override("font_size", 8)
			child.theme_type_variation = &"SecondaryAction"
	_game.visible = false
	_controls = VBoxContainer.new()
	_controls.add_theme_constant_override("separation", 4)
	_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_scroll = ScrollContainer.new()
	_controls_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_place(_controls_scroll, _content, Rect2(0, 0, 404, 132))
	_controls_scroll.add_child(_controls)
	_controls_scroll.visible = false
	_build_controls()
	_controls.visible = false
	_audio = VBoxContainer.new()
	_audio.add_theme_constant_override("separation", 6)
	_place(_audio, _content, Rect2(0, 0, 404, 132))
	for bus: StringName in [&"Master", &"Music", &"SFX"]:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		_audio.add_child(row)
		var header := HBoxContainer.new()
		row.add_child(header)
		var name_label := _label({"Master": "MASTER", "Music": "MUSIC", "SFX": "SOUND EFFECTS"}[bus])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(name_label)
		var value_label := _label("100%")
		header.add_child(value_label)
		_values[bus] = value_label
		var slider := HSlider.new()
		slider.max_value = 1.0
		slider.step = 0.01
		slider.custom_minimum_size = Vector2(380, 16)
		slider.value_changed.connect(_set_volume.bind(bus))
		row.add_child(slider)
		_sliders[bus] = slider
	_gesture_dialog = FileDialog.new()
	var picker_theme := SKIN.make_theme().duplicate() as Theme
	picker_theme.default_font_size = 10
	picker_theme.set_font_size("font_size", "LineEdit", 10)
	picker_theme.set_font_size("font_size", "Button", 10)
	picker_theme.set_font_size("title_font_size", "Window", 11)
	picker_theme.set_stylebox("embedded_border", "Window", SKIN.panel())
	picker_theme.set_stylebox("embedded_unfocused_border", "Window", SKIN.panel())
	picker_theme.set_stylebox("panel", "AcceptDialog", SKIN.inset())
	_gesture_dialog.theme = picker_theme
	_gesture_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_gesture_dialog.mode_overrides_title = false
	_gesture_dialog.title = "Choose Gesture State"
	_gesture_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_gesture_dialog.display_mode = FileDialog.DISPLAY_LIST
	_gesture_dialog.filters = PackedStringArray(["*.json ; Gesture state"])
	_gesture_dialog.file_selected.connect(_import_gesture_state)
	_gesture_dialog.file_selected.connect(_restore_import_focus.unbind(1))
	_gesture_dialog.canceled.connect(_restore_import_focus)
	_gesture_dialog.use_native_dialog = OS.has_feature("windows")
	add_child(_gesture_dialog)
	_feedback = _label("", 8)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.clip_text = true
	_feedback.max_lines_visible = 2
	_feedback.mouse_filter = Control.MOUSE_FILTER_PASS
	_place(_feedback, _panel, Rect2(18, 226, 404, 12))
	_build_confirmation()

func _build_confirmation() -> void:
	_confirm = Control.new()
	root.add_child(_confirm)
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.8)
	_confirm.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dialog := Panel.new()
	_confirm.add_child(dialog)
	dialog.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	dialog.offset_left = -148
	dialog.offset_right = 148
	dialog.offset_top = -56
	dialog.offset_bottom = 56
	dialog.add_theme_stylebox_override("panel", SKIN.panel())
	_confirm_text = _label("")
	_confirm_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_confirm_text, dialog, Rect2(12, 17, 272, 22))
	_confirm_note = _label("CURRENT PROGRESS WILL BE LOST", 9)
	_confirm_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_note.add_theme_color_override("font_color", SKIN.MUTED)
	_place(_confirm_note, dialog, Rect2(12, 42, 272, 14))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	_place(buttons, dialog, Rect2(26, 68, 244, 26))
	_cancel = _button("CANCEL", buttons, _cancel_confirmation)
	_accept = _button("CONFIRM", buttons, _confirm_action)
	_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_accept.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm.visible = false

func _refresh() -> void:
	_feedback.text = ""
	_feedback.tooltip_text = ""
	_feedback.add_theme_color_override("font_color", SKIN.TEXT)
	if LevelManager.practice_mode:
		_feedback.text = "Practice mode: saving and loading are disabled."
	if int(AudioManager.get("last_settings_error")) != OK:
		_on_storage_error(&"load", int(AudioManager.get("last_settings_error")))
	for child in _bag.get_children():
		_bag.remove_child(child)
		child.queue_free()
	_bag_use_buttons.clear()
	var heading := HBoxContainer.new()
	var bag_texture := AtlasTexture.new()
	bag_texture.atlas = preload("res://ui/theme/ui_icons.png")
	bag_texture.region = Rect2(224, 0, 32, 32)
	var bag_icon := TextureRect.new()
	bag_icon.texture = bag_texture
	heading.add_child(bag_icon)
	var bag_title := _label("BAG", 24)
	bag_title.add_theme_font_override("font", SKIN.HEADING_FONT)
	bag_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_child(bag_title)
	_bag.add_child(heading)
	if not _title_context and bag_provider.is_valid():
		var info: Dictionary = bag_provider.call()
		var status := _label(str(info.get("status", "")), 9)
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bag.add_child(status)
		for row: Dictionary in info.get("rows", []):
			var line := HBoxContainer.new()
			var icon := TextureRect.new()
			var tex := AtlasTexture.new()
			tex.atlas = ITEMS_TEXTURE
			var region: Rect2 = row["region"]
			tex.region = region.grow(-4.0)
			icon.texture = tex
			icon.custom_minimum_size = Vector2(20, 24)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			line.add_child(icon)
			var words := VBoxContainer.new()
			words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			words.add_theme_constant_override("separation", -2)
			words.add_child(_label("%s  %s" % [row["name"], row["value"]], 10))
			var note := _label(str(row.get("note", "")), 8)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			words.add_child(note)
			line.add_child(words)
			if row.has("kind"):
				var kind := int(row["kind"])
				var use := _button("USE %s" % ("Q" if kind == Pickup.Kind.APPLE else "E"), line, _use_bag_item.bind(kind))
				use.custom_minimum_size.y = 20
				use.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				use.add_theme_font_size_override("font_size", 8)
				use.disabled = not bool(row.get("can_use", false))
				_bag_use_buttons[kind] = use
			_bag.add_child(line)
		_bag.add_child(_label("UPGRADES", 12))
		var upgrades: Array = info.get("upgrades", [])
		var owned := _label("\n".join(PackedStringArray(upgrades)) if not upgrades.is_empty() else "NONE YET", 9)
		owned.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bag.add_child(owned)
	else:
		var welcome := _label("PSI HAND\n\nSOUND SETTINGS\n\nChanges apply instantly.", 12)
		welcome.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bag.add_child(welcome)
	_resume.text = "RESUME"
	_restart.visible = not _title_context and restart_handler.is_valid()
	_title.visible = not _title_context
	_saved_games.visible = not _title_context
	_import_gesture.visible = _can_import_gesture() and _controls.visible
	for bus: StringName in _sliders:
		if AudioManager.has_method("get_bus_volume"):
			_on_volume_changed(bus, float(AudioManager.call("get_bus_volume", bus)))
		_sliders[bus].editable = AudioManager.has_method("set_bus_volume")

func _use_bag_item(kind: int) -> void:
	if not item_user.is_valid() or not bool(item_user.call(kind)):
		return
	_refresh()
	if _page != Page.INVENTORY:
		return
	_update_focus()
	var button: Button = _bag_use_buttons.get(kind)
	if is_instance_valid(button) and not button.disabled:
		button.grab_focus()
	else:
		_focus_inventory()

func _focusables(node: Node) -> Array[Control]:
	var controls: Array[Control] = []
	for child in node.get_children():
		if child is Control and child.is_visible_in_tree() and (child is Button or child is HSlider):
			if not (child is Button and child.disabled) and not (child is HSlider and not child.editable):
				controls.append(child)
		controls.append_array(_focusables(child))
	return controls

func _update_focus() -> void:
	var controls := _focusables(_confirm if _confirm.visible else _panel)
	for i in controls.size():
		var control := controls[i]
		control.focus_mode = Control.FOCUS_ALL
		var previous := controls[(i + controls.size() - 1) % controls.size()].get_path()
		var next := controls[(i + 1) % controls.size()].get_path()
		control.focus_previous = previous
		control.focus_next = next
		# Directions are resolved at input time, after containers have laid out.
		control.focus_neighbor_top = control.get_path()
		control.focus_neighbor_bottom = control.get_path()
		control.focus_neighbor_left = control.get_path()
		control.focus_neighbor_right = control.get_path()

func _navigate_focus(event: InputEvent) -> void:
	var direction := Vector2.ZERO
	if event.is_action_pressed("ui_up", true):
		direction = Vector2.UP
	elif event.is_action_pressed("ui_down", true):
		direction = Vector2.DOWN
	elif event.is_action_pressed("ui_left", true):
		direction = Vector2.LEFT
	elif event.is_action_pressed("ui_right", true):
		direction = Vector2.RIGHT
	else:
		return
	if _page == Page.MENU and direction.y != 0.0:
		var menu_controls: Array[Control] = [_resume, _inventory_button, _saved_games, _settings_button]
		if _game.visible:
			for secondary in _game.get_children():
				if secondary is Button and secondary.is_visible_in_tree() and not secondary.disabled:
					menu_controls.append(secondary)
		var menu_focus := get_viewport().gui_get_focus_owner()
		var menu_index := menu_controls.find(menu_focus)
		if menu_index >= 0 or (menu_focus == null and direction == Vector2.DOWN):
			get_viewport().set_input_as_handled()
			var start_index := 0 if menu_index < 0 else menu_index
			var step := 1 if direction.y > 0.0 else -1
			var target_index := posmod(start_index + step, menu_controls.size())
			menu_controls[target_index].grab_focus()
			return
	var controls := _focusables(_confirm if _confirm.visible else _panel)
	var current := get_viewport().gui_get_focus_owner()
	if current is HSlider and current in controls and direction.x != 0.0:
		return
	# Consume even at an edge so Godot's automatic search cannot leave the modal.
	get_viewport().set_input_as_handled()
	if controls.is_empty():
		return
	if current not in controls:
		controls[0].grab_focus()
		return
	var origin := current.get_global_rect()
	var best: Control
	var best_aligned := false
	var best_distance := INF
	for candidate in controls:
		if candidate == current or candidate.focus_mode == Control.FOCUS_NONE:
			continue
		var rect := candidate.get_global_rect()
		if not rect.has_area():
			continue
		var offset := rect.get_center() - origin.get_center()
		# Ignore center drift between differently sized controls in the same row/column.
		if offset.dot(direction) <= origin.size.dot(direction.abs()) * 0.5:
			continue
		var aligned := false
		if direction.x == 0.0:
			aligned = minf(origin.end.x, rect.end.x) > maxf(origin.position.x, rect.position.x)
		else:
			aligned = minf(origin.end.y, rect.end.y) > maxf(origin.position.y, rect.position.y)
		var distance := offset.length_squared()
		if best == null or (aligned and not best_aligned) or (aligned == best_aligned and distance < best_distance):
			best = candidate
			best_aligned = aligned
			best_distance = distance
	if best != null:
		best.grab_focus()

func _ask(message: String, action: Callable, close_before_action := true, keep_open := false, note := "CURRENT PROGRESS WILL BE LOST") -> void:
	_action_focus = get_viewport().gui_get_focus_owner()
	_pending = action
	_confirm_text.text = message
	_confirm_close_before_action = close_before_action
	_confirm_keep_open = keep_open
	_confirm_note.text = note
	_confirm_note.visible = not note.is_empty()
	for control in _focusables(_panel):
		control.focus_mode = Control.FOCUS_NONE
	_confirm.visible = true
	_update_focus()
	_cancel.grab_focus()

func _cancel_confirmation() -> void:
	_confirm.visible = false
	_pending = Callable()
	_update_focus()
	_restore_action_focus()

func _confirm_action() -> void:
	var action := _pending
	if not action.is_valid():
		return
	if action == _quit_game:
		AudioManager.flush_settings()
	if _confirm_close_before_action:
		hide_pause_menu()
		action.call()
		return
	_pending = Callable()
	var result: Variant = await action.call()
	_confirm.visible = false
	if result is bool and not bool(result):
		_update_focus()
		_restore_action_focus()
		return
	if _confirm_keep_open:
		_update_focus()
		_restore_action_focus()
		return
	hide_pause_menu()

func _restore_action_focus() -> void:
	if is_instance_valid(_action_focus) and _action_focus.is_visible_in_tree():
		if not (_action_focus is Button and _action_focus.disabled):
			_action_focus.grab_focus()
			return
	_resume.grab_focus()

func _open_saved_games() -> void:
	if _title_context or not is_paused or not SavedGames.open(false):
		return
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED

func _on_saved_games_closed() -> void:
	if not is_paused:
		return
	visible = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh()
	_update_focus()
	_saved_games.grab_focus()

func _restart_run() -> void:
	if restart_handler.is_valid():
		restart_handler.call()

func _return_title() -> void:
	LevelManager.load_new_level(TITLE_SCENE)

func _quit_game() -> void:
	get_tree().quit()

func _set_volume(value: float, bus: StringName) -> void:
	if AudioManager.has_method("set_bus_volume"):
		AudioManager.call("set_bus_volume", bus, value)
	_on_volume_changed(bus, value)

func _on_volume_changed(bus: StringName, value: float) -> void:
	if _sliders.has(bus):
		_sliders[bus].set_value_no_signal(value)
		_values[bus].text = "%d%%" % roundi(value * 100.0)

func _on_storage_error(operation: StringName, error: int) -> void:
	if operation == &"load":
		_feedback.text = "Could not load sound settings. Default volumes are in use."
	else:
		_feedback.text = "Could not save sound settings. Changes apply this session."
	_feedback.add_theme_color_override("font_color", Color("#ffb08c"))
	_feedback.tooltip_text = "%s: %s (%d)" % [String(operation), error_string(error), error]

func _choose_gesture_state() -> void:
	if _gesture_dialog.use_native_dialog and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_gesture_dialog.popup_centered()
		return
	_gesture_dialog.popup_centered_clamped(Vector2i(420, 215), 0.9)

func _restore_import_focus() -> void:
	if _confirm.visible:
		return
	_import_gesture.call_deferred("grab_focus")


func _can_import_gesture() -> bool:
	return _title_context and OS.has_feature("template") and OS.has_feature("windows")


func _import_gesture_state(source: String) -> void:
	if source.get_file() != "state.json" or source.get_base_dir().get_file() != "gesture":
		_feedback.text = "Choose gesture/state.json from the old game folder."
		return
	var source_file := FileAccess.open(source, FileAccess.READ)
	if source_file == null or source_file.get_length() > 8192:
		_feedback.text = "Could not read the selected gesture state."
		return
	var parser := JSON.new()
	var parse_error := parser.parse(source_file.get_as_text())
	source_file.close()
	if parse_error != OK or not parser.data is Dictionary:
		_feedback.text = "Gesture settings are invalid."
		return
	var value: Variant = parser.data.get("roi_index")
	if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)):
		_feedback.text = "Gesture settings are invalid."
		return
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(_gesture_config_path()))
	var presets: Variant = cfg.get("roi_presets") if cfg is Dictionary else null
	if not presets is Array or value < 0 or value >= presets.size():
		_feedback.text = "Gesture settings contain an unsupported camera region."
		return
	var target := ProjectSettings.globalize_path("user://gesture/state.json")
	var index := int(value)
	if FileAccess.file_exists(target):
		_ask("Replace current gesture settings?", _commit_gesture_import.bind(target, index), false, true, "CURRENT SETTINGS WILL BE REPLACED")
		_action_focus = _import_gesture
	else:
		await _commit_gesture_import(target, index)

func _gesture_config_path() -> String:
	var dir := OS.get_executable_path().get_base_dir().path_join("gesture") if OS.has_feature("template") else ProjectSettings.globalize_path("res://gesture")
	return dir.path_join("config.json")

func _commit_gesture_import(target: String, index: int) -> bool:
	var err: Error = await GestureInput.stop_managed_recognizer()
	if err != OK:
		_feedback.text = "Could not stop gesture recognition. Please retry."
		GestureInput.restart_managed_recognizer()
		return false
	var tmp := target + ".tmp"
	var dir_error := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		_feedback.text = "Could not create gesture data folder."
		GestureInput.restart_managed_recognizer()
		return false
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		_feedback.text = "Could not write gesture settings."
		GestureInput.restart_managed_recognizer()
		return false
	file.store_string(JSON.stringify({"roi_index": index}))
	file.flush()
	err = file.get_error()
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(tmp, target)
	if err != OK:
		DirAccess.remove_absolute(tmp)
		_feedback.text = "Could not replace gesture settings."
		GestureInput.restart_managed_recognizer()
		return false
	GestureInput.restart_managed_recognizer()
	_feedback.text = "Gesture settings imported."
	return true
