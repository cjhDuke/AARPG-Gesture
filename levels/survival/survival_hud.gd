class_name SurvivalHud extends CanvasLayer
## 生存模式的界面：角落关卡标签、WAVE 提示、胜负结算面板（念力条在主角头顶，见 psi_bar.gd）

signal retry_pressed
signal title_pressed
signal item_used( kind : int )
var bag_provider : Callable

const SLATE := preload("res://ui/settings/settings_theme.gd")

@onready var status_label : Label = %StatusLabel
@onready var gameplay : Control = $Root/Gameplay
@onready var banner : CenterContainer = %Banner
@onready var banner_label : Label = %BannerLabel
@onready var result_panel : Control = %ResultPanel
@onready var result_frame : PanelContainer = %ResultFrame
@onready var result_title : Label = %ResultTitle
@onready var result_location : Label = %ResultLocation
@onready var result_buttons : HBoxContainer = %Buttons
@onready var progress_value : Label = %ProgressValue
@onready var time_caption : Label = %TimeCaption
@onready var best_caption : Label = %BestCaption
@onready var best_value : Label = %BestValue
@onready var trophy : TextureRect = %Trophy
@onready var retry_button : Button = %RetryButton
@onready var title_button : Button = %TitleButton
@onready var leaderboard_button : Button = %LeaderboardButton
@onready var ranking_label : Label = %RankingLabel
@onready var congrats_music : AudioStreamPlayer = %CongratsMusic

## 已拥有强化的图标行：状态行上方，最多九枚原生 24px 图标。
const UPGRADE_POS := Vector2( 8, 218 )
const UPGRADE_ICON : float = 24.0
const UPGRADE_STEP : float = 27.0

var _upgrade_frame : Panel
var _banner_tween : Tween
var _save_notice_plate : PanelContainer
var _save_notice_label : Label
var _save_notice_tween : Tween
var _status_plate: Panel
var _upgrade_icons : Array[Control] = []
var _item_buttons : Dictionary = {}
var _leaderboard: LeaderboardPanel
var _result_snapshot: Dictionary = {}
## Boss 血条位于顶部提示下方，避开左侧的完整摄像头面板。
var _boss_bar : BossBar
const BOSS_BAR_POS := Vector2( 165, 29 )
const STATUS_CHIP_RECT := Rect2(350, 249, 126, 18)
const STATUS_CHIP_PAD := 7.0


func _ready() -> void:
	$Root.theme = DungeonTheme.THEME
	result_panel.theme = SLATE.make_theme()
	%MetricsFrame.add_theme_stylebox_override("panel", SLATE.inset())
	banner.get_node("Plate").add_theme_stylebox_override("panel", SLATE.inset())
	for label in [banner_label, result_title, result_location]:
		label.add_theme_font_override("font", SLATE.HEADING_FONT)
	banner_label.add_theme_color_override("font_color", SLATE.TEXT)
	result_location.add_theme_color_override("font_color", SLATE.TEXT)
	_build_save_notice()
	_build_settings_button()
	_status_plate = _make_frame(STATUS_CHIP_RECT)
	_status_plate.name = "StatusPlate"
	gameplay.add_child(_status_plate)
	gameplay.move_child(_status_plate, status_label.get_index())
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_label.mouse_filter = Control.MOUSE_FILTER_PASS
	status_label.add_theme_color_override("font_color", Color("#CED6D8"))
	status_label.add_theme_constant_override("outline_size", 2)
	# Slim framing leaves native pixels and level marks unobstructed.
	_upgrade_frame = _make_frame( Rect2( 4, 216, 248, 33 ) )
	_upgrade_frame.visible = false
	gameplay.add_child( _upgrade_frame )
	gameplay.move_child( _upgrade_frame, 0 )
	for button in [retry_button, title_button, leaderboard_button]:
		SLATE.add_focus_marker(button)
	retry_button.pressed.connect( retry_pressed.emit )
	title_button.pressed.connect( title_pressed.emit )
	leaderboard_button.pressed.connect(_open_leaderboard)
	leaderboard_button.focus_neighbor_left = retry_button.get_path()
	leaderboard_button.focus_neighbor_right = title_button.get_path()
	retry_button.focus_neighbor_right = leaderboard_button.get_path()
	title_button.focus_neighbor_left = leaderboard_button.get_path()
	_leaderboard = LeaderboardPanel.new()
	_leaderboard.name = "LeaderboardPanel"
	add_child(_leaderboard)
	_leaderboard.closed.connect(_on_leaderboard_closed)
	RunStats.stats_changed.connect(_refresh_result_ranking)
	LeaderboardManager.run_status_changed.connect(_refresh_result_ranking)


