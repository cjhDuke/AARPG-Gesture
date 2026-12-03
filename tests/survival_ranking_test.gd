extends Node
## 由隔离 APPDATA 的 Godot 运行，真实标题/转场/关卡与存读档整合回归。

var _checks := 0
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("RANKING INTEGRATION: " + message)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _until(predicate: Callable, seconds: float = 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await _wait(0.02)
	_check(false, "Timeout waiting for scene state")
	return false


func _elapsed() -> int:
	return int(RunStats.get_run_snapshot()["elapsed_ms"])


func _check_three_phase_boss(arena: SurvivalArena) -> void:
	var boss := arena._boss
	var hint := arena.hud._boss_bar._hint
	_check(boss.form_title() == "STONE" and boss.current_form != null and not boss.vulnerable, "Stone form starts with its own armor challenge")
	_check(arena.hud._boss_bar._name.text == "STONE" and hint.is_visible_in_tree(), "Boss HUD names the active form and shows its hint")
	_check(hint.get_global_rect().end.y < 250.0 and hint.get_minimum_size().x <= hint.size.x, "Boss objective fits above the status strip")
	_check(boss.body_center() is Vector2, "Boss exposes its combat body center")
	await _capture("wizard-stone-form")


func _capture(name: String) -> void:
	if not OS.get_cmdline_user_args().has("--capture-previews") or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("AARPG_UI_PREVIEW_DIR")
	if folder.is_empty():
		folder = "res://build/previews/leaderboard"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	_check(get_viewport().get_texture().get_image().save_png(folder.path_join(name + ".png")) == OK, "Save actual scene preview")


func _run() -> void:
	if not OS.get_user_data_dir().replace("\\", "/").contains(".stage1_checks/"):
		push_error("Run this test with an isolated APPDATA under .stage1_checks.")
		get_tree().quit(2)
		return
	AuthManager.set_process(false)
	AuthManager.startup_prompt_handled = true
	GestureInput.set_process(false)
	AudioServer.set_bus_mute(0, true)
	var tutorial := ConfigFile.new()
	tutorial.set_value("tutorial", "state", "skipped")
	var tutorial_saved := tutorial.save("user://tutorial.cfg") == OK
	_check(tutorial_saved, "Seed a guest who has skipped training")
	if not tutorial_saved:
		get_tree().quit(1)
		return
	get_tree().current_scene = null
	get_tree().change_scene_to_file("res://ui/title/title_scene.tscn")
	if not await _until(func() -> bool: return get_tree().current_scene != null):
		get_tree().quit(1)
		return
	var title := get_tree().current_scene
	title.logo.skip_intro()
	if not await _until(func() -> bool: return title._menu_ready):
		get_tree().quit(1)
		return
	_check(get_tree().paused, "Title owns pause state")
	title.start_game()
	if not await _until(func() -> bool:
		return get_tree().current_scene is SurvivalArena and not LevelManager.is_loading_level and get_tree().current_scene.wave == 1):
		get_tree().quit(1)
		return
	var arena := get_tree().current_scene as SurvivalArena
	PlayerManager.player.god_mode = true
	_check(not RunStats.get_run_snapshot()["continued"], "START begins fresh statistics")
	await _wait(0.12)
	_check(_elapsed() >= 70, "First playable wave starts monotonic clock")
	var checkpoint := arena.get_checkpoint()
	_check(not checkpoint.is_empty(), "Wave checkpoint still available")
	var legacy_checkpoint := checkpoint.duplicate(true)
	legacy_checkpoint.erase("campaign_version")
	var save_id := SaveManager.create_save(legacy_checkpoint, "Ranking regression")
	_check(not save_id.is_empty(), "Rank clock does not prevent manual saving")
	_check(not RunStats.get_run_snapshot()["continued"], "Saving does not mark the current run continued")
	_check(not SaveManager.list_saves().is_empty(), "Autosave/manual saves still exist")
	PauseMenu.show_pause_menu()
	_check(PauseMenu.is_paused, "Actual settings opens")
	var before := _elapsed()
	await _wait(0.2)
	_check(abs(_elapsed() - before) <= 25, "Pause settings duration excluded")
	PauseMenu.hide_pause_menu()
	await _wait(0.12)
	_check(_elapsed() > before + 65, "Clock resumes after settings")

	# 快速产生清波信号；不是 debug_clear_wave，不改变正式入口的统计状态。
	arena.spawner.clear()
	arena._on_wave_cleared()
	_check(RunStats.get_run_snapshot()["progress"] == 1, "Clearing wave records milestone one")
	var rank_time := int(RunStats.get_run_snapshot()["rank_time_ms"])
	before = _elapsed()
	await _wait(0.12)
	_check(_elapsed() > before + 65, "Time walking toward reward chest counts")
	_check(RunStats.get_run_snapshot()["rank_time_ms"] == rank_time, "Incomplete progress does not change ranking time")
	arena._clear_rewards()
	arena._choose_upgrade()
	_check(get_tree().paused and is_instance_valid(arena._upgrade_menu), "Actual upgrade menu pauses")
	before = _elapsed()
	await _wait(0.48)
	_check(abs(_elapsed() - before) <= 25, "Upgrade choice duration excluded")
	arena._upgrade_menu._confirm()
	await _wait(0.12)
	_check(not get_tree().paused and _elapsed() > before + 65, "Clock resumes after upgrade selection")

	# 连续补足两波，走真实跨关淡出/淡入/横幅流程。
	RunStats.record_milestone(2)
	RunStats.record_milestone(3)
	arena.wave = 3
	for id in Upgrades.pool_ids():
		arena.controller.set_upgrade_level(id, Upgrades.max_level(id))
	arena._advance_stage()
	before = _elapsed()
	if not await _until(func() -> bool: return arena.stage == 1 and not arena._stage_changing):
		get_tree().quit(1)
		return
	_check(abs(_elapsed() - before) <= 25, "Forced stage transition excluded")
	_check(arena.wave == 0, "Stage banner precedes first grassland wave")
	_check(arena.hud.banner.visible and arena.hud.banner_label.text == arena.stage_name(), "Stage change uses the named slate banner")
	await _wait(0.2)
	await _capture("stage-banner")
	_check(abs(_elapsed() - before) <= 25, "Forced stage banner excluded")
	if not await _until(func() -> bool: return arena.wave == 1):
		get_tree().quit(1)
		return
	await _wait(0.1)
	_check(_elapsed() > before + 50, "Next stage resumes clock")
	var save_plate := arena.hud._save_notice_plate
	var save_label := arena.hud._save_notice_label
	_check(save_plate.visible and save_plate.get_global_rect().encloses(save_label.get_global_rect()), "Autosave confirmation sits inside its slate panel")
	await _capture("autosave-notice")

	# Boss 的最后一击停止计时，死亡演出仍走原来的 defeated -> 结算。
	arena.wave_timer.stop()
	arena.spawner.clear()
	for milestone in range(4, 9):
		RunStats.record_milestone(milestone)
	arena._load_stage(3)
	arena._begin_boss()
	before = _elapsed()
	await _wait(0.15)
	_check(abs(_elapsed() - before) <= 25, "Boss forced entrance excluded")
	if not await _until(func() -> bool: return arena._boss.phase == WizardBoss.Phase.SHIELD):
		get_tree().quit(1)
		return
	await _wait(0.1)
	_check(_elapsed() > before + 50, "Boss battle clock resumes")
	var boss := arena._boss
	await _check_three_phase_boss(arena)
	var hit := HitBox.new()
	hit.damage = boss.segment_hp
	_check(boss.form_title() == "STONE", "Formal boss begins in stone form")
	boss.debug_advance_form()
	_check(boss.phase == WizardBoss.Phase.STUN and boss.vulnerable, "Breaking stone armor opens its damage window")
	_check(_elapsed() > before + 50, "Boss battle clock advances during the vulnerable phase")
	boss._on_damaged(hit)
	_check(RunStats.get_run_snapshot()["progress"] == 9, "Stone segment clear records milestone")
	var stone_clear_time := _elapsed()
	if not await _until(func() -> bool: return boss.form_title() == "HANDS" and boss.phase == WizardBoss.Phase.SHIELD and boss.current_form != null):
		get_tree().quit(1)
		return
	_check(boss.form_title() == "HANDS" and boss.current_form != null, "Stone advances into the two-chain form")
	_check(arena._result_location(false) == "WIZARD HALL · HANDS", "A Boss loss names the current form")
	await _wait(0.12)
	_check(_elapsed() > stone_clear_time, "Elapsed ranking time advances into the hands form")
	boss.debug_advance_form()
	boss.debug_advance_form()
	_check(RunStats.get_run_snapshot()["progress"] == 10, "Both chain cuts record one segment")
	var hands_clear_time := _elapsed()
	if not await _until(func() -> bool: return boss.form_title() == "CORE" and boss.phase == WizardBoss.Phase.SHIELD and boss.current_form != null):
		get_tree().quit(1)
		return
	_check(boss.form_title() == "CORE", "Both chain cuts advance into the core form")
	await _wait(0.12)
	_check(_elapsed() > hands_clear_time, "Elapsed ranking time advances into the core form")
	boss.debug_advance_form()
	_check(RunStats.get_run_snapshot()["progress"] == 10 and boss.seg_hp > 0, "First core return only removes half the segment")
	boss.debug_advance_form()
	_check(RunStats.get_run_snapshot()["progress"] == 11, "Second core return clears the final segment")
	_check(boss.phase == WizardBoss.Phase.DYING, "Final segment enters the death presentation")
	hit.free()
	before = _elapsed()
	await _wait(0.25)
	_check(_elapsed() == before, "Final hit freezes clock before death presentation")
	if not await _until(func() -> bool: return arena.hud.result_panel.visible):
		get_tree().quit(1)
		return
	await get_tree().process_frame
	_check(RunStats.get_last_result()["victory"], "Victory result recorded")
	_check(arena.hud.progress_value.text == "11/11" and arena.hud.result_location.text == "WIZARD DEFEATED", "Formal victory displays all eleven milestones and the defeated boss")
	_check(not arena.hud.is_boss_bar_visible() and get_tree().get_nodes_in_group("boss_fx").is_empty(), "Victory removes form hazards and boss effects")
	_check(RunStats.get_last_result()["elapsed_ms"] == before, "Victory result does not count death animation")
	_check(RunStats.get_last_result()["ranking_status"] == "NOT RANKED", "Candidate never claims online upload")
	await _capture("actual-victory")
	_check(get_viewport().gui_get_focus_owner() == arena.hud.retry_button, "Victory focuses Retry")
	arena.hud.retry_button.pressed.emit()
	_check(not get_tree().paused and RunStats.get_run_snapshot()["progress"] == 0, "Retry resets progress and pause")
	_check(arena.hud.gameplay.visible and PlayerHud.visible and not arena.hud.result_panel.visible, "Retry restores gameplay and player HUD")
	await _wait(1.2)
	before = _elapsed()
	arena._player.update_hp(-arena._player.hp)
	arena._player.die()
	await _wait(0.25)
	_check(abs(_elapsed() - before) <= 25, "Player death slow motion excluded")
	if not await _until(func() -> bool: return arena.hud.result_panel.visible):
		get_tree().quit(1)
		return
	_check(not RunStats.get_last_result()["victory"], "Game over result recorded")
	_check(arena.hud.result_location.text == "DUNGEON · WAVE 1/3" and arena.hud.progress_value.text == "0/11", "Game over names the active wave before it has been cleared")
	_check(is_equal_approx(Engine.time_scale, 1.0), "Death resets game time scale")
	await _capture("actual-game-over")
	arena.hud.title_button.pressed.emit()
	if not await _until(func() -> bool:
		return get_tree().current_scene != null and not get_tree().current_scene is SurvivalArena and not LevelManager.is_loading_level):
		get_tree().quit(1)
		return
	_check(get_tree().paused, "Returning title preserves its pause")
	_check(SaveManager.load_game(save_id), "Load real saved checkpoint")
	if not await _until(func() -> bool: return get_tree().current_scene is SurvivalArena and not LevelManager.is_loading_level):
		get_tree().quit(1)
		return
	arena = get_tree().current_scene as SurvivalArena
	_check(RunStats.get_run_snapshot()["continued"], "Manual load becomes continued run")
	_check(RunStats.get_run_snapshot()["ranking_reason"] == "CONTINUED RUN", "Continued run clearly ineligible")
	_check(arena.kills == int(checkpoint["kills"]), "Checkpoint kills preserved")
	_check(RunStats.get_run_snapshot()["progress"] == 0, "First-wave checkpoint not credited as cleared")
	arena._player.update_hp(-arena._player.hp)
	arena._player.die()
	if not await _until(func() -> bool: return arena.hud.result_panel.visible):
		get_tree().quit(1)
		return
	_check(arena.hud.time_caption.text == "SESSION TIME" and arena.hud.progress_value.text == "0/9", "A real legacy checkpoint shows its session clock and nine milestones")
	_check(arena.hud.ranking_label.text == "CONTINUED RUN - NOT RANKED", "A real continued loss is excluded from ranking")
	await _capture("legacy-continued-game-over")
	arena.hud.title_button.pressed.emit()
	await _until(func() -> bool: return not LevelManager.is_loading_level)
	print("SURVIVAL_RANKING_TEST checks=%d failures=%d" % [_checks, _failures])
	get_tree().quit(0 if _failures == 0 else 1)
