extends CanvasLayer

const SettingsTheme = preload("res://ui/settings/settings_theme.gd")

signal closed

var _root: Control
var _panel: Panel
var _content: VBoxContainer
var _status: Label
var _email: LineEdit
var _password: LineEdit
var _confirm: LineEdit
var _code: LineEdit
var _remember: CheckBox
var _mode_button: Button
var _reset_button: Button
var _submit: Button
var _send_code: Button
var _password_toggle: Button
var _mode := "LOGIN"
var _challenge_id := ""
var _challenge_email := ""
var _challenge_purpose := ""
var _countdown := 0
var _countdown_timer: Timer
var _sensitive_controls: Array[LineEdit] = []
var _pending_code_email := ""
var _pending_code_purpose := ""
var _username: LineEdit
var _profile_name: LineEdit
var _profile_email: Label
var _save_name: Button
var _form_rows: Array[Control] = []
var _close_button: Button
var _fade_tween: Tween
var _error_overlay: Control
var _error_message: Label
var _error_ok: Button
var _error_cancel: Button
var _error_return_focus: Control
var _error_confirm_callback: Callable
var _guest_button: Button
var _email_error: Label
var _password_error: Label
var _confirm_error: Label
var _code_error: Label
var _username_error: Label
var _profile_error: Label
var _field_errors: Dictionary = {}
var _field_labels: Dictionary = {}
var _title_label: Label
var _footer: VBoxContainer
var _footer_options: HBoxContainer
var _credentials_row: HBoxContainer
var _password_column: VBoxContainer
var _confirm_column: VBoxContainer
var _scroll: ScrollContainer
const PASSWORD_MIN_LENGTH := 8
const PASSWORD_MAX_LENGTH := 128
const FADE_IN_SECONDS := 0.28

func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	AuthManager.request_finished.connect(_on_request_finished)
	AuthManager.busy_changed.connect(_on_busy_changed)
	AuthManager.session_changed.connect(_on_session_changed)
	_countdown_timer = Timer.new()
	_countdown_timer.wait_time = 1.0
	_countdown_timer.timeout.connect(_tick_countdown)
	add_child(_countdown_timer)

func open() -> void:
	if visible:
		_refresh()
		return
	visible = true
	_mode = "LOGIN"
	_clear_sensitive()
	_clear_field_errors()
	if AuthManager.authenticated:
		_profile_name.text = AuthManager.username
	else:
		_status.text = AuthManager.last_error
	_refresh()
	_root.modulate.a = 0.0
	_fade_tween = _root.create_tween()
	_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(_root, "modulate:a", 1.0, FADE_IN_SECONDS)
	if AuthManager.authenticated:
		_profile_name.grab_focus()
	else:
		_email.grab_focus()

func close() -> void:
	if not visible:
		return
	if _fade_tween:
		_fade_tween.kill()
	_dismiss_error(false)
	_clear_sensitive()
	visible = false
	_root.modulate.a = 1.0
	closed.emit()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _error_overlay.visible:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			_dismiss_error()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_accept"):
			if _error_confirm_callback.is_valid():
				var focus := get_viewport().gui_get_focus_owner()
				if focus == _error_cancel:
					_dismiss_error()
				elif focus == _error_ok:
					_confirm_error_dialog()
				else:
					_error_cancel.grab_focus()
			else:
				_confirm_error_dialog()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()

