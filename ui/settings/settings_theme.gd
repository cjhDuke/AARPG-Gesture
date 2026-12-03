extends RefCounted
## Nearest-filtered slate theme shared by the migrated game menus.

const HEADING_FONT := preload("res://ui/fonts/slate_heading.tres")
const ACCENT := Color("#5A8C90")
const TEXT := Color("#CED6D8")
const MUTED := Color("#89979D")
const DANGER := Color("#C58183")
const SURFACE := Color("#202831")
const EDGE := Color("#505C66")
const BUTTON_SURFACE := Color("#30484D")
const SHADOW := Color("#10161E")
const OUTLINE := Color("#151C24")
const RECESS := Color("#19212A")
const FRAME_STEPS: Array[int] = [12, 12, 8, 8, 5, 5, 2, 2]
const PLATE_STEPS: Array[int] = [5, 5, 2, 2]

static var _theme: Theme
static var _panel: StyleBoxTexture
static var _inset: StyleBoxTexture
static var _marker_texture: ImageTexture


## Legacy swatch still used by the leaderboard in its original theme.
static func flat(color: Color, border: Color, width := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(width)
	style.anti_aliasing = false
	return style


static func panel() -> StyleBoxTexture:
	if _panel == null:
		var image := Image.create_empty(100, 90, false, Image.FORMAT_RGBA8)
		var frame := Rect2i(0, 0, 98, 88)
		_silhouette(image, Rect2i(Vector2i(2, 2), frame.size), FRAME_STEPS, SHADOW)
		_silhouette(image, frame, FRAME_STEPS, OUTLINE)
		_silhouette(image, frame.grow(-1), FRAME_STEPS, Color("#3D4D5B"))
		_silhouette(image, frame.grow(-3), FRAME_STEPS, Color("#19212B"))
		_silhouette(image, frame.grow(-4), FRAME_STEPS, SURFACE)
		# The repeatable edge band has one joint. Corners stay in the fixed slices.
		for right in [false, true]:
			for bottom in [false, true]:
				_draw_frame_joint(image, frame.size, right, bottom)
		image.fill_rect(Rect2i(16, 1, 10, 1), Color("#65747D"))
		image.fill_rect(Rect2i(50, 1, 3, 2), SHADOW)
		image.fill_rect(Rect2i(53, 2, 4, 2), EDGE)
		image.fill_rect(Rect2i(74, 1, 8, 1), Color("#64747E"))
		image.fill_rect(Rect2i(1, 10, 1, 14), Color("#64747E"))
		image.fill_rect(Rect2i(1, 56, 2, 4), EDGE)
		image.fill_rect(Rect2i(95, 31, 2, 4), EDGE)
		image.fill_rect(Rect2i(33, 85, 6, 1), EDGE)
		image.fill_rect(Rect2i(62, 85, 4, 1), Color("#171F29"))
		_panel = _slice(image, Vector2i(16, 13), Vector2i(12, 9), true)
	return _panel


static func inset() -> StyleBoxTexture:
	if _inset == null:
		_inset = _slice(_plate(RECESS, Color("#3D4A56"), Color("#28333D")), Vector2i(7, 6), Vector2i(6, 4))
	return _inset


static func add_focus_marker(button: Button) -> void:
	if _marker_texture == null:
		var image := Image.create_empty(5, 7, false, Image.FORMAT_RGBA8)
		for y in range(7):
			image.fill_rect(Rect2i(3 - absi(3 - y), y, 2, 1), TEXT)
		_marker_texture = ImageTexture.create_from_image(image)
	var marker := TextureRect.new()
	marker.name = "FocusMarker"
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	marker.texture = _marker_texture
	marker.visible = button.has_focus()
	button.add_child(marker)
	marker.anchor_top = 0.5
	marker.anchor_bottom = 0.5
	marker.offset_left = 8
	marker.offset_right = 13
	marker.offset_top = -4
	marker.offset_bottom = 3
	button.focus_entered.connect(marker.show)
	button.focus_exited.connect(marker.hide)


static func make_theme() -> Theme:
	if _theme != null:
		return _theme
	_theme = Theme.new()
	_theme.default_font = DungeonTheme.BODY_FONT
	_theme.default_font_size = 12
	_theme.set_font("font", "Button", HEADING_FONT)
	_theme.set_color("font_color", "Label", TEXT)
	_theme.set_color("font_shadow_color", "Label", Color.TRANSPARENT)
	_theme.set_stylebox("panel", "Panel", panel())
	_theme.set_stylebox("panel", "PanelContainer", panel())
	_set_buttons(_theme)
	_set_checkboxes(_theme)
	_set_line_edit(_theme)
	_set_slider(_theme)
	_set_scrollbar(_theme)
	return _theme


static func _set_checkboxes(theme: Theme) -> void:
	theme.set_icon("unchecked", "CheckBox", _checkbox_icon(false, false))
	theme.set_icon("checked", "CheckBox", _checkbox_icon(true, false))
	theme.set_icon("unchecked_disabled", "CheckBox", _checkbox_icon(false, true))
	theme.set_icon("checked_disabled", "CheckBox", _checkbox_icon(true, true))
	theme.set_constant("h_separation", "CheckBox", 5)


static func _checkbox_icon(checked: bool, disabled: bool) -> ImageTexture:
	var image := Image.create_empty(14, 14, false, Image.FORMAT_RGBA8)
	var outline := Rect2i(0, 0, 13, 13)
	_silhouette(image, Rect2i(1, 1, 13, 13), [1], SHADOW)
	_silhouette(image, outline, [1], OUTLINE)
	var border := EDGE if disabled or not checked else ACCENT
	_silhouette(image, outline.grow(-1), [1], border)
	image.fill_rect(Rect2i(2, 2, 9, 9), BUTTON_SURFACE if checked else RECESS)
	if checked:
		var ink := MUTED if disabled else TEXT
		for point in [Vector2i(3, 6), Vector2i(4, 7), Vector2i(5, 8), Vector2i(6, 7), Vector2i(7, 6), Vector2i(8, 5), Vector2i(9, 4)]:
			image.fill_rect(Rect2i(point, Vector2i(2, 2)), ink)
	return ImageTexture.create_from_image(image)


static func _silhouette(image: Image, rect: Rect2i, cuts: Array[int], color: Color) -> void:
	for row in range(rect.size.y):
		var distance := mini(row, rect.size.y - 1 - row)
		var cut := cuts[distance] if distance < cuts.size() else 0
		image.fill_rect(Rect2i(rect.position.x + cut, rect.position.y + row, rect.size.x - 2 * cut, 1), color)


static func _draw_frame_joint(image: Image, frame_size: Vector2i, right: bool, bottom: bool) -> void:
	var steel := Color("#485A68") if bottom else Color("#586C78")
	for block in [Rect2i(12, 1, 5, 3), Rect2i(8, 2, 4, 2), Rect2i(5, 4, 4, 2), Rect2i(2, 6, 4, 2), Rect2i(1, 8, 3, 4)]:
		var step: Rect2i = block
		if right:
			step.position.x = frame_size.x - step.end.x
		if bottom:
			step.position.y = frame_size.y - step.end.y
		image.fill_rect(step, steel)


static func _slice(image: Image, border: Vector2i, padding: Vector2i, tile_edges := false) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = ImageTexture.create_from_image(image)
	for side in [SIDE_LEFT, SIDE_RIGHT]:
		style.set_texture_margin(side, border.x)
		style.set_content_margin(side, padding.x)
	for side in [SIDE_TOP, SIDE_BOTTOM]:
		style.set_texture_margin(side, border.y)
		style.set_content_margin(side, padding.y)
	if tile_edges:
		style.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
		style.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	return style


static func _plate(body: Color, edge: Color, lip: Color) -> Image:
	var image := Image.create_empty(38, 19, false, Image.FORMAT_RGBA8)
	var rect := Rect2i(0, 0, 37, 17)
	_silhouette(image, Rect2i(Vector2i(1, 2), rect.size), PLATE_STEPS, SHADOW)
	_silhouette(image, rect, PLATE_STEPS, OUTLINE)
	_silhouette(image, rect.grow(-1), PLATE_STEPS, edge)
	var interior := Rect2i(2, 2, 33, 13)
	_silhouette(image, interior, PLATE_STEPS, body)
	image.fill_rect(Rect2i(5, 14, 27, 2), lip)
	image.fill_rect(Rect2i(7, 1, 4, 2), edge.lightened(0.19))
	image.fill_rect(Rect2i(26, 1, 4, 1), edge.lightened(0.15))
	return image


static func _button_plate(body: Color, edge: Color, lip: Color) -> StyleBoxTexture:
	return _slice(_plate(body, edge, lip), Vector2i(8, 7), Vector2i(7, 3))


static func _focus_style() -> StyleBoxTexture:
	var image := Image.create_empty(38, 19, false, Image.FORMAT_RGBA8)
	_silhouette(image, Rect2i(2, 2, 33, 13), PLATE_STEPS, Color("#547E824C"))
	image.fill_rect(Rect2i(6, 1, 5, 1), ACCENT)
	image.fill_rect(Rect2i(27, 1, 4, 1), ACCENT)
	image.fill_rect(Rect2i(1, 5, 1, 8), ACCENT)
	image.fill_rect(Rect2i(35, 5, 1, 8), ACCENT)
	return _slice(image, Vector2i(8, 7), Vector2i.ZERO)


static func _set_buttons(theme: Theme) -> void:
	var neutral := _button_plate(Color("#26313B"), Color("#4C5D6A"), Color("#1B252F"))
	var hover := _button_plate(Color("#303D48"), Color("#5C6F7B"), Color("#202C36"))
	var pressed := _button_plate(Color("#1F2931"), Color("#3D535D"), Color("#17212A"))
	var selected := _button_plate(BUTTON_SURFACE, ACCENT, Color("#243B41"))
	var selected_hover := _button_plate(Color("#365257"), Color("#638E91"), Color("#293E44"))
	var disabled := _button_plate(Color("#252D35"), Color("#38434D"), Color("#1E262F"))
	var focus := _focus_style()
	var variants: Array[StringName] = [&"Button", &"PrimaryAction", &"SecondaryAction", &"SettingsTab", &"SaveRow", &"SelectedSaveRow"]
	for variant in variants:
		if variant != &"Button":
			theme.set_type_variation(variant, &"Button")
		var highlighted := variant == &"PrimaryAction"
		var toggled := variant == &"SettingsTab"
		theme.set_stylebox("normal", variant, selected if highlighted else neutral)
		theme.set_stylebox("hover", variant, selected_hover if highlighted else hover)
		theme.set_stylebox("pressed", variant, selected if toggled else pressed)
		theme.set_stylebox("hover_pressed", variant, selected_hover if toggled else pressed)
		theme.set_stylebox("disabled", variant, disabled)
		theme.set_stylebox("focus", variant, focus)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			theme.set_color(state, variant, TEXT)
		theme.set_color("font_disabled_color", variant, MUTED)
	theme.set_stylebox("normal", "SelectedSaveRow", _button_plate(Color("#283742"), Color("#60878C"), Color("#202F38")))
	theme.set_stylebox("hover", "SelectedSaveRow", _button_plate(Color("#2C3C47"), Color("#688F93"), Color("#23333C")))


static func _set_line_edit(theme: Theme) -> void:
	theme.set_font("font", "LineEdit", DungeonTheme.BODY_FONT)
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("font_uneditable_color", "LineEdit", MUTED)
	theme.set_color("caret_color", "LineEdit", TEXT)
	theme.set_color("selection_color", "LineEdit", Color("#405A60"))
	theme.set_stylebox("normal", "LineEdit", inset())
	theme.set_stylebox("focus", "LineEdit", _focus_style())
	theme.set_stylebox("read_only", "LineEdit", _button_plate(RECESS, Color("#35404A"), SHADOW))


static func _track(fill: Color, highlight: Color) -> StyleBoxTexture:
	var image := Image.create_empty(16, 6, false, Image.FORMAT_RGBA8)
	_silhouette(image, Rect2i(0, 0, 16, 6), [2, 1], SHADOW)
	image.fill_rect(Rect2i(2, 1, 12, 3), fill)
	image.fill_rect(Rect2i(3, 1, 10, 1), highlight)
	return _slice(image, Vector2i(3, 2), Vector2i(0, 3))


static func _grabber(face: Color, edge: Color) -> ImageTexture:
	var image := Image.create_empty(11, 13, false, Image.FORMAT_RGBA8)
	_silhouette(image, Rect2i(0, 0, 11, 13), [2, 1], SHADOW)
	_silhouette(image, Rect2i(1, 1, 9, 10), [1], edge)
	image.fill_rect(Rect2i(2, 3, 7, 7), face)
	image.fill_rect(Rect2i(2, 2, 5, 1), edge.lightened(0.16))
	return ImageTexture.create_from_image(image)


static func _set_slider(theme: Theme) -> void:
	theme.set_stylebox("slider", "HSlider", _track(Color("#2C3944"), Color("#40505C")))
	theme.set_stylebox("grabber_area", "HSlider", _track(Color("#577580"), Color("#708C97")))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _track(Color("#52787D"), ACCENT))
	var focus := Image.create_empty(14, 8, false, Image.FORMAT_RGBA8)
	focus.fill_rect(Rect2i(0, 1, 1, 6), ACCENT)
	focus.fill_rect(Rect2i(1, 0, 3, 1), ACCENT)
	focus.fill_rect(Rect2i(13, 1, 1, 6), ACCENT)
	focus.fill_rect(Rect2i(10, 7, 3, 1), ACCENT)
	theme.set_stylebox("focus", "HSlider", _slice(focus, Vector2i(4, 2), Vector2i.ZERO))
	theme.set_icon("grabber", "HSlider", _grabber(Color("#57707D"), Color("#81939C")))
	theme.set_icon("grabber_highlight", "HSlider", _grabber(ACCENT, Color("#8AA4A8")))
	theme.set_icon("grabber_disabled", "HSlider", _grabber(Color("#35434D"), EDGE))


static func _scroll_piece(color: Color) -> StyleBoxTexture:
	var image := Image.create_empty(6, 8, false, Image.FORMAT_RGBA8)
	_silhouette(image, Rect2i(0, 0, 6, 8), [1], SHADOW)
	image.fill_rect(Rect2i(1, 1, 4, 6), color)
	return _slice(image, Vector2i(2, 3), Vector2i(3, 3))


static func _set_scrollbar(theme: Theme) -> void:
	theme.set_stylebox("scroll", "VScrollBar", _scroll_piece(RECESS))
	theme.set_stylebox("scroll_focus", "VScrollBar", _scroll_piece(EDGE))
	theme.set_stylebox("grabber", "VScrollBar", _scroll_piece(Color("#5B6C76")))
	theme.set_stylebox("grabber_highlight", "VScrollBar", _scroll_piece(ACCENT))
	theme.set_stylebox("grabber_pressed", "VScrollBar", _scroll_piece(Color("#3B666B")))
