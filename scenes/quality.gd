# SPDX-License-Identifier: GPL-3.0-only
extends Control

enum Pattern { WALL, TARGET, TYPE, TEXT, DESKTOP, GRAY, COLOR, TEXTURE, NOISE, SLIDES, SCROLL, PAN, LINE, FADE }
const IDS := ["wall", "target", "type", "text", "desktop", "gray", "color", "texture",
	"noise", "slides", "scroll", "pan", "line", "fade"]
const NAMES := ["综合测试墙", "清晰度标板", "文字阶梯", "密集小字", "桌面细节", "灰阶渐变",
	"色彩检验", "自然纹理", "高频噪声", "PPT 翻页", "滚动小字", "慢速平移", "细线移动", "淡入淡出"]
const PAGES := {
	Pattern.TARGET: ["组合", "棋盘格", "竖线", "横线", "西门子星", "斜线", "同心圆"],
	Pattern.GRAY: ["全幅 8-bit", "全幅抖动", "近黑 8-bit", "近黑抖动", "近白 8-bit", "近白抖动"],
	Pattern.COLOR: ["24 色卡", "肤色", "六色", "红", "绿", "蓝", "白", "黑"],
	Pattern.TEXTURE: ["组合", "草叶", "发丝", "木纹", "织物"],
	Pattern.NOISE: ["多尺度", "高复杂度原图"],
	Pattern.SLIDES: ["标题与正文", "文字与图表", "大色块", "密集文字"],
	Pattern.LINE: ["竖线横移", "横线竖移"],
	Pattern.FADE: ["纯色", "渐变"],
}
const SYNC_FPS := 60
const SLOT_FRAMES := 12 * SYNC_FPS
const INTERVALS := [0, 2, 3, 5]
const FONTS := [preload("res://asset/test_regular.otf"), preload("res://asset/test_light.otf"),
	preload("res://asset/test_bold.otf")]
const TARGETS := preload("res://scenes/quality_patterns.gdshader")
const TEXTURES := preload("res://scenes/quality_texture.gdshader")
const SIZES := [48, 36, 28, 24, 20, 18, 16, 14, 12, 10]
const PAPER := [Color.BLACK, Color.WHITE, Color("dedede"), Color.BLUE]
const INK := [Color.WHITE, Color.BLACK, Color("454545"), Color.RED]
const CARD := ["735244","c29682","627a9d","576c43","8580b1","67bdaa",
	"d67e2c","505ba6","c15a63","5e3c6c","9dbc40","e0a32e",
	"383d96","469449","af363c","e7c71f","bb5695","0885a1",
	"f3f3f2","c8c8c8","a0a0a0","7a7a79","555555","343434"]
const SKIN := ["ffe1c6","f2c6ac","daaa88","b38064","805440","533426"]
const RGB := ["ff0000","00ff00","0000ff","00ffff","ff00ff","ffff00","ffffff","000000"]
const COPY := [
	"微风吹过湖面，细密的波纹映出远处山林的轮廓。",
	"静态图像细节检验  AaBb  0123456789  Il1| O0 Q8",
	"清晨的光线穿过树叶，在桌面留下深浅交错的影子。",
	"Frame Sync Lab   1920 x 1080   60 Hz   +0.25 ms",
	"横竖撇捺 永字八法  精密网格  清晰度与色彩还原",
	"RGB #5EA8FF   AVMW   fi fl   :;,./?   [x] {y} (z)",
]
const CODE := ["def sample(frame, t):", "    delta = t - frame.start", "    if delta > 16.67:",
	"        return 'late'", "    return 'ready'", "# render next frame", "for i in range(120):",
	"    tick = clock.now()", "    draw(grid[i], tick)", "    total += 0.125"]
const ACCENT := Color("51dfc4")
const DARK := Color("101824")

var pattern: Pattern = Pattern.WALL
var page := 0
var weight := 0
var interval := 0
var scroll_speed := 120
var pan_speed := 1.0
var cycle := 5.0
var seed_value := 0
var origin_usec := 0
var offset_px := 0
var brightness := 0.0
var tiles: Array[ColorRect] = []
var used := 0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for i in 4:
		var tile := ColorRect.new()
		tile.mouse_filter = MOUSE_FILTER_IGNORE
		tile.material = ShaderMaterial.new()
		tile.hide()
		add_child(tile)
		tiles.append(tile)
	resized.connect(queue_redraw)


func pages() -> Array:
	return PAGES.get(pattern, ["单页"])


func restart(now: int) -> void:
	origin_usec = now
	offset_px = 0
	brightness = 0.0
	queue_redraw()


