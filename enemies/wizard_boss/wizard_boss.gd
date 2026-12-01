class_name WizardBoss extends Node2D
## 三相巫师 Boss。形态规则由 WizardTrialForm 实例承载；本类统一管理转场、血条、受击与死亡。

signal hp_changed(round_no: int, seg_hp: int, seg_max: int)
signal segment_cleared(segment: int)
signal defeated

enum Phase { ENTER, SHIELD, STUN, DYING, DEAD }

const CLOAK: Texture2D = preload("res://enemies/art_v2/boss_cloak_actions.png")
const HANDS: Texture2D = preload("res://enemies/art_v2/boss_hand.png")
const SND_HURT: AudioStream = preload("res://enemies/wizard_boss/boss_hurt.wav")
const SND_DESTROY: AudioStream = preload("res://enemies/wizard_boss/boss_destroy.wav")
const BODY_RADIUS := 24.0
const ROUNDS := 3
const FORM_CHANGE_TIME := 1.0
const FORM_NAMES := ["STONE", "HANDS", "CORE"]
const FORM_INTROS := ["LEAD THE SLAM TO THE CRACKED STONE", "SEND THE BOOMERANG PAST THE CHAIN", "STEP OFF THE MARKED LINE"]
const FORM_POSITIONS := [Vector2(256, 118), Vector2(256, 124), Vector2(256, 103)]
const CLOAK_SCALES := [1.0, 1.18, 1.42]
const FORM_SCRIPTS := [
	preload("res://enemies/wizard_boss/forms/wizard_stone_form.gd"),
	preload("res://enemies/wizard_boss/forms/wizard_chain_form.gd"),
	preload("res://enemies/wizard_boss/forms/wizard_core_form.gd"),
]
const DEATH_TIME := 1.5
const DEATH_BIG_BOOM := 1.1
const CORE_HIT_FLASH_TIME := 0.42

@export_category("Health")
@export var segment_hp: int = 10

var phase: Phase = Phase.ENTER
var round_idx := 0
var seg_hp := 10
var active := true
var controller: HandController
var current_form: WizardTrialForm

var _player: Player
var _enter_left := 0.0
var _anim_t := 0.0
var _fall_t := 1.0
var _flash_left := 0.0
var _core_hit_flash_left: float = 0.0
var _dying_t := 0.0
var _small_boom_t := 0.0
var _boomed := false
var _cloak: Sprite2D
var _hand_l: Sprite2D
var _hand_r: Sprite2D
var _over: Node2D
var _hurt: HurtBox
var _audio: AudioStreamPlayer

var vulnerable: bool:
	get:
		return phase == Phase.STUN and _fall_t >= 1.0

static func spawn(parent: Node, ctrl: HandController) -> WizardBoss:
	var boss := WizardBoss.new()
	boss.controller = ctrl
	parent.add_child(boss)
	return boss


func _ready() -> void:
	add_to_group("wizard_boss")
	_player = PlayerManager.player
	seg_hp = segment_hp
	z_index = 2
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	process_physics_priority = 1
	_build_nodes()
	_begin_transition()
	hp_changed.emit(round_idx + 1, seg_hp, segment_hp)


func _build_nodes() -> void:
	_cloak = Sprite2D.new()
	_cloak.texture = CLOAK
	_cloak.hframes = 10
	_cloak.position = Vector2(0, -7)
	add_child(_cloak)
	_hand_l = _make_hand(false)
	_hand_r = _make_hand(true)
	_over = Node2D.new()
	_over.draw.connect(_draw_over)
	add_child(_over)
	_hurt = HurtBox.new()
	_hurt.collision_layer = 256
	_hurt.collision_mask = 0
	_hurt.monitoring = false
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = BODY_RADIUS
	shape.shape = circle
	_hurt.add_child(shape)
	add_child(_hurt)
	_hurt.Damaged.connect(_on_damaged)
	_audio = AudioStreamPlayer.new()
	_audio.bus = &"SFX"
	add_child(_audio)


func _make_hand(flip: bool) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = HANDS
	sprite.hframes = 16
	sprite.frame = 1
	sprite.flip_h = flip
	add_child(sprite)
	return sprite


