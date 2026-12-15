# SPDX-License-Identifier: GPL-3.0-only
extends Control

const Recorder = preload("res://scripts/frame_record.gd")
const Background = preload("res://scenes/background.gd")
const Quality = preload("res://scenes/quality.gd")
const MODES := ["轻负载", "典型桌面", "中强度负载 · 动态彩条", "高复杂度", "画质检验"]
const MODE_IDS := [Background.Mode.LIGHT, Background.Mode.DESKTOP, Background.Mode.MEDIUM, Background.Mode.HIGH, Background.Mode.QUALITY]
const LEVELS := ["低", "中", "高"]
const SIZES := [Vector2i(1152, 648), Vector2i(1920, 1080), Vector2i(2560, 1440)]
const MAX_SAMPLES := 2000000
const LOG_FILES := ["frames.csv", "report.json"]

@onready var background: Background = $Background
@onready var readout: Panel = $Interface/Readout
@onready var clock_label: Label = $Interface/Readout/Time
@onready var frame_label: Label = $Interface/Readout/Frame
@onready var stats_label: Label = $Interface/Readout/Stats
@onready var config_label: Label = $Interface/Readout/Config
@onready var status_label: Label = $Notifications/Toast/Margin/Row/Status
@onready var settings_panel: Control = $Interface/SettingsPanel
@onready var about_panel: Control = $Interface/AboutPanel
var fields: VBoxContainer
@onready var start_button: Button = $Interface/SettingsPanel/Panel/Margin/Content/Tabs/Record/Layout/Choices/Actions/Start
@onready var stop_button: Button = $Interface/SettingsPanel/Panel/Margin/Content/Tabs/Record/Layout/Choices/Actions/Stop
@onready var export_button: Button = $Interface/SettingsPanel/Panel/Margin/Content/Tabs/Record/Layout/Choices/Actions/Export
@onready var logs_button: Button = $Interface/SettingsPanel/Panel/Margin/Content/Tabs/Record/Layout/Detail/Files/Logs

var record := Recorder.new()
var controls: Dictionary = {}
var export_thread: Thread
var refresh_at := 0
var last_elapsed := 0
var last_number := 0
var initialized := false
var last_export_path := ""
var web_export_zip := PackedByteArray()
var toast_export_path := ""
@onready var fullscreen_button: Button = $Interface/SettingsPanel/Panel/Margin/Content/Header/Fullscreen
var fullscreen := false
var restore_mode := Window.MODE_WINDOWED
var quality := Quality.new()
var original_scale_mode: Window.ContentScaleMode
@onready var tabs: TabContainer = $Interface/SettingsPanel/Panel/Margin/Content/Tabs
@onready var detail: VBoxContainer = tabs.get_node("Quality/Layout/Detail")
@onready var sync: CheckButton = $Interface/SettingsPanel/Panel/Margin/Content/Footer/Sync
@onready var playback_status: Label = $Interface/SettingsPanel/Panel/Margin/Content/Footer/Status
var pattern_buttons: Array[Button] = []
var selected_pattern := 0
var previous_background := MODE_IDS.find(Background.Mode.MEDIUM)
var selected_mode := previous_background
var mode_buttons: Array[Button] = []
const MODE_GUIDE := [
	"静止网格适合测量低负载下的帧间隔和延迟。",
	"移动窗口与文字模拟桌面操作，最多显示 12 个窗口。",
	"彩条每秒移动一格，灰阶来回移动。速度设为 0 可定格。",
	"用噪声纹理和移动图元增加编码压力。",
	"按原生像素显示图案，自动隐藏计时。",
]
var playlist := false
var preview := false
const GUIDE := [
	"同屏比较 12 个区域。先找出模糊、色偏或细节丢失最明显的位置，再选左侧单项放大检查。",
	"用 1 px 棋盘格和横竖线检查缩放。观察星形中心、斜线和同心圆是否出现摩尔纹。",
	"从大到小读四列文字，比较不同底色下的最小可读字号。",
	"对照中英文、数字和标点，检查细笔画丢失与字符粘连。",
	"检查代码高亮、表格边框、小字和折线图的清晰度。",
	"切换原始与抖动渐变，对比近黑、近白区域的色带。",
	"对比肤色、六色与大面积纯色，检查色偏与边缘渗色。",
	"比较草叶、发丝、木纹和织物的细节保留程度。",
	"比较不同颗粒大小，观察编码后的块效应与涂抹。",
	"翻页后观察文字恢复清晰的时间。同步自动翻页按 UTC 对齐。",
	"观察匀速上滚时小字的可读性和拖影。",
	"以 24 px/s 为基准移动纹理，观察运动时细节变化。",
	"跟踪每秒移动 120 像素的单像素线，观察断线与残影。",
	"由暗到亮再到暗，观察亮度跳变与色带。",
]



