extends Node2D

const SKIN := preload("res://ui/settings/settings_theme.gd")

class SlateTitleFrame extends Control:
	func _draw() -> void:
		var bounds := Rect2(Vector2(8, 8), size - Vector2(16, 16))
		draw_rect(bounds, Color("#8293A0"), false, 1.0)
		draw_rect(bounds.grow(-3), Color("#465762"), false, 1.0)
		for x in [14.0, size.x - 17.0]:
			for y in [14.0, size.y - 17.0]:
				draw_rect(Rect2(Vector2(x, y), Vector2(3, 3)), Color("#8293A0"))
		for x in range(int(size.x * 0.5) - 66, int(size.x * 0.5) + 66, 10):
			draw_rect(Rect2(x, 85, 5, 2), Color("#8293A0"))

## 标题背景的镜头位置（主角被隐藏，只借用它身上的 Camera2D）。
## x 取房间中心，y 比中心靠上，让顶部露出一截墙，看得出是个房间
const CAMERA_POS := Vector2(256, 112)
## 按钮从下方滑入的距离、时长
const MENU_SLIDE_DISTANCE := 28.0
const MENU_SLIDE_TIME := 0.4

@export var music: AudioStream
@export var button_focus_audio: AudioStream
@export var button_press_audio: AudioStream

@onready var title_ui: Control = $CanvasLayer/Control
@onready var logo: TitleLogo = $CanvasLayer/Control/Logo
@onready var subtitle: Label = $CanvasLayer/Control/Subtitle
@onready var orbit_boomerang: TitleBoomerang = $CanvasLayer/Control/OrbitBoomerang
@onready var menu: VBoxContainer = $CanvasLayer/Control/Menu
@onready var button_start: Button = $CanvasLayer/Control/Menu/Button_start
@onready var button_continue: Button = $CanvasLayer/Control/Menu/Button_continue
@onready var button_saved: Button = $CanvasLayer/Control/Menu/Button_saved
@onready var button_quit: Button = $CanvasLayer/Control/Menu/Button_quit
@onready var button_settings: Button = $CanvasLayer/Control/Menu/Button_settings
@onready var button_leaderboard: Button = $CanvasLayer/Control/Menu/Button_leaderboard
@onready var audio_stream_player: AudioStreamPlayer = $AudioStreamPlayer

var _starting: bool = false
var _settings_open: bool = false
var _saved_open: bool = false
var _leaderboard_open: bool = false
var _leaderboard: LeaderboardPanel
var _title_active: bool = true
var _account_open: bool = false
var _account_button: Button
var _account_panel: CanvasLayer
var _menu_ready := false
var _account_was_authenticated := false
var _menu_origin_y := 0.0
var _menu_position_known := false
var _menu_tween: Tween
var _update_dialog: GameUpdateDialog
var _update_open := false
var _update_requested := false
var _update_applying := false
var _update_target := ""
var _update_attempt := 0
var _update_return_focus: Control
var _continue_save_id := ""
var _continue_profile_id := ""
var _refresh_queued := false
var _save_prompt: Control
var _save_prompt_heading: Label
var _save_prompt_body: Label
var _save_prompt_cancel: Button
var _save_prompt_action: Button
var _save_prompt_escape: Shortcut
var _new_run_profile_id := ""
var _new_run_save_id := ""


func _ready() -> void:
	get_tree().paused = true
	logo.process_mode = Node.PROCESS_MODE_ALWAYS
	var copper_frame := $CanvasLayer/Control/CopperFrame as Control
	copper_frame.hide()
	var slate_frame := SlateTitleFrame.new()
	slate_frame.name = "SlateTitleFrame"
	slate_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slate_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_ui.add_child(slate_frame)
	title_ui.move_child(slate_frame, 2)
	# 从游戏里返回标题时，加载流程结束会取消暂停，这里重新暂停
	LevelManager.level_loaded.connect( _pause_tree )
	PlayerManager.player.visible = false
	PlayerManager.player.global_position = CAMERA_POS

	PlayerHud.visible = false
	PauseMenu.process_mode = Node.PROCESS_MODE_DISABLED
	PauseMenu.hidden.connect(_on_settings_closed)
	SavedGames.closed.connect(_on_saved_games_closed)
	AuthManager.session_changed.connect(_queue_account_sync)
	AuthManager.busy_changed.connect(_queue_account_sync)
	SaveManager.save_changed.connect(_queue_saves_refresh)
	CloudSaveManager.changed.connect(_queue_saves_refresh)

	title_ui.visible = false
	menu.visible = false

	_build_account_entry()
	if GameUpdate.is_enabled():
		_build_update_dialog()

	LevelManager.level_load_started.connect(exit_title_screen)

	# 启动和从游戏里返回标题都一样：直接进标题，字母下落动画每次都重播
	setup_title_screen()
	_sync_account_state.call_deferred()