func _unhandled_input(_event: InputEvent) -> void:
	if visible:
		get_viewport().set_input_as_handled()

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.03, 0.025, 0.035, 0.72)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(shade)
	_panel = Panel.new()
	_panel.name = "Panel"
	_panel.theme = SettingsTheme.make_theme()
	_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_panel.add_theme_stylebox_override("panel", SettingsTheme.panel())
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.position = Vector2(-175, -130)
	_panel.size = Vector2(350, 260)
	_root.add_child(_panel)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.position = Vector2(12, 10)
	_scroll.size = Vector2(326, 187)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_panel.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.name = "Content"
	_content.custom_minimum_size.x = 310
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 1)
	_scroll.add_child(_content)
	var header := HBoxContainer.new()
	_content.add_child(header)
	_title_label = _label("SIGN IN", 19, SettingsTheme.TEXT)
	_title_label.add_theme_font_override("font", SettingsTheme.HEADING_FONT)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	_close_button = _button("X", close)
	_close_button.custom_minimum_size = Vector2(28, 24)
	header.add_child(_close_button)
	_status = _label("", 10, SettingsTheme.MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 0
	_content.add_child(_status)
	_email = _field("EMAIL")
	_email.max_length = 254
	_email.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_email.text_changed.connect(_on_email_changed)
	_content.add_child(_email)
	_email_error = _error_label()
	_content.add_child(_email_error)
	_credentials_row = HBoxContainer.new()
	_credentials_row.add_theme_constant_override("separation", 6)
	_content.add_child(_credentials_row)
	_password_column = VBoxContainer.new()
	_password_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_password_column.add_theme_constant_override("separation", 1)
	_credentials_row.add_child(_password_column)
	_confirm_column = VBoxContainer.new()
	_confirm_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm_column.add_theme_constant_override("separation", 1)
	_credentials_row.add_child(_confirm_column)
	_password = _field("PASSWORD", _password_column)
	_password.max_length = 128
	_password.secret = true
	_password.tooltip_text = "Use 8-128 characters. Uppercase, lowercase and numbers are allowed."
	_password.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sensitive_controls.append(_password)
	var password_row := HBoxContainer.new()
	password_row.add_child(_password)
	_password_toggle = _button("SHOW", _toggle_password)
	_password_toggle.custom_minimum_size = Vector2(48, 22)
	password_row.add_child(_password_toggle)
	_password_column.add_child(password_row)
	_password_error = _error_label()
	_password_column.add_child(_password_error)
	_confirm = _field("CONFIRM PASSWORD", _confirm_column)
	_confirm.max_length = 128
	_confirm.secret = true
	_confirm.tooltip_text = "Use 8-128 characters. Uppercase, lowercase and numbers are allowed."
	_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sensitive_controls.append(_confirm)
	_confirm_column.add_child(_confirm)
	_confirm_error = _error_label()
	_confirm_column.add_child(_confirm_error)
	_username = _field("DISPLAY NAME")
	_username.max_length = 24
	_sensitive_controls.append(_username)
	_content.add_child(_username)
	_username_error = _error_label()
	_content.add_child(_username_error)
	_code = _field("VERIFICATION CODE")
	_code.max_length = 6
	_sensitive_controls.append(_code)
	var code_row := HBoxContainer.new()
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(_code)
	_send_code = _button("SEND CODE", _request_code)
	_send_code.custom_minimum_size.x = 86
	code_row.add_child(_send_code)
	_content.add_child(code_row)
	_code_error = _error_label()
	_content.add_child(_code_error)
	_remember = CheckBox.new()
	_remember.text = "Remember me on this device"
	_remember.button_pressed = false
	_submit = _button("LOGIN", _submit_form)
	_submit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_button = _button("CREATE ACCOUNT", _cycle_mode)
	var secondary := HBoxContainer.new()
	_content.add_child(secondary)
	_mode_button.text = "CREATE ACCOUNT"
	_reset_button = _button("FORGOT PASSWORD", _open_reset)
	_reset_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	secondary.add_child(_reset_button)
	_guest_button = _button("CONTINUE AS GUEST", close)
	_footer = VBoxContainer.new()
	_footer.position = Vector2(12, 198)
	_footer.size = Vector2(326, 55)
	_footer.add_theme_constant_override("separation", 6)
	_panel.add_child(_footer)
	_footer_options = HBoxContainer.new()
	_footer_options.add_theme_constant_override("separation", 4)
	_footer.add_child(_footer_options)
	_remember.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_options.add_child(_remember)
	_mode_button.custom_minimum_size = Vector2(124, 20)
	_footer_options.add_child(_mode_button)
	var footer_actions := HBoxContainer.new()
	footer_actions.add_theme_constant_override("separation", 6)
	_footer.add_child(footer_actions)
	_submit.custom_minimum_size = Vector2(190, 27)
	_guest_button.custom_minimum_size = Vector2(130, 27)
	_submit.theme_type_variation = &"PrimaryAction"
	footer_actions.add_child(_submit)
	footer_actions.add_child(_guest_button)
	var logout := _button("LOG OUT", _logout)
	logout.name = "Logout"
	_content.add_child(logout)
	_profile_name = _field("DISPLAY NAME")
	_profile_name.max_length = 24
	_profile_email = _label("", 10, SettingsTheme.MUTED)
	_save_name = _button("SAVE NAME", _save_username)
	_profile_error = _error_label()
	_content.add_child(_profile_name)
	_content.add_child(_profile_email)
	_content.add_child(_profile_error)
	_content.add_child(_save_name)
	_content.move_child(_field_labels[_profile_name], 2)
	_content.move_child(_profile_name, 3)
	_content.move_child(_profile_email, 4)
	_content.move_child(_profile_error, 5)
	_content.move_child(_save_name, 6)
	for node in _content.get_children():
		if node is Control:
			node.theme = SettingsTheme.make_theme()
	for button in [_close_button, _password_toggle, _send_code, _submit, _mode_button, _reset_button, _guest_button, logout, _save_name]:
		SettingsTheme.add_focus_marker(button)
	_field_errors = {_email: _email_error, _password: _password_error, _confirm: _confirm_error, _code: _code_error, _username: _username_error, _profile_name: _profile_error}
	_build_error_dialog()
	_refresh()

func _field(label_text: String, parent: Control = null) -> LineEdit:
	var label := _label(label_text, 10, SettingsTheme.TEXT)
	label.add_theme_font_override("font", SettingsTheme.HEADING_FONT)
	var field_parent := _content if parent == null else parent
	field_parent.add_child(label)
	var field := _line("")
	_field_labels[field] = label
	return field

func _error_label() -> Label:
	var label := _label("", 9, SettingsTheme.DANGER)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.visible = false
	return label

func _build_error_dialog() -> void:
	_error_overlay = Control.new()
	_error_overlay.name = "ErrorDialog"
	_error_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_error_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_error_overlay)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.03, 0.025, 0.035, 0.78)
	_error_overlay.add_child(shade)
	var card := PanelContainer.new()
	card.theme = SettingsTheme.make_theme()
	card.add_theme_stylebox_override("panel", SettingsTheme.panel())
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.position = Vector2(-164, -72)
	card.size = Vector2(328, 144)
	_error_overlay.add_child(card)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	card.add_child(margin)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)
	var heading := _label("LOG OUT?", 17, SettingsTheme.TEXT)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(heading)
	_error_message = _label("", 12, SettingsTheme.TEXT)
	_error_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_message.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_error_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	content.add_child(_error_message)
	var dialog_actions := HBoxContainer.new()
	dialog_actions.add_theme_constant_override("separation", 8)
	content.add_child(dialog_actions)
	_error_ok = _button("OK", _confirm_error_dialog)
	_error_ok.name = "Confirm"
	_error_ok.custom_minimum_size.y = 26
	_error_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dialog_actions.add_child(_error_ok)
	_error_cancel = _button("CANCEL", _dismiss_error)
	_error_cancel.name = "Cancel"
	_error_cancel.custom_minimum_size.y = 26
	_error_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dialog_actions.add_child(_error_cancel)
	_error_overlay.visible = false
	_error_cancel.visible = false
	SettingsTheme.add_focus_marker(_error_ok)
	SettingsTheme.add_focus_marker(_error_cancel)

