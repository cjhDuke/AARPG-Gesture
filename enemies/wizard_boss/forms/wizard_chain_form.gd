class_name WizardChainForm extends WizardTrialForm

const HANDS: Texture2D = preload("res://enemies/art_v2/boss_hand.png")
const CHAIN_X := [174.0, 338.0]
const CHAIN_Y_MIN := 120.0
const CHAIN_Y_MAX := 185.0
const OPENING_TIME := 3.0
const ATTACK_WARNING := 1.4
const ATTACK_DURATION := 0.48
const ATTACK_GAP := 0.52
const PSI_REWARD := 0.15
const ATTACK_EDGE_MARGIN := 4.0
const CHAIN_TEAL := Color(0.35, 0.59, 0.55, 1.0)
const CHAIN_TEAL_LIGHT := Color(0.57, 0.72, 0.61, 1.0)
const COPPER := Color(0.72, 0.39, 0.22, 1.0)
const WARM_GOLD := Color(0.96, 0.69, 0.32, 1.0)

var chains_cut: int = 0
var _cut := [false, false]
var _hands: Array[Sprite2D] = []
var _timer := OPENING_TIME
var _attack_side := 0
var _attacking := false
var _attack_elapsed := 0.0
var _attack_hit := false
var _anim_time := 0.0


func _ready() -> void:
	z_index = 1
	for side in 2:
		var hand := Sprite2D.new()
		hand.texture = HANDS
		hand.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		hand.hframes = 16
		hand.frame = 1
		hand.flip_h = side == 1
		hand.position = Vector2(CHAIN_X[side], 152.0)
		hand.z_index = 1
		add_child(hand)
		_hands.append(hand)
	queue_redraw()


func begin() -> void:
	super.begin()
	_timer = OPENING_TIME
	queue_redraw()


func step(delta: float) -> void:
	if not running:
		return
	_anim_time += delta
	if _attacking:
		_attack_elapsed += delta
		if not _attack_hit and _attack_elapsed >= ATTACK_WARNING:
			_attack_hit = true
			_resolve_attack()
		if _attack_elapsed >= ATTACK_WARNING + ATTACK_DURATION:
			_attacking = false
			_attack_side = _next_live_side(_attack_side)
			_timer = ATTACK_GAP
	else:
		_timer -= delta
		if _timer <= 0.0:
			if _has_live_chain():
				_start_attack()
			else:
				_timer = 0.0
	for side in 2:
		if is_instance_valid(_hands[side]):
			if _cut[side]:
				_hands[side].position = Vector2(CHAIN_X[side], 195.0 + minf(_anim_time * 24.0, 20.0))
			else:
				_hands[side].position.y = 152.0 + sin(_anim_time * 2.2 + side * PI) * 2.0
			_hands[side].frame = 1 if not (_attacking and side == _attack_side and _attack_elapsed >= ATTACK_WARNING) else 6
	queue_redraw()


func inspect_boomerang(dart: Boomerang) -> void:
	if not running or not is_instance_valid(dart) or dart.state != Boomerang.State.RETURN:
		return
	var from := to_local(dart.flight_start)
	var to := to_local(dart.global_position + Boomerang.SPRITE_OFFSET)
	for side in 2:
		if _cut[side]:
			continue
		if _chain_crossing_y(from, to, side) >= 0.0:
			_cut_chain(side)
			return


func hint(hand_mode: bool) -> String:
	if _attacking:
		var side_text := "LEFT" if _attack_side == 0 else "RIGHT"
		if _attack_elapsed >= ATTACK_WARNING:
			return "DODGE RIGHT" if _attack_side == 0 else "DODGE LEFT"
		return "MOVE OUT OF %s SIDE" % side_text
	if chains_cut < 2 and hand_mode:
		if _preview_chain() >= 0:
			return "OPEN HAND TO CUT"
		return "PAST THE CHAIN"
	if chains_cut < 2:
		if _preview_chain() >= 0:
			return "RELEASE L TO CUT"
		return "PAST THE CHAIN"
	return "BOTH CHAINS CUT"


func is_casting() -> bool:
	return _attacking


func stop() -> void:
	super.stop()
	for hand in _hands:
		if is_instance_valid(hand):
			hand.queue_free()
	_hands.clear()
	queue_redraw()


func debug_advance() -> void:
	for side in 2:
		if not _cut[side]:
			_cut_chain(side)
			return


