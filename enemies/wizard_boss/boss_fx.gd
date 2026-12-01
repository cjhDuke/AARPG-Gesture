class_name BossExplosion extends Node2D
## Boss 战的一次性爆炸特效：energy_explosion.png（8 帧 128x128）播完自行释放。
## 加入节点组 boss_fx，关卡清理 Boss 时统一释放。

const SHEET : Texture2D = preload( "res://enemies/wizard_boss/energy_explosion.png" )
const FRAMES : int = 8

var _sprite : Sprite2D


## 在 world_pos 放一次爆炸。k 是缩放（1 = 128 像素），time 是播放时长（秒）
static func spawn( parent : Node, world_pos : Vector2, k : float = 1.0, time : float = 0.5, tint : Color = Color.WHITE ) -> BossExplosion:
	var fx := BossExplosion.new()
	fx.add_to_group( "boss_fx" )
	fx.z_index = 6
	parent.add_child( fx )
	fx.global_position = world_pos
	fx._play( k, time, tint )
	return fx


func _play( k : float, time : float, tint : Color ) -> void:
	_sprite = Sprite2D.new()
	_sprite.texture = SHEET
	_sprite.hframes = FRAMES
	_sprite.scale = Vector2( k, k )
	_sprite.modulate = tint
	add_child( _sprite )
	var tween := create_tween()
	tween.tween_property( _sprite, "frame", FRAMES - 1, time ).from( 0 )
	tween.tween_callback( queue_free )
