extends CanvasLayer
## 手势调试面板：左上角小窗，显示识别画面和当前手势。
## 紧凑画面随当前训练或真实手势使用出现；完整模式可在游戏中主动查看调试数据。
## F1 在 紧凑 / 完整（带文字）/ 隐藏 之间切换，F2 切换阶段 0-3，F3 重新采集背景，F4 切换操作框位置，F5 开始/停止录像。

const PANEL_W := 110
const SKIN = preload("res://ui/settings/settings_theme.gd")
const COMPACT_SIZE := Vector2(48, 36)
const TRAINING_SIZE := Vector2(64, 48)
const FULL_IMAGE_SIZE := Vector2(PANEL_W, 80)
const FULL_SIZE := Vector2(PANEL_W, 124)
const EDGE_PAD := Vector2(3, 3)
enum Mode { COMPACT, FULL, HIDDEN }
const FONT_SIZE := 12
const STAGE_NAMES := ["RAW", "DIFF", "MASK", "MORPH"]

var _gi: Node
var _root: Control
var _image: TextureRect
var _placeholder: Label
var _line_gesture: Label
var _line_perf: Label
var _line_stage: Label
var _stage := 0
var _mode := Mode.COMPACT
var _bg: Panel


func _ready() -> void:
	_gi = get_parent()
	_root = Control.new()
	_root.theme = SKIN.make_theme()
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_root.position = Vector2(7, 7)
	_ignore(_root)
	add_child(_root)

	_bg = Panel.new()
	_bg.add_theme_stylebox_override("panel", SKIN.inset())
	_bg.position = -EDGE_PAD
	_ignore(_bg)
	_root.add_child(_bg)

	_image = TextureRect.new()
	_image.position = Vector2(0, 0)
	_image.size = Vector2(PANEL_W, 80)
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# 画面按窗口分辨率显示（项目拉伸模式是 canvas_items），用线性过滤
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_ignore(_image)
	_root.add_child(_image)

	_placeholder = _make_label(Vector2(0, 34), "NO CAMERA")
	_placeholder.size.x = PANEL_W
	_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_line_gesture = _make_label(Vector2(2, 80), "")
	_line_perf = _make_label(Vector2(2, 94), "")
	_line_stage = _make_label(Vector2(2, 108), "")

	_gi.state_updated.connect(_on_state)
	_gi.frame_updated.connect(_on_frame)
	_gi.connection_changed.connect(_on_connection)
	get_tree().scene_changed.connect(_apply_mode)
	_on_connection(_gi.connected)
	_refresh_stage()
	_apply_mode()


func _process(_delta: float) -> void:
	_update_visibility()


func overlay_bottom() -> float:
	return _root.position.y + _root.size.y + EDGE_PAD.y if _root.visible else 4.0


func _update_visibility() -> void:
	var guidance: bool = _gi.gesture_guidance and (_gi.is_training_overlay()
		or _gi.used_hand_recently() or _gi.calibrating)
	_root.visible = _gi.is_play_overlay() and (_mode == Mode.FULL
		or (_mode == Mode.COMPACT and guidance and _gi.connected and _image.texture != null))


func _apply_mode() -> void:
	var full := _mode == Mode.FULL
	var compact := TRAINING_SIZE if _gi.is_training_overlay() else COMPACT_SIZE
	_root.size = FULL_SIZE if full else compact
	_bg.size = _root.size + EDGE_PAD * 2.0
	_image.size = FULL_IMAGE_SIZE if full else compact
	_placeholder.visible = full and _image.texture == null
	_placeholder.text = "WAITING FOR FRAME" if _gi.connected else "NO CAMERA"
	for l in [_line_gesture, _line_perf, _line_stage]:
		l.visible = full
	_update_visibility()


func _ignore(c: Control) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.focus_mode = Control.FOCUS_NONE


func _make_label(pos: Vector2, text: String) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.add_theme_font_size_override("font_size", FONT_SIZE)
	_ignore(l)
	_root.add_child(l)
	return l


func _on_frame(texture: ImageTexture) -> void:
	if _gi.connected and _image.texture != texture:
		_image.texture = texture
		_apply_mode()


func _on_connection(connected: bool) -> void:
	if not connected:
		_image.texture = null
		_line_gesture.text = ""
		_line_perf.text = ""
	_apply_mode()


func _on_state(st: Dictionary) -> void:
	var g := str(st.get("gesture", "none")).to_upper()
	_line_gesture.text = "%s %.2f" % [g, float(st.get("open_ratio", 0.0))]
	_line_perf.text = "%dfps %.1fms" % [int(float(st.get("fps", 0.0))), float(st.get("proc_ms", 0.0))]
	_refresh_stage()


func _refresh_stage() -> void:
	var cal := ""
	if not _gi.last_state.is_empty() and not bool(_gi.last_state.get("calibrated", false)):
		cal = " !CAL"
	_line_stage.text = "S%d %s%s" % [_stage, STAGE_NAMES[_stage], cal]


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_F1:
			_mode = (_mode + 1) % Mode.size() as Mode
			_apply_mode()
		KEY_F2:
			_stage = (_stage + 1) % 4
			_gi.set_stage(_stage)
			_refresh_stage()
		KEY_F3:
			_gi.request_calibrate()
		KEY_F4:
			_gi.cycle_roi()
		KEY_F5:
			_gi.toggle_record()
