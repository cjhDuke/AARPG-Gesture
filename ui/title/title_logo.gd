class_name TitleLogo extends Control
## PSIHAND 使用独立的方形点阵字。每个字母保留各自的入场和落地音效。
## 入场：字母逐个从上方落下并回弹，每落一个发一次 letter_landed；
## 全部落定后整体缓慢上下浮动（约 ±2 像素，周期 2 秒）并发出 intro_finished。
## 本节点处于暂停的场景树里，所以要挂在 ALWAYS 的父节点下（CanvasLayer 已是）。

signal letter_landed( index: int )
signal intro_finished

@export var text: String = "PSIHAND"
@export var font_size: int = 32
## 字母静止时的顶边 y
@export var rest_y: float = 30.0
@export var letter_gap: float = 6.0
@export var shadow_offset := Vector2(1, 2)
@export var face_color := Color("#D4D7CF")
@export var outline_color := Color("#141B23")
@export var shadow_color := Color("#465967")
@export var outline_size: int = 1

const FALLBACK_FONT := preload("res://ui/fonts/slate_heading.tres")
const GLYPH_HEIGHT := 8
## One bit per square. Keep letter strokes and counters aligned to this grid.
const GLYPHS := {
	"P": ["111111100", "111111110", "110000011", "110000011",
		"111111110", "111111100", "110000000", "110000000"],
	"S": ["011111110", "111111111", "110000000", "111111100",
		"011111110", "000000011", "111111111", "011111110"],
	"I": ["1111111", "1111111", "0011100", "0011100",
		"0011100", "0011100", "1111111", "1111111"],
	"H": ["110000011", "110000011", "110000011", "111111111",
		"111111111", "110000011", "110000011", "110000011"],
	"A": ["001111100", "011111110", "110000011", "110000011",
		"111111111", "111111111", "110000011", "110000011"],
	"N": ["110000011", "111000011", "111100011", "110110011",
		"110011011", "110001111", "110000111", "110000011"],
	"D": ["111111100", "111111110", "110000011", "110000011",
		"110000011", "110000011", "111111110", "111111100"],
}

const DROP_FROM_Y := -90.0
const DROP_TIME := 0.6
const DROP_STAGGER := 0.13
## TRANS_BOUNCE 的第一次触地发生在总时长的约 36% 处
const FIRST_IMPACT := 0.36
const FLOAT_AMPLITUDE := 2.0
const FLOAT_PERIOD := 2.0

var _holder: Control
var _letters: Array[Control] = []
var _float_t: float = 0.0
var _floating: bool = false
var _skipped: bool = false
var _intro_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder = Control.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child( _holder )
	_build()
	_center_wordmark()
	resized.connect(_center_wordmark)


func _process( delta: float ) -> void:
	if not _floating:
		return
	_float_t += delta
	_holder.position.y = roundf( sin( _float_t * TAU / FLOAT_PERIOD ) * FLOAT_AMPLITUDE )


## 下落动画期间按确认键（回车 / 空格）直接跳过
func _unhandled_input( event: InputEvent ) -> void:
	if _intro_tween != null and not _floating and event.is_action_pressed( "ui_accept" ):
		skip_intro()
		get_viewport().set_input_as_handled()


## 标题总宽度（屏幕像素），给外部对齐其他元素用
func get_text_width() -> float:
	var total := 0.0
	for ch in text:
		total += _advance(ch) + letter_gap
	return maxf(total - letter_gap, 0.0)


func play_intro() -> void:
	_floating = false
	_skipped = false
	_float_t = 0.0
	_holder.position.y = 0.0
	for l in _letters:
		l.position.y = DROP_FROM_Y
		l.visible = true
	var tw := create_tween()
	_intro_tween = tw
	tw.set_parallel( true )
	var k := 0
	for i in _letters.size():
		var l: Control = _letters[ i ]
		var delay := DROP_STAGGER * k
		tw.tween_property( l, "position:y", rest_y, DROP_TIME ) \
			.set_delay( delay ).set_trans( Tween.TRANS_BOUNCE ).set_ease( Tween.EASE_OUT )
		tw.tween_callback( letter_landed.emit.bind( i ) ).set_delay( delay + DROP_TIME * FIRST_IMPACT )
		k += 1
	tw.chain().tween_callback( _on_intro_done )


## 跳过下落动画：字母直接就位并发 intro_finished（按确认键跳过；动画已结束时无效）
func skip_intro() -> void:
	if _floating or _skipped:
		return
	_skipped = true
	if _intro_tween:
		_intro_tween.kill()
	_float_t = 0.0
	_holder.position.y = 0.0
	for l in _letters:
		l.position.y = rest_y
		l.visible = true
	_on_intro_done()


func _on_intro_done() -> void:
	_floating = true
	intro_finished.emit()


func _build() -> void:
	var x := 0.0
	for ch in text:
		if ch != " ":
			var letter := _make_letter(ch)
			letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
			letter.position = Vector2( x, DROP_FROM_Y )
			letter.visible = false
			_holder.add_child( letter )
			_letters.append( letter )
		x += _advance(ch) + letter_gap


func _center_wordmark() -> void:
	_holder.position.x = roundf((size.x - get_text_width() - shadow_offset.x) * 0.5)


func _pixel_size() -> int:
	return maxi(1, roundi(float(font_size) / GLYPH_HEIGHT))


func _make_letter(ch: String) -> Control:
	if GLYPHS.has(ch):
		var glyph := Glyph.new()
		glyph.rows = GLYPHS[ch]
		glyph.pixel_size = _pixel_size()
		glyph.size = Vector2(_advance(ch), GLYPH_HEIGHT * glyph.pixel_size)
		glyph.face_color = face_color
		glyph.outline_color = outline_color
		glyph.outline_size = outline_size
		glyph.shadow_color = shadow_color
		glyph.shadow_offset = shadow_offset
		return glyph
	var letter := Control.new()
	letter.add_child(_make_label(ch, shadow_color, shadow_offset))
	letter.add_child(_make_label(ch, face_color, Vector2.ZERO))
	return letter


func _make_label( ch: String, color: Color, offset: Vector2 ) -> Label:
	var l := Label.new()
	l.text = ch
	l.position = offset
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override( "font", FALLBACK_FONT )
	l.add_theme_font_size_override( "font_size", font_size )
	l.add_theme_color_override( "font_color", color )
	l.add_theme_color_override( "font_outline_color", outline_color )
	l.add_theme_constant_override( "outline_size", outline_size )
	return l


func _advance(ch: String) -> float:
	if GLYPHS.has(ch):
		return GLYPHS[ch][0].length() * _pixel_size()
	if ch == " ":
		return roundf( float( font_size ) * 0.4 )
	return roundf(FALLBACK_FONT.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)


class Glyph extends Control:
	var rows: Array
	var pixel_size: int
	var face_color: Color
	var outline_color: Color
	var outline_size: int
	var shadow_color: Color
	var shadow_offset: Vector2


	func _draw() -> void:
		_draw_pixels(shadow_color, shadow_offset, 0)
		_draw_pixels(outline_color, Vector2.ZERO, outline_size)
		_draw_pixels(face_color, Vector2.ZERO, 0)


	func _draw_pixels(color: Color, offset: Vector2, grow_by: int) -> void:
		var cell_size := Vector2(pixel_size, pixel_size)
		for y in rows.size():
			var row: String = rows[y]
			for x in row.length():
				if row[x] == "1":
					var cell := Rect2(Vector2(x, y) * pixel_size + offset, cell_size)
					draw_rect(cell.grow(grow_by), color)