func _ready() -> void:
	original_scale_mode = get_window().content_scale_mode
	quality.hide()
	add_child(quality)
	quality.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Engine.max_fps = 60
	if not OS.has_feature("web"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		get_window().min_size = Vector2i(800, 450)
	_build_modes()
	fields = tabs.get_node("Background/Layout/Detail/Fields")
	_option("level", "复杂度", LEVELS, 0)
	_number("speed", "运动速度 (倍)", 0.0, 5.0, 0.1, 1.0)
	_number("density", "细节密度", 0.5, 4.0, 0.5, 1.0)
	_number("elements", "动态元素", 0, 4096, 1, 64)
	_number("seed", "固定种子", 0, 2147483647, 1, 20260905)
	fields = tabs.get_node("Display/Layout/Choices/Fields")
	_option("size", "窗口客户区", ["1152 × 648", "1920 × 1080", "2560 × 1440"], 0)
	fields = tabs.get_node("Display/Layout/Detail/Fields")
	_option("vsync", "垂直同步", ["开启", "关闭"], 0)
	_number("target", "目标 FPS", 30, 240, 1, 60)
	fields = tabs.get_node("Record/Layout/Choices/Fields")
	_text("capture", "采集分辨率", "1920x1080")
	_number("bitrate", "码率 (kbps)", 1, 200000, 1000, 20000)
	_text("sink", "接收端预览尺寸", "1152x648（请核实）")
	fields = tabs.get_node("Record/Layout/Detail/Fields")
	_number("refresh", "刷新率 (Hz)", 1, 1000, 1, 60)
	_text("machine", "机器 / 显示器", OS.get_processor_name())
	_text("notes", "测试备注", "单独运行 / BreFlow source 请填写")
	_build_patterns()
	fields = detail.get_node("Fields")
	_option("page", "子页 / 方向", quality.pages(), 0)
	_option("weight", "测试字重", ["常规", "细体", "粗体"], 0)
	_option("interval", "自动翻页", ["手动", "2 秒", "3 秒", "5 秒"], 0)
	_option("scroll", "滚动速度", ["120 px/s", "300 px/s"], 0)
	_number("pan", "平移速度 (倍)", 0.0, 5.0, 0.1, 1.0)
	_number("cycle", "明暗周期（秒）", 1, 60, 1, 5)
	detail.get_node("Playback/Play").pressed.connect(_play_quality.bind(false))
	detail.get_node("Playback/Loop").pressed.connect(_play_quality.bind(true))
	sync.toggled.connect(_sync_toggled)
	start_button.pressed.connect(_new_round)
	stop_button.pressed.connect(_stop_round)
	export_button.pressed.connect(_export_round)
	fullscreen_button.pressed.connect(_toggle_fullscreen)
	$Interface/SettingsPanel/Panel/Margin/Content/Header/About.pressed.connect(_toggle_about)
	logs_button.pressed.connect(_open_last_export)
	$Notifications/Toast/Margin/Row/Open.pressed.connect(_open_toast_export)
	$NotificationTimer.timeout.connect(func(): $Notifications/Toast.hide())
	$Interface/SettingsPanel/Panel/Margin/Content/Header/Close.pressed.connect(_toggle_settings)
	tabs.get_node("Record/Layout/Detail/Files/Folder").pressed.connect(_open_folder)
	if OS.has_feature("web"):
		controls.size.set_item_text(0, "随浏览器调整")
		controls.vsync.set_item_text(0, "由浏览器调度")
		controls.size.disabled = true
		controls.vsync.disabled = true
		logs_button.text = "下载日志"
		logs_button.disabled = true
		$Notifications/Toast/Margin/Row/Open.text = "下载日志"
		tabs.get_node("Record/Layout/Detail/Files/Folder").hide()
	$Interface/AboutPanel/Panel/Margin/Content/Header/Close.pressed.connect(_toggle_about)
	tabs.set_tab_title(0, "画面与运动")
	tabs.set_tab_title(1, "画质检验")
	tabs.set_tab_title(2, "窗口与帧率")
	tabs.set_tab_title(3, "测试记录")
	$Interface/AboutPanel/Panel/Margin/Content/Body.meta_clicked.connect(_open_about_link)
	$Interface/AboutPanel/Panel/Margin/Content/Identity/VersionBadge/Version.text = "v" + str(ProjectSettings.get_setting("application/config/version", "2.0"))
	get_window().size_changed.connect(_window_changed)
	_update_setting_availability()
	initialized = true
	_new_round()


const HELP := {
	"page": "F 循环切换子页、方向或幻灯片。单页图案无需切换。",
	"weight": "使用内置字体。字重对比区固定展示三种字重。",
	"interval": "仅用于 PPT。手动翻页后重新计时。",
	"scroll": "小字每秒向上滚动的实际像素数。",
	"pan": "1 倍为每秒 24 像素，与画面与运动中的速度同步。",
	"cycle": "完成一次由暗到亮再到暗的时间。",
	"level": "一键设置细节密度与元素数量。低 1× / 64，中 2× / 512，高 4× / 2048。",
	"speed": "运动速度倍率：1 为默认，0 为静止。中强度彩条每秒横移一格，灰阶同步变化。",
	"density": "高复杂度纹理的细密程度。数值越大，纹理越细；不等于编码码率。",
	"elements": "移动图元的数量。典型桌面最多显示 12 个窗口，高复杂度最多 4096 个图元。",
	"seed": "相同种子与设置可重复相同运动轨迹；改变种子会重新排列动态元素。",
	"size": "只改变此程序的客户区，不改变桌面、BreFlow 采集或 sink 预览尺寸。",
	"vsync": "与显示器刷新同步。建议以 60 Hz + 开启为基线，关闭后另建轮次比较。",
	"target": "应用更新帧率上限，不是实测 FPS。基线使用 60，实测值见主画面。",
	"refresh": "手动填写显示器当前刷新率，仅写入报告，不会修改显示器设置。",
	"capture": "填写 BreFlow source 的采集分辨率，例如 1920x1080，仅记录。",
	"bitrate": "填写 BreFlow 编码器目标码率，单位 kbps。20000 = 20 Mbps，仅记录。",
	"sink": "填写接收端预览客户区大小，与采集分辨率分开记录。",
	"machine": "填写 CPU / GPU、显示器型号和 source 机器信息，便于复现。",
	"notes": "注明单独运行或同时运行 BreFlow、连接方式及本轮要比较的条件。"
}

const WEB_HELP := {
	"size": "客户区大小随浏览器页面调整。",
	"vsync": "网页更新由浏览器调度。"
}


func _field(key: String, caption: String, input: Control) -> void:
	var help: String = HELP[key]
	if OS.has_feature("web"):
		help = WEB_HELP.get(key, help)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := Label.new()
	label.text = caption
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.tooltip_text = help
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(label)
	input.custom_minimum_size = Vector2(266, 40)
	if input is LineEdit:
		input.expand_to_text_length = false
	input.tooltip_text = help
	row.add_child(input)
	fields.add_child(row)
	controls[key] = input


func _open_about_link(meta: Variant) -> void:
	var error := OS.shell_open(str(meta))
	if error != OK:
		_notify("打开链接失败：" + error_string(error))


func _update_setting_availability() -> void:
	var mode: int = MODE_IDS[selected_mode]
	var has_elements := mode == Background.Mode.DESKTOP or mode == Background.Mode.HIGH
	mode_buttons[selected_mode].button_pressed = true
	var info := tabs.get_node("Background/Layout/Detail")
	info.get_node("Title").text = MODES[selected_mode]
	info.get_node("Hint").text = MODE_GUIDE[selected_mode]
	info.get_node("Preview").visible = mode in [Background.Mode.LIGHT, Background.Mode.MEDIUM]
	info.get_node("OpenQuality").visible = mode == Background.Mode.QUALITY
	controls.level.get_parent().visible = has_elements
	controls.speed.get_parent().visible = mode != Background.Mode.LIGHT and mode != Background.Mode.QUALITY
	controls.elements.get_parent().visible = has_elements
	controls.seed.get_parent().visible = has_elements or mode == Background.Mode.QUALITY
	controls.density.get_parent().visible = mode == Background.Mode.HIGH
	var p := selected_pattern
	controls.page.get_parent().visible = controls.page.item_count > 1
	controls.weight.get_parent().visible = p in [Quality.Pattern.WALL, Quality.Pattern.TYPE, Quality.Pattern.TEXT,
		Quality.Pattern.DESKTOP, Quality.Pattern.SCROLL, Quality.Pattern.SLIDES]
	controls.interval.get_parent().visible = p == Quality.Pattern.SLIDES
	controls.scroll.get_parent().visible = p == Quality.Pattern.SCROLL
	controls.pan.get_parent().visible = p == Quality.Pattern.PAN
	controls.cycle.get_parent().visible = p == Quality.Pattern.FADE
	pattern_buttons[p].button_pressed = true
	detail.get_node("Title").text = Quality.NAMES[p]
	detail.get_node("Hint").text = GUIDE[p]


func _option(key: String, caption: String, items: Array, selected: int) -> void:
	var input := OptionButton.new()
	for item in items:
		input.add_item(item)
	input.select(selected)
	_field(key, caption, input)
	input.item_selected.connect(func(_index: int): _changed(key))


func _number(key: String, caption: String, minimum: float, maximum: float, step: float, value: float) -> void:
	var input := SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = step
	input.value = value
	_field(key, caption, input)
	input.value_changed.connect(func(_value: float): _changed(key))


func _text(key: String, caption: String, value: String) -> void:
	var input := LineEdit.new()
	input.text = value
	_field(key, caption, input)
	input.text_submitted.connect(func(_text_value: String): _changed(key))
	input.focus_exited.connect(func(): _changed(key))


func _config() -> Dictionary:
	var web := OS.has_feature("web")
	var screen := DisplayServer.window_get_current_screen()
	var client := DisplayServer.window_get_size()
	var desktop := DisplayServer.screen_get_size(screen)
	var refresh_rate := -1.0 if web else DisplayServer.screen_get_refresh_rate(screen)
	var config := {"mode": MODES[selected_mode], "mode_index": MODE_IDS[selected_mode],
		"complexity": LEVELS[controls.level.selected], "speed": controls.speed.value,
		"density": controls.density.value, "elements": int(controls.elements.value),
		"seed": int(controls.seed.value),
		"requested_window": "browser" if web else str(SIZES[controls.size.selected]),
		"client_width": client.x, "client_height": client.y,
		"desktop_width": desktop.x, "desktop_height": desktop.y, "screen_index": screen,
		"screen_refresh_hz_reported": refresh_rate if is_finite(refresh_rate) else -1.0,
		"display_refresh_hz_user": controls.refresh.value,
		"vsync_requested": "browser" if web else ("enabled" if controls.vsync.selected == 0 else "disabled"),
		"vsync_reported": DisplayServer.window_get_vsync_mode(), "target_fps": Engine.max_fps,
		"capture_resolution_user": controls.capture.text, "bitrate_kbps_user": controls.bitrate.value,
		"sink_preview_user": controls.sink.text, "machine_user": controls.machine.text,
		"notes_user": controls.notes.text, "os": OS.get_name(), "os_version": OS.get_version(),
		"app_version": ProjectSettings.get_setting("application/config/version", "2.0"),
		"godot": Engine.get_version_info().string, "renderer": "gl_compatibility",
		"background_resource_error": background.resource_error,
		"settings_visible": settings_panel.visible, "about_visible": about_panel.visible,
		"toolbar_visible": false, "fullscreen": fullscreen,
		"playback_clock": "utc_60" if sync.button_pressed else "local", "playlist": playlist}
	if playlist:
		config.seed = quality.seed_value
		config.speed = quality.pan_speed
	if quality.visible:
		config.merge({"pattern_id": Quality.IDS[quality.pattern], "page": quality.page + 1,
			"font_weight": controls.weight.get_item_text(quality.weight),
			"flip_interval_s": quality.interval, "scroll_px_s": quality.scroll_speed,
			"fade_period_s": quality.cycle})
	return config


func _choice(title: String, group: ButtonGroup, action: Callable) -> Button:
	var button := Button.new()
	button.toggle_mode = true
	button.button_group = group
	button.text = title
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 47
	button.pressed.connect(action)
	return button


func _build_modes() -> void:
	var group := ButtonGroup.new()
	tabs.get_node("Background/Layout/Detail/Preview/Texture").material = background.get_node("Texture").material
	var list := tabs.get_node("Background/Layout/Choices/Modes")
	for i in MODES.size():
		var button := _choice(MODES[i], group, _select_mode.bind(i))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		list.add_child(button)
		mode_buttons.append(button)
	tabs.get_node("Background/Layout/Detail/OpenQuality").pressed.connect(_show_quality_tab)


func _select_mode(index: int) -> void:
	selected_mode = index
	_changed("mode")


func _show_quality_tab() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(tabs.get_node("Quality"))


func _build_patterns() -> void:
	var group := ButtonGroup.new()
	var choices := tabs.get_node("Quality/Layout/Choices")
	for i in Quality.NAMES.size():
		var button := _choice(Quality.NAMES[i], group, _choose_pattern.bind(i))
		var section := "Static" if i < Quality.Pattern.SLIDES else "Motion"
		choices.get_node(section).add_child(button)
		pattern_buttons.append(button)


func _choose_pattern(index: int) -> void:
	selected_pattern = index
	playlist = false
	_changed("pattern")


func _quick_quality() -> void:
	if quality.visible:
		playlist = false
		_select_mode(previous_background)
	else:
		_show_quality_tab()
		_toggle_settings()


func _play_quality(loop: bool) -> void:
	playlist = loop
	if loop:
		sync.set_pressed_no_signal(true)
	preview = not record.active
	_select_mode(MODE_IDS.find(Background.Mode.QUALITY))
	_toggle_settings()


func _sync_toggled(enabled: bool) -> void:
	if not enabled:
		playlist = false
	_changed("sync")


func _update_playback_status(frame: int) -> void:
	var label: String = MODES[selected_mode]
	if quality.visible:
		label = ("轮播 · " if playlist else "") + Quality.NAMES[quality.pattern]
	var live := record.active or preview
	var clock := "本机计时"
	if sync.button_pressed:
		var seconds := frame / Quality.SYNC_FPS
		clock = "UTC %02d:%02d:%02d" % [(seconds / 3600) % 24, (seconds / 60) % 60, seconds % 60]
	if not live:
		clock = "已停止 · N 新一轮"
	var client := get_window().size
	playback_status.text = "%s    %s    %d × %d" % [label, clock, client.x, client.y]


func _toggle_fullscreen() -> void:
	var window := get_window()
	if settings_panel.visible or about_panel.visible:
		settings_panel.hide()
		about_panel.hide()
		get_viewport().gui_release_focus()
	if fullscreen:
		window.mode = restore_mode
	else:
		restore_mode = window.mode
		window.mode = Window.MODE_FULLSCREEN if OS.has_feature("web") else Window.MODE_EXCLUSIVE_FULLSCREEN
	_refresh_window_mode()


func _refresh_window_mode() -> void:
	# Browsers and the desktop can also leave fullscreen outside our input handler.
	var active := get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if active != fullscreen:
		fullscreen = active
		fullscreen_button.text = "退出全屏   F11" if active else "全屏   F11"
		controls.size.disabled = active or OS.has_feature("web")
		if active:
			$NotificationTimer.stop()
			$Notifications/Toast.hide()
		_apply_scale()
		record.mark(Time.get_ticks_usec(), "fullscreen_changed", _config())
	var hide_cursor := fullscreen and not settings_panel.visible and not about_panel.visible
	var cursor := Input.MOUSE_MODE_HIDDEN if hide_cursor else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != cursor:
		Input.mouse_mode = cursor


func _apply_scale() -> void:
	var native_size := fullscreen or quality.visible
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED if native_size else original_scale_mode
	_fit_interface()


func _fit_interface() -> void:
	if quality.visible or fullscreen:
		var client := get_viewport_rect().size
		var factor := minf(client.x / 1152.0, client.y / 648.0)
		$Interface.transform = Transform2D(0, Vector2.ONE * factor, 0,
			(client - Vector2(1152, 648) * factor) * 0.5)
	else:
		$Interface.transform = Transform2D.IDENTITY


func _set_quality_mode(enabled: bool) -> void:
	quality.visible = enabled
	_apply_scale()
	readout.visible = not enabled
	if enabled:
		$NotificationTimer.stop()
		$Notifications/Toast.hide()
		quality.restart(Time.get_ticks_usec())


func _sync_quality(key: String) -> void:
	if key == "pattern":
		controls.page.clear()
		for title in Quality.PAGES.get(selected_pattern, ["单页"]):
			controls.page.add_item(title)
		controls.page.select(0)
	if playlist:
		quality.weight = 0
		quality.interval = 3
		quality.scroll_speed = 120
		quality.cycle = 5
		quality.seed_value = 20260905
		quality.pan_speed = 1.0
		quality.restart(Time.get_ticks_usec())
		quality.seek_utc(_utc_frame(), true)
		return
	quality.pattern = selected_pattern as Quality.Pattern
	quality.page = controls.page.selected
	quality.weight = controls.weight.selected
	quality.interval = Quality.INTERVALS[controls.interval.selected]
	quality.scroll_speed = [120, 300][controls.scroll.selected]
	quality.cycle = controls.cycle.value
	quality.seed_value = int(controls.seed.value)
	if key == "pan":
		controls.speed.set_value_no_signal(controls.pan.value)
	else:
		controls.pan.set_value_no_signal(controls.speed.value)
	quality.pan_speed = controls.speed.value
	if key in ["pattern", "page", "interval", "cycle", "scroll", "pan", "speed", "sync"]:
		quality.restart(Time.get_ticks_usec())
	else:
		quality.queue_redraw()


func _changed(key: String) -> void:
	if not initialized:
		return
	if key == "level":
		var index: int = controls.level.selected
		controls.density.set_value_no_signal([1.0, 2.0, 4.0][index])
		controls.elements.set_value_no_signal([64, 512, 2048][index])
	if key == "size":
		DisplayServer.window_set_size(SIZES[controls.size.selected])
	if key == "vsync":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if controls.vsync.selected == 0 else DisplayServer.VSYNC_DISABLED)
	if key == "target":
		Engine.max_fps = int(controls.target.value)
	if key == "mode":
		var enabled: bool = MODE_IDS[selected_mode] == Background.Mode.QUALITY
		if not enabled:
			previous_background = selected_mode
			playlist = false
			preview = false
		_set_quality_mode(enabled)
	_sync_quality(key)
	if quality.visible and sync.button_pressed and not playlist:
		quality.seek_utc(_utc_frame(), false)
		controls.page.select(quality.page)
	_update_setting_availability()
	var config := _config()
	var kind := "setting_changed:" + key
	if quality.visible and key in ["pattern", "page"]:
		kind = "pattern_changed" if key == "pattern" else "page_flip"
	record.mark(Time.get_ticks_usec(), kind, config)
	background.configure(config)
	background.update_frame(last_elapsed, last_number)
	_update_config_label(config)
	if not settings_panel.visible:
		_notify("设置已更新")
	_show_resource_error()