func _build_save_notice() -> void:
	_save_notice_plate = PanelContainer.new()
	_save_notice_plate.name = "SaveNoticePlate"
	_save_notice_plate.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_save_notice_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_save_notice_plate.add_theme_stylebox_override("panel", SLATE.inset())
	_save_notice_plate.hide()
	gameplay.add_child(_save_notice_plate)
	_save_notice_label = Label.new()
	_save_notice_label.name = "SaveNotice"
	_save_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_notice_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_save_notice_label.max_lines_visible = 3
	_save_notice_label.add_theme_font_size_override( "font_size", 9 )
	_save_notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_save_notice_plate.add_child(_save_notice_label)


## 非模态存档提示；错误消息保留更长时间并可自动换行。
func show_save_notice( message : String, is_error : bool = false ) -> void:
	if _save_notice_tween and _save_notice_tween.is_running():
		_save_notice_tween.kill()
	_save_notice_plate.position = Vector2(76, 174) if is_error else Vector2(203, 190)
	_save_notice_plate.custom_minimum_size = Vector2(328, 42) if is_error else Vector2(74, 19)
	_save_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if is_error else TextServer.AUTOWRAP_OFF
	_save_notice_label.text = message
	_save_notice_label.add_theme_color_override("font_color", SLATE.DANGER if is_error else SLATE.TEXT)
	_save_notice_plate.modulate.a = 1.0
	_save_notice_plate.show()
	_save_notice_plate.reset_size.call_deferred()
	_save_notice_tween = create_tween()
	_save_notice_tween.set_pause_mode( Tween.TWEEN_PAUSE_PROCESS )
	_save_notice_tween.tween_interval( 5.0 if is_error else 1.5 )
	_save_notice_tween.tween_property(_save_notice_plate, "modulate:a", 0.0, 0.5)
	_save_notice_tween.tween_callback(_save_notice_plate.hide)


func _build_settings_button() -> void:
	var button := Button.new()
	button.name = "SettingsButton"
	button.theme = SLATE.make_theme()
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var icon := AtlasTexture.new()
	icon.atlas = preload("res://ui/theme/ui_icons.png")
	icon.region = Rect2(64, 128, 32, 32)
	button.icon = icon
	button.expand_icon = true
	button.tooltip_text = "Settings (Esc)"
	button.position = Vector2(450, 6)
	button.size = Vector2(24, 28)
	button.pressed.connect(PauseMenu.show_pause_menu)
	gameplay.add_child(button)


func _make_frame( rect : Rect2 ) -> Panel:
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = rect.position
	frame.size = rect.size
	frame.add_theme_stylebox_override("panel", SLATE.inset())
	return frame


## Boss 关由独立的血条提供反馈，普通波才显示地名和波次。
func set_status( stage : int, wave : int, total_waves : int, _kills : int, _best : int, stage_label: String = "" ) -> void:
	if total_waves <= 0:
		status_label.visible = false
		_status_plate.visible = false
		return
	var location := stage_label.strip_edges().to_upper()
	if location.is_empty():
		location = "STAGE %d" % stage
	set_custom_status("%s · WAVE %d/%d" % [location, wave, total_waves])


func set_custom_status(text: String) -> void:
	status_label.visible = true
	_status_plate.visible = true
	status_label.text = text
	var font := status_label.get_theme_font("font")
	var font_size := status_label.get_theme_font_size("font_size")
	var text_width := ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	var chip_width := clampf(text_width + STATUS_CHIP_PAD * 2.0, 32.0, STATUS_CHIP_RECT.size.x)
	var label_width := chip_width - STATUS_CHIP_PAD * 2.0
	_status_plate.position.x = STATUS_CHIP_RECT.end.x - chip_width
	_status_plate.size.x = chip_width
	status_label.position = _status_plate.position + Vector2(STATUS_CHIP_PAD, 0)
	status_label.size = Vector2(label_width, STATUS_CHIP_RECT.size.y - 2.0)
	status_label.tooltip_text = text if text_width > label_width else ""


