class_name WizardCoreForm
extends WizardTrialForm
## 终段：先以光束封锁路线，再发射可由回旋镖反弹的慢速巫火。

const CORE_CENTER := Vector2( 256.0, 103.0 )
const FIRST_BEAM_WARNING : float = 1.8
const ENRAGED_BEAM_WARNING : float = 1.55
const BEAM_GAP : float = 0.55
const FIREBALL_WINDUP : float = 1.15
const FIREBALL_SPEED : float = 56.0
const FIREBALL_RADIUS : float = 12.0
const SWEEP_RADIUS : float = 22.0

enum CastState { IDLE, BEAMS, WINDUP, ORB }

var core_hits: int = 0
var _state: CastState = CastState.IDLE
var _timer: float = 0.0
var _beam_index: int = 0
var _beams: Array[BossBeam] = []
var _orb: CoreFireball
var _orb_target: Vector2 = CORE_CENTER
var _visual_time: float = 0.0


func begin() -> void:
	super.begin()
	z_index = 3
	position = Vector2.ZERO
	core_hits = 0
	_state = CastState.IDLE
	_timer = 0.0
	_beam_index = 0
	_beams.clear()
	_orb = null
	queue_redraw()


func step( delta: float ) -> void:
	if not running:
		return
	for i in range( _beams.size() - 1, -1, -1 ):
		if not is_instance_valid( _beams[i] ) or _beams[i].is_queued_for_deletion():
			_beams.remove_at( i )
	_visual_time += delta
	match _state:
		CastState.IDLE:
			_timer += delta
			if _timer >= 0.65:
				_start_beam_sequence()
		CastState.BEAMS:
			_timer += delta
			if _beam_index == 0 and _beams.is_empty():
				if core_hits > 0:
					_beam_index = 1
					_timer = -BEAM_GAP
				else:
					_start_windup()
			elif _beam_index == 1 and _timer >= 0.0:
				_beam_index = 2
				_timer = 0.0
				_spawn_beam( true )
			elif _beam_index == 2 and _beams.is_empty():
				_start_windup()
		CastState.WINDUP:
			_timer += delta
			if _timer >= FIREBALL_WINDUP:
				_launch_orb()
		CastState.ORB:
			if not is_instance_valid( _orb ) or _orb.is_queued_for_deletion():
				_orb = null
				_start_beam_sequence()
	queue_redraw()


func inspect_boomerang( dart: Boomerang ) -> void:
	if not running or _state != CastState.ORB or not is_instance_valid( _orb ) or _orb.reflected or _orb._gone:
		return
	if dart.state != Boomerang.State.GUIDED and dart.state != Boomerang.State.RETURN:
		return
	var nearest := Geometry2D.get_closest_point_to_segment( _orb.global_position, dart.flight_start, dart.global_position + Boomerang.SPRITE_OFFSET )
	if nearest.distance_squared_to( _orb.global_position ) <= SWEEP_RADIUS * SWEEP_RADIUS:
		_orb.reflect_from_boomerang()


func hint( hand_mode: bool ) -> String:
	match _state:
		CastState.BEAMS:
			return "DODGE BEAM"
		CastState.WINDUP:
			return "FIRE INCOMING"
		CastState.ORB:
			if is_instance_valid( _orb ) and _orb.reflected:
				return "FIRE RETURNING"
			return "FIST TO DEFLECT" if hand_mode else "HOLD L + ARROWS"
		_:
			return "DODGE BEAM"


func stop() -> void:
	super.stop()
	for beam in _beams:
		if is_instance_valid( beam ) and not beam.is_queued_for_deletion():
			beam.cancel()
	_beams.clear()
	if is_instance_valid( _orb ) and not _orb.is_queued_for_deletion():
		_orb.destroy_by_player()
	_orb = null
	_state = CastState.IDLE


func debug_advance() -> void:
	if not running:
		return
	if _state == CastState.ORB and is_instance_valid( _orb ) and not _orb.reflected:
		_orb.reflect_from_boomerang()
		_orb.global_position = CORE_CENTER
		_orb._physics_process( 0.0 )
	else:
		for beam in _beams:
			if is_instance_valid( beam ) and not beam.is_queued_for_deletion():
				beam.cancel()
		_beams.clear()
		if is_instance_valid( _orb ) and not _orb.is_queued_for_deletion():
			_orb.destroy_by_player()
		_orb = null
		core_hits += 1
		_state = CastState.IDLE
		_timer = 0.0
		strike_scored.emit()


func current_orb() -> Node2D:
	if is_instance_valid( _orb ) and not _orb.is_queued_for_deletion():
		return _orb
	return null


