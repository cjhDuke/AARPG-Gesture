extends CanvasLayer

const SKIN = preload("res://ui/settings/settings_theme.gd")

signal confirmation_opened
signal confirmation_cancelled
signal confirmed(action: String)

var _controls: Control
var _upgrade_actions: Control
var _upgrade_skip: Button
var _modal: ColorRect
var _question: Label
var _accept: Button
var _cancel: Button
var _action: String
var _upgrade_open := false


func _ready() -> void:
	_controls = Control.new()
	_controls.name = "Controls"
	_controls.theme = SKIN.make_theme()
	_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_controls)
	_button(_controls, "SkipButton", "SKIP", Rect2(346, 244, 54, 21), 10).pressed.connect(_open.bind("skipped"))
	_button(_controls, "TitleButton", "TITLE", Rect2(406, 244, 58, 21), 10).pressed.connect(_open.bind("title"))
	_upgrade_actions = Control.new()
	_upgrade_actions.name = "UpgradeActions"
	_upgrade_actions.theme = SKIN.make_theme()
	_upgrade_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_upgrade_actions.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_upgrade_actions)
	_upgrade_skip = _button(_upgrade_actions, "UpgradeSkipButton", "SKIP", Rect2(406, 244, 58, 21), 10)
	_upgrade_skip.pressed.connect(_open.bind("skipped"))
	_upgrade_actions.hide()

	_modal = ColorRect.new()
	_modal.name = "Confirmation"
	_modal.color = UpgradeMenu.COL_DIM
	_modal.theme = SKIN.make_theme()
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_modal)
	var panel := Panel.new()
	panel.position = Vector2(120, 92)
	panel.size = Vector2(240, 86)
	_modal.add_child(panel)
	_question = Label.new()
	_question.name = "Question"
	_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_question.position = Vector2(0, 11)
	_question.size = Vector2(panel.size.x, 28)
	panel.add_child(_question)
	_cancel = _button(panel, "CancelButton", "CANCEL", Rect2(22, 48, 90, 25), 12, true)
	_accept = _button(panel, "ConfirmButton", "SKIP", Rect2(128, 48, 90, 25), 12, true)
	_cancel.pressed.connect(_close)
	_accept.pressed.connect(_confirm)
	_modal.hide()
	_modal.z_index = 10
	_controls.z_index = 1
	_controls.get_node("SkipButton").z_index = 2
	_controls.get_node("TitleButton").z_index = 2
	_upgrade_actions.z_index = 3
	_apply_slate_style()


func set_upgrade_open(is_open: bool) -> void:
	# The tutorial's persistent actions sit behind the upgrade selection.
	_upgrade_open = is_open
	_controls.visible = not is_open and not _modal.visible
	_upgrade_actions.visible = is_open and not _modal.visible


func _apply_slate_style() -> void:
	for button in [_controls.get_node("SkipButton"), _controls.get_node("TitleButton"), _upgrade_skip, _cancel, _accept]:
		button.theme = SKIN.make_theme()
		button.add_theme_font_size_override("font_size", 10 if button == _controls.get_node("SkipButton") or button == _controls.get_node("TitleButton") else 12)
		SKIN.add_focus_marker(button)
	var panel := _modal.get_child(0) as Panel
	panel.add_theme_stylebox_override("panel", SKIN.panel())
	_question.theme = SKIN.make_theme()
	_question.add_theme_color_override("font_color", SKIN.TEXT)
	_question.add_theme_font_override("font", SKIN.HEADING_FONT)
	_question.add_theme_font_size_override("font_size", 14)


func _input(event: InputEvent) -> void:
	if LevelManager.is_loading_level:
		return
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if _modal.visible:
			_close()
		else:
			request_skip()


func request_skip() -> void:
	_open("skipped")


func _open(action: String) -> void:
	if LevelManager.is_loading_level or _modal.visible:
		return
	_action = action
	_question.text = "SKIP TRAINING?" if action == "skipped" else "RETURN TO TITLE?"
	_accept.text = "SKIP" if action == "skipped" else "TITLE"
	_modal.show()
	_upgrade_actions.hide()
	_accept.grab_focus()
	confirmation_opened.emit()


func _close() -> void:
	_modal.hide()
	_controls.visible = not _upgrade_open
	_upgrade_actions.visible = _upgrade_open
	confirmation_cancelled.emit()


func _confirm() -> void:
	_modal.hide()
	_controls.hide()
	_upgrade_actions.hide()
	confirmed.emit(_action)


func _button(parent: Control, node_name: String, caption: String, rect: Rect2, font_size := 12, focusable := false) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = caption
	button.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	button.position = rect.position
	button.add_theme_font_size_override("font_size", font_size)
	parent.add_child(button)
	button.size = rect.size
	return button