func _show_error(message: String, field: Control = null) -> void:
	_status.text = ""
	_status.visible = false
	_clear_field_errors()
	if is_instance_valid(field) and _field_errors.has(field):
		var error_label: Label = _field_errors[field]
		error_label.text = message
		error_label.visible = true
		field.grab_focus()
		await get_tree().process_frame
		if is_instance_valid(field):
			$Root/Panel/Scroll.ensure_control_visible(field)
	else:
		_status.text = message

func _clear_field_errors() -> void:
	for field in _field_errors:
		var label: Label = _field_errors[field]
		label.text = ""
		label.visible = false

func _dismiss_error(restore_focus: bool = true) -> void:
	_error_overlay.visible = false
	_panel.process_mode = Node.PROCESS_MODE_INHERIT
	if restore_focus and is_instance_valid(_error_return_focus) and _error_return_focus.is_visible_in_tree():
		_error_return_focus.grab_focus()
	_error_return_focus = null
	_error_confirm_callback = Callable()
	_error_cancel.visible = false
	_error_ok.text = "OK"
	_configure_error_dialog_focus(false)

func _confirm_error_dialog() -> void:
	var callback := _error_confirm_callback
	var return_focus := _error_return_focus
	_dismiss_error(false)
	if callback.is_valid():
		callback.call()
	elif is_instance_valid(return_focus) and return_focus.is_visible_in_tree():
		return_focus.grab_focus()