func setup_title_screen() -> void:
	title_ui.visible = true

	AudioManager.play_music(music)
	button_start.pressed.connect(start_game)
	button_continue.pressed.connect(continue_game)
	button_saved.pressed.connect(open_saved_games)
	button_leaderboard.pressed.connect(open_leaderboard)
	button_quit.pressed.connect(quit_game)
	button_settings.pressed.connect(open_settings)

	# 竖排菜单：上下循环，左右也能在按钮间切换
	var buttons: Array[Button] = [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]
	for i in buttons.size():
		var button := buttons[i]
		button.add_theme_font_size_override("font_size", 9 if button in [button_saved, button_leaderboard, button_settings, button_quit] else 11)
		button.theme = SKIN.make_theme()
		button.theme_type_variation = &"PrimaryAction" if button in [button_continue, button_start] else &"SecondaryAction"
		SKIN.add_focus_marker(button)
		var prev_path := buttons[(i + buttons.size() - 1) % buttons.size()].get_path()
		var next_path := buttons[(i + 1) % buttons.size()].get_path()
		button.focus_neighbor_top = prev_path
		button.focus_neighbor_left = prev_path
		button.focus_neighbor_bottom = next_path
		button.focus_neighbor_right = next_path
		button.focus_entered.connect(play_audio.bind(button_focus_audio))
		# Focus appearance is supplied by the stepped-slate button theme.
	_build_save_prompt()
	_refresh_continue_entry()
	if is_instance_valid(_account_button):
		_account_button.theme = SKIN.make_theme()
	_update_menu_focus_chain()

	# 标题入场：字母逐个落下，每落一个响一声；全部落定后淡入副标题和回旋镖，按钮滑入
	logo.letter_landed.connect(func(_i: int) -> void: play_audio(button_focus_audio))
	logo.intro_finished.connect(_on_logo_finished)
	# 动画约 1.5 秒，期间按确认键可跳过（见 TitleLogo.skip_intro）
	logo.play_intro()


func _on_logo_finished() -> void:
	if not _title_active:
		return
	orbit_boomerang.visible = true
	var tw := title_ui.create_tween()
	tw.tween_property(subtitle, "modulate:a", 1.0, 0.4)
	_show_menu()


func _show_menu() -> void:
	_refresh_continue_entry()
	menu.visible = true
	# 等一帧让容器排好版，再记下按钮的最终位置
	await get_tree().process_frame
	if not is_inside_tree() or not _title_active:
		return
	if not _menu_position_known:
		_menu_origin_y = menu.position.y
		_menu_position_known = true
	var final_y := _menu_origin_y
	menu.position.y = final_y + MENU_SLIDE_DISTANCE
	menu.modulate.a = 0.0
	if _menu_tween:
		_menu_tween.kill()
	var tw := title_ui.create_tween()
	_menu_tween = tw
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(menu, "position:y", final_y, MENU_SLIDE_TIME) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(menu, "modulate:a", 1.0, MENU_SLIDE_TIME)
	tw.chain().tween_callback(func() -> void:
		_menu_ready = true
		if _title_active and not _starting and not _has_title_modal():
			(button_continue if button_continue.visible else button_start).grab_focus()
		_sync_account_state.call_deferred())


func start_game() -> void:
	if _starting or not _menu_ready or _has_title_modal():
		return
	var overwrite := _current_campaign_autosave()
	if not overwrite.is_empty():
		_new_run_profile_id = SaveManager.profile_id
		_new_run_save_id = str(overwrite.get("id", ""))
		var message := "The next autosave will replace your current checkpoint for this campaign.\n\n%s" % _checkpoint_caption(overwrite)
		_show_save_prompt("START A NEW RUN?", message, true)
		return
	_begin_new_run()


