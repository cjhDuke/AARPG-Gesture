class_name ArcherGoblin extends Enemy
## 弓手哥布林：绿色，不追主角。离主角近于 keep_distance 就后退，否则站定；
## 每 shoot_interval 秒射一箭：先 telegraph_time 秒预警（朝主角画一条细瞄准线并停步），
## 预警结束时锁定方向发射。生成淡入期间不射箭。行为在 EnemyStateArcher（场景里的 Approach 节点）里。
## stationary 为 true 时完全不动（阶段 C 放在高台上用），仍然会射箭。

const BOW_SOUND : AudioStream = preload( "res://enemies/archer_goblin/bow_fire.wav" )

## 离主角近于这个距离就后退（像素）
@export var keep_distance : float = 90.0
## 后退速度（像素/秒）
@export var move_speed : float = 30.0
## 射击间隔、预警时长（秒）
@export var shoot_interval : float = 2.5
@export var telegraph_time : float = 0.5
## 箭速（像素/秒）、箭伤害
@export var arrow_speed : float = 120.0
@export var arrow_damage : int = 1
## 完全不动（高台弓手）
@export var stationary : bool = false

## 钉在高台站位上（WaveSpawner 设置）：不会被击退位移推下高台，也不和高台碰撞
var pinned : bool = false
var pin_position : Vector2 = Vector2.ZERO

## 正在预警：瞄准线朝 aim_dir 画
var aiming : bool = false
var aim_dir : Vector2 = Vector2.DOWN

var _marks : Node2D
var _aim_end: Vector2


func _ready() -> void:
	super._ready()
	if pinned:
		# 站位在高台碰撞体里面，所以不检测高台层
		collision_mask &= ~LEDGE_LAYER
	_marks = Node2D.new()
	_marks.draw.connect( _draw_aim )
	add_child( _marks )


func _physics_process( delta : float ) -> void:
	super._physics_process( delta )
	if pinned and not _is_defeated:
		global_position = pin_position
		velocity = Vector2.ZERO
	if aiming:
		var from := muzzle()
		var to := from + aim_dir * minf( global_position.distance_to( player.global_position ) + 20.0, 200.0 )
		_aim_end = Arrow.cover_endpoint( get_world_2d().direct_space_state, from, to )


func _process( _delta : float ) -> void:
	_marks.visible = aiming and not _is_defeated
	if _marks.visible:
		_marks.queue_redraw()


## 弓手射击 / 瞄准的出发点（身体中心）
func muzzle() -> Vector2:
	return global_position + Vector2( 0, -7 )


## 主角身体中心（主角受击框在原点上方 14 像素）
func target_point() -> Vector2:
	return player.global_position + Vector2( 0, -14 )


## 朝 dir 射出一支箭
func shoot( dir : Vector2 ) -> void:
	var arrow := EnemyProjectile.fire( Arrow, get_parent(), muzzle() + dir * 14.0, dir )
	arrow.speed = arrow_speed
	arrow.damage = arrow_damage
	var audio : AudioStreamPlayer2D = $AudioStreamPlayer2D
	audio.stream = BOW_SOUND
	audio.play()


func _draw_aim() -> void:
	var from := to_local( muzzle() )
	var to := to_local( _aim_end )
	var segments := _aim_dash_segments( from, to )
	var color := Color( 1.0, 0.62, 0.28, 0.9 )
	for segment in segments:
		_marks.draw_line( segment[0], segment[1], color, 1.0 )
	if not segments.is_empty():
		var direction: Vector2 = ( to - from ).normalized()
		var cap_center := to - direction * 1.0
		var cap_side := direction.rotated( PI / 4.0 ) * 2.0
		var cap_start := _clip_aim_cap_point( from, to, cap_center - cap_side )
		var cap_end := _clip_aim_cap_point( from, to, cap_center + cap_side )
		_marks.draw_line( cap_start, cap_end, color, 1.0 )


static func _aim_dash_segments( from: Vector2, to: Vector2 ) -> Array[PackedVector2Array]:
	var segments: Array[PackedVector2Array] = []
	var offset := to - from
	var length := offset.length()
	if length <= 0.001:
		return segments
	var direction := offset / length
	var start := 0.0
	while start < length:
		var finish := minf( start + 4.0, length )
		segments.append( PackedVector2Array([ from + direction * start, from + direction * finish ]) )
		start += 7.0
	return segments


static func _clip_aim_cap_point( from: Vector2, to: Vector2, point: Vector2 ) -> Vector2:
	var offset := to - from
	var length := offset.length()
	if length <= 0.001:
		return from
	var direction := offset / length
	var along := ( point - from ).dot( direction )
	var clamped_along := clampf( along, 0.0, length )
	return from + direction * clamped_along + point - ( from + direction * along )
