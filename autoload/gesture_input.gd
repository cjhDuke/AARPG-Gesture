extends Node
## 手势输入接收端（autoload: GestureInput）
## 通过本机 UDP 接收 Python 识别端的状态包和画面包。
## 只对外提供状态（hand_pos / is_fist 等），由关卡控制器在游戏中使用；
## 不向 Godot 注入任何输入动作，菜单（标题、暂停、结算）只用键盘 / 手柄操作。

## 握拳 / 张开切换时发出
signal fist_changed(is_fist: bool)
signal state_updated(state: Dictionary)
signal frame_updated(texture: ImageTexture)
signal connection_changed(connected: bool)

const RECV_PORT := 47800
const SEND_PORT := 47801
const HOST := "127.0.0.1"
const TIMEOUT_MSEC := 1000
const PING_INTERVAL_MSEC := 1000
const PANEL_SCENE := preload("res://ui/gesture_panel/gesture_panel.tscn")
const TOAST_SCENE := preload("res://ui/gesture_toast/gesture_toast.tscn")
const GUIDANCE_PATH := "user://gesture_guidance.cfg"
const TRAINING_SCENE := "res://levels/tutorial/tutorial_room.tscn"
const RECOVERY_WINDOW_MSEC := 10000
## 命令行用户参数（`-- --no-gesture-autostart`）：不拉起识别进程，用于配合 fake_sender 测试
const NO_AUTOSTART_ARG := "--no-gesture-autostart"

## 是否在游戏启动时自动拉起识别进程
@export var autostart: bool = true

var connected: bool = false
var last_state: Dictionary = {}
## 只反映状态包里的 proc_ms（识别端单帧处理耗时），不是端到端延迟
var latency_ms: float = 0.0
## Godot 侧统计的状态包到达间隔（毫秒，指数平滑）
var packet_interval_ms: float = 0.0
var last_stage: int = 0

## 操作框内是否有手
var hand_present: bool = false
## 掌心在操作框内的归一化坐标（0-1，原点左上，画面已镜像）
var hand_pos: Vector2 = Vector2(0.5, 0.5)
var is_fist: bool = false
## 识别端是否已有背景模型 / 是否正在采集背景
var calibrated: bool = false
var calibrating: bool = false
var gesture_guidance := true

## 最近一张画面包的纹理（还没收到过为 null）；练习场的 CAMERA 手影用
var frame_texture: ImageTexture :
	get:
		return _texture

var _udp := PacketPeerUDP.new()
var _bound := false
var _last_seq: int = -1
var _last_rx_msec: int = 0
var _last_ping_msec: int = 0
var _texture: ImageTexture
var _pid: int = -1
var _restart_after_stop := false
var _stopping := false
var _toast: Node
var _preview: Node
var _last_guidance_use := -RECOVERY_WINDOW_MSEC


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var guidance := ConfigFile.new()
	if guidance.load(GUIDANCE_PATH) == OK:
		gesture_guidance = guidance.get_value("controls", "gesture_guidance", true) != false
	get_tree().scene_changed.connect(_reset_guidance_activity)
	_last_ping_msec = Time.get_ticks_msec()
	var err := _udp.bind(RECV_PORT, HOST)
	if err != OK:
		push_warning("GestureInput: 无法绑定 UDP %d（错误码 %d），手势输入禁用" % [RECV_PORT, err])
	else:
		_bound = true
		_udp.set_dest_address(HOST, SEND_PORT)
	_preview = PANEL_SCENE.instantiate()
	add_child(_preview)
	_toast = TOAST_SCENE.instantiate()
	add_child(_toast)
	if autostart and _bound and not OS.get_cmdline_user_args().has(NO_AUTOSTART_ARG):
		_start_recognizer()


func _process(_delta: float) -> void:
	if not _bound:
		return
	# 读完缓冲区：状态包只留 seq 最新的，画面包只留最后一个
	var newest_state: Dictionary = {}
	var newest_seq := _last_seq
	var last_frame := PackedByteArray()
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		if pkt.size() < 2:
			continue
		if pkt[0] == 83: # 'S'
			var parsed = JSON.parse_string(pkt.slice(1).get_string_from_utf8())
			if parsed is Dictionary and parsed.has("seq"):
				var s := int(parsed["seq"])
				if s > newest_seq:
					newest_seq = s
					newest_state = parsed
		elif pkt[0] == 70 and pkt.size() > 2: # 'F'
			last_frame = pkt
	if not newest_state.is_empty():
		_last_seq = newest_seq
		_on_state(newest_state)
	if last_frame.size() > 2:
		_on_frame(last_frame)

	var now := Time.get_ticks_msec()
	if connected and now - _last_rx_msec > TIMEOUT_MSEC:
		_set_connected(false)
	if now - _last_ping_msec >= PING_INTERVAL_MSEC:
		_last_ping_msec = now
		_send_cmd({"cmd": "ping"})