func _begin_new_run() -> void:
	if _starting or not _menu_ready or _has_title_modal():
		return
	_starting = true
	play_audio(button_press_audio)
	LevelManager.start_new_game()


func continue_game() -> void:
	if _starting or not _menu_ready or _has_title_modal() or not button_continue.visible:
		return
	var expected_id := _continue_save_id
	var expected_profile := _continue_profile_id
	if expected_id.is_empty() or SaveManager.profile_id != expected_profile:
		_continue_notice("The autosave changed or the account switched. Open Saved Games to choose a save.")
		return
	var current := _find_save(expected_id)
	if current.is_empty() or not current.get("valid", false) or not current.get("automatic", false):
		_continue_notice("This autosave is no longer available. Open Saved Games to review your saves.")
		return
	if not SaveManager.load_game(expected_id):
		_continue_notice("Could not load this save: %s" % SaveManager.last_error)
		return
	_starting = true


func quit_game() -> void:
	if _has_title_modal():
		return
	get_tree().quit()


func open_settings() -> void:
	if _starting or not _menu_ready or _has_title_modal():
		return
	PauseMenu.show_title_settings()
	if not PauseMenu.is_paused:
		return
	_settings_open = true
	title_ui.process_mode = Node.PROCESS_MODE_DISABLED
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		button.disabled = true


func open_saved_games() -> void:
	if _starting or not _menu_ready or _has_title_modal() or not _title_active:
		return
	if not SavedGames.open(true):
		return
	_saved_open = true
	title_ui.process_mode = Node.PROCESS_MODE_DISABLED
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		button.disabled = true


func _on_settings_closed() -> void:
	if not _settings_open or not _title_active:
		return
	_settings_open = false
	title_ui.process_mode = Node.PROCESS_MODE_INHERIT
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		button.disabled = false
	_sync_account_state.call_deferred()


func open_leaderboard() -> void:
	if _starting or not _menu_ready or _has_title_modal() or not _title_active:
		return
	_leaderboard_open = true
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit, _account_button]:
		if is_instance_valid(button):
			button.disabled = true
	title_ui.process_mode = Node.PROCESS_MODE_DISABLED
	LeaderboardManager.select_ruleset(StageData.CURRENT_RULESET)
	_leaderboard = LeaderboardPanel.new()
	_leaderboard.name = "LeaderboardPanel"
	add_child(_leaderboard)
	_leaderboard.closed.connect(_on_leaderboard_closed)
	_leaderboard.open()

func _on_leaderboard_closed() -> void:
	if not _leaderboard_open or not _title_active:
		return
	_leaderboard_open = false
	title_ui.process_mode = Node.PROCESS_MODE_INHERIT
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		button.disabled = false
	if is_instance_valid(_account_button):
		_account_button.disabled = not AuthManager.startup_check_complete
	button_leaderboard.grab_focus.call_deferred()
	if is_instance_valid(_leaderboard):
		_leaderboard.queue_free()
	_leaderboard = null
	_sync_account_state.call_deferred()
func _on_saved_games_closed() -> void:
	if not _saved_open or not _title_active:
		return
	_saved_open = false
	title_ui.process_mode = Node.PROCESS_MODE_INHERIT
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		button.disabled = false
	button_saved.grab_focus()
	_sync_account_state.call_deferred()


func _build_account_entry() -> void:
	_account_button = Button.new()
	_account_button.name = "AccountEntry"
	_account_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_account_button.offset_left = -102.0
	_account_button.offset_right = -16.0
	_account_button.offset_top = 12.0
	_account_button.offset_bottom = 38.0
	_account_button.text = "GUEST"
	_account_button.add_theme_font_size_override("font_size", 10)
	_account_button.clip_text = true
	_account_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_account_button.pressed.connect(_open_account)
	_account_button.focus_entered.connect(play_audio.bind(button_focus_audio))
	title_ui.add_child(_account_button)
	_account_button.focus_neighbor_bottom = button_start.get_path()
	_account_button.focus_neighbor_left = button_start.get_path()
	_account_panel = CanvasLayer.new()
	_account_panel.set_script(load("res://ui/account/account_panel.gd"))
	_account_panel.name = "AccountPanel"
	add_child(_account_panel)
	_account_panel.closed.connect(_on_account_closed)
	_refresh_account_button()


