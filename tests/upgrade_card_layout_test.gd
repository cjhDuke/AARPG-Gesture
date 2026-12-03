extends Node

var _cards := 0
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error("UPGRADE CARD: " + message)


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	for id in Upgrades.all_ids():
		for level in range(1, Upgrades.max_level(id) + 1):
			await _exercise(id, level)
	await _exercise_selection()
	print("UPGRADE CARD LAYOUT checks=%d failures=%d" % [_cards, _failures])
	get_tree().quit(int(_failures != 0))


func _exercise(id: String, to_level: int) -> void:
	var menu := UpgradeMenu.new()
	var ids: Array[String] = [id, id, id]
	menu.setup(ids, {id: to_level - 1})
	add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	var viewport := get_viewport().get_visible_rect()
	var previous_right := 0.0
	var context := "%s LV%d" % [id, to_level]
	_check(menu.card_count() == 3 and menu.selected_index() == 1 and get_tree().paused,
		context + " starts with three cards, center focus and a paused game")
	for card in menu._cards:
		_cards += 1
		var bounds := card.get_global_rect()
		_check(viewport.encloses(bounds) and bounds.position.x >= previous_right, context + " fits the viewport")
		previous_right = bounds.end.x
		_check(_has_description(card, Upgrades.level_desc(id, to_level)), context + " shows the full actual effect")
	menu.abort()
	await get_tree().process_frame
	_check(not get_tree().paused, context + " releases its pause on abort")


func _exercise_selection() -> void:
	var menu := UpgradeMenu.new()
	var ids: Array[String] = ["pierce", "pool", "blast"]
	var applied: Array[String] = []
	menu.setup(ids, {})
	menu.chosen.connect(func(id: String) -> void: applied.append(id))
	add_child(menu)
	await get_tree().process_frame
	var cancel := InputEventKey.new()
	cancel.keycode = KEY_ESCAPE
	cancel.physical_keycode = KEY_ESCAPE
	cancel.pressed = true
	get_viewport().push_input(cancel, true)
	_check(get_tree().paused and not PauseMenu.is_paused, "Escape cannot stack the pause menu in a formal upgrade")
	var target := menu._cards[0].get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = target
	motion.global_position = target
	get_viewport().push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = target
	click.global_position = target
	click.pressed = true
	get_viewport().push_input(click, true)
	_check(applied.is_empty(), "Mouse confirmation is locked right after opening")
	click = click.duplicate() as InputEventMouseButton
	click.pressed = false
	get_viewport().push_input(click, true)
	await get_tree().create_timer(0.45).timeout
	click = click.duplicate() as InputEventMouseButton
	click.pressed = true
	get_viewport().push_input(click, true)
	get_viewport().push_input(click, true)
	_check(applied == ["pierce"] and not get_tree().paused, "Mouse applies the pointed-at upgrade once and resumes play")


func _has_description(card: Control, effect: String) -> bool:
	var bounds := Rect2(Vector2.ZERO, card.size)
	var includes_effect := false
	for child in card.get_children():
		if not child is Label:
			continue
		var label := child as Label
		if not bounds.encloses(label.get_rect()):
			return false
		if label.text != effect:
			continue
		includes_effect = true
		var shaped := TextParagraph.new()
		shaped.width = label.size.x
		shaped.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		shaped.add_string(label.text, label.get_theme_font("font"), label.get_theme_font_size("font_size"))
		if shaped.get_size().y > label.size.y or shaped.get_line_count() > 3 or label.clip_text:
			return false
	return includes_effect
