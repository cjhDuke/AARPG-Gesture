extends CanvasLayer
## 当前手势动作与恢复提示放在预览下方，暂停、标题和转场时收起。

const SKIN = preload("res://ui/settings/settings_theme.gd")
const PAD := Vector2(7, 3)
const READY_HOLD_MSEC := 1500
const LOST_HAND_DELAY_MSEC := 650
const WARNING := Color("#E2967A")

var _gi: Node
var _plate: Panel
var _label: Label
var _flash_text := ""
var _flash_until := 0
var _ready_until := 0
var _prev_calibrated := true
var _last_hand := 0


func _ready() -> void:
	_gi = get_parent()
	_plate = Panel.new()
	_plate.theme = SKIN.make_theme()
	_plate.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_plate.add_theme_stylebox_override("panel", SKIN.inset())
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.hide()
	add_child(_plate)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 10)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.position = PAD
	_plate.add_child(_label)


func flash_message(text: String, seconds: float) -> void:
	_flash_text = text
	_flash_until = Time.get_ticks_msec() + int(seconds * 1000.0)


func reset_activity() -> void:
	_flash_until = 0
	_ready_until = 0
	_last_hand = 0
	_prev_calibrated = not _gi.connected or _gi.calibrated


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _gi.connected and _gi.calibrated and not _prev_calibrated:
		_ready_until = now + READY_HOLD_MSEC
	_prev_calibrated = not _gi.connected or _gi.calibrated
	if _gi.connected and _gi.calibrated and _gi.hand_present:
		_last_hand = now

	var info := _current_info(now)
	var text: String = info[0]
	_plate.visible = not text.is_empty()
	if not _plate.visible:
		return
	_plate.position = Vector2(4, _gi.preview_bottom() + 2)
	if _label.text != text:
		_label.text = text
		_label.reset_size()
		_plate.size = _label.get_minimum_size() + PAD * 2.0
		_label.add_theme_color_override("font_color", info[1])


func _current_info(now: int) -> Array:
	if not _gi.is_play_overlay():
		return ["", SKIN.TEXT]
	if _gi.gesture_guidance:
		var recent: bool = _gi.used_hand_recently()
		var training: bool = _gi.is_training_overlay()
		if not _gi.connected and recent:
			return ["CAMERA DISCONNECTED", WARNING]
		if _gi.connected:
			if _gi.calibrating:
				return ["KEEP HAND OUT", SKIN.TEXT]
			if not _gi.calibrated and (recent or training):
				return ["HAND OUT + F3 TO CALIBRATE", WARNING]
			if _gi.calibrated and now < _ready_until:
				return ["READY - HAND IN", SKIN.ACCENT]
			if _gi.calibrated and not _gi.hand_present and (recent or training) and now - _last_hand >= LOST_HAND_DELAY_MSEC:
				return ["RETURN HAND TO FRAME", WARNING]
	if now < _flash_until:
		return [_flash_text, WARNING]
	return ["", SKIN.TEXT]