func _window_changed() -> void:
	if initialized:
		_fit_interface()
		var config := _config()
		record.mark(Time.get_ticks_usec(), "window_size_changed", config)
		_update_config_label(config)


func _new_round() -> void:
	if export_thread != null:
		return
	preview = false
	var config := _config()
	background.configure(config)
	record.begin(Time.get_ticks_usec(), config)
	if quality.visible:
		quality.restart(record.start_usec)
	last_elapsed = 0
	last_number = 0
	cached_fps = 0.0
	refresh_at = 0
	stop_button.disabled = false
	export_button.disabled = false
	_update_config_label(config)
	_notify("前 3 秒预热 · Tab 设置 · F11 全屏")
	_show_resource_error()


func _show_resource_error() -> void:
	if not background.resource_error.is_empty():
		_notify(background.resource_error)


func _stop_round() -> void:
	preview = false
	if record.active:
		record.finish(Time.get_ticks_usec(), _config())
		stop_button.disabled = true
		_notify("本轮已结束")


func _utc_frame() -> int:
	return floori(Time.get_unix_time_from_system() * Quality.SYNC_FPS)


func _advance_quality(now: int, frame: int) -> void:
	var old_pattern := quality.pattern
	var old_page := quality.page
	if sync.button_pressed:
		quality.seek_utc(frame, playlist)
	else:
		quality.advance(now)
	if old_pattern == quality.pattern and old_page == quality.page:
		return
	if not playlist:
		controls.page.select(quality.page)
	record.mark(now, "pattern_changed" if old_pattern != quality.pattern else "page_flip", _config())


