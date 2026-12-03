extends Node
## Run with isolated APPDATA under .stage1_checks and --no-gesture-autostart.

const MANUAL := "11111111111111111111111111111111"
const LEGACY_AUTO := "22222222222222222222222222222222"
const CURRENT_AUTO := "33333333333333333333333333333333"
const PROFILE_AUTO := "44444444444444444444444444444444"
const PROFILE := "6b58c659-200a-4b3b-aec2-ff10465a3db9"

var _checks := 0
var _failures := 0
var _preview_dir := OS.get_environment("AARPG_UI_PREVIEW_DIR")


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("TITLE FLOW: " + message)


func _until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await get_tree().process_frame
	return false


func _key(code: Key, target: Viewport = null) -> void:
	var viewport := target if target != null else get_viewport()
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	viewport.push_input(event, true)
	event = event.duplicate() as InputEventKey
	event.pressed = false
	viewport.push_input(event, true)


func _capture(name: String) -> void:
	if _preview_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	_check(get_viewport().get_texture().get_image().save_png(_preview_dir.path_join(name + ".png")) == OK, "Capture " + name)


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


func _finish() -> void:
	print("TITLE FLOW: %d/%d passed" % [_checks - _failures, _checks])
	get_tree().quit(int(_failures > 0))


func _seed(id: String, saved_unix: int, automatic: bool, version: int, boss := false) -> void:
	var checkpoint := {
		"stage": 2 if boss else 0, "stage_name": "WIZARD HALL" if boss else "DUNGEON",
		"kind": "boss" if boss else "waves", "wave": 1 if boss else 2,
		"hp": 5, "psi": 0.5, "upgrades": {}, "kills": 12,
		"loot": {"bag_apples": 1, "picked": [1, 0, 0], "kills_since_apple": 0, "eat_timer": 0.0},
	}
	if version > 1:
		checkpoint["campaign_version"] = version
	var now := Time.get_datetime_string_from_unix_time(saved_unix)
	var record := {
		"version": 2, "id": id, "name": "UI fixture", "created_at": now, "saved_at": now,
		"saved_unix": saved_unix, "checkpoint": checkpoint, "save_kind": "auto" if automatic else "manual",
	}
	_check(SaveManager.apply_cloud_record(id, JSON.stringify(record), ""), "Seed " + id.left(4))


func _frames() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	if not OS.get_environment("APPDATA").replace("\\", "/").contains("/.stage1_checks/"):
		push_error("Use isolated APPDATA under .stage1_checks")
		get_tree().quit(2)
		return
	AudioServer.set_bus_mute(0, true)
	CloudSaveManager.set_process(false)
	GameUpdate._session_dir = ProjectSettings.globalize_path("user://")
	GameUpdate.set_process(false)
	get_tree().current_scene = null
	get_tree().change_scene_to_file("res://ui/title/title_scene.tscn")
	if not await _until(func() -> bool: return get_tree().current_scene != null):
		_check(false, "Title instantiated")
		_finish()
		return
	var title = get_tree().current_scene
	var logo: TitleLogo = title.logo
	var natural_intro := OS.get_cmdline_user_args().has("--natural-title-intro")
	var landings: Array[int] = []
	if natural_intro:
		logo.letter_landed.connect(func(index: int) -> void: landings.append(index))
	else:
		_key(KEY_ENTER)
	if not await _until(func() -> bool: return title._menu_ready):
		_check(false, "Title ready")
		_finish()
		return
	_check_wordmark(logo)
	if natural_intro:
		_check(landings == [0, 1, 2, 3, 4, 5, 6], "Natural intro lands the seven bitmap letters in order")
	var account = title._account_panel
	_check(not account.visible and _focus() == title.button_start, "Fresh guest starts on New Run without an account modal")
	await _capture("01-title-guest")
	if OS.get_cmdline_user_args().has("--fresh-guest"):
		_key(KEY_ENTER)
		_check(await _until(func() -> bool:
			var scene := get_tree().current_scene
			return is_instance_valid(scene) and scene.scene_file_path.contains("tutorial") and not LevelManager.is_loading_level
		), "Fresh guest enters the tutorial through New Run")
		_finish()
		return
	await _exercise_account(title, account)
	await _exercise_file_picker(title)
	await _exercise_update(title)
	await _exercise_restored_session(title)
	await _exercise_continue(title)
	_finish()


