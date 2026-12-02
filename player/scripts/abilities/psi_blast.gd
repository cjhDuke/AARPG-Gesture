class_name PsiBlast extends Node2D
## 念力爆破：回旋镖受控飞行结束时在它的精灵位置炸一次。
## 伤害走现有的 HitBox / HurtBox：生成一个短暂存在的圆形 HitBox（对敌人受击层生效），
## 每个敌人只会在进入范围时结算一次。HitBox 的父节点是 PsiBlast，
## LootDropper 据此把爆破击杀按"回旋镖击杀"处理。

const SOUND : AudioStream = preload( "res://player/audio/psi_blast.wav" )
## 特效只在短促扩张阶段重绘；尾烟采用固定数量的程序粒子。
const FX_TIME : float = 0.30
const ARC_COUNT : int = 3
const SMOKE_COUNT : int = 5
const CREAM := Color( 1.0, 0.94, 0.78, 0.92 )
const PSI_CYAN := Color( 0.56, 0.94, 0.89, 0.84 )
const SMOKE_TINT := Color( 0.32, 0.68, 0.65, 0.0 )
const ARC_TRAVEL_TIME : float = 0.10
const ARC_FADE_END : float = 0.18
## 爆破节点本身从生成时起仍按原时长存活，兼容音效播放和 LootDropper。
const ANIM_TIME : float = 0.45
## HitBox 保持开启的时长（秒）：够物理引擎做一次重叠检测即可
const HIT_TIME : float = 0.1
const ENEMY_HURT_LAYER : int = 256

var _hit_box : HitBox
var _elapsed := 0.0
var _radius := 0.0


## 在 world_pos 生成一次爆破，加到 parent 下
static func spawn( parent : Node, world_pos : Vector2, radius : float, damage : int, knockback : float = 1.0 ) -> PsiBlast:
	var blast := PsiBlast.new()
	blast.add_to_group( "loot_fx" )
	blast.z_index = 5
	parent.add_child( blast )
	blast.global_position = world_pos
	blast._setup( radius, damage, knockback )
	return blast


func _setup( radius : float, damage : int, knockback : float ) -> void:
	_radius = radius
	_hit_box = HitBox.new()
	_hit_box.knockback_mult = knockback
	_hit_box.damage = damage
	_hit_box.ignores_stun_invulnerability = true
	_hit_box.collision_layer = 0
	_hit_box.collision_mask = ENEMY_HURT_LAYER
	_hit_box.monitorable = false
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	_hit_box.add_child( shape )
	add_child( _hit_box )

	var player := AudioStreamPlayer.new()
	player.stream = SOUND
	player.bus = &"SFX"
	add_child( player )
	player.play()

	# 判定只开一小会儿
	get_tree().create_timer( HIT_TIME ).timeout.connect( _stop_hit )
	await get_tree().create_timer( ANIM_TIME ).timeout
	# 音效没播完就等它播完
	if player.playing:
		await player.finished
	queue_free()


func _process( delta : float ) -> void:
	if _elapsed >= FX_TIME:
		set_process( false )
		return
	_elapsed += delta
	queue_redraw()


func _draw() -> void:
	if _elapsed >= FX_TIME or _radius <= 0.0:
		return
	var travel := clampf( _elapsed / ARC_TRAVEL_TIME, 0.0, 1.0 )
	var eased_travel := 1.0 - pow( 1.0 - travel, 2.0 )
	var arc_fade := 1.0 - clampf( ( _elapsed - ARC_TRAVEL_TIME ) / ( ARC_FADE_END - ARC_TRAVEL_TIME ), 0.0, 1.0 )
	var arc_sweep := deg_to_rad( 60.0 )
	var arc_radius := _radius * lerpf( 0.40, 0.95, eased_travel )
	if arc_fade > 0.0:
		var arc_width := minf( 1.5, _radius * 0.1 )
		for i in ARC_COUNT:
			var start := -PI * 0.5 + float( i ) * TAU / ARC_COUNT
			var color := CREAM if i == 0 else PSI_CYAN
			color.a *= arc_fade
			var radius_offset := 1.0 - float( i ) * 0.025
			draw_arc( Vector2.ZERO, arc_radius * radius_offset, start, start + arc_sweep, 12, color, arc_width, false )

	# 少量低亮尾烟在弧线淡出时接续出现，并逐步变淡、消失。
	var smoke_progress := clampf( ( _elapsed - ARC_TRAVEL_TIME ) / ( FX_TIME - ARC_TRAVEL_TIME ), 0.0, 1.0 )
	if smoke_progress <= 0.0 or smoke_progress >= 1.0:
		return
	for i in SMOKE_COUNT:
		var angle := float( i ) * TAU / SMOKE_COUNT + 0.37
		var distance := _radius * ( 0.78 + smoke_progress * 0.08 )
		var drift := Vector2( cos( angle ), sin( angle ) ) * distance
		var alpha := ( 1.0 - smoke_progress ) * 0.12
		var smoke_color := SMOKE_TINT
		smoke_color.a = alpha
		var smoke_radius := minf( 1.1 + smoke_progress * 0.6, _radius - distance )
		draw_circle( drift, smoke_radius, smoke_color )


func _stop_hit() -> void:
	if is_instance_valid( _hit_box ):
		_hit_box.set_deferred( "monitoring", false )