func _process(_delta: float) -> void:
	_refresh_window_mode()
	if export_thread != null and not export_thread.is_alive():
		var result: Dictionary = export_thread.wait_to_finish()
		export_thread = null
		start_button.disabled = false
		export_button.disabled = false
		var export_path: String = result.get("path", "")
		if not export_path.is_empty():
			last_export_path = export_path
		_notify(result.message, export_path)
	var frame := _utc_frame() if sync.button_pressed else 0
	if settings_panel.visible:
		_update_playback_status(frame)
	if not record.active and not preview:
		return
	# Frame statistics always use the monotonic clock, even during UTC playback.
	var now := Time.get_ticks_usec()
	if quality.visible:
		_advance_quality(now, frame)
	if not record.active:
		return
	record.sample(now)
	last_elapsed = now - record.start_usec
	last_number = record.ticks.size()
	var presentation := last_elapsed
	if sync.button_pressed:
		presentation = (frame % (86400 * Quality.SYNC_FPS)) * 1000000 / Quality.SYNC_FPS
	var millis := int(presentation / 1000)
	clock_label.text = "%02d:%02d:%02d.%03d" % [int(millis / 3600000), int(millis / 60000) % 60, int(millis / 1000) % 60, millis % 1000]
	frame_label.text = "UPDATE #%09d  |  dt %7.3f ms" % [last_number, record.intervals[-1] / 1000.0]
	background.update_frame(presentation, last_number)
	if sync.button_pressed and not quality.visible:
		frame_label.text = "UTC   /   FRAME %07d" % (frame % (86400 * Quality.SYNC_FPS))
	# Rolling maximum is live every frame; the rolling window is only five seconds.
	var recent := record.recent()
	if now >= refresh_at:
		cached_fps = recent.fps
		refresh_at = now + 250000
	stats_label.text = "实际更新 %.2f FPS  ·  最近 5 秒最大 %.3f ms  ·  %s" % [cached_fps, recent.max_ms, "预热 / 切换区间" if record.stable[-1] == 0 else "稳定统计区间"]
	if sync.button_pressed and not quality.visible:
		stats_label.text = "同步播放   ·   60 帧 / 秒"
	if last_number >= MAX_SAMPLES:
		_stop_round()
		_notify("达到 200 万条内存记录上限，已停止；请导出后新建轮次。")