func _check_wordmark(logo: TitleLogo) -> void:
	var letters := logo._letters
	_check(logo.text == "PSIHAND" and letters.size() == 7, "Title spells PSIHAND as seven bitmap glyphs")
	if letters.size() != 7:
		return
	var first := letters.front() as Control
	var last := letters.back() as Control
	var left := first.get_global_rect().position.x
	var right := last.get_global_rect().end.x + logo.shadow_offset.x
	_check(absf((left + right) * 0.5 - logo.get_global_rect().get_center().x) <= 1.0, "Wordmark including shadow is centered")
	_check(letters.all(func(letter: Control) -> bool:
		return letter is TitleLogo.Glyph and letter.visible and letter.position.y == logo.rest_y
	), "All bitmap letters settle on the same baseline")
	for index in range(1, letters.size()):
		_check(letters[index - 1].get_global_rect().end.x + logo.outline_size * 2 < letters[index].get_global_rect().position.x,
			"Adjacent glyph outlines have a visible gap")


func _exercise_account(title, account) -> void:
	title._account_button.grab_focus()
	_key(KEY_ENTER)
	_check(await _until(func() -> bool: return account.visible and _focus() == account._email), "Account opens on Email")
	await get_tree().create_timer(0.3, true).timeout
	var email_font: Font = account._email.get_theme_font("font")
	_check(email_font.has_char(64) and email_font.has_char(46) and email_font.has_char(95), "Email font includes @, period, underscore")
	_key(KEY_TAB)
	_check(_focus() == account._password, "Tab advances from Email to Password")
	var address := "knight_archivist+demo@an-overlong-kingdom-domain.example"
	account._email.insert_text_at_caret(address)
	_check(account._email.text == address and account._email.shortcut_keys_enabled, "Email accepts the complete long address and enables text shortcuts")
	var sample_password := "DaggerTest1"
	account._password.text = sample_password
	account._password_toggle.pressed.emit()
	_check(not account._password.secret, "Show reveals the password")
	account._password_toggle.pressed.emit()
	_check(account._password.secret, "Hide restores password masking")
	account._email.grab_focus()
	await _capture("03-sign-in")
	account._email.text = "knight_archivist"
	account._submit.pressed.emit()
	_check(account._email_error.is_visible_in_tree() and _focus() == account._email, "Invalid email is an inline field error and restores focus")
	await _capture("06-email-error")
	account._email.text = address
	account._email.text_changed.emit(address)
	account._on_request_finished("login", false, "Could not connect. Please try again.", {})
	_check(account._status.text.contains("try again") and not account._error_overlay.visible
		and account._email.text == address and account._password.text == sample_password and not account._submit.disabled,
		"Offline error keeps fields and the retry action")
	await _capture("07-network-error")
	account._mode_button.pressed.emit()
	await _frames()
	_check(account._username.is_visible_in_tree() and account._code.is_visible_in_tree()
		and account._password.text.is_empty(), "Register exposes name and code and clears the old password")
	account._username.text = "杜克_像素骑士"
	account._code.text = "123456"
	_check(account._username.text == "杜克_像素骑士" and account._code.text.length() == 6, "Name supports mixed Unicode and code displays all six digits")
	var name_font: Font = account._username.get_theme_font("font")
	var fallbacks := name_font.get_fallbacks()
	_check(fallbacks.size() > 0 and fallbacks[0].has_char("杜".unicode_at(0))
		and fallbacks[0].has_char("克".unicode_at(0)), "Name uses the bundled pixel font for Chinese characters")
	var remember: CheckBox = account._remember
	var check_icon := remember.get_theme_icon("checked")
	_check(check_icon is ImageTexture and check_icon.get_size() == Vector2(14, 14)
		and remember.get_theme_icon("unchecked") != check_icon
		and remember.get_theme_icon("checked_disabled") != check_icon,
		"Checkbox uses distinct native-pixel icons for checked, unchecked and disabled")
	remember.grab_focus()
	_key(KEY_SPACE)
	_check(remember.button_pressed, "Space still toggles Remember me through normal CheckBox input")
	_check(account._scroll.get_global_rect().encloses(account._send_code.get_global_rect()),
		"Registration shows the complete verification row without scrolling in its normal state")
	await _capture("04-register")
	account._mode_button.pressed.emit()
	account._reset_button.pressed.emit()
	await _frames()
	_check(account._code.is_visible_in_tree() and not account._username.is_visible_in_tree(), "Password reset keeps code and omits name")
	await _capture("05-reset-password")
	_key(KEY_ESCAPE)
	await _frames()
	_check(not account.visible and _focus() == title._account_button and get_tree().paused, "Esc closes account and restores its entry")
	title._account_button.pressed.emit()
	await _frames()
	account._guest_button.pressed.emit()
	await _frames()
	_check(not account.visible and _focus() == title._account_button, "Guest link returns focus to the account entry")