func _cut_chain(side: int) -> void:
	if _cut[side]:
		return
	_cut[side] = true
	chains_cut += 1
	if _attacking and _attack_side == side:
		_attacking = false
		_attack_side = _next_live_side(side)
		_timer = ATTACK_GAP
		_attack_hit = true
	if is_instance_valid(_hands[side]):
		_hands[side].frame = 9
	if is_instance_valid(boss.controller):
		boss.controller.add_psi(PSI_REWARD)
	if chains_cut >= 2:
		stop()
	else:
		queue_redraw()
	strike_scored.emit()


func _start_attack() -> void:
	if not _has_live_chain():
		return
	if _cut[_attack_side]:
		_attack_side = _next_live_side(_attack_side)
	_attacking = true
	_attack_elapsed = 0.0
	_attack_hit = false


func _resolve_attack() -> void:
	if _cut[_attack_side] or not is_instance_valid(player) or player.is_dead:
		return
	var danger := _attack_rect(_attack_side)
	var player_center := to_local(player.global_position + Vector2(0.0, -10.0))
	if danger.has_point(player_center):
		hurt_player_from(to_global(danger.get_center()))


func _next_live_side(after: int) -> int:
	for offset in [1, 0]:
		var side: int = (after + offset) % 2
		if not _cut[side]:
			return side
	return after


func _attack_rect(side: int) -> Rect2:
	var arena := HandController.ARENA_RECT
	var midpoint := arena.position.x + arena.size.x * 0.5
	var top := arena.position.y + ATTACK_EDGE_MARGIN
	var height := arena.size.y - ATTACK_EDGE_MARGIN * 2.0
	if side == 0:
		var left := arena.position.x + ATTACK_EDGE_MARGIN
		return Rect2(left, top, midpoint - left, height)
	var right := arena.end.x - ATTACK_EDGE_MARGIN
	return Rect2(midpoint, top, right - midpoint, height)


func _chain_crossing_y(from: Vector2, to: Vector2, side: int) -> float:
	var delta_x := to.x - from.x
	if is_zero_approx(delta_x) or (from.x - CHAIN_X[side]) * (to.x - CHAIN_X[side]) > 0.0:
		return -1.0
	var crossing_y := lerpf(from.y, to.y, (CHAIN_X[side] - from.x) / delta_x)
	if crossing_y < CHAIN_Y_MIN or crossing_y > CHAIN_Y_MAX:
		return -1.0
	return crossing_y


func _has_live_chain() -> bool:
	return chains_cut < 2


func _preview_chain() -> int:
	var dart := _guided_dart()
	if not is_instance_valid(dart) or not is_instance_valid(player):
		return -1
	var from := to_local(dart.global_position + Boomerang.SPRITE_OFFSET)
	var to := to_local(player.global_position + Boomerang.SPRITE_OFFSET)
	for side in 2:
		if _cut[side]:
			continue
		if _chain_crossing_y(from, to, side) >= 0.0:
			return side
	return -1


func _draw() -> void:
	var preview := _preview_chain()
	for side in 2:
		var x: float = CHAIN_X[side]
		var color := COPPER if _cut[side] else CHAIN_TEAL
		if preview == side:
			color = WARM_GOLD
		# Block links and dark gaps keep the chain legible at native game resolution.
		for y in range(int(CHAIN_Y_MIN), int(CHAIN_Y_MAX), 8):
			var link_y := y + 1
			draw_rect(Rect2i(int(x) - 3, link_y, 6, 5), Color(0.24, 0.18, 0.29), true)
			draw_rect(Rect2i(int(x) - 2, link_y, 4, 3), color, true)
			draw_rect(Rect2i(int(x) - 5, link_y + 1, 2, 2), color.darkened(0.28), true)
			draw_rect(Rect2i(int(x) + 3, link_y + 1, 2, 2), color.darkened(0.28), true)
		_draw_anchor(Vector2(x, CHAIN_Y_MIN - 5.0), color)
		_draw_anchor(Vector2(x, CHAIN_Y_MAX + 5.0), color)
		if _cut[side]:
			_draw_pixel_slash(int(x) - 9, 147, COPPER)
			_draw_pixel_slash(int(x) + 2, 153, WARM_GOLD)
	# Predicted return route uses the projectile sprite center at both ends.
	var dart := _guided_dart()
	if is_instance_valid(dart) and is_instance_valid(player):
		var start := to_local(dart.global_position + Boomerang.SPRITE_OFFSET)
		var finish := to_local(player.global_position + Boomerang.SPRITE_OFFSET)
		var route_color := WARM_GOLD if preview >= 0 else CHAIN_TEAL_LIGHT
		_draw_pixel_route(start, finish, route_color, preview >= 0)
		if preview >= 0:
			var crossing_y := _chain_crossing_y(start, finish, preview)
			_draw_hit_marker(int(CHAIN_X[preview]), int(crossing_y))
	if _attacking and not _cut[_attack_side]:
		var danger := _attack_rect(_attack_side)
		var warning := _attack_elapsed < ATTACK_WARNING
		_draw_half_arena_warning(danger, warning)