func _refresh_account_button() -> void:
	if not is_instance_valid(_account_button):
		return
	_account_button.text = AuthManager.display_name() if AuthManager.authenticated else ("CHECKING..." if not AuthManager.startup_check_complete else "GUEST")
	if AuthManager.authenticated:
		_account_button.add_theme_font_override("font", DungeonTheme.BODY_FONT)
	else:
		_account_button.remove_theme_font_override("font")
	_account_button.add_theme_font_size_override("font_size", 12 if AuthManager.authenticated else 10)
	if not AuthManager.authenticated and CloudSaveManager.is_account_context():
		_account_button.text = "OFFLINE"
	_account_button.disabled = not _menu_ready or not AuthManager.startup_check_complete or _starting or _has_title_modal()


func _open_account() -> void:
	if _starting or not _menu_ready or _has_title_modal() or not _title_active:
		return
	AuthManager.startup_prompt_handled = true
	_account_was_authenticated = AuthManager.authenticated
	_account_open = true
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit, _account_button]:
		button.disabled = true
	title_ui.process_mode = Node.PROCESS_MODE_DISABLED
	_account_panel.open()


func _on_account_closed() -> void:
	if not _account_open or not _title_active:
		return
	_account_open = false
	title_ui.process_mode = Node.PROCESS_MODE_INHERIT
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit, _account_button]:
		button.disabled = false
	_refresh_account_button()
	if is_instance_valid(_account_button) and not _account_button.disabled:
		_account_button.grab_focus()
	else:
		(button_continue if button_continue.visible else button_start).grab_focus()
	_sync_account_state.call_deferred()


func _queue_account_sync(_value: bool = false) -> void:
	_sync_account_state.call_deferred()
	_queue_saves_refresh()


func _queue_saves_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_refresh_continue_deferred.call_deferred()


func _refresh_continue_deferred() -> void:
	_refresh_queued = false
	_refresh_continue_entry()


func _refresh_continue_entry() -> void:
	if not is_instance_valid(button_continue):
		return
	if LevelManager.practice_mode:
		button_continue.hide()
		_update_menu_focus_chain()
		return
	_continue_save_id = ""
	_continue_profile_id = SaveManager.profile_id
	button_continue.text = "CONTINUE"
	for save in SaveManager.list_saves():
		if save.get("valid", false) and save.get("automatic", false):
			_continue_save_id = str(save.get("id", ""))
			button_continue.text = "CONTINUE  ·  " + _checkpoint_caption(save)
			break
	button_continue.visible = not _continue_save_id.is_empty()
	button_continue.disabled = not _menu_ready or _starting or _has_title_modal()
	if button_continue.visible:
		button_continue.add_theme_font_size_override("font_size", 9)
	button_start.text = "NEW RUN"
	button_continue.theme_type_variation = &"PrimaryAction" if button_continue.visible else &"SecondaryAction"
	button_start.theme_type_variation = &"SecondaryAction" if button_continue.visible else &"PrimaryAction"
	_update_menu_focus_chain()
	if _menu_ready and not button_continue.visible and get_viewport().gui_get_focus_owner() == button_continue:
		button_start.grab_focus()


func _update_menu_focus_chain() -> void:
	if not is_instance_valid(button_start):
		return
	var buttons: Array[Button] = []
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		if button.visible:
			buttons.append(button)
	for index in buttons.size():
		var button := buttons[index]
		button.focus_neighbor_top = buttons[(index + buttons.size() - 1) % buttons.size()].get_path()
		button.focus_neighbor_left = buttons[(index + buttons.size() - 1) % buttons.size()].get_path()
		button.focus_neighbor_bottom = buttons[(index + 1) % buttons.size()].get_path()
		button.focus_neighbor_right = buttons[(index + 1) % buttons.size()].get_path()
	if is_instance_valid(_account_button) and not buttons.is_empty():
		buttons[0].focus_neighbor_top = _account_button.get_path()
		buttons[0].focus_neighbor_left = _account_button.get_path()


func _find_save(id: String) -> Dictionary:
	for save in SaveManager.list_saves():
		if str(save.get("id", "")) == id:
			return save
	return {}