func _on_state(st: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	if _last_rx_msec > 0 and connected:
		var dt := float(now - _last_rx_msec)
		packet_interval_ms = dt if packet_interval_ms == 0.0 else lerpf(packet_interval_ms, dt, 0.1)
	_last_rx_msec = now
	latency_ms = float(st.get("proc_ms", 0.0))
	if not connected:
		_set_connected(true)

	var gesture := str(st.get("gesture", "none"))

	# 对外状态（识别端发的 zone 字段只给菜单用过，现在忽略）
	hand_present = bool(st.get("hand", false))
	hand_pos = Vector2(float(st.get("px", 0.5)), float(st.get("py", 0.5)))
	calibrated = bool(st.get("calibrated", false))
	calibrating = bool(st.get("calibrating", false))
	_set_fist(gesture == "fist")
	last_state = st
	state_updated.emit(st)


func _on_frame(pkt: PackedByteArray) -> void:
	var img := Image.new()
	if img.load_jpg_from_buffer(pkt.slice(2)) != OK:
		return
	if _texture == null:
		_texture = ImageTexture.create_from_image(img)
	else:
		_texture.set_image(img)
	frame_updated.emit(_texture)


func _set_fist(v: bool) -> void:
	if is_fist == v:
		return
	is_fist = v
	fist_changed.emit(v)


func _set_connected(v: bool) -> void:
	if not v:
		_last_seq = -1
		_last_rx_msec = 0
	if connected == v:
		return
	connected = v
	if not v:
		last_state = {}
		hand_present = false
		hand_pos = Vector2(0.5, 0.5)
		calibrated = false
		calibrating = false
		_set_fist(false)
		packet_interval_ms = 0.0
	connection_changed.emit(v)


# ---------- 命令 ----------

func _send_cmd(d: Dictionary) -> void:
	if _bound:
		_udp.put_packet(JSON.stringify(d).to_utf8_buffer())


func request_calibrate() -> void:
	_send_cmd({"cmd": "calibrate"})


## 把操作框换到下一个预设位置（脸或杂物在框里时用）
func cycle_roi() -> void:
	_send_cmd({"cmd": "roi"})


## 开始 / 停止录像（识别端把镜像后的画面存到 gesture/recordings/）
func toggle_record() -> void:
	_send_cmd({"cmd": "record"})


## 战斗中的短反馈，例如念力不足。
func flash_toast(text: String, seconds: float = 1.0) -> void:
	if _toast:
		_toast.flash_message(text, seconds)


func set_gesture_guidance(enabled: bool) -> Error:
	var guidance := ConfigFile.new()
	guidance.set_value("controls", "gesture_guidance", enabled)
	var result := guidance.save(GUIDANCE_PATH)
	if result == OK:
		gesture_guidance = enabled
		_reset_guidance_activity()
	return result


func note_hand_guidance() -> void:
	_last_guidance_use = Time.get_ticks_msec()


func note_keyboard_guidance() -> void:
	_last_guidance_use = -RECOVERY_WINDOW_MSEC


func used_hand_recently() -> bool:
	return Time.get_ticks_msec() - _last_guidance_use < RECOVERY_WINDOW_MSEC


func is_training_overlay() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == TRAINING_SCENE


func is_play_overlay() -> bool:
	var scene := get_tree().current_scene
	return (not get_tree().paused and not LevelManager.is_loading_level and scene != null
		and scene.has_node("HandController") and is_instance_valid(PlayerManager.player)
		and not PlayerManager.player.is_dead)


func preview_bottom() -> float:
	return _preview.overlay_bottom() if is_instance_valid(_preview) else 6.0



func _reset_guidance_activity() -> void:
	note_keyboard_guidance()
	if is_instance_valid(_toast):
		_toast.reset_activity()


func set_stage(n: int) -> void:
	last_stage = n
	_send_cmd({"cmd": "stage", "value": n})


# ---------- 识别进程 ----------

func _gesture_dir() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("gesture")
	return ProjectSettings.globalize_path("res://gesture")


func _start_recognizer() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var dir := _gesture_dir()
	var main_py := dir.path_join("main.py")
	if not FileAccess.file_exists(main_py):
		print("GestureInput: 未找到 %s，跳过启动识别进程" % main_py)
		return
	var python := "python"
	var cfg_path := dir.path_join("config.json")
	if FileAccess.file_exists(cfg_path):
		var cfg = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
		if cfg is Dictionary and cfg.has("python") and str(cfg["python"]) != "":
			python = str(cfg["python"])
		# 配置的是绝对路径但文件不存在（换了机器）时，退回 PATH 里的 python
		if python.is_absolute_path() and not FileAccess.file_exists(python):
			python = "python"
	var args := ["-u", main_py, "--managed"]
	if OS.has_feature("template") and OS.get_name() == "Windows":
		args.append_array(["--data-dir", OS.get_user_data_dir().path_join("gesture")])
	_pid = OS.create_process(python, args)
	if _pid <= 0:
		push_warning("GestureInput: 启动识别进程失败（%s）" % python)
		_pid = -1


func stop_managed_recognizer() -> Error:
	if _stopping:
		return ERR_BUSY
	_stopping = true
	_restart_after_stop = _pid > 0
	if _pid > 0:
		_send_cmd({"cmd": "quit"})
		var deadline := Time.get_ticks_msec() + 5000
		while OS.is_process_running(_pid) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		if OS.is_process_running(_pid):
			_stopping = false
			return ERR_TIMEOUT
		_pid = -1
		_set_connected(false)
	_stopping = false
	return OK


func restart_managed_recognizer() -> void:
	if _restart_after_stop:
		_restart_after_stop = false
		if _pid > 0 and OS.is_process_running(_pid):
			return
		if autostart and _bound and not OS.get_cmdline_user_args().has(NO_AUTOSTART_ARG):
			_start_recognizer()


func _stop_recognizer() -> void:
	if _pid > 0:
		_send_cmd({"cmd": "quit"})
		# _exit_tree 无法 await；同步短暂等待，确保 Python finally 完成录像 flush。
		var deadline := Time.get_ticks_msec() + 1200
		while OS.is_process_running(_pid) and Time.get_ticks_msec() < deadline:
			OS.delay_msec(20)
		if OS.is_process_running(_pid):
			OS.kill(_pid)
		_pid = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_recognizer()


func _exit_tree() -> void:
	_stop_recognizer()
	if _bound:
		_udp.close()
		_bound = false