func _exercise_file_picker(title) -> void:
	title.button_settings.grab_focus()
	_key(KEY_ENTER)
	await _frames()
	var dialog: FileDialog = PauseMenu._gesture_dialog
	var import_button: Button = PauseMenu._import_gesture
	_check(PauseMenu.is_paused and dialog.use_native_dialog == OS.has_feature("windows"), "Windows selects the native picker")
	dialog.use_native_dialog = false
	import_button.show()
	import_button.grab_focus()
	import_button.pressed.emit()
	await _frames()
	var frame := Rect2i(dialog.position, dialog.size)
	var viewport_size := Vector2i(get_viewport().get_visible_rect().size)
	_check(dialog.visible and Rect2i(Vector2i.ZERO, viewport_size).encloses(frame),
		"Embedded picker retains its bounds inside the logical viewport (%s in %s)" % [frame, viewport_size])
	await _capture("08-file-picker-fallback")
	dialog.hide()
	dialog.canceled.emit()
	await _frames()
	_check(_focus() == import_button, "Canceling the picker returns to Import Gesture Settings")
	dialog.file_selected.emit("user://fixture/not-a-state.json")
	await _frames()
	_check(PauseMenu._feedback.text.contains("gesture/state.json") and _focus() == import_button,
		"Invalid file reports the expected file name and restores Import focus")
	var fixture_dir := "user://fixture/gesture"
	var target_dir := "user://gesture"
	DirAccess.make_dir_recursive_absolute(fixture_dir)
	DirAccess.make_dir_recursive_absolute(target_dir)
	var fixture_path := fixture_dir.path_join("state.json")
	var target_path := target_dir.path_join("state.json")
	if _write_text(fixture_path, '{"roi_index":1}') and _write_text(target_path, '{"roi_index":0}'):
		dialog.file_selected.emit(ProjectSettings.globalize_path(fixture_path))
		await _frames()
		_check(PauseMenu._confirm.visible and _focus() == PauseMenu._cancel, "Replacing existing gesture state opens confirmation on Cancel")
		_key(KEY_ESCAPE)
		await _frames()
		_check(not PauseMenu._confirm.visible and _focus() == import_button
			and FileAccess.get_file_as_string(target_path).contains('"roi_index":0'), "Cancel keeps the existing state and returns to Import")
		dialog.file_selected.emit(ProjectSettings.globalize_path(fixture_path))
		PauseMenu._accept.pressed.emit()
		await _frames()
		var imported: Variant = JSON.parse_string(FileAccess.get_file_as_string(target_path))
		_check(imported is Dictionary and imported.get("roi_index") == 1 and _focus() == import_button, "Valid gesture state applies and restores Import focus")
	else:
		_check(false, "Create gesture fixtures in isolated user data")
	dialog.use_native_dialog = OS.has_feature("windows")
	_key(KEY_ESCAPE)
	await _frames()
	_check(not PauseMenu.is_paused and _focus() == title.button_settings, "File picker closes back through Settings")