func is_casting() -> bool:
	return _state == CastState.BEAMS or _state == CastState.WINDUP


func fireball_returned() -> void:
	if not running or _state != CastState.ORB or not is_instance_valid( _orb ):
		return
	_orb = null
	core_hits += 1
	_state = CastState.IDLE
	_timer = 0.0
	strike_scored.emit()


func _start_beam_sequence() -> void:
	_state = CastState.BEAMS
	_timer = 0.0
	_beam_index = 0
	_spawn_beam( false )


func _spawn_beam( second: bool ) -> void:
	if not is_instance_valid( player ):
		return
	var locked := player.global_position + Vector2( 0.0, -14.0 )
	var local_lock := to_local( locked )
	var horizontal := true
	if core_hits == 0:
		horizontal = false
	elif second:
		horizontal = false
	else:
		horizontal = true
	var line := local_lock.y if horizontal else local_lock.x
	var warning := FIRST_BEAM_WARNING if core_hits == 0 else ENRAGED_BEAM_WARNING
	var beam := BossBeam.spawn( get_parent(), horizontal, line, warning )
	_beams.append( beam )


func _start_windup() -> void:
	_state = CastState.WINDUP
	_timer = 0.0
	if is_instance_valid( player ):
		_orb_target = player.global_position + Vector2( 0.0, -14.0 )


func _launch_orb() -> void:
	if not is_instance_valid( player ):
		_start_beam_sequence()
		return
	var direction := _orb_target - CORE_CENTER
	if direction.is_zero_approx():
		direction = Vector2.DOWN
	else:
		direction = direction.normalized()
	var spawn_position := CORE_CENTER + direction * 24.0
	_orb = EnemyProjectile.fire( CoreFireball, get_parent(), spawn_position, direction ) as CoreFireball
	_orb.boss = boss
	_orb.z_index = 4
	_orb.rotation = direction.angle()
	_state = CastState.ORB
	_timer = 0.0


func _draw() -> void:
	if _state == CastState.WINDUP:
		var target_local := to_local( _orb_target )
		var charge := clampf( _timer / FIREBALL_WINDUP, 0.0, 1.0 )
		var line_color := Color( 1.0, 0.78, 0.36, 0.3 + 0.55 * charge )
		var line_vec := target_local - CORE_CENTER
		var line_length := line_vec.length()
		if line_length > 0.0:
			var line_dir := line_vec / line_length
			var pixel := 0.0
			while pixel < line_length:
				var dash_end := minf( pixel + 3.0, line_length )
				draw_line( CORE_CENTER + line_dir * pixel, CORE_CENTER + line_dir * dash_end, line_color, 1.0 )
				pixel += 6.0
		var marker := Vector2i( roundi( target_local.x ), roundi( target_local.y ) )
		for offset in [ Vector2i( -2, 0 ), Vector2i( 2, 0 ), Vector2i( 0, -2 ), Vector2i( 0, 2 ) ]:
			draw_rect( Rect2( marker + offset, Vector2( 1.0, 1.0 ) ), line_color )
		for i in int( roundi( charge * 8.0 ) ):
			var tick := CORE_CENTER + Vector2( -4.0 + i, -10.0 )
			draw_rect( Rect2( tick, Vector2( 1.0, 1.0 ) ), Color( 1.0, 0.82, 0.43 ) )
	# 胸口紫金咒印以 1px 阶梯块绘制；每次命中剥落一枚金色符片。
	var colors := {
		"p": Color( 0.30, 0.10, 0.48 ),
		"v": Color( 0.58, 0.28, 0.78 ),
		"g": Color( 0.95, 0.70, 0.25 ),
		"h": Color( 1.0, 0.88, 0.50 )
	}
	var rows := [
		"..ghp...",
		".pvghgv.",
		"pvpghgvp",
		"pvgphgvg",
		".pvgpgv.",
		"..pvhp..",
		"...pg...",
		"....g..."
	]
	var origin := CORE_CENTER.round() + Vector2( -4.0, 0.0 )
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var symbol: String = row.substr( x, 1 )
			if symbol == ".":
				continue
			if core_hits > 0 and y <= 3 and x >= 5:
				continue
			if core_hits > 1 and y >= 4 and x <= 2:
				continue
			draw_rect( Rect2( origin + Vector2( x, y ), Vector2.ONE ), colors[symbol] )


