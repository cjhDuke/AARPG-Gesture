class_name WizardStoneForm extends WizardTrialForm
## 第一段：引导巨手砸中裂石台，打碎石甲后以近身挥拳持续施压。

const SLAB_CENTER := Vector2(256, 181)
const BOSS_CENTER := Vector2(256, 118)
const SLAB_SIZE := Vector2(112, 44)
const LOCK_TIME := 1.6
const TRACKING_TIME := 0.9
const SLAM_INTERVAL := 3.0
const PLAYER_BODY_OFFSET := Vector2(0, -14)
const PLAYER_RADIUS := 10.0
const SLAM_RADIUS := 37.0
const FIST_RADIUS := 30.0
const FIST_INTERVAL := 3.8
const FIST_WARNING := 0.78
const STONE_COLOR := Color("#56515a")
const CRACK_COLOR := Color("#d8f4ee")
const WARN_COLOR := Color("#f5b85b")
const SND_SLAM: AudioStream = preload("res://enemies/wizard_boss/boss_destroy.wav")
const SND_CRACK: AudioStream = preload("res://enemies/wizard_boss/boss_hurt.wav")

var stone_cracked: bool = false

var _attack_clock := 0.7
var _tracking := false
var _tracking_left := 0.0
var _locked := false
var _lock_left := 0.0
var _target := SLAB_CENTER
var _warning_pulse := 0.0
var _slam_flash := 0.0
var _fist_clock := 2.4
var _fist_windup := 0.0
var _fist_side := -1.0
var _fist_flash := 0.0


func _ready() -> void:
	z_index = 1
	queue_redraw()


func begin() -> void:
	super.begin()
	stone_cracked = false
	_attack_clock = 0.7
	_tracking = false
	_tracking_left = 0.0
	_locked = false
	_lock_left = 0.0
	_target = SLAB_CENTER
	_warning_pulse = 0.0
	_slam_flash = 0.0
	_fist_clock = 2.4
	_fist_windup = 0.0
	_fist_side = -1.0
	_fist_flash = 0.0
	queue_redraw()


func step(delta: float) -> void:
	if not running:
		return
	_warning_pulse += delta
	_slam_flash = maxf(_slam_flash - delta, 0.0)
	_fist_flash = maxf(_fist_flash - delta, 0.0)
	if stone_cracked:
		_step_fist(delta)
	else:
		_step_slam(delta)
	queue_redraw()


func _step_slam(delta: float) -> void:
	if _locked:
		_lock_left -= delta
		if _lock_left <= 0.0:
			_resolve_slam()
		return
	if _player_on_slab():
		_lock_on(SLAB_CENTER)
		return
	if _tracking:
		_target = _player_center()
		_tracking_left -= delta
		if _tracking_left <= 0.0:
			_lock_on(_target)
		return
	_attack_clock -= delta
	if _attack_clock <= 0.0:
		_begin_tracking()


func _begin_tracking() -> void:
	_tracking = true
	_tracking_left = TRACKING_TIME
	_target = _player_center()


func _lock_on(point: Vector2) -> void:
	if _locked:
		return
	_tracking = false
	_locked = true
	_target = point
	_lock_left = LOCK_TIME
	play_sound(SND_CRACK, -7.0)


func _resolve_slam() -> void:
	_locked = false
	_slam_flash = 0.42
	play_sound(SND_SLAM, -4.0)
	var center := _target + Vector2(0, -8)
	var body_center := player.global_position + PLAYER_BODY_OFFSET
	if body_center.distance_to(center) <= SLAM_RADIUS + PLAYER_RADIUS:
		hurt_player_from(center)
	if not stone_cracked and _target.distance_to(SLAB_CENTER) <= 1.0:
		stone_cracked = true
		armor_opened.emit()
		_fist_clock = 2.0
	else:
		_attack_clock = SLAM_INTERVAL


func _step_fist(delta: float) -> void:
	if _fist_windup > 0.0:
		_fist_windup -= delta
		if _fist_windup <= 0.0:
			_resolve_fist()
		return
	_fist_clock -= delta
	if _fist_clock <= 0.0:
		_fist_side *= -1.0
		_fist_windup = FIST_WARNING
		play_sound(SND_CRACK, -10.0)


func _resolve_fist() -> void:
	_fist_flash = 0.28
	var origin := BOSS_CENTER + Vector2(_fist_side * 30.0, 18.0)
	if (player.global_position + PLAYER_BODY_OFFSET).distance_to(origin) <= FIST_RADIUS + PLAYER_RADIUS:
		hurt_player_from(origin)
	_fist_clock = FIST_INTERVAL


func _player_center() -> Vector2:
	if not is_instance_valid(player):
		return SLAB_CENTER
	return player.global_position + PLAYER_BODY_OFFSET


func _player_on_slab() -> bool:
	if not is_instance_valid(player):
		return false
	var p := player.global_position
	return absf(p.x - SLAB_CENTER.x) <= SLAB_SIZE.x * 0.5 and absf(p.y - SLAB_CENTER.y) <= SLAB_SIZE.y * 0.5


func inspect_boomerang(_dart: Boomerang) -> void:
	pass


func hint(hand_mode: bool) -> String:
	if not stone_cracked:
		if _locked and _target.distance_to(SLAB_CENTER) <= 1.0:
			return "MOVE OFF THE CIRCLE"
		if _tracking:
			return "STEP ON THE CRACKED STONE" if hand_mode else "MOVE ONTO THE CRACKED STONE"
		return "STEP ON THE CRACKED STONE" if hand_mode else "MOVE ONTO THE CRACKED STONE"
	return "MOVE CLOSE TO SLASH"


func stop() -> void:
	super.stop()
	_locked = false
	_fist_windup = 0.0