func _write_text(path: String, content: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(content)
	file.close()
	return true


func _exercise_update(title) -> void:
	title.button_settings.grab_focus()
	GameUpdate._status = {"state": "available", "target_version": "9.9.9", "notes": "UI fixture"}
	GameUpdate.state_changed.emit(GameUpdate.get_status())
	await _frames()
	_check(title._update_open and title._update_dialog.visible and title.button_settings.disabled,
		"An available update opens its own modal and locks the title menu")
	await _capture("09-update")
	title._update_dialog._later.pressed.emit()
	await _frames()
	_check(not title._update_dialog.visible and GameUpdate.is_deferred() and _focus() == title.button_settings,
		"Later resumes the title and restores the triggering focus")


func _exercise_restored_session(title) -> void:
	AuthManager.set_process(false)
	AuthManager.user_id = PROFILE
	AuthManager.username = "像素骑士"
	AuthManager.email = "archer@example.invalid"
	AuthManager.authenticated = true
	AuthManager.session_changed.emit()
	await _frames()
	_check(not title._account_panel.visible and title._account_button.text == "像素骑士" and SaveManager.profile_id == PROFILE,
		"Restored session updates the title and save profile without opening a modal")
	await _capture("11-title-account")
	AuthManager.authenticated = false
	AuthManager.user_id = ""
	AuthManager.email = ""
	AuthManager.username = ""
	AuthManager.session_changed.emit()
	await _frames()
	_check(not title._account_panel.visible and title._account_button.text == "GUEST" and SaveManager.profile_id.is_empty(),
		"Returning to guest keeps the title menu in place")


func _exercise_continue(title) -> void:
	var now := int(Time.get_unix_time_from_system())
	_seed(MANUAL, now, false, 2)
	CloudSaveManager.changed.emit()
	await _frames()
	_check(not title.button_continue.visible, "A manual save alone does not offer Continue")
	_seed(LEGACY_AUTO, now - 10, true, 1, true)
	CloudSaveManager.changed.emit()
	await _frames()
	_check(title.button_continue.visible and title.button_continue.text.to_lower().contains("boss"), "A valid legacy automatic checkpoint shows its Boss")
	_check(title._current_campaign_autosave().is_empty(), "A legacy-only automatic checkpoint does not need a New Run warning")
	_seed(CURRENT_AUTO, now + 10, true, 2)
	CloudSaveManager.changed.emit()
	await _frames()
	_check(title.button_continue.visible and title.button_continue.text.to_lower().contains("wave 2"), "The latest valid automatic checkpoint shows its actual wave")
	title.button_continue.grab_focus()
	await _capture("02-title-autosave")
	title.button_start.grab_focus()
	_key(KEY_ENTER)
	await _frames()
	_check(title._save_prompt.visible and _focus() == title._save_prompt_cancel and title.button_settings.disabled,
		"New Run with a current automatic checkpoint defaults to Cancel")
	await _capture("10-new-run-confirmation")
	_key(KEY_ESCAPE)
	await _frames()
	_check(not title._save_prompt.visible and _focus() == title.button_start and SaveManager.list_saves().size() == 3, "Cancel keeps all three existing saves")
	_check(SaveManager.set_profile(PROFILE), "Switch from guest to an account save directory")
	title.button_continue.pressed.emit()
	await _frames()
	_check(title._save_prompt.visible and get_tree().current_scene == title, "Stale Continue cannot load the guest checkpoint after switching profiles")
	await _close_save_notice(title)
	CloudSaveManager.changed.emit()
	await _frames()
	_check(not title.button_continue.visible, "Empty account directory hides Continue after refresh")
	_seed(PROFILE_AUTO, now, true, 2)
	CloudSaveManager.changed.emit()
	await _frames()
	_check(title.button_continue.visible, "A cloud-downloaded checkpoint appears in the current profile")
	var damaged_path := SaveManager.save_directory().path_join(PROFILE_AUTO + ".json")
	var damaged_file := FileAccess.open(damaged_path, FileAccess.WRITE)
	_check(damaged_file != null, "Open profile checkpoint to simulate external corruption")
	if damaged_file == null:
		return
	damaged_file.store_string("damaged checkpoint")
	damaged_file.close()
	title.button_continue.pressed.emit()
	await _frames()
	_check(title._save_prompt.visible and get_tree().current_scene == title,
		"A checkpoint corrupted after display cannot load")
	await _close_save_notice(title)
	_check(SaveManager.set_profile(""), "Return to guest saves")
	CloudSaveManager.changed.emit()
	await _frames()
	title.button_continue.grab_focus()
	_key(KEY_ENTER)
	if not await _until(func() -> bool:
		return get_tree().current_scene is SurvivalArena and not LevelManager.is_loading_level and not get_tree().paused
	):
		_check(false, "Continue enters the arena")
		return
	var arena := get_tree().current_scene as SurvivalArena
	var stats := RunStats.get_run_snapshot()
	_check(arena.stage == 0 and arena.wave == 2, "Continue restores Dungeon wave 2")
	_check(bool(stats.get("continued", false)), "Continued run is flagged so it cannot rank")


func _close_save_notice(title) -> void:
	_key(KEY_ENTER)
	await _frames()
	_check(not title._save_prompt.visible and _focus() == title.button_saved, "Closing a save notice advances focus to Saved Games")