func _checkpoint_caption(save: Dictionary) -> String:
	var encounter := "BOSS" if save.get("kind", "") == "boss" else "WAVE %d" % int(save.get("wave", 1))
	return "%s  ·  %s" % [str(save.get("stage_name", "")), encounter]


func _current_campaign_autosave() -> Dictionary:
	if LevelManager.practice_mode:
		return {}
	for save in SaveManager.list_saves():
		if save.get("valid", false) and save.get("automatic", false) and int(save.get("campaign_version", 0)) == StageData.CURRENT_VERSION:
			return save
	return {}


func _build_save_prompt() -> void:
	_save_prompt = Control.new()
	_save_prompt.name = "SavePrompt"
	_save_prompt.theme = SKIN.make_theme()
	_save_prompt.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_save_prompt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$CanvasLayer.add_child(_save_prompt)
	var dim := ColorRect.new()
	dim.color = Color(SKIN.SHADOW, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_save_prompt.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_save_prompt.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 280
	center.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 8)
	panel.add_child(content)
	_save_prompt_heading = Label.new()
	_save_prompt_heading.add_theme_font_override("font", SKIN.HEADING_FONT)
	_save_prompt_heading.add_theme_font_size_override("font_size", 18)
	content.add_child(_save_prompt_heading)
	_save_prompt_body = Label.new()
	_save_prompt_body.custom_minimum_size.x = 254
	_save_prompt_body.add_theme_font_size_override("font_size", 11)
	_save_prompt_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_save_prompt_body)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	content.add_child(buttons)
	_save_prompt_cancel = Button.new()
	_save_prompt_cancel.text = "CANCEL"
	_save_prompt_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_prompt_cancel.pressed.connect(_close_save_prompt.bind(button_start))
	buttons.add_child(_save_prompt_cancel)
	_save_prompt_action = Button.new()
	_save_prompt_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_prompt_action.pressed.connect(_submit_save_prompt)
	buttons.add_child(_save_prompt_action)
	SKIN.add_focus_marker(_save_prompt_cancel)
	SKIN.add_focus_marker(_save_prompt_action)
	_save_prompt_escape = Shortcut.new()
	var escape_event := InputEventAction.new()
	escape_event.action = &"ui_cancel"
	_save_prompt_escape.events = [escape_event]
	_save_prompt_cancel.shortcut = _save_prompt_escape
	_save_prompt.hide()


func _show_save_prompt(heading: String, message: String, confirmation: bool) -> void:
	_save_prompt_heading.text = heading
	_save_prompt_body.text = message
	_save_prompt_cancel.visible = confirmation
	_save_prompt_action.text = "START NEW RUN" if confirmation else "OK"
	_save_prompt_action.shortcut = null if confirmation else _save_prompt_escape
	_save_prompt.show()
	_set_title_controls_locked(true)
	var initial := _save_prompt_cancel if confirmation else _save_prompt_action
	initial.grab_focus()


func _close_save_prompt(return_to: Button) -> void:
	_save_prompt.hide()
	_set_title_controls_locked(false)
	return_to.grab_focus()


func _submit_save_prompt() -> void:
	if not _save_prompt_cancel.visible:
		_close_save_prompt(button_saved)
		return
	_close_save_prompt(button_start)
	_confirm_new_run()


func _confirm_new_run() -> void:
	if SaveManager.profile_id != _new_run_profile_id:
		_continue_notice("The account changed. No new run was started.")
		return
	var current := _current_campaign_autosave()
	if str(current.get("id", "")) != _new_run_save_id:
		_continue_notice("The autosave changed. Review Saved Games before starting a new run.")
		return
	_begin_new_run()


func _continue_notice(message: String) -> void:
	_queue_saves_refresh()
	_show_save_prompt("SAVE UNAVAILABLE", message, false)


func _sync_account_state() -> void:
	if not is_inside_tree() or not _title_active or _starting or LevelManager.practice_mode:
		return
	_refresh_account_button()
	if _account_open:
		if not AuthManager.authenticated and not AuthManager.busy:
			_account_was_authenticated = false
		elif AuthManager.authenticated and not AuthManager.busy and not _account_was_authenticated:
			_account_panel.close()
		return
	if not _menu_ready or _has_title_modal():
		return
	if _try_show_update() or not AuthManager.startup_check_complete or AuthManager.busy:
		return
	if AuthManager.authenticated:
		AuthManager.startup_prompt_handled = true
	# 登录只由玩家主动打开；游客可直接开始，新会话静默恢复。