var cached_fps := 0.0


func _update_config_label(config: Dictionary) -> void:
	if sync.button_pressed:
		config_label.text = "%s  ·  %d × %d  ·  v%s" % [config.mode, config.client_width, config.client_height, config.app_version]
		return
	config_label.text = "%s / %s  密度 %.1f  数量 %d  ·  客户区 %d×%d  ·  %s" % [
		config.mode, config.complexity, config.density, config.elements,
		config.client_width, config.client_height, record.round_id]


func _toggle_settings() -> void:
	if not settings_panel.visible and quality.visible:
		_show_quality_tab()
	settings_panel.visible = not settings_panel.visible
	if settings_panel.visible:
		$Notifications/Toast.hide()
		_update_playback_status(_utc_frame())
	about_panel.hide()
	if not settings_panel.visible:
		get_viewport().gui_release_focus()
	record.mark(Time.get_ticks_usec(), "settings_visibility", _config())


func _toggle_about() -> void:
	about_panel.visible = not about_panel.visible
	settings_panel.hide()
	if not about_panel.visible:
		get_viewport().gui_release_focus()
	record.mark(Time.get_ticks_usec(), "about_visibility", _config())


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and not settings_panel.visible and not about_panel.visible:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_toggle_settings()
		elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
			_toggle_fullscreen()
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	# Tab always controls the settings overlay, including while editing a field.
	if event.keycode == KEY_F11:
		_toggle_fullscreen()
	elif event.keycode == KEY_TAB:
		_toggle_settings()
	elif event.keycode == KEY_ESCAPE and (settings_panel.visible or about_panel.visible):
		settings_panel.hide()
		about_panel.hide()
		get_viewport().gui_release_focus()
		record.mark(Time.get_ticks_usec(), "overlay_closed", _config())
	elif settings_panel.visible or about_panel.visible:
		return
	else:
		match event.keycode:
			KEY_Q: _quick_quality()
			KEY_ESCAPE:
				if fullscreen:
					_toggle_fullscreen()
			KEY_H:
				_toggle_settings()
				tabs.current_tab = tabs.get_tab_idx_from_control(tabs.get_node("Record"))
			KEY_P:
				if quality.visible:
					var step := -1 if event.shift_pressed else 1
					_choose_pattern(posmod(quality.pattern + step, Quality.IDS.size()))
			KEY_F:
				if quality.visible and quality.pages().size() > 1:
					var next_page := (quality.page + 1) % quality.pages().size()
					if playlist:
						_choose_pattern(quality.pattern)
					if sync.button_pressed and quality.pattern == Quality.Pattern.SLIDES:
						controls.interval.select(0)
					controls.page.select(next_page)
					_changed("page")
			KEY_N: _new_round()
			KEY_SPACE: _stop_round()
			KEY_E: _export_round()
			_: return
	get_viewport().set_input_as_handled()