# Local playback uses the monotonic round clock. A delayed update may skip pages.
func advance(now: int) -> bool:
	var elapsed := now - origin_usec
	if pattern == Pattern.SLIDES and interval > 0:
		var step := interval * 1000000
		var flips := elapsed / step
		if flips > 0:
			origin_usec += flips * step
			page = (page + flips) % pages().size()
			queue_redraw()
			return true
	_animate(elapsed, 1000000)
	return false


# Seek directly to a shared UTC frame. No dependence on the last update or launch time.
func seek_utc(frame: int, playlist: bool) -> void:
	var before := pattern
	var previous_page := page
	if playlist:
		pattern = ((frame / SLOT_FRAMES) % IDS.size()) as Pattern
		frame %= SLOT_FRAMES
		page = frame * pages().size() / SLOT_FRAMES
		if before != pattern:
			offset_px = 0
			brightness = 0.0
	elif pattern == Pattern.SLIDES and interval > 0:
		page = (frame / (interval * SYNC_FPS)) % pages().size()
	if before != pattern or previous_page != page:
		queue_redraw()
	_animate(frame, SYNC_FPS)


func _animate(ticks: int, rate: int) -> void:
	match pattern:
		Pattern.SCROLL:
			var next := (ticks * scroll_speed / rate) % (COPY.size() * 18)
			if offset_px != next:
				offset_px = next
				queue_redraw()
		Pattern.PAN, Pattern.LINE, Pattern.FADE:
			if pattern == Pattern.PAN:
				# Bound shader coordinates even when ticks is an absolute timestamp.
				offset_px = (ticks % (rate * 3600)) * roundi(pan_speed * 10) * 24 / (rate * 10)
			elif pattern == Pattern.LINE:
				offset_px = (ticks * 120 / rate) % maxi(1, int(size[page]))
			else:
				var period := roundi(cycle * rate)
				brightness = 0.5 - 0.5 * cos(TAU * float(ticks % period) / period)
			_motion(tiles[0].material)


