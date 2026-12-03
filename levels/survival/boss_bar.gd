class_name BossBar extends Control
## Compact three-phase Boss HUD. Only shown during the Boss encounter.

const SLATE := preload("res://ui/settings/settings_theme.gd")
const SEGMENTS: int = 3
const SEG_W: float = 44.0
const SEG_H: float = 7.0
const SEG_GAP: float = 3.0
const BAR_X: float = 5.0
const BAR_Y: float = 12.0
const HUD_SIZE := Vector2(150, 24)
const COL_BACK := SLATE.SHADOW
const COL_FULL := Color("#b568a3")
const COL_HURT := SLATE.TEXT
const COL_EDGE := SLATE.EDGE

var round_idx: int = 0
var seg_hp: int = 10
var seg_max: int = 10
var boss: WizardBoss
var _flash: float = 0.0
var _name: Label
var _hint: Label
var _core_count: Label


func _ready() -> void:
	size = HUD_SIZE
	theme = SLATE.make_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name = Label.new()
	_name.position = Vector2(5, 0)
	_name.size = Vector2(42, 10)
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name.add_theme_font_size_override("font_size", 8)
	_name.add_theme_color_override("font_outline_color", Color.BLACK)
	_name.add_theme_constant_override("outline_size", 3)
	add_child(_name)
	_hint = Label.new()
	_hint.position = Vector2(48, 0)
	_hint.size = Vector2(66, 10)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_font_size_override("font_size", 7)
	_hint.add_theme_color_override("font_color", SLATE.TEXT)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override("outline_size", 2)
	_hint.visible = false
	add_child(_hint)
	_core_count = Label.new()
	_core_count.position = Vector2(118, 0)
	_core_count.size = Vector2(27, 10)
	_core_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_core_count.add_theme_font_size_override("font_size", 7)
	_core_count.add_theme_color_override("font_color", SLATE.TEXT)
	_core_count.add_theme_color_override("font_outline_color", Color.BLACK)
	_core_count.add_theme_constant_override("outline_size", 2)
	_core_count.visible = false
	add_child(_core_count)
	_update_hint()


func set_hp(round_no: int, hp: int, hp_max: int) -> void:
	if round_no - 1 == round_idx and hp < seg_hp:
		_flash = 0.15
	round_idx = round_no - 1
	seg_hp = hp
	seg_max = maxi(hp_max, 1)
	_core_count.visible = round_no == 3
	if round_no == 3:
		var core_hits := 0
		if is_instance_valid(boss) and is_instance_valid(boss.current_form) and boss.current_form is WizardCoreForm:
			core_hits = boss.current_form.core_hits
		_core_count.text = "%d/2" % core_hits
	queue_redraw()


func _process(delta: float) -> void:
	_update_hint()
	if _flash > 0.0:
		_flash = maxf(_flash - delta, 0.0)
		queue_redraw()


func _update_hint() -> void:
	if is_instance_valid(boss):
		_name.text = boss.form_title()
	var show_hint := is_instance_valid(boss) and boss.active and boss.phase in [WizardBoss.Phase.SHIELD, WizardBoss.Phase.STUN]
	if not show_hint:
		_hint.visible = false
		return
	var raw_hint := boss.form_hint()
	match raw_hint:
		"STEP ON THE CRACKED STONE", "MOVE ONTO THE CRACKED STONE":
			_hint.text = "STEP ON STONE"
		"MOVE OFF THE CIRCLE":
			_hint.text = "MOVE OFF CIRCLE"
		"MOVE CLOSE TO SLASH":
			_hint.text = "CLOSE TO SLASH"
		_:
			_hint.text = raw_hint
	_hint.visible = not _hint.text.is_empty()


func _draw() -> void:
	var frame := Rect2(Vector2.ZERO, HUD_SIZE)
	draw_style_box(SLATE.inset(), frame)
	for slot in SEGMENTS:
		# Left to right, slots represent rounds 3, 2, 1; the current segment drains right to left.
		var r := SEGMENTS - 1 - slot
		var frac := 0.0
		if r > round_idx:
			frac = 1.0
		elif r == round_idx:
			frac = clampf(float(seg_hp) / float(seg_max), 0.0, 1.0)
		var x := BAR_X + slot * (SEG_W + SEG_GAP)
		var rect := Rect2(x, BAR_Y, SEG_W, SEG_H)
		draw_rect(rect, COL_BACK)
		if frac > 0.0:
			var col := COL_HURT if r == round_idx and _flash > 0.0 else COL_FULL
			draw_rect(Rect2(x + 1, BAR_Y + 1, (SEG_W - 2.0) * frac, SEG_H - 2.0), col)
		draw_rect(rect, COL_EDGE, false, 1.0)