func _notify(message: String, export_path: String = "") -> void:
	if (quality.visible or fullscreen) and not settings_panel.visible:
		return
	status_label.text = message
	status_label.tooltip_text = message if export_path.is_empty() else export_path
	toast_export_path = export_path
	$Notifications/Toast/Margin/Row/Open.visible = not export_path.is_empty()
	$Notifications/Toast.show()
	$NotificationTimer.start()


func _open_toast_export() -> void:
	if OS.has_feature("web"):
		_download_web_export()
	else:
		_open_log_path(toast_export_path)


func _open_last_export() -> void:
	if OS.has_feature("web"):
		_download_web_export()
	elif last_export_path.is_empty():
		_open_folder()
	else:
		_open_log_path(last_export_path)


func _open_log_path(path: String) -> void:
	if path.is_empty():
		return
	var error := OS.shell_open(path)
	if error != OK:
		_notify("打开日志失败：" + error_string(error))


func _open_folder() -> void:
	var path := ProjectSettings.globalize_path("user://exports")
	var error := DirAccess.make_dir_recursive_absolute(path)
	if error == OK:
		error = OS.shell_open(path)
	if error != OK:
		_notify("无法打开记录目录：" + error_string(error))


func _export_round() -> void:
	if export_thread != null:
		return
	_stop_round()
	if record.ticks.is_empty():
		_notify("没有帧记录，请先开始一轮测试。")
		return
	var export_name := "%s_export_%d" % [record.round_id, Time.get_ticks_usec()]
	if OS.has_feature("web"):
		_export_web(export_name)
		return
	start_button.disabled = true
	export_button.disabled = true
	_notify("正在导出日志…")
	var path := ProjectSettings.globalize_path("user://exports".path_join(export_name))
	export_thread = Thread.new()
	var error := export_thread.start(_write_export.bind(path, record))
	if error != OK:
		export_thread = null
		start_button.disabled = false
		export_button.disabled = false
		_notify("无法启动导出：" + error_string(error))