func form_title() -> String:
	return FORM_NAMES[round_idx]


func form_hint() -> String:
	if not is_instance_valid(current_form):
		return FORM_INTROS[round_idx]
	return current_form.hint(is_instance_valid(controller) and controller.uses_hand_controls())


func phase_name() -> String:
	return Phase.keys()[phase]


func body_center() -> Vector2:
	return global_position


func melee_distance(from: Vector2) -> float:
	return maxf(from.distance_to(global_position) - BODY_RADIUS, 0.0)


func total_hp() -> int:
	return (ROUNDS - 1 - round_idx) * segment_hp + seg_hp


func freeze() -> void:
	active = false
	_core_hit_flash_left = 0.0
	if is_instance_valid(current_form):
		current_form.stop()


func cleanup() -> void:
	active = false
	_core_hit_flash_left = 0.0
	phase = Phase.DEAD
	_discard_form()
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group("boss_fx"):
			if node != self:
				node.queue_free()
		queue_free()


func debug_advance_form() -> void:
	if active and is_instance_valid(current_form):
		current_form.debug_advance()


func on_fireball_hit() -> void:
	if active and current_form is WizardCoreForm:
		var hp_before := seg_hp
		current_form.fireball_returned()
		if seg_hp < hp_before:
			_core_hit_flash_left = CORE_HIT_FLASH_TIME
			_over.queue_redraw()


func _begin_transition() -> void:
	_core_hit_flash_left = 0.0
	_over.z_index = 2 if round_idx == 2 else 0
	phase = Phase.ENTER
	_enter_left = FORM_CHANGE_TIME
	position = FORM_POSITIONS[round_idx]
	if round_idx == 0:
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, FORM_CHANGE_TIME * 0.65)


func _start_form() -> void:
	phase = Phase.SHIELD
	var form := FORM_SCRIPTS[round_idx].new() as WizardTrialForm
	form.boss = self
	form.player = _player
	form.add_to_group("boss_fx")
	form.armor_opened.connect(_open_stone_armor)
	form.strike_scored.connect(_score_form_strike)
	current_form = form
	get_parent().add_child(form)
	form.begin()


func _open_stone_armor() -> void:
	if not active or round_idx != 0 or phase != Phase.SHIELD:
		return
	phase = Phase.STUN
	_fall_t = 1.0
	BossExplosion.spawn(get_parent(), global_position, 0.62, 0.36, Color("#ecce9e"))
	_play(SND_DESTROY, -8.0, 1.35, 0.4)


func _score_form_strike() -> void:
	if not active or round_idx == 0 or phase != Phase.SHIELD:
		return
	seg_hp = maxi(seg_hp - ceili(float(segment_hp) * 0.5), 0)
	_flash_left = 0.16
	hp_changed.emit(round_idx + 1, seg_hp, segment_hp)
	if seg_hp == 0:
		_segment_cleared()


func _on_damaged(hit_box: HitBox) -> void:
	if not active or round_idx != 0 or not vulnerable or phase == Phase.DYING or phase == Phase.DEAD:
		return
	seg_hp = maxi(seg_hp - hit_box.damage, 0)
	_flash_left = 0.12
	_play(SND_HURT)
	hp_changed.emit(round_idx + 1, seg_hp, segment_hp)
	if seg_hp == 0:
		_segment_cleared()


func _segment_cleared() -> void:
	segment_cleared.emit(round_idx + 1)
	_discard_form()
	if round_idx == ROUNDS - 1:
		_die()
		return
	round_idx += 1
	seg_hp = segment_hp
	hp_changed.emit(round_idx + 1, seg_hp, segment_hp)
	_begin_transition()


func _discard_form() -> void:
	if is_instance_valid(current_form):
		current_form.stop()
		current_form.queue_free()
	current_form = null


func _physics_process(delta: float) -> void:
	if not active or not is_instance_valid(current_form):
		return
	var form := current_form
	form.step(delta)
	if round_idx == 0 or current_form != form or not active:
		return
	for child in get_parent().get_children():
		if child is Boomerang and (child.state == Boomerang.State.GUIDED or child.state == Boomerang.State.RETURN):
			form.inspect_boomerang(child)
			if current_form != form:
				return