func _motion(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("offset_px", float(offset_px))
	if pattern == Pattern.FADE:
		mat.set_shader_parameter("brightness", brightness)


func _tile(rect: Rect2i, shader: Shader, kind: int) -> void:
	var tile := tiles[used]
	used += 1
	tile.position = rect.position
	tile.size = rect.size
	var mat := tile.material as ShaderMaterial
	mat.shader = shader
	mat.set_shader_parameter("pattern", kind)
	mat.set_shader_parameter("extent", Vector2(rect.size))
	mat.set_shader_parameter("seed_value", float(seed_value % 65521))
	_motion(mat)
	tile.show()


func _draw() -> void:
	used = 0
	var rect := Rect2i(Vector2i.ZERO, Vector2i(size))
	draw_rect(rect, DARK)
	match pattern:
		Pattern.WALL: _wall(rect)
		Pattern.TARGET: _tile(rect, TARGETS, page)
		Pattern.TYPE: _ladder(rect)
		Pattern.TEXT, Pattern.SCROLL: _text_wall(rect)
		Pattern.DESKTOP:
			_code(_cell(rect, 0, 2, 2))
			_table(_cell(rect, 1, 2, 2))
			_text_wall(_cell(rect, 2, 2, 2))
			_chart(_cell(rect, 3, 2, 2))
		Pattern.GRAY: _tile(rect, TARGETS, 7 + page)
		Pattern.COLOR:
			match page:
				0: _colors(rect, CARD, 6)
				1: _colors(rect, SKIN, 6)
				2: _colors(rect, RGB.slice(0, 6), 3)
				_: draw_rect(rect, Color(RGB[[0, 1, 2, 6, 7][page - 3]]))
		Pattern.TEXTURE: _tile(rect, TEXTURES, page)
		Pattern.NOISE: _tile(rect, TEXTURES, 5 + page)
		Pattern.SLIDES: _slide(rect)
		Pattern.PAN: _tile(rect, TEXTURES, 0)
		Pattern.LINE: _tile(rect, TARGETS, 14 + page)
		Pattern.FADE: _tile(rect, TARGETS, 16 + page)
	for i in range(used, tiles.size()):
		tiles[i].hide()


# Shared integer boundaries avoid gaps at odd viewport sizes.
func _cell(r: Rect2i, i: int, cols: int, rows: int) -> Rect2i:
	var at := Vector2i(i % cols, i / cols)
	var grid := Vector2i(cols, rows)
	var start := r.size * at / grid
	return Rect2i(r.position + start, r.size * (at + Vector2i.ONE) / grid - start)


func _label(r: Rect2i, text: String, px: int, color: Color, face := -1) -> void:
	var font: Font = FONTS[weight if face < 0 else face]
	var baseline := (r.size.y - roundi(font.get_height(px))) / 2 + roundi(font.get_ascent(px))
	draw_string(font, r.position + Vector2i(0, baseline), text, HORIZONTAL_ALIGNMENT_LEFT,
		maxi(1, r.size.x), px, color)


func _wall(rect: Rect2i) -> void:
	const TITLES := ["字号 / TYPE", "字重 / WEIGHT", "色度 / CHROMA", "代码 / CODE",
		"数据 / GRID", "分辨率 / OPTICS", "线对 / 1–4 PX", "灰阶 / LUMA",
		"色卡 / COLOR", "纹理 / FIBER", "图形 / PLOT", "颗粒 / NOISE"]
	for i in TITLES.size():
		var r := _cell(rect, i, 4, 3).grow(-3)
		_label(Rect2i(r.position + Vector2i(4, 0), Vector2i(r.size.x - 4, 22)),
			"%02d    %s" % [i + 1, TITLES[i]], 12, ACCENT, 2)
		r = r.grow_individual(0, -22, 0, 0)
		match i:
			0:
				var y := r.position.y
				var steps := SIZES if r.size.y >= 266 else [48, 36, 24, 18, 14, 10]
				if r.size.y < 174:
					steps = [28, 24, 18, 14, 10]
				for px in steps:
					var h: int = px + 4
					if y + h <= r.end.y:
						_label(Rect2i(r.position.x, y, r.size.x, h), "%d 永 Aa 08 清晰度 Il1 O0 123456789" % px, px, Color.WHITE)
					y += h
				for j in (r.end.y - y) / 16:
					_label(Rect2i(r.position.x, y + j * 16, r.size.x, 16), COPY[j % COPY.size()], 12, ACCENT)
			1:
				draw_rect(r, Color("f1f4f8"))
				for j in 3:
					var part := _cell(r, j, 1, 3).grow(-3)
					var rows := 3 if part.size.y > 75 else 2
					_label(_cell(part, 0, 1, rows), ["细体 Light", "常规 Regular", "粗体 Bold"][j], 18, DARK, j)
					_label(_cell(part, 1, 1, rows), "微风中的快乐  Il1|  O0Q8  123456", 13, DARK, j)
					if rows == 3:
						_label(_cell(part, 2, 1, rows), COPY[4], 11, DARK, j)
			2, 6:
				for j in 4:
					var part := _cell(r, j, 1, 4)
					if i == 2:
						draw_rect(part, PAPER[j])
						var rows := maxi(1, part.size.y / 23)
						for k in rows:
							_label(_cell(part, k, 1, rows).grow(-3), "彩色小字  Aa  0123456789  Il1 O0",
								16 - 2 * ((j + k) % 4), INK[j])
					else:
						draw_rect(part, Color.WHITE)
						for k in range(0, part.size.x, (j + 1) * 2):
							draw_rect(Rect2i(part.position.x + k, part.position.y,
								mini(j + 1, part.size.x - k), part.size.y), Color.BLACK)
			3: _code(r)
			4: _table(r)
			5: _tile(r, TARGETS, 0)
			7: _tile(r, TARGETS, 13)
			8:
				_colors(_cell(r, 0, 1, 3), SKIN, 6)
				_colors(_cell(r, 1, 1, 3), CARD, 6)
				_colors(_cell(r, 2, 1, 3), RGB.slice(0, 6), 6)
			9: _tile(r, TEXTURES, 0)
			10: _chart(r)
			11: _tile(r, TEXTURES, 5)


func _ladder(r: Rect2i) -> void:
	for i in 4:
		var col := _cell(r, i, 4, 1)
		draw_rect(col, PAPER[i])
		var y := col.position.y
		var gap := (r.size.y - 226) / SIZES.size()
		for px in SIZES:
			var h: int = px + gap
			_label(Rect2i(col.position.x + 4, y, col.size.x - 8, h),
				"%d 永Aa8 清晰度 Il1 O0" % px, px, INK[i])
			y += h


func _text_wall(r: Rect2i) -> void:
	draw_rect(r, Color("f7f7f4"))
	var cols := maxi(1, r.size.x / 340)
	for i in cols:
		var col := _cell(r, i, cols, 1).grow_individual(-7, 0, -7, 0)
		for j in range(-1, r.size.y / 18 + COPY.size() + 2):
			var y := col.position.y + j * 18 - offset_px
			if pattern != Pattern.SCROLL and (y < col.position.y or y + 18 > col.end.y):
				continue
			var index := posmod(j + i, COPY.size())
			_label(Rect2i(col.position.x, y, col.size.x, 18), COPY[index], 12, DARK)


func _code(r: Rect2i) -> void:
	const COLORS := ["83caff","eeeeee","ef9cbf","d1ed91","d1ed91","8e9dac"]
	draw_rect(r, Color("202739"))
	for i in r.size.y / 18:
		var line := Rect2i(r.position.x + 4, r.position.y + i * 18, r.size.x - 8, 18)
		_label(line, "%03d" % (i + 1), 11, Color("91a3bb"))
		var index := i % CODE.size()
		var value: String = CODE[index]
		var first := value.find(" ", value.length() - value.lstrip(" ").length())
		var area := line.grow_individual(-32, 0, 0, 0)
		if first < 0 or value.begins_with("#"):
			_label(area, value, 13, Color(COLORS[index % 6]))
		else:
			var prefix := value.left(first)
			var width := ceili(FONTS[weight].get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
			_label(area, prefix, 13, Color(COLORS[index % 6]))
			if width < area.size.x:
				_label(area.grow_individual(-width, 0, 0, 0), value.substr(first), 13, Color("f3c78b"))


func _table(r: Rect2i) -> void:
	var cols := maxi(1, r.size.x / 62)
	var rows := maxi(1, r.size.y / 20)
	draw_rect(r, Color("99adbb"))
	for i in rows * cols:
		var cell := _cell(r, i, cols, rows).grow_individual(0, 0, -1, -1)
		var header := i < cols
		draw_rect(cell, Color("16575b") if header else Color("edf6f6") if (i / cols) % 2 else Color.WHITE)
		_label(cell.grow(-3), "列 %02d" % (i + 1) if header else "%.3f" % (sin(i) * 83.0),
			12, Color.WHITE if header else DARK)


func _chart(r: Rect2i) -> void:
	draw_rect(r, Color("eff4fa"))
	for i in r.size.x / 24:
		var center := Vector2(r.position.x + 12 + i * 24, r.position.y + 12)
		match i % 3:
			0: draw_arc(center, 6, 0, TAU, 24, DARK, 1)
			1: draw_rect(Rect2(center - Vector2(5, 5), Vector2(10, 10)), DARK, false, 1)
			2:
				draw_line(center + Vector2(-6, 0), center + Vector2(6, 0), DARK, 1)
				draw_line(center + Vector2(0, -6), center + Vector2(0, 6), DARK, 1)
	r = r.grow_individual(0, -24, 0, 0)
	for y in range(12, r.size.y, 20):
		draw_rect(Rect2i(r.position.x, r.position.y + y, r.size.x, 1), Color("bccadd"))
	var previous := Vector2.ZERO
	for i in maxi(1, r.size.x / 16):
		var x := r.position.x + 8 + i * 16
		var h := roundi(r.size.y * (0.42 + 0.29 * sin(i * 0.52)))
		draw_rect(Rect2i(x - 5, r.end.y - h, 10, h), Color("3689ac"))
		var point := Vector2(x, r.position.y + roundi(r.size.y * (0.42 + 0.25 * cos(i * 0.74))))
		if i > 0:
			draw_line(previous, point, Color("d44233"), 1.0)
		draw_circle(point, 3, Color("d44233"))
		previous = point


func _colors(r: Rect2i, colors: Array, cols: int) -> void:
	for i in colors.size():
		draw_rect(_cell(r, i, cols, colors.size() / cols), Color(colors[i]))


func _slide(r: Rect2i) -> void:
	if page == 2:
		_colors(r, ["15354c","ef664b","ffca60","35b3aa"], 2)
		return
	if page == 3:
		_text_wall(r)
		return
	var body := r.grow(-mini(r.size.x, r.size.y) / 10)
	_label(_cell(body, 0, 1, 6), "0%d   /   FRAME SYNC LAB" % (page + 1), 20, ACCENT, 2)
	_label(_cell(body, 1, 1, 6), "细节与色彩" if page == 0 else "数据与趋势", 48, Color.WHITE, 2)
	body = body.grow_individual(0, -body.size.y / 3, 0, 0)
	if page == 1:
		_chart(_cell(body, 1, 2, 1))
		body = _cell(body, 0, 2, 1)
	for i in COPY.size():
		_label(_cell(body, i, 1, COPY.size()), COPY[i], 24 if page == 0 else 16, Color.WHITE)