func _show_confirmation(message: String, confirm_label: String, callback: Callable) -> void:
	_error_message.text = message
	_error_return_focus = get_viewport().gui_get_focus_owner()
	_error_confirm_callback = callback
	_error_ok.text = confirm_label
	_error_cancel.visible = true
	_configure_error_dialog_focus(true)
	_panel.process_mode = Node.PROCESS_MODE_DISABLED
	_error_overlay.visible = true
	_error_cancel.grab_focus()

func _configure_error_dialog_focus(with_cancel: bool) -> void:
	var ok_target := NodePath("../Cancel") if with_cancel else NodePath(".")
	var cancel_target := NodePath("../Confirm") if with_cancel else NodePath(".")
	_error_ok.focus_next = ok_target
	_error_ok.focus_previous = ok_target
	_error_cancel.focus_next = cancel_target
	_error_cancel.focus_previous = cancel_target
	for direction in ["top", "bottom", "left", "right"]:
		_error_ok.set("focus_neighbor_" + direction, ok_target)
		_error_cancel.set("focus_neighbor_" + direction, cancel_target)

func _label(value: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _line(placeholder: String) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.custom_minimum_size.y = 22
	field.add_theme_font_size_override("font_size", 12)
	return field

func _button(value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 22
	button.pressed.connect(action)
	return button

func _refresh() -> void:
	var logged := AuthManager.authenticated
	var body_height := 133.0 if logged else (187.0 if _mode == "REGISTER" else 150.0)
	var frame_height := body_height + (24.0 if logged else 73.0)
	_panel.offset_top = -frame_height * 0.5
	_panel.offset_bottom = frame_height * 0.5
	_scroll.size.y = body_height
	_footer.position.y = _scroll.position.y + body_height + 1.0
	_status.visible = not _status.text.is_empty()
	for c in [_email, _password, _confirm, _code, _remember, _submit, _mode_button, _send_code, _password_toggle, _reset_button, _username]:
		c.visible = not logged
		if c is Control and c in [_email, _password, _confirm, _code, _username]:
			var label: Label = _field_labels.get(c)
			if label != null:
				label.visible = not logged
	$Root/Panel/Scroll/Content/Logout.visible = logged
	_profile_name.visible = logged
	_field_labels[_profile_name].visible = logged
	_profile_email.visible = logged
	_save_name.visible = logged
	_footer.visible = not logged
	if logged:
		_profile_email.text = AuthManager.mask_email()
		_profile_name.editable = not AuthManager.busy
		_save_name.disabled = AuthManager.busy
		return
	_email.editable = not AuthManager.busy
	_password.editable = not AuthManager.busy
	_confirm.editable = not AuthManager.busy
	_username.editable = not AuthManager.busy
	_code.editable = not AuthManager.busy
	_remember.disabled = AuthManager.busy
	_mode_button.disabled = AuthManager.busy
	_reset_button.disabled = AuthManager.busy
	_submit.disabled = AuthManager.busy
	_send_code.disabled = AuthManager.busy or _countdown > 0 or _email.text.strip_edges().is_empty()
	_password_toggle.disabled = AuthManager.busy
	_set_field_visible(_confirm, _mode in ["REGISTER", "RESET"])
	_set_field_visible(_username, _mode == "REGISTER")
	_set_field_visible(_code, _mode in ["REGISTER", "RESET"])
	_send_code.visible = _mode in ["REGISTER", "RESET"]
	_remember.visible = _mode in ["LOGIN", "REGISTER"]
	_reset_button.visible = _mode == "LOGIN"
	_submit.text = _mode
	_title_label.text = "SIGN IN" if _mode == "LOGIN" else ("CREATE ACCOUNT" if _mode == "REGISTER" else "RESET PASSWORD")
	_password_column.visible = not logged
	_confirm_column.visible = not logged and _mode in ["REGISTER", "RESET"]
	_mode_button.text = "CREATE ACCOUNT" if _mode == "LOGIN" else "BACK TO LOGIN"
	if _countdown > 0:
		_send_code.text = "WAIT %ds" % _countdown
	else:
		_send_code.text = "SEND CODE"

func _set_field_visible(field: LineEdit, shown: bool) -> void:
	field.visible = shown
	var label: Label = _field_labels.get(field)
	if label != null:
		label.visible = shown
	var error_label: Label = _field_errors.get(field)
	if error_label != null and not error_label.text.is_empty():
		error_label.visible = shown

func _cycle_mode() -> void:
	if _mode == "LOGIN":
		_mode = "REGISTER"
	else:
		_mode = "LOGIN"
	if _mode != _challenge_purpose.to_upper():
		_clear_challenge()
		_pending_code_email = ""
		_pending_code_purpose = ""
	_clear_sensitive()
	_clear_field_errors()
	_status.text = ""
	_refresh()

func _open_reset() -> void:
	if AuthManager.busy:
		return
	_mode = "RESET"
	if _challenge_purpose != "reset":
		_clear_challenge()
		_pending_code_email = ""
		_pending_code_purpose = ""
	_clear_sensitive()
	_clear_field_errors()
	_status.text = ""
	_refresh()

func _request_code() -> void:
	if AuthManager.busy or _error_overlay.visible:
		return
	var addr := _email.text.strip_edges().to_lower()
	var purpose := "register" if _mode == "REGISTER" else "reset"
	if not _valid_email(addr):
		_show_error("Enter a valid email address before requesting a code.", _email)
		return
	if _challenge_email != addr or _challenge_purpose != purpose:
		_clear_challenge()
	_pending_code_email = addr
	_pending_code_purpose = purpose
	_status.text = "Sending verification code…"
	_status.visible = true
	AuthManager.send_code(addr, purpose)

func _submit_form() -> void:
	if AuthManager.busy or _error_overlay.visible:
		return
	var addr := _email.text.strip_edges().to_lower()
	if not _valid_email(addr):
		_show_error("Enter a valid email address.", _email)
		return
	if _mode != "LOGIN" and (_password.text.length() < PASSWORD_MIN_LENGTH or _password.text.length() > PASSWORD_MAX_LENGTH):
		_show_error("Use 8-128 characters for your password. Uppercase, lowercase and numbers are allowed.", _password)
		return
	if _mode == "LOGIN":
		if _password.text.is_empty():
			_show_error("Enter your password.", _password)
			return
		_status.text = "Working…"
		_status.visible = true
		AuthManager.login(addr, _password.text, _remember.button_pressed)
	elif _mode == "REGISTER":
		if not _valid_username(_username.text):
			_show_error("Display name must be 2-24 letters, numbers, spaces, _ or -.", _username)
			return
		if _password.text != _confirm.text:
			_show_error("Passwords do not match. Re-enter the confirmation password.", _confirm)
			return
		if not _valid_challenge(addr, "register"):
			_show_error("Request a registration code for this email, then enter its 6 digits.", _code)
			return
		_status.text = "Working…"
		_status.visible = true
		AuthManager.register_account(addr, _password.text, _challenge_id, _code.text.strip_edges(), _remember.button_pressed, _username.text.strip_edges())
	else:
		if _password.text != _confirm.text:
			_show_error("Passwords do not match. Re-enter the confirmation password.", _confirm)
			return
		if not _valid_challenge(addr, "reset"):
			_show_error("Request a password reset code for this email, then enter its 6 digits.", _code)
			return
		_status.text = "Working…"
		_status.visible = true
		AuthManager.reset_password(addr, _password.text, _challenge_id, _code.text.strip_edges())

func _valid_challenge(addr: String, purpose: String) -> bool:
	var digits := _code.text.strip_edges()
	return not _challenge_id.is_empty() and _challenge_email == addr and _challenge_purpose == purpose and digits.length() == 6 and digits.is_valid_int() and not digits.begins_with("-") and not digits.begins_with("+")

func _on_request_finished(operation: String, ok: bool, message: String, data: Dictionary) -> void:
	if not visible:
		return
	if operation == "email_codes":
		if ok:
			var current_purpose := ""
			if _mode == "REGISTER":
				current_purpose = "register"
			elif _mode == "RESET":
				current_purpose = "reset"
			if _pending_code_email != _email.text.strip_edges().to_lower() or _pending_code_purpose != current_purpose:
				return
			_challenge_id = str(data.get("challenge_id", ""))
			_challenge_email = _pending_code_email
			_challenge_purpose = _pending_code_purpose
			_countdown = int(data.get("retry_after", 60))
			if _countdown > 0:
				_countdown_timer.start()
			else:
				_countdown_timer.stop()
			_status.text = message if not message.is_empty() else "Code sent. Check your email."
		else:
			_status.text = message if not message.is_empty() else AuthManager.last_error
			if int(data.get("retry_after", 0)) > 0:
				_countdown = int(data["retry_after"])
				_countdown_timer.start()
	elif operation == "update_profile":
		_status.text = message if not message.is_empty() else ("Name saved." if ok else (AuthManager.last_error if not AuthManager.last_error.is_empty() else "Could not save display name. Please try again."))
		if ok:
			_profile_name.text = AuthManager.username
	elif operation in ["register", "login", "password_reset", "logout", "restore"]:
		_status.text = message if not message.is_empty() else ("Success." if ok else AuthManager.last_error)
		if ok and operation in ["login", "register"]:
			_clear_sensitive()
		if ok and operation == "password_reset":
			_clear_sensitive()
			_clear_challenge()
			_mode = "LOGIN"
	_refresh()
	if not ok and operation in ["email_codes", "update_profile", "register", "login", "password_reset", "logout"]:
		var message_text := _status.text if not _status.text.is_empty() else "Request failed. Please try again."
		var error_data: Variant = data.get("error", {})
		var error_code := str(error_data.get("code", "")) if error_data is Dictionary else ""
		if error_code in ["invalid_email", "invalid_code", "invalid_code_input", "invalid_username"]:
			_show_error(message_text, _error_field(operation, data))
		else:
			_status.text = message_text
			_scroll.scroll_vertical = 0

func _error_field(operation: String, data: Dictionary) -> Control:
	var error_data: Variant = data.get("error", {})
	var code := str(error_data.get("code", "")) if error_data is Dictionary else ""
	if code == "invalid_email" or operation == "email_codes":
		return _email
	if code in ["invalid_code", "invalid_code_input"]:
		return _code
	if code == "invalid_username" or operation == "update_profile":
		return _profile_name if AuthManager.authenticated else _username
	return _password

func _on_busy_changed(_busy: bool) -> void:
	if visible:
		_refresh()

func _on_session_changed() -> void:
	if visible:
		if AuthManager.authenticated:
			_profile_name.text = AuthManager.username
		_refresh()

func _on_email_changed(value: String) -> void:
	_clear_one_field_error(_email)
	if value.strip_edges().to_lower() != _challenge_email:
		_clear_challenge()
		_pending_code_email = ""
		_pending_code_purpose = ""
	_refresh()

func _clear_one_field_error(field: LineEdit) -> void:
	if not _field_errors.has(field):
		return
	var label: Label = _field_errors[field]
	label.text = ""
	label.visible = false

func _clear_challenge() -> void:
	_challenge_id = ""
	_challenge_email = ""
	_challenge_purpose = ""
	_pending_code_email = ""
	_pending_code_purpose = ""
	_countdown = 0
	if is_instance_valid(_countdown_timer):
		_countdown_timer.stop()

func _tick_countdown() -> void:
	_countdown = maxi(0, _countdown - 1)
	_refresh()
	if _countdown == 0:
		_countdown_timer.stop()

func _toggle_password() -> void:
	var show := _password.secret
	_password.secret = not show
	_confirm.secret = not show
	_password_toggle.text = "HIDE" if show else "SHOW"

func _valid_username(value: String) -> bool:
	var name := value.strip_edges()
	if name.length() < 2 or name.length() > 24:
		return false
	var regex := RegEx.new()
	regex.compile("^[\\p{L}\\p{N}_ -]+$")
	return regex.search(name) != null

func _valid_email(value: String) -> bool:
	var regex := RegEx.new()
	regex.compile("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
	return regex.search(value) != null

func _save_username() -> void:
	if AuthManager.busy:
		return
	if not _valid_username(_profile_name.text):
		_show_error("Display name must be 2-24 letters, numbers, spaces, _ or -.", _profile_name)
		return
	_status.text = "Saving display name…"
	_status.visible = true
	AuthManager.update_username(_profile_name.text.strip_edges())

func _logout() -> void:
	if not AuthManager.busy:
		var cloud: Node = get_node_or_null("/root/CloudSaveManager")
		if cloud != null and bool(cloud.call("is_account_context")) and int(cloud.call("pending_count")) > 0:
			_show_confirmation("Queued save changes will stay on this device and stop syncing while you are signed out. Log out now?", "LOG OUT", func() -> void: AuthManager.logout())
		else:
			AuthManager.logout()

func _clear_sensitive() -> void:
	for field in _sensitive_controls:
		field.clear()
	_password.secret = true
	_confirm.secret = true
	_password_toggle.text = "SHOW"