func _export_web(export_name: String) -> void:
	# The single-threaded Web template exports after the round stops.
	# Keep the download in the same browser input event.
	var path := "/tmp".path_join(export_name)
	var result := _write_export(path, record)
	var zip_path := path.path_join(export_name + ".zip")
	var error := OK
	var contents := PackedByteArray()
	if result.has("path"):
		error = _zip_export(path, zip_path)
		if error == OK:
			var file := FileAccess.open(zip_path, FileAccess.READ)
			if file == null:
				error = FileAccess.get_open_error()
			else:
				contents = file.get_buffer(file.get_length())
				if contents.size() != file.get_length():
					error = ERR_FILE_CANT_READ
	for filename in LOG_FILES + [zip_path.get_file()]:
		var artifact := path.path_join(filename)
		if FileAccess.file_exists(artifact):
			DirAccess.remove_absolute(artifact)
	if DirAccess.dir_exists_absolute(path):
		DirAccess.remove_absolute(path)
	if not result.has("path"):
		_notify(result.message)
	elif error != OK or contents.is_empty():
		_notify("日志压缩失败：" + error_string(error if error != OK else ERR_FILE_CANT_READ))
	else:
		web_export_zip = contents
		last_export_path = zip_path.get_file()
		logs_button.disabled = false
		_download_web_export()
		_notify("已发起日志下载", last_export_path)