func debug_advance() -> void:
	if not running or stone_cracked:
		return
	stone_cracked = true
	_locked = false
	_fist_windup = 0.0
	armor_opened.emit()
	queue_redraw()


func _draw() -> void:
	_draw_slab()
	if _slam_flash > 0.0:
		var flash_alpha := _slam_flash / 0.42
		_draw_pixel_ring(_target, 44.0 * (1.0 - flash_alpha * 0.28), Color(WARN_COLOR, flash_alpha), 4.0)
	if not stone_cracked:
		_draw_slam_warning()
	else:
		_draw_fist_warning()


func _draw_slab() -> void:
	var rect := Rect2(SLAB_CENTER - SLAB_SIZE * 0.5, SLAB_SIZE)
	draw_rect(rect.grow(3.0), Color("#272832"))
	draw_rect(rect, STONE_COLOR)
	draw_rect(Rect2(rect.position + Vector2(3, 3), rect.size - Vector2(6, 6)), Color("#625e63"))
	draw_rect(Rect2(rect.position + Vector2(4, 3), Vector2(rect.size.x - 8, 3)), Color("#aaa099", 0.68))
	# 规则的像素裂纹既能作为目标轮廓，也能在锁定时高亮。
	var c := CRACK_COLOR if _locked or stone_cracked else Color("#3a3942")
	var a := 0.92 if _locked or stone_cracked else 0.72
	draw_line(SLAB_CENTER + Vector2(-25, -12), SLAB_CENTER + Vector2(-13, -3), Color(c, a), 2.0)
	draw_line(SLAB_CENTER + Vector2(-13, -3), SLAB_CENTER + Vector2(-22, 10), Color(c, a), 2.0)
	draw_line(SLAB_CENTER + Vector2(-13, -3), SLAB_CENTER + Vector2(-3, 8), Color(c, a), 2.0)
	draw_line(SLAB_CENTER + Vector2(15, -13), SLAB_CENTER + Vector2(8, -4), Color(c, a), 2.0)
	draw_line(SLAB_CENTER + Vector2(8, -4), SLAB_CENTER + Vector2(22, 4), Color(c, a), 2.0)
	if stone_cracked:
		draw_line(SLAB_CENTER + Vector2(-31, 4), SLAB_CENTER + Vector2(-22, 8), Color("#272832"), 3.0)
		draw_line(SLAB_CENTER + Vector2(3, 12), SLAB_CENTER + Vector2(13, 15), Color("#272832"), 3.0)
		return
	var corners := rect.grow(7.0)
	var border := Color(WARN_COLOR, 0.42 + 0.17 * sin(_warning_pulse * 2.3))
	for x: float in [corners.position.x, corners.end.x - 2.0]:
		for y: float in [corners.position.y, corners.end.y - 2.0]:
			var left := x if x == corners.position.x else x - 6.0
			var top := y if y == corners.position.y else y - 6.0
			draw_rect(Rect2(left, y, 8, 2), border)
			draw_rect(Rect2(x, top, 2, 8), border)
	draw_rect(Rect2(SLAB_CENTER + Vector2(-4, -26), Vector2(8, 2)), WARN_COLOR)


func _draw_slam_warning() -> void:
	if not _tracking and not _locked:
		return
	var marker := _target
	if not _locked:
		var body := BOSS_CENTER
		# 虚线轨迹将地面标记与即将落下的巨手清晰连接。
		var count := 9
		for i in count:
			var t0 := float(i) / count
			var t1 := minf(t0 + 0.055, 1.0)
			draw_line(body.lerp(marker, t0).round(), body.lerp(marker, t1).round(), Color(WARN_COLOR, 0.8), 2.0)
		_draw_hand(marker, 0.78, WARN_COLOR)
	else:
		var edge := Color("#fff0b0") if sin(_warning_pulse * 8.0) >= 0.0 else WARN_COLOR
		_draw_pixel_ring(marker, SLAM_RADIUS, edge, 4.0)
		_draw_hand(marker, 0.95, Color("#fff0b0"))


func _draw_pixel_ring(center: Vector2, radius: float, color: Color, pixel_size: float) -> void:
	var grid := Vector2.ONE * 2.0
	var count := maxi(12, ceili(TAU * radius / 3.0))
	for i in count:
		var offset := Vector2.from_angle(TAU * i / count) * radius
		var point := center.round() + offset.snapped(grid)
		draw_rect(Rect2(point - Vector2.ONE * (pixel_size / 2.0), Vector2.ONE * pixel_size), color)


func _draw_hand(center: Vector2, scale: float, tint: Color) -> void:
	draw_set_transform(center + Vector2(0, -20), 0.0, Vector2(scale, scale))
	draw_rect(Rect2(-19, -16, 38, 26), Color("#493a38"))
	draw_rect(Rect2(-16, -14, 32, 21), Color(tint, 0.92))
	for i in 4:
		draw_rect(Rect2(-15 + i * 8, -23, 6, 11), Color(tint, 0.92))
	draw_rect(Rect2(-24, -8, 10, 14), Color(tint, 0.92))
	draw_set_transform(Vector2.ZERO)


func _draw_fist_warning() -> void:
	var origin := BOSS_CENTER + Vector2(_fist_side * 30.0, 18.0)
	if _fist_windup > 0.0:
		var edge := Color("#fff0b0") if sin(_warning_pulse * 12.0) >= 0.0 else WARN_COLOR
		_draw_pixel_ring(origin, FIST_RADIUS, edge, 4.0)
		_draw_hand(origin, 0.48, WARN_COLOR)
	if _fist_flash > 0.0:
		_draw_pixel_ring(origin, FIST_RADIUS * (1.0 - _fist_flash), Color(WARN_COLOR, _fist_flash / 0.28), 4.0)