## 巫火命中主角后消失，接触回旋镖后转向巫师。
class CoreFireball extends EnemyProjectile:
	const REFLECT_SPEED := 160.0
	const HIT_BOSS_DIST := 20.0

	var reflected := false
	var boss: WizardBoss

	func _init() -> void:
		speed = FIREBALL_SPEED
		max_lifetime = 9.0
		hit_radius = FIREBALL_RADIUS

	func _physics_process( delta: float ) -> void:
		if reflected and not _gone and is_instance_valid( boss ) and boss.is_inside_tree():
			var to_boss := boss.body_center() - global_position
			if to_boss.length_squared() <= HIT_BOSS_DIST * HIT_BOSS_DIST:
				_gone = true
				_spawn_pop()
				boss.on_fireball_hit()
				queue_free()
				return
			direction = to_boss.normalized()
			rotation = direction.angle()
		super._physics_process( delta )

	func reflect_from_boomerang() -> void:
		if reflected or _gone:
			return
		reflected = true
		speed = REFLECT_SPEED
		_age = 0.0
		set_deferred( "collision_mask", 0 )
		_spawn_pop()
		queue_redraw()

	func _on_area_entered( area: Area2D ) -> void:
		if not reflected:
			super._on_area_entered( area )

	func _on_hurt( hit_box: HitBox ) -> void:
		if reflected or _gone:
			return
		if hit_box.get_parent() is Boomerang:
			reflect_from_boomerang()
		else:
			super._on_hurt( hit_box )

	func _draw() -> void:
		var blue := reflected
		if blue:
			# 尖头朝当前速度方向（本地 +X）；三根短箭羽明确表示返程。
			var outline := Color( 0.05, 0.10, 0.25 )
			var body := Color( 0.18, 0.42, 0.96 )
			draw_colored_polygon( PackedVector2Array( [
				Vector2( 9, 0 ), Vector2( 3, -3 ), Vector2( 1, -6 ), Vector2( -3, -6 ),
				Vector2( -3, -3 ), Vector2( -8, -3 ), Vector2( -8, 3 ), Vector2( -3, 3 ),
				Vector2( -3, 6 ), Vector2( 1, 6 ), Vector2( 3, 3 )
			] ), outline )
			draw_colored_polygon( PackedVector2Array( [
				Vector2( 6, 0 ), Vector2( 2, -2 ), Vector2( 0, -4 ), Vector2( -2, -4 ),
				Vector2( -2, -1 ), Vector2( -6, -1 ), Vector2( -6, 1 ), Vector2( -2, 1 ),
				Vector2( -2, 4 ), Vector2( 0, 4 ), Vector2( 2, 2 )
			] ), body )
			draw_rect( Rect2( -8, -6, 3, 1 ), Color( 0.55, 0.88, 1.0 ) )
			draw_rect( Rect2( -10, -2, 3, 1 ), Color( 0.55, 0.88, 1.0 ) )
			draw_rect( Rect2( -8, 5, 3, 1 ), Color( 0.55, 0.88, 1.0 ) )
			draw_rect( Rect2( 0, -1, 4, 2 ), Color( 0.92, 1.0, 1.0 ) )
		else:
			# 来球是朝外发散的暖色尖焰，带深色像素暗边。
			var outline := Color( 0.25, 0.055, 0.025 )
			var flame := Color( 0.93, 0.20, 0.045 )
			draw_colored_polygon( PackedVector2Array( [
				Vector2( 10, 0 ), Vector2( 5, -3 ), Vector2( 5, -7 ), Vector2( 2, -5 ),
				Vector2( 0, -9 ), Vector2( -2, -5 ), Vector2( -6, -6 ), Vector2( -5, -2 ),
				Vector2( -9, 0 ), Vector2( -5, 2 ), Vector2( -6, 6 ), Vector2( -2, 5 ),
				Vector2( 0, 9 ), Vector2( 2, 5 ), Vector2( 5, 7 ), Vector2( 5, 3 )
			] ), outline )
			draw_colored_polygon( PackedVector2Array( [
				Vector2( 7, 0 ), Vector2( 3, -2 ), Vector2( 2, -5 ), Vector2( 0, -3 ),
				Vector2( -2, -6 ), Vector2( -3, -2 ), Vector2( -6, 0 ), Vector2( -3, 2 ),
				Vector2( -2, 5 ), Vector2( 0, 3 ), Vector2( 2, 5 ), Vector2( 3, 2 )
			] ), flame )
			draw_rect( Rect2( -1, -2, 5, 4 ), Color( 1.0, 0.58, 0.10 ) )
			draw_rect( Rect2( 1, -1, 3, 2 ), Color( 1.0, 0.91, 0.52 ) )
