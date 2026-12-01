extends Node
## 关卡加载：淡出 -> 通知旧关卡释放 -> 换场景 -> 淡入

signal level_load_started
signal level_loaded
signal TileMapBoundsChanged(bounds: Array[Vector2])

const START_LEVEL := "res://levels/survival/survival_arena.tscn"
const TUTORIAL_LEVEL := "res://levels/tutorial/tutorial_room.tscn"
const GUEST_TUTORIAL_PATH := "user://tutorial.cfg"

var current_tilemap_bounds: Array[Vector2]
var is_loading_level: bool = false
var practice_mode: bool = false
## 本机试玩入口。正常 START 按开课时账号状态或游客本机教程记忆分流。
var tutorial_preview := OS.get_cmdline_user_args().has("--tutorial-preview")
var _tutorial_owner_id := ""
var _tutorial_started_as_guest := false


func _ready() -> void:
	await get_tree().process_frame
	level_loaded.emit()


func change_tilemap_bounds(bounds: Array[Vector2]) -> void:
	current_tilemap_bounds = bounds
	TileMapBoundsChanged.emit(bounds)


func start_new_game() -> void:
	if is_loading_level:
		return
	_tutorial_owner_id = ""
	_tutorial_started_as_guest = false
	if practice_mode:
		load_new_level(START_LEVEL)
		return
	if tutorial_preview:
		load_new_level(TUTORIAL_LEVEL)
		return
	if AuthManager.authenticated:
		if not AuthManager.should_start_tutorial():
			load_new_level(START_LEVEL)
			return
		_tutorial_owner_id = AuthManager.user_id
	elif _read_guest_tutorial_state().is_empty():
		_tutorial_started_as_guest = true
	else:
		load_new_level(START_LEVEL)
		return
	load_new_level(TUTORIAL_LEVEL)


func finish_tutorial(state: String) -> void:
	var scene := get_tree().current_scene
	if is_loading_level or scene == null or scene.scene_file_path != TUTORIAL_LEVEL or state not in ["completed", "skipped"]:
		return
	if _tutorial_started_as_guest:
		_write_guest_tutorial_state(state)
	elif not _tutorial_owner_id.is_empty():
		AuthManager.finish_tutorial(_tutorial_owner_id, state)
	load_new_level(START_LEVEL)


func _read_guest_tutorial_state() -> String:
	var config := ConfigFile.new()
	if config.load(GUEST_TUTORIAL_PATH) != OK:
		return ""
	var state := str(config.get_value("tutorial", "state", ""))
	return state if state in ["completed", "skipped"] else ""


func _write_guest_tutorial_state(state: String) -> void:
	var config := ConfigFile.new()
	config.set_value("tutorial", "state", state)
	if config.save(GUEST_TUTORIAL_PATH) != OK:
		push_warning("Could not save local tutorial progress.")


func load_new_level(level_path: String) -> void:
	if is_loading_level:
		return
	if level_path != TUTORIAL_LEVEL:
		_tutorial_owner_id = ""
		_tutorial_started_as_guest = false
	is_loading_level = true
	get_tree().paused = true

	await SceneTransition.fade_out()
	level_load_started.emit()
	await get_tree().process_frame
	get_tree().change_scene_to_file(level_path)
	await SceneTransition.fade_in()

	get_tree().paused = false
	await get_tree().process_frame
	is_loading_level = false
	level_loaded.emit()