func _has_title_modal() -> bool:
	return _settings_open or _saved_open or _leaderboard_open or _account_open or _update_open or (is_instance_valid(_save_prompt) and _save_prompt.visible)


func _build_update_dialog() -> void:
	_update_dialog = GameUpdateDialog.new()
	_update_dialog.name = "UpdateDialog"
	add_child(_update_dialog)
	_update_dialog.update_pressed.connect(_submit_update)
	_update_dialog.later_pressed.connect(_defer_update)
	_update_dialog.cancel_pressed.connect(_cancel_update)
	GameUpdate.state_changed.connect(_on_update_state_changed)


func _try_show_update() -> bool:
	if _update_dialog == null or GameUpdate.is_deferred() or not _title_active or _starting or not _menu_ready or _has_title_modal():
		return false
	var status := GameUpdate.get_status()
	var target := str(status.get("target_version", ""))
	if status.get("state") != "available" or target.is_empty():
		return false
	_update_open = true
	_update_target = target
	_update_return_focus = get_viewport().gui_get_focus_owner()
	_set_title_controls_locked(true)
	_update_dialog.offer(target, str(status.get("notes", "")))
	return true


func _set_title_controls_locked(locked: bool) -> void:
	title_ui.process_mode = Node.PROCESS_MODE_DISABLED if locked else Node.PROCESS_MODE_INHERIT
	for button in [button_continue, button_start, button_saved, button_leaderboard, button_settings, button_quit]:
		button.disabled = locked
	_refresh_account_button()


func _submit_update() -> void:
	if not _update_open or _update_requested or _update_applying:
		return
	var status := GameUpdate.get_status()
	if status.get("target_version") == _update_target and status.get("state") == "ready":
		_apply_update()
		return
	if GameUpdate.request_download() != OK:
		_update_dialog.failed("Could not start the download. You can retry or play this version.")
		return
	_update_requested = true
	_update_attempt += 1
	_update_dialog.waiting()
	_watch_download_start(_update_attempt)


func _watch_download_start(attempt: int) -> void:
	await get_tree().create_timer(8.0, true).timeout
	if _update_open and _update_requested and not _update_applying and attempt == _update_attempt:
		_update_requested = false
		_update_dialog.failed("The update has not started. You can retry or play this version.")


func _on_update_state_changed(status: Dictionary) -> void:
	if not _update_open:
		_try_show_update()
		return
	if status.get("target_version", "") != _update_target:
		if not _update_applying:
			_defer_update()
		return
	if not _update_requested or _update_applying:
		return
	match status.get("state"):
		"downloading":
			_update_attempt += 1
			_update_dialog.downloading(float(status.get("progress", 0)))
		"ready":
			_apply_update()
		"error":
			_update_requested = false
			_update_dialog.failed("The download failed. Check your connection and retry.")


func _apply_update() -> void:
	_update_applying = true
	_update_dialog.preparing()
	var error := await GameUpdate.prepare_and_apply()
	if error == OK:
		return
	_update_applying = false
	_update_requested = false
	_update_dialog.failed("The game could not close safely for the update. You can retry or keep playing.")


func _cancel_update() -> void:
	if _update_requested and not _update_applying:
		GameUpdate.cancel_download()
	_defer_update()


func _defer_update() -> void:
	if not _update_open or _update_applying:
		return
	GameUpdate.defer_for_session()
	_update_open = false
	_update_requested = false
	_update_dialog.hide()
	_set_title_controls_locked(false)
	if is_instance_valid(_update_return_focus):
		_update_return_focus.grab_focus()
	else:
		button_start.grab_focus()
	_sync_account_state.call_deferred()


func exit_title_screen() -> void:
	AuthManager.startup_prompt_handled = true
	_title_active = false
	PlayerManager.player.visible = true

	PlayerHud.visible = true
	PauseMenu.process_mode = Node.PROCESS_MODE_ALWAYS
	if is_instance_valid(_account_panel):
		_account_panel.queue_free()

	self.queue_free()


func _pause_tree() -> void:
	get_tree().paused = true


func play_audio(_a: AudioStream) -> void:
	audio_stream_player.stream = _a
	audio_stream_player.play()