## 显示包含当前形态名、分段血量和短指令的 Boss HUD。
func show_boss_bar( boss : WizardBoss ) -> void:
	if _boss_bar == null:
		_boss_bar = BossBar.new()
		_boss_bar.position = BOSS_BAR_POS
		_boss_bar.boss = boss
		gameplay.add_child( _boss_bar )
	_boss_bar.visible = true


func set_boss_hp( round_no : int, hp : int, hp_max : int ) -> void:
	if _boss_bar != null:
		_boss_bar.set_hp( round_no, hp, hp_max )


func hide_boss_bar() -> void:
	if _boss_bar != null:
		_boss_bar.queue_free()
		_boss_bar = null


func is_boss_bar_visible() -> bool:
	return _boss_bar != null and _boss_bar.visible


## 心形下方的两种库存，点击或按 Q / E 使用
func set_bag( count : int, capacity : int ) -> void:
	if _item_buttons.is_empty():
		for kind : int in [ Pickup.Kind.APPLE, Pickup.Kind.POTION ]:
			var button := Button.new()
			# 先设置紧凑样式再放图标，避免默认按钮边距提前撑高且不自动缩回。
			button.add_theme_font_size_override( "font_size", 8 )
			for state in [ "normal", "hover", "pressed", "hover_pressed", "disabled", "focus" ]:
				button.add_theme_stylebox_override( state, StyleBoxEmpty.new() )
			var tex := AtlasTexture.new()
			tex.atlas = Pickup.ITEMS_TEXTURE
			tex.region = Pickup.REGIONS[kind].grow( -8 )
			button.icon = tex
			button.position = Vector2( 356 + ( 46 if kind == Pickup.Kind.POTION else 0 ), 21 )
			button.focus_mode = Control.FOCUS_NONE
			button.tooltip_text = "Apple (Q): +1 HP" if kind == Pickup.Kind.APPLE else "Potion (E): +2 HP, PSI MAX"
			button.pressed.connect( item_used.emit.bind( kind ) )
			gameplay.add_child( button )
			button.size = Vector2( 42, 16 )
			_item_buttons[kind] = button
	var potions : int = int( bag_provider.call() ) if bag_provider.is_valid() else 0
	_item_buttons[Pickup.Kind.APPLE].text = "Q %d/%d" % [ count, capacity ]
	_item_buttons[Pickup.Kind.POTION].text = "E %d/%d" % [ potions, capacity ]
	_item_buttons[Pickup.Kind.APPLE].disabled = count <= 0
	_item_buttons[Pickup.Kind.POTION].disabled = potions <= 0


## 已拥有的强化用小图标排成一行，图标底部用小点标出等级（levels 是 { id: 等级 }）
func set_upgrades( levels : Dictionary ) -> void:
	for c in _upgrade_icons:
		c.queue_free()
	_upgrade_icons.clear()
	_upgrade_frame.visible = not levels.is_empty()
	_upgrade_frame.size.x = 8.0 + maxf( 0.0, levels.size() - 1 ) * UPGRADE_STEP + UPGRADE_ICON
	var i := 0
	for id in levels:
		var icon := Upgrades.Icon.new( id, UPGRADE_ICON, int( levels[id] ) )
		icon.position = UPGRADE_POS + Vector2( UPGRADE_STEP * i, 0 )
		gameplay.add_child( icon )
		_upgrade_icons.append( icon )
		i += 1


func show_banner( text : String ) -> void:
	banner_label.text = text
	if _banner_tween:
		_banner_tween.kill()
	banner.modulate.a = 0.0
	banner.show()
	_banner_tween = create_tween()
	_banner_tween.tween_property(banner, "modulate:a", 1.0, 0.15)
	_banner_tween.tween_interval( 0.9 )
	_banner_tween.tween_property(banner, "modulate:a", 0.0, 0.4)
	_banner_tween.tween_callback(banner.hide)


