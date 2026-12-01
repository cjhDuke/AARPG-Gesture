class_name BossBeam extends Node2D
## 巫师的光束：先在地面画 WARN_TIME 秒预警线（位置在生成时锁定，不再跟随主角），
## 然后 FIRE_TIME 秒光束（energy_beam.png 沿线平铺），线内的主角受 1 点伤害（一道光束最多伤一次）。
## 光束只检测主角受击层，不伤小怪。贯穿整个房间，画在主角之上。

enum BeamState { WARN, FIRE, DONE }

const TEXTURE : Texture2D = preload( "res://enemies/wizard_boss/energy_beam.png" )
const SOUND : AudioStream = preload( "res://enemies/wizard_boss/boss_beam.wav" )
const WARN_TIME : float = 1.0
const FIRE_TIME : float = 0.6
## 光束宽度（像素）
const WIDTH : float = 22.0
## 光束沿战场本地坐标覆盖固定范围，比可见地板（x 16..496、y 9..279）两头各多出一截
const SPAN_MIN := Vector2( -16, -16 )
const SPAN_MAX := Vector2( 528, 304 )
const PLAYER_HURT_LAYER : int = 2

var horizontal : bool = true
## 横向光束是 y 坐标，纵向是 x 坐标
var line_pos : float = 0.0
var state : BeamState = BeamState.WARN
## 当前状态已持续的时间
var t : float = 0.0
var warning_time : float = WARN_TIME
var hit_box : HitBox


## 在 parent 下生成一道光束
static func spawn( parent : Node, is_horizontal : bool, pos : float, warn_seconds : float = WARN_TIME ) -> BossBeam:
	var b := BossBeam.new()
	b.horizontal = is_horizontal
	b.line_pos = pos
	b.warning_time = warn_seconds
	b.add_to_group( "boss_fx" )
	b.z_index = 6
	parent.add_child( b )
	return b


func is_firing() -> bool:
	return state == BeamState.FIRE


func cancel() -> void:
	state = BeamState.DONE
	if is_instance_valid( hit_box ):
		hit_box.set_deferred( "monitoring", false )
	hide()
	queue_free()


func _process( delta : float ) -> void:
	t += delta
	match state:
		BeamState.WARN:
			if t >= warning_time:
				_begin_fire()
		BeamState.FIRE:
			if t >= FIRE_TIME:
				state = BeamState.DONE
				queue_free()
				return
	queue_redraw()


func _begin_fire() -> void:
	state = BeamState.FIRE
	t = 0.0
	hit_box = BeamHitBox.new()
	hit_box.beam = self
	hit_box.damage = 1
	hit_box.collision_layer = 0
	hit_box.collision_mask = PLAYER_HURT_LAYER
	hit_box.monitorable = false
	var band := _band()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = band.size
	shape.position = band.get_center()
	shape.shape = rect
	hit_box.add_child( shape )
	add_child( hit_box )
	var audio := AudioStreamPlayer.new()
	audio.stream = SOUND
	audio.volume_db = -4.0
	audio.bus = &"SFX"
	add_child( audio )
	audio.play()


func _band() -> Rect2:
	if horizontal:
		return Rect2( SPAN_MIN.x, line_pos - WIDTH * 0.5, SPAN_MAX.x - SPAN_MIN.x, WIDTH )
	return Rect2( line_pos - WIDTH * 0.5, SPAN_MIN.y, WIDTH, SPAN_MAX.y - SPAN_MIN.y )


func _draw() -> void:
	var band := _band()
	if state == BeamState.WARN:
		var k := t / warning_time
		# 越接近发射闪得越快
		var blink := 0.5 + 0.5 * sin( t * ( 10.0 + 22.0 * k ) )
		draw_rect( band, Color( 1.0, 0.2, 0.3, 0.1 + 0.12 * blink + 0.08 * k ) )
		var edge_col := Color( 1.0, 0.3, 0.22, 0.82 + 0.18 * blink )
		_dashed_edges( band, edge_col )
		# 轴向中心线提供明确瞄准位置，低透明度避免预警时遮住玩家。
		if horizontal:
			draw_line( Vector2( band.position.x, line_pos ), Vector2( band.end.x, line_pos ), Color( 1.0, 0.82, 0.46, 0.68 ), 1.0 )
		else:
			draw_line( Vector2( line_pos, band.position.y ), Vector2( line_pos, band.end.y ), Color( 1.0, 0.82, 0.46, 0.68 ), 1.0 )
	elif state == BeamState.FIRE:
		var fade := clampf( ( FIRE_TIME - t ) / 0.15, 0.0, 1.0 )
		var col := Color( 1, 1, 1, fade )
		var span := band.size.x if horizontal else band.size.y
		var width := band.size.y if horizontal else band.size.x
		var start := Vector2( band.position.x, band.get_center().y ) if horizontal else Vector2( band.get_center().x, band.position.y )
		# 先沿本地 X 轴平铺，再绕预警中心线旋转，横纵发射都保持相同的宽度。
		draw_set_transform( start, 0.0 if horizontal else PI * 0.5 )
		var drawn := 0.0
		while drawn < span:
			var tile_span := minf( 32.0, span - drawn )
			var tile := Rect2( drawn, -width * 0.5, tile_span, width )
			draw_texture_rect_region( TEXTURE, tile, Rect2( 0, 0, tile_span, 16 ), col )
			drawn += tile_span
		draw_set_transform( Vector2.ZERO )
		# 白色高亮芯
		if horizontal:
			draw_line( Vector2( band.position.x, line_pos ), Vector2( band.end.x, line_pos ), Color( 1, 0.9, 1, 0.8 * fade ), 3.0 )
		else:
			draw_line( Vector2( line_pos, band.position.y ), Vector2( line_pos, band.end.y ), Color( 1, 0.9, 1, 0.8 * fade ), 3.0 )


## 预警带的两条虚线边
func _dashed_edges( band : Rect2, col : Color ) -> void:
	var dash := 8.0
	if horizontal:
		var x := band.position.x
		while x < band.end.x:
			draw_line( Vector2( x, band.position.y ), Vector2( x + dash, band.position.y ), col, 1.0 )
			draw_line( Vector2( x, band.end.y ), Vector2( x + dash, band.end.y ), col, 1.0 )
			x += dash * 2.0
	else:
		var y := band.position.y
		while y < band.end.y:
			draw_line( Vector2( band.position.x, y ), Vector2( band.position.x, y + dash ), col, 1.0 )
			draw_line( Vector2( band.end.x, y ), Vector2( band.end.x, y + dash ), col, 1.0 )
			y += dash * 2.0


## 光束的判定：伤到主角一次后就关闭
class BeamHitBox extends HitBox:
	var beam : BossBeam

	func _on_area_entered( a : Area2D ) -> void:
		if beam.state != BeamState.FIRE:
			return
		super._on_area_entered( a )
		if a is HurtBox:
			set_deferred( "monitoring", false )