func _guided_dart() -> Boomerang:
	if is_instance_valid(player):
		var abilities := player.get_node_or_null("Abilities") as PlayerAbilities
		if is_instance_valid(abilities):
			var dart := abilities.boomerang_instance
			if is_instance_valid(dart) and dart.state == Boomerang.State.GUIDED:
				return dart
	return null


func _draw_pixel_route(from: Vector2, to: Vector2, color: Color, is_hit: bool) -> void:
	var distance := from.distance_to(to)
	if distance < 1.0:
		return
	var direction := (to - from) / distance
	var length := 3.0 if is_hit else 2.0
	var gap := 5.0 if is_hit else 7.0
	var cursor := 0.0
	while cursor < distance:
		var point := from + direction * cursor
		var pixel := Vector2i(roundi(point.x), roundi(point.y))
		var size := Vector2i(3, 3) if is_hit else Vector2i(2, 2)
		draw_rect(Rect2i(pixel - size / 2, size), color, true)
		cursor += length + gap


func _draw_anchor(center: Vector2, color: Color) -> void:
	var x := int(center.x)
	var y := int(center.y)
	draw_rect(Rect2i(x - 5, y - 3, 10, 6), Color(0.24, 0.18, 0.29), true)
	draw_rect(Rect2i(x - 3, y - 1, 6, 2), color, true)
	draw_rect(Rect2i(x - 1, y - 3, 2, 6), color.darkened(0.25), true)


func _draw_pixel_slash(x: int, y: int, color: Color) -> void:
	for step in 5:
		draw_rect(Rect2i(x + step * 2, y + step * 2, 3, 2), color, true)


func _draw_hit_marker(x: int, y: int) -> void:
	# A gold, square burst makes a predicted chain hit unmistakable.
	draw_rect(Rect2i(x - 6, y - 2, 13, 5), Color(0.26, 0.18, 0.13), true)
	draw_rect(Rect2i(x - 2, y - 6, 5, 13), Color(0.26, 0.18, 0.13), true)
	draw_rect(Rect2i(x - 4, y - 1, 9, 3), WARM_GOLD, true)
	draw_rect(Rect2i(x - 1, y - 4, 3, 9), WARM_GOLD, true)


func _draw_half_arena_warning(danger: Rect2, warning: bool) -> void:
	var left := int(danger.position.x)
	var top := int(danger.position.y)
	var right := int(danger.end.x)
	var bottom := int(danger.end.y)
	var amber := WARM_GOLD
	if warning:
		# Sparse edge ticks and a narrow center stripe signal the coming sweep.
		for y in range(top + 4, bottom, 16):
			draw_rect(Rect2i(left, y, 4, 5), amber, true)
			draw_rect(Rect2i(right - 4, y + 8, 4, 5), amber, true)
		var mid_x := int(danger.get_center().x)
		for y in range(top + 5, bottom, 12):
			draw_rect(Rect2i(mid_x - 2, y, 4, 3), Color(0.55, 0.34, 0.21), true)
	else:
		# The full collision half remains visibly dangerous; the block edge shows sweep progress.
		var progress := clampf((_attack_elapsed - ATTACK_WARNING) / ATTACK_DURATION, 0.0, 1.0)
		var sweep_x := int(lerpf(float(left), float(right), progress)) if _attack_side == 0 else int(lerpf(float(right), float(left), progress))
		for y in range(top, bottom, 8):
			var offset := 0 if (y / 8) % 2 == 0 else 8
			for x in range(left + offset, right, 16):
				draw_rect(Rect2i(x, y, mini(8, right - x), 4), Color(0.48, 0.28, 0.19), true)
		for y in range(top, bottom, 16):
			draw_rect(Rect2i(sweep_x - 3, y, 6, 8), amber, true)
	# Broken perimeter dashes frame the exact same half-arena collision region.
	for x in range(left, right, 12):
		draw_rect(Rect2i(x, top, 6, 2), amber, true)
		draw_rect(Rect2i(x, bottom - 2, 6, 2), amber, true)
	for y in range(top, bottom, 12):
		draw_rect(Rect2i(left, y, 2, 6), amber, true)
		draw_rect(Rect2i(right - 2, y, 2, 6), amber, true)
