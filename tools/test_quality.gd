# SPDX-License-Identifier: GPL-3.0-only
# Run with Godot 4.7 --script res://tools/test_quality.gd on a real or virtual display.
extends SceneTree

const Quality = preload("res://scenes/quality.gd")
var lab
var failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	if not ok:
		push_error(detail)
		failed = true


func _select(key: String, index: int) -> void:
	if key == "mode":
		lab._select_mode(index)
		return
	if key == "pattern":
		lab._choose_pattern(index)
		return
	lab.controls[key].select(index)
	lab._changed(key)


func _press(code: Key, shift := false) -> void:
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = code
	key.shift_pressed = shift
	lab._input(key)


func _frame() -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _run() -> void:
	lab = load("res://scenes/lab.tscn").instantiate()
	root.add_child(lab)
	await process_frame
	var original := root.content_scale_mode
	_check(not lab.has_node("Interface/Header") and not lab.has_node("Interface/Actions"), "Top bar still present")
	_press(KEY_H)
	await _frame()
	_check(lab.start_button.is_visible_in_tree() and lab.export_button.is_visible_in_tree(), "Record actions")
	_press(KEY_ESCAPE)
	if "--check-fullscreen" in OS.get_cmdline_user_args():
		_press(KEY_F11)
		await create_timer(0.5).timeout
		var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
		_check(lab.fullscreen and root.size == screen and Vector2i(lab.background.size) == screen, "Fullscreen bounds")
		_check(Input.mouse_mode == Input.MOUSE_MODE_HIDDEN, "Fullscreen cursor")
		_press(KEY_TAB)
		await _frame()
		_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and lab.controls.size.disabled, "Fullscreen settings")
		_press(KEY_ESCAPE)
		_press(KEY_ESCAPE)
		await create_timer(0.5).timeout
		_check(not lab.fullscreen and root.content_scale_mode == original, "Fullscreen exit")
	_select("mode", 0)
	var shared_rect: Rect2 = lab.readout.get_rect()
	var shared_style: StyleBox = lab.readout.get_theme_stylebox("panel")
	_select("mode", 2)
	lab.set_process(false)
	lab.background.update_frame(0, 0)
	var bars := await _frame()
	lab.background.update_frame(1000000, 1)
	var moved := await _frame()
	_check(bars.get_pixel(200, 150) != moved.get_pixel(200, 150), "Static rainbow bars")
	_check(bars.get_pixel(200, 150) == moved.get_pixel(323, 150), "Rainbow speed")
	lab.controls.speed.value = 0.0
	lab.background.update_frame(2000000, 2)
	_check(bars.get_data() == (await _frame()).get_data(), "Zero speed")
	lab.controls.speed.value = 1.0
	lab.set_process(true)
	_press(KEY_Q)
	_check(lab.tabs.get_current_tab_control().name == "Quality" and lab.settings_panel.visible, "Quick entry")
	_select("pattern", Quality.Pattern.SLIDES)
	_check(lab.pattern_buttons.filter(func(button): return button.button_pressed).size() == 1, "Pattern selection")
	_check(lab.mode_buttons.filter(func(button): return button.button_pressed).size() == 1, "Mode selection")
	_check(not lab.get_node("Notifications/Toast").visible, "Settings obscured by toast")
	await _frame()
	var panel = lab.settings_panel.get_node("Panel")
	_check(panel.get_rect().end.y <= 648 and panel.get_rect().end.x <= 1152, "Settings overflow")
	for index in lab.tabs.get_tab_count():
		lab.tabs.current_tab = index
		await _frame()
		var content: Control = lab.tabs.get_current_tab_control()
		_check(content.get_rect().end.x <= lab.tabs.size.x and content.get_rect().end.y <= lab.tabs.size.y, "Tab overflow")
	lab._show_quality_tab()
	_select("pattern", Quality.Pattern.WALL)
	lab._play_quality(false)
	_check(not lab.readout.visible
		and not lab.get_node("Notifications/Toast").visible, "UI leaked into quality mode")
	for dimensions in [Vector2i(1152, 648), Vector2i(1920, 1080)]:
		root.size = dimensions
		await _frame()
		_select("pattern", Quality.Pattern.WALL)
		var wall := await _frame()
		_check(wall.get_size() == dimensions and Vector2i(lab.quality.size) == dimensions, "Native size")
		_check(wall.get_data() == (await _frame()).get_data(), "Static wall changed")
		_press(KEY_P)
		_check(lab.record.events.back().kind == "pattern_changed", "Pattern event")
		for page in [1, 2, 3]:
			_press(KEY_F)
			var image := await _frame()
			_check(lab.record.events.back().kind == "page_flip", "Page event")
			for y in [0, 1, dimensions.y / 2, dimensions.y - 1]:
				for x in dimensions.x:
					var parity: int = (x + y if page == 1 else x if page == 2 else y) % 2
					if image.get_pixel(x, y) != (Color.WHITE if parity else Color.BLACK):
						_check(false, "Line mismatch %s page %d at %d,%d" % [dimensions, page, x, y])
						break
		_press(KEY_P, true)
		_check(wall.get_data() == (await _frame()).get_data(), "Re-entered wall changed")
		_select("pattern", Quality.Pattern.GRAY)
		for page in 6:
			_select("page", page)
			var image := await _frame()
			_check(image.get_pixel(0, 0).r8 == [0, 0, 224][page / 2], "Gray minimum")
			_check(image.get_pixel(dimensions.x - 1, 0).r8 == [255, 32, 255][page / 2], "Gray maximum")
		print("Checked ", dimensions)
		_select("pattern", Quality.Pattern.TYPE)
		var weights := []
		for weight in 3:
			_select("weight", weight)
			var ladder := await _frame()
			_check(not weights.has(hash(ladder.get_data())), "Indistinguishable font weights")
			weights.append(hash(ladder.get_data()))
		_select("weight", 0)
	root.size = Vector2i(997, 602)
	_select("pattern", Quality.Pattern.WALL)
	await _frame()
	_check(Vector2i(lab.quality.size) == root.size, "Odd aspect ratio")
	for pattern in Quality.IDS.size():
		_select("pattern", pattern)
		for page in lab.quality.pages().size():
			_select("page", page)
			await RenderingServer.frame_post_draw
	_select("pattern", Quality.Pattern.SLIDES)
	_select("interval", 1)
	lab.quality.origin_usec -= 2000000
	await _frame()
	_check(lab.quality.page == 1 and lab.record.events.back().config.page == 2, "Auto flip")
	_check(lab.record.stable[-1] == 0, "Transition sample")
	var q = lab.quality
	for speed in [0, 1]:
		_select("pattern", Quality.Pattern.SCROLL)
		_select("scroll", speed)
		q.advance(q.origin_usec + 250000)
		_check(q.offset_px == [30, 75][speed], "Scroll speed")
	_select("pattern", Quality.Pattern.PAN)
	q.advance(q.origin_usec + 1500000)
	_check(q.offset_px == 36, "Pan speed")
	_select("pattern", Quality.Pattern.FADE)
	q.advance(q.origin_usec + 2500000)
	_check(is_equal_approx(q.brightness, 1.0), "Fade peak")
	q.advance(q.origin_usec + 5000000)
	_check(is_zero_approx(q.brightness), "Fade period")
	_press(KEY_TAB)
	lab._play_quality(true)
	lab.set_process(false)
	_check(lab.playlist and lab.sync.button_pressed, "Playlist sync")
	var peer := Quality.new()
	lab.add_child(peer)
	peer.size = q.size
	peer.seed_value = 20260905
	peer.interval = 3
	peer.hide()
	for i in Quality.NAMES.size():
		var at := 17000000 * Quality.SLOT_FRAMES * Quality.NAMES.size() + i * Quality.SLOT_FRAMES + 415
		q.seek_utc(at, true)
		_check(q.pattern == i, "Wrong playlist slot")
		var local := await _frame()
		q.hide()
		peer.show()
		peer.seek_utc(at + 5 * Quality.SLOT_FRAMES, true)
		peer.seek_utc(at, true)
		_check(local.get_data() == (await _frame()).get_data(), "UTC replay mismatch " + Quality.IDS[i])
		peer.hide()
		q.show()
	peer.queue_free()
	q.seek_utc(Quality.SLOT_FRAMES * Quality.Pattern.SLIDES + 179, true)
	_check(q.page == 0, "Early UTC flip")
	q.seek_utc(Quality.SLOT_FRAMES * Quality.Pattern.SLIDES + 180, true)
	_check(q.page == 1, "UTC flip boundary")
	_press(KEY_Q)
	_check(lab.selected_mode == 2 and not lab.quality.visible, "Restore rate background")
	lab.sync.button_pressed = false
	lab.set_process(true)
	_select("mode", 4)
	lab._stop_round()
	for page in 2:
		_select("pattern", Quality.Pattern.LINE)
		_select("page", page)
		q.advance(q.origin_usec + 1000000)
		var line := await _frame()
		for i in root.size[page]:
			var pixel := line.get_pixel(i, 10) if page == 0 else line.get_pixel(10, i)
			_check(pixel == (Color.WHITE if i == 120 else Color.BLACK), "Moving line thickness")
	for mode in 4:
		_select("mode", mode)
		await RenderingServer.frame_post_draw
		_check(lab.readout.get_rect() == shared_rect, "Readout layout differs by background")
		_check(lab.readout.get_theme_stylebox("panel") == shared_style, "Readout style differs by background")
		_check(lab.config_label.text.contains("密度"), "Missing shared configuration line")
		_check(root.content_scale_mode == original and lab.readout.visible and lab.background.visible, "Restore")
	if "--check-log" in OS.get_cmdline_user_args():
		lab._export_round()
		while lab.export_thread != null:
			await process_frame
		_check(not lab.last_export_path.is_empty(), "Log export")
		print("Log directory ", lab.last_export_path)
	print("Quality checks ", "FAILED" if failed else "passed")
	quit(1 if failed else 0)