func _process(delta: float) -> void:
	_anim_t += delta
	_flash_left = maxf(_flash_left - delta, 0.0)
	_core_hit_flash_left = maxf(_core_hit_flash_left - delta, 0.0)
	if active and phase == Phase.ENTER:
		_enter_left -= delta
		if _enter_left <= 0.0:
			_start_form()
	elif active and phase == Phase.DYING:
		_update_dying(delta)
	_update_visuals()
	_update_form_pose()
	_over.queue_redraw()


func _update_visuals() -> void:
	var frame: int = [1, 2, 3, 2][int(_anim_t * 5.0) % 4]
	if phase == Phase.ENTER and _anim_t < FORM_CHANGE_TIME * 0.25:
		frame = 0
	elif phase == Phase.STUN:
		frame = 6 if _fall_t >= 1.0 else 5
	elif phase == Phase.DYING:
		frame = 8 if _dying_t < 0.55 else 9
	if phase != Phase.DYING and _flash_left > 0.0:
		frame = 7
	_cloak.frame = frame
	var shake := Vector2.ZERO
	if phase == Phase.DYING:
		shake = Vector2(randf_range(-2, 2), randf_range(-1, 1))
	elif phase == Phase.STUN:
		shake = Vector2(sin(_anim_t * 25.0) * 0.8, 0)
	_cloak.position = Vector2(0, -7) + shake
	_cloak.modulate = Color(2.2, 2.2, 2.2) if _flash_left > 0.0 else (Color(0.8, 0.8, 0.9) if phase == Phase.STUN else Color.WHITE)
	var bob := sin(_anim_t * 3.0) * 2.0
	var left_position := Vector2(-40, 8 + bob)
	var right_position := Vector2(40, 8 - bob)
	var hand_frame: int = [1, 3, 1, 4][int(_anim_t * 5.0) % 4]
	if phase == Phase.STUN:
		left_position = Vector2(-36, 24)
		right_position = Vector2(36, 24)
		hand_frame = 0 if _fall_t >= 1.0 else 9
	elif phase == Phase.DYING:
		left_position = Vector2(-39, 19)
		right_position = Vector2(39, 19)
		hand_frame = 11 if _dying_t < 0.55 else 14
	_hand_l.position = left_position + shake
	_hand_r.position = right_position + shake
	_hand_l.frame = hand_frame
	_hand_r.frame = hand_frame


func _update_form_pose() -> void:
	_cloak.scale = Vector2.ONE * CLOAK_SCALES[round_idx]
	_cloak.position = (_cloak.position + Vector2(0, 15 if round_idx == 2 else 0)).round()
	if _boomed:
		return
	_hand_l.visible = round_idx != 1
	_hand_r.visible = round_idx != 1
	var casting := false
	if current_form is WizardChainForm:
		casting = current_form.is_casting()
	elif current_form is WizardCoreForm:
		casting = current_form.is_casting()
	if casting and _flash_left <= 0.0:
		_cloak.frame = 4
	if round_idx != 2:
		return
	_hand_l.scale = Vector2.ONE * 1.28
	_hand_r.scale = _hand_l.scale
	var lift := Vector2(0, -14 if casting else -2)
	_hand_l.position = (_hand_l.position + Vector2(-14, 0) + lift).round()
	_hand_r.position = (_hand_r.position + Vector2(14, 0) + lift).round()
	if casting:
		_hand_l.frame = 5
		_hand_r.frame = 5