## 显示结算面板并暂停游戏；RETRY 获得焦点，回车确认（手势不参与菜单操作）
func show_result(victory: bool, location: String, isolated_encounter: bool = false) -> void:
	# 战斗控件统一隐藏，避免运行时新增节点盖住结算或接收点击。
	gameplay.hide()
	result_title.text = "VICTORY" if victory else "GAME OVER"
	result_title.add_theme_color_override("font_color", Color("#A7C8BD") if victory else SLATE.DANGER)
	result_location.text = location
	var result := RunStats.get_last_result()
	_result_snapshot = result
	var progress := int(result.get("progress", 0))
	var elapsed_ms := int(result.get("elapsed_ms", 0))
	var continued := bool(result.get("continued", false))
	var new_best := bool(result.get("new_best_kills", false))
	var milestone_limit := int(result.get("milestone_limit", 9))
	var practice := bool(result.get("practice", false)) or LevelManager.practice_mode
	%ProgressMetric.visible = not isolated_encounter
	%TimeMetric.visible = not isolated_encounter
	progress_value.text = "%d/%d" % [progress, milestone_limit]
	time_caption.text = "SESSION TIME" if continued else "TIME"
	%TimeValue.text = RunStats.format_time(elapsed_ms)
	%KillsValue.text = str(result.get("kills", 0))
	best_caption.text = "NEW BEST KILLS" if new_best else "BEST KILLS"
	best_caption.add_theme_color_override("font_color", Color("#A7C8BD") if new_best else SLATE.MUTED)
	best_value.text = str(result.get("best_kills", RunStats.best_kills))
	%BestMetric.visible = not practice
	_update_result_ranking_label(result)
	trophy.visible = victory
	if victory:
		AudioManager.stop_music()
		congrats_music.play()
	leaderboard_button.visible = not practice
	for button in [retry_button, title_button, leaderboard_button]:
		button.disabled = false
	retry_button.focus_neighbor_right = leaderboard_button.get_path() if leaderboard_button.visible else title_button.get_path()
	title_button.focus_neighbor_left = leaderboard_button.get_path() if leaderboard_button.visible else retry_button.get_path()
	result_panel.show()
	get_tree().paused = true
	retry_button.grab_focus.call_deferred()


func hide_result() -> void:
	if _leaderboard.is_open:
		_leaderboard.close()
	congrats_music.stop()
	result_panel.hide()
	_result_snapshot = {}
	if _banner_tween:
		_banner_tween.kill()
	banner.hide()
	if _save_notice_tween:
		_save_notice_tween.kill()
	_save_notice_plate.hide()
	gameplay.show()
	retry_button.disabled = false
	title_button.disabled = false

func _open_leaderboard() -> void:
	if not result_panel.visible or not leaderboard_button.visible or _leaderboard == null:
		return
	LeaderboardManager.select_ruleset(StageData.CURRENT_RULESET)
	_leaderboard.open()
	for button in [retry_button, title_button, leaderboard_button]:
		button.disabled = true

func _on_leaderboard_closed() -> void:
	if result_panel.visible and leaderboard_button.visible:
		for button in [retry_button, title_button, leaderboard_button]:
			button.disabled = false
		leaderboard_button.grab_focus.call_deferred()

func _refresh_result_ranking(_changed: Variant = null) -> void:
	if result_panel.visible and not _result_snapshot.is_empty():
		_update_result_ranking_label(_result_snapshot)


func _update_result_ranking_label(result: Dictionary) -> void:
	if bool(result.get("practice", false)) or LevelManager.practice_mode:
		ranking_label.text = "PRACTICE MODE - NOT RANKED"
		return
	if bool(result.get("continued", false)):
		ranking_label.text = "CONTINUED RUN - NOT RANKED"
		return
	var run_status := LeaderboardManager.get_run_status()
	var status := str(run_status.get("status", "NOT RANKED"))
	var status_text := _ranking_status_text(status)
	var rank := int(run_status.get("rank", 0))
	if rank > 0 and status in ["RANKED", "UPLOADED"]:
		status_text += "  #%d" % rank
	ranking_label.text = status_text


func _ranking_status_text(status: String) -> String:
	match status:
		"PREPARING": return "PREPARING"
		"RANKED": return "RANKED"
		"UPLOADING": return "UPLOADING"
		"UPLOADED": return "UPLOADED"
		"PENDING": return "PENDING SYNC"
		_: return "NOT RANKED"
