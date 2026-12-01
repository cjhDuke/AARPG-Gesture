class_name WizardTrialForm extends Node2D
## 三相的独立战斗规则。巫师主节点负责切换形态及结算。

signal armor_opened
signal strike_scored

var boss: WizardBoss
var player: Player
var running := false
var _hit_source: HitBox


func begin() -> void:
	running = true


func step(_delta: float) -> void:
	pass


func inspect_boomerang(_dart: Boomerang) -> void:
	pass


func hint(_hand_mode: bool) -> String:
	return ""


func debug_advance() -> void:
	pass


func stop() -> void:
	running = false
	hide()


func hurt_player_from(origin: Vector2) -> void:
	if not running or not is_instance_valid(player) or player.is_dead:
		return
	if not is_instance_valid(_hit_source):
		_hit_source = HitBox.new()
		_hit_source.monitoring = false
		_hit_source.monitorable = false
		_hit_source.collision_layer = 0
		_hit_source.collision_mask = 0
		add_child(_hit_source)
	_hit_source.global_position = origin
	player.hurt_box.take_damage(_hit_source)


func play_sound(stream: AudioStream, volume_db: float = -5.0) -> void:
	var audio := AudioStreamPlayer.new()
	audio.stream = stream
	audio.volume_db = volume_db
	audio.bus = &"SFX"
	add_child(audio)
	audio.finished.connect(audio.queue_free)
	audio.play()