func _draw_over() -> void:
	if _core_hit_flash_left > 0.0:
		var life := _core_hit_flash_left / CORE_HIT_FLASH_TIME
		var intensity := sqrt(life)
		var radius := roundf(8.0 + (1.0 - life) * 7.0)
		var center := Vector2(0.0, 4.0)
		var top := center - Vector2(0, radius)
		var diamond := PackedVector2Array([top, center + Vector2(radius, 0), center + Vector2(0, radius), center - Vector2(radius, 0), top])
		_over.draw_polyline(diamond, Color(0.07, 0.20, 0.31, intensity), 4.0)
		_over.draw_polyline(diamond, Color(0.62, 0.94, 1.0, intensity), 2.0)
		_over.draw_rect(Rect2(center - Vector2(2, 2), Vector2(4, 4)), Color(1.0, 0.93, 0.65, intensity))
		if phase == Phase.DYING:
			_over.draw_rect(Rect2(center + Vector2(-radius, -radius), Vector2(3, 2)), Color(1.0, 0.88, 0.48, intensity))
			_over.draw_rect(Rect2(center + Vector2(radius - 3, radius - 2), Vector2(3, 2)), Color(1.0, 0.88, 0.48, intensity))
	if current_form is WizardCoreForm and current_form.is_casting():
		for hand in [_hand_l, _hand_r]:
			var hand_position: Vector2 = hand.position
			var spark := hand_position + Vector2(0, -19)
			_over.draw_rect(Rect2(spark + Vector2(-3, -1), Vector2(6, 3)), Color("#7c4092"))
			_over.draw_rect(Rect2(spark + Vector2(-1, -4), Vector2(2, 8)), Color("#cc83ce"))
			_over.draw_rect(Rect2(spark + Vector2(-1, -1), Vector2(2, 2)), Color("#f5ce8b"))
		return
	if round_idx != 0:
		return
	if phase == Phase.STUN:
		for side in [-1.0, 1.0]:
			var anchor := Vector2(side * 34.0, 20.0)
			var tip := anchor + Vector2(-side * 8.0, 0.0)
			_over.draw_line(anchor + Vector2(0, -5), tip, DungeonTheme.PSI, 2.0)
			_over.draw_line(tip, anchor + Vector2(0, 5), DungeonTheme.PSI, 2.0)
		return
	for side in [-1.0, 1.0]:
		_over.draw_set_transform(Vector2.ZERO, 0.0, Vector2(side, 1.0))
		_over.draw_rect(Rect2(10, 0, 16, 17), Color("#382e3a"))
		_over.draw_rect(Rect2(4, 11, 18, 14), Color("#382e3a"))
		_over.draw_rect(Rect2(0, 20, 14, 8), Color("#382e3a"))
		_over.draw_rect(Rect2(13, 2, 11, 11), Color("#706977"))
		_over.draw_rect(Rect2(7, 13, 12, 8), Color("#635963"))
		_over.draw_rect(Rect2(0, 22, 11, 4), Color("#514756"))
		_over.draw_rect(Rect2(13, 2, 11, 2), Color("#b1a294"))
		_over.draw_rect(Rect2(7, 13, 10, 2), Color("#948584"))
	_over.draw_set_transform(Vector2.ZERO)


func _die() -> void:
	phase = Phase.DYING
	_dying_t = 0.0
	_small_boom_t = 0.0
	_boomed = false
	_hurt.set_deferred("monitorable", false)
	_discard_form()
	for node in get_tree().get_nodes_in_group("boss_fx"):
		if node != self:
			node.queue_free()
	z_index = 4
	_play(SND_DESTROY)


func _update_dying(delta: float) -> void:
	_dying_t += delta
	_small_boom_t -= delta
	if _small_boom_t <= 0.0 and _dying_t < DEATH_BIG_BOOM:
		_small_boom_t = 0.12
		var offset := Vector2(randf_range(-26, 26), randf_range(-30, 24))
		BossExplosion.spawn(get_parent(), global_position + offset, randf_range(0.35, 0.7), 0.35)
	if not _boomed and _dying_t >= DEATH_BIG_BOOM:
		_boomed = true
		BossExplosion.spawn(get_parent(), global_position, 2.0, 0.5, Color(1.0, 0.9, 1.0))
		_cloak.visible = false
		_hand_l.visible = false
		_hand_r.visible = false
	if _dying_t >= DEATH_TIME:
		phase = Phase.DEAD
		defeated.emit()


func _play(stream: AudioStream, volume_db: float = 0.0, pitch: float = 1.0, stop_after: float = 0.0) -> void:
	_audio.stream = stream
	_audio.volume_db = volume_db
	_audio.pitch_scale = pitch
	_audio.play()
	if stop_after > 0.0:
		get_tree().create_timer(stop_after).timeout.connect(func() -> void:
			if is_instance_valid(_audio) and _audio.stream == stream:
				_audio.stop())