static func _zip_export(path: String, zip_path: String) -> Error:
	var zip := ZIPPacker.new()
	zip.compression_level = ZIPPacker.COMPRESSION_FAST
	var error := zip.open(zip_path)
	if error != OK:
		return error
	for filename in LOG_FILES:
		var input := FileAccess.open(path.path_join(filename), FileAccess.READ)
		if input == null:
			error = FileAccess.get_open_error()
			break
		error = zip.start_file(filename)
		if error != OK:
			break
		while input.get_position() < input.get_length() and error == OK:
			var chunk := input.get_buffer(65536)
			error = ERR_FILE_CANT_READ if chunk.is_empty() else zip.write_file(chunk)
		var close_error := zip.close_file()
		if error == OK:
			error = close_error
		if error != OK:
			break
	var close_error := zip.close()
	return close_error if error == OK else error


func _download_web_export() -> void:
	if not web_export_zip.is_empty():
		JavaScriptBridge.download_buffer(web_export_zip, last_export_path, "application/zip")


static func _write_export(path: String, data: FrameRecord) -> Dictionary:
	# Main thread freezes this record until the worker has finished. No scene API here.
	var error := DirAccess.make_dir_recursive_absolute(path)
	if error != OK:
		return {"message": "创建导出目录失败：" + error_string(error)}
	var file := FileAccess.open(path.path_join(LOG_FILES[0]), FileAccess.WRITE)
	if file == null:
		return {"message": "创建 CSV 失败：" + error_string(FileAccess.get_open_error())}
	file.store_csv_line(PackedStringArray(["round_id", "ticks_usec", "elapsed_usec", "update_number", "interval_usec", "stable_sample", "segment"]))
	var all_values: Array[int] = []
	var stable_values: Array[int] = []
	var by_segment: Dictionary = {}
	for i in data.ticks.size():
		file.store_csv_line(PackedStringArray([data.round_id, str(data.ticks[i]),
			str(data.ticks[i] - data.start_usec), str(i + 1), str(data.intervals[i]),
			str(data.stable[i]), str(data.segments[i])]))
		if data.intervals[i] > 0:
			all_values.append(data.intervals[i])
		if data.stable[i] == 1:
			stable_values.append(data.intervals[i])
			var segment_id: int = data.segments[i]
			if not by_segment.has(segment_id):
				var empty: Array[int] = []
				by_segment[segment_id] = empty
			by_segment[segment_id].append(data.intervals[i])
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		return {"message": "CSV 写入失败（可能留下不完整文件）：" + error_string(error)}
	var summaries: Dictionary = {}
	for segment_id in by_segment:
		summaries[str(segment_id)] = Recorder.summarize(by_segment[segment_id])
	var report := {"schema_version": 1, "round_id": data.round_id,
		"initial_config": data.initial_config, "events": data.events,
		"all_intervals": Recorder.summarize(all_values),
		"stable_intervals": Recorder.summarize(stable_values), "stable_by_segment": summaries,
		"sample_count": data.ticks.size(), "percentile_method": "nearest_rank",
		"exclusion_policy": "first sample has no interval; 3s warmup; 1s after config/window/UI events; both interval endpoints must follow exclusion boundary",
		"measurement_scope": "application updates, not GPU completion, display presentation, capture frames or packet loss"}
	file = FileAccess.open(path.path_join(LOG_FILES[1]), FileAccess.WRITE)
	if file == null:
		return {"message": "统计报告创建失败：" + error_string(FileAccess.get_open_error())}
	file.store_string(JSON.stringify(report, "\t"))
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		return {"message": "统计报告写入失败：" + error_string(error)}
	return {"message": "日志已导出", "path": path}


func _exit_tree() -> void:
	if export_thread != null:
		export_thread.wait_to_finish()
