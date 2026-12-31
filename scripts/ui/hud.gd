class_name Hud
extends Control

var game: Game
var selected := 1
var spectating := ""
var _fx: ShaderMaterial
var _hurt := 0.0
var _mini: MapView
var _map: MapView
var _clock: Label
var _where: Label
var _cash: Label
var _stars: Label
var _bars: Control
var _slots: HBoxContainer
var _prompts: VBoxContainer
var _toasts: VBoxContainer
var _feed: VBoxContainer
var _big: Label
var _big_sub: Label
var _voice: VBoxContainer
var _speed: Label
var _goal: Label
var _results: PanelContainer
var _intro: PanelContainer
var _slot_sig := ""
var _talk: Dictionary = {}
var _tick := 0.0
var _where_t := 0
var _state_label: Label


func setup(g: Game) -> void:
	game = g
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = UiStyle.theme()
	var fx := ColorRect.new()
	fx.set_anchors_preset(PRESET_FULL_RECT)
	fx.mouse_filter = MOUSE_FILTER_IGNORE
	_fx = ShaderMaterial.new()
	_fx.shader = load("res://shaders/drunk.gdshader")
	fx.material = _fx
	add_child(fx)
	_mini = MapView.new()
	_mini.game = g
	_mini.clip_contents = true
	_mini.custom_minimum_size = Vector2(230, 230)
	_place(_mini, PRESET_BOTTOM_LEFT, Vector2(24, -254), Vector2(230, 230))
	_clock = UiStyle.label("02:00", 34)
	_place(_clock, PRESET_TOP_LEFT, Vector2(26, 16), Vector2(200, 40))
	_where = UiStyle.label("", 18, Color(1, 1, 1, 0.7))
	_place(_where, PRESET_TOP_LEFT, Vector2(28, 58), Vector2(400, 26))
	_goal = UiStyle.label("", 18, UiStyle.GOLD)
	_place(_goal, PRESET_TOP_LEFT, Vector2(28, 84), Vector2(600, 26))
	_cash = UiStyle.label("", 32, Color(0.5, 1, 0.55))
	_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_cash, PRESET_TOP_RIGHT, Vector2(-326, 14), Vector2(300, 40))
	_stars = UiStyle.label("", 34, Color(0.4, 0.65, 1))
	_stars.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_stars, PRESET_TOP_RIGHT, Vector2(-326, 50), Vector2(300, 44))
	_feed = VBoxContainer.new()
	_place(_feed, PRESET_TOP_RIGHT, Vector2(-446, 104), Vector2(420, 300))
	_bars = Control.new()
	_bars.draw.connect(_draw_bars)
	_place(_bars, PRESET_BOTTOM_LEFT, Vector2(268, -100), Vector2(240, 80))
	_slots = HBoxContainer.new()
	_slots.alignment = BoxContainer.ALIGNMENT_CENTER
	_place(_slots, PRESET_CENTER_BOTTOM, Vector2(-260, -92), Vector2(520, 72))
	_prompts = VBoxContainer.new()
	_prompts.alignment = BoxContainer.ALIGNMENT_END
	_place(_prompts, PRESET_CENTER_BOTTOM, Vector2(-260, -260), Vector2(520, 150))
	_toasts = VBoxContainer.new()
	_place(_toasts, PRESET_CENTER_TOP, Vector2(-330, 90), Vector2(660, 200))
	_big = UiStyle.label("", 72)
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_big, PRESET_CENTER, Vector2(-600, -170), Vector2(1200, 90))
	_big_sub = UiStyle.label("", 26, Color(1, 1, 1, 0.8))
	_big_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_big_sub, PRESET_CENTER, Vector2(-600, -80), Vector2(1200, 40))
	_state_label = UiStyle.label("", 28, Color(1, 0.75, 0.75))
	_state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_state_label, PRESET_CENTER, Vector2(-600, 40), Vector2(1200, 80))
	_voice = VBoxContainer.new()
	_voice.alignment = BoxContainer.ALIGNMENT_END
	_place(_voice, PRESET_BOTTOM_RIGHT, Vector2(-250, -330), Vector2(226, 200))
	_speed = UiStyle.label("", 44)
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_speed, PRESET_BOTTOM_RIGHT, Vector2(-326, -90), Vector2(300, 60))
	_map = MapView.new()
	_map.game = g
	_map.full = true
	_map.clip_contents = true
	_map.visible = false
	add_child(_map)
	_map.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 60)
	for l: Label in [_clock, _where, _goal, _cash, _stars, _big, _big_sub, _speed, _state_label]:
		l.add_theme_constant_override("outline_size", 8)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	Voice.talking_changed.connect(_on_talk)


func _exit_tree() -> void:
	if Voice.talking_changed.is_connected(_on_talk):
		Voice.talking_changed.disconnect(_on_talk)


func _place(c: Control, preset: int, pos: Vector2, s: Vector2) -> void:
	add_child(c)
	c.set_anchors_preset(preset)
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + s.x
	c.offset_bottom = pos.y + s.y
	c.mouse_filter = MOUSE_FILTER_IGNORE


func on_begin() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var s: Dictionary = game.st[game.me]
	var home: Dictionary = game.layout.homes[s.home]
	big(game.layout.venue_name().to_upper(), "02:00. Closing time. Find your way home before sunrise.")
	_intro = PanelContainer.new()
	var v := VBoxContainer.new()
	_intro.add_child(v)
	v.add_child(UiStyle.label("YOUR PHONE", 16, UiStyle.CYAN))
	v.add_child(UiStyle.label("Home: %s" % home.address, 24, UiStyle.GOLD))
	if game.find_item(game.me, "house_key", s.home) < 0:
		var holder := "Your house key fell on the floor. Find it in here, or break a window later."
		if game.players.size() > 1:
			holder = "You have the WRONG house key. Another player has yours. Trade, steal, or break a window."
		v.add_child(UiStyle.label(holder, 18, Color(1, 0.5, 0.5)))
	var mods := {"train_strike": "TRAIN STRIKE: no trains tonight.", "bus_strike": "BUS STRIKE: no buses tonight.", "checkpoint": "POLICE CHECKPOINTS on the north and south bridges.",
		"rain": "HEAVY RAIN: slippery roads.", "crackdown": "POLICE CRACKDOWN: more cops, more stars.", "football": "MATCH DAY: more trouble on the streets."}
	for m in game.layout.modifiers:
		v.add_child(UiStyle.label("News: " + mods[m], 18, Color(1, 0.7, 0.35)))
	v.add_child(UiStyle.label("Bus £2  |  Train £3  |  Taxi £%.0f shared pot  |  Or find a car" % game.taxi_fare(), 18))
	v.add_child(UiStyle.label("[M] map   [E] use   [F] vehicle   [T] team up   [V] talk", 18, Color(1, 1, 1, 0.7)))
	for l in v.get_children():
		(l as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place(_intro, PRESET_TOP_LEFT, Vector2(24, 130), Vector2(430, 150))
	move_child(_map, -1)
	var tw := create_tween()
	tw.tween_interval(13.0)
	tw.tween_property(_intro, "modulate:a", 0.0, 1.0)
	tw.tween_callback(_intro.queue_free)


func big(a: String, b: String) -> void:
	_big.text = a
	_big_sub.text = b
	_big.modulate.a = 1.0
	_big_sub.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(_big, "modulate:a", 0.0, 1.5)
	tw.parallel().tween_property(_big_sub, "modulate:a", 0.0, 1.5)


func toast(text: String, level := 0) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.INK, 8, UiStyle.PINK if level else UiStyle.CYAN, 10))
	var l := UiStyle.label(text, 20)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p.add_child(l)
	_toasts.add_child(p)
	while _toasts.get_child_count() > 3:
		var o := _toasts.get_child(0)
		_toasts.remove_child(o)
		o.queue_free()
	var tw := p.create_tween()
	tw.tween_interval(4.5)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)
	if level:
		Sfx.play("fail", -14.0)


func feed(text: String) -> void:
	var l := UiStyle.label(text, 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_feed.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(8.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)


func hurt(a: float) -> void:
	_hurt = maxf(_hurt, a)


func _on_talk(pid: int, on: bool) -> void:
	if on:
		_talk[pid] = true
	else:
		_talk.erase(pid)
	for c in _voice.get_children():
		c.queue_free()
	for k: int in _talk:
		_voice.add_child(UiStyle.label("♪ " + String(Net.roster.get(k, "?")), 20, UiStyle.CYAN))


func _process(delta: float) -> void:
	if game == null or not game.st.has(game.me):
		return
	var s: Dictionary = game.st[game.me]
	_hurt = maxf(0.0, _hurt - delta * 1.4)
	_fx.set_shader_parameter("amount", clampf((s.drunk - 20.0) / 75.0, 0.0, 1.0))
	_fx.set_shader_parameter("hurt", maxf(_hurt, 0.45 if s.hp < 25.0 else 0.0))
	_fx.set_shader_parameter("grey", 0.85 if s.state == "down" else 0.0)
	_map.visible = game.running and Input.is_action_pressed("map") or _map_pin
	_mini.visible = not _map.visible
	_bars.queue_redraw()
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.1
	var t := 2.0 + (1.0 - game.time_left / Game.MATCH_TIME) * 4.0
	_clock.text = "%02d:%02d" % [int(t), int(fmod(t, 1.0) * 60.0)]
	_clock.modulate = Color(1, 0.4, 0.3) if game.time_left < 120.0 else Color.WHITE
	var pl: Player = game.players[game.me]
	var p := pl.global_position
	_where_t -= 1
	if _where_t <= 0:
		_where_t = 6
		_where.text = "%s, %s" % [CityLayout.street_name(p), CityLayout.district_name(p)]
	var h: Dictionary = game.layout.homes[s.home]
	_goal.text = "HOME  %s   %d m" % [h.address, int(p.distance_to(h.door))]
	_cash.text = "£%.2f" % s.cash
	_stars.text = "★".repeat(s.wanted) if s.wanted > 0 else ""
	_speed.text = ""
	if s.car >= 0:
		_speed.text = "%d mph" % int(game.vehicle_speed(game.me) * 2.237)
	elif s.ride >= 0:
		var tr := game.transit[s.ride]
		_speed.text = ("Next: %s" if not tr.doors else "At: %s") % tr.stop_name
		_speed.add_theme_font_size_override("font_size", 24)
	if s.car >= 0:
		_speed.add_theme_font_size_override("font_size", 44)
	_state_label.text = ""
	if s.state == "down":
		_state_label.text = "KNOCKED OUT. Another player can help you up. Hospital in %d" % ceili(s.timer - _since(s))
	elif s.state == "jail":
		_state_label.text = "UNDER ARREST. Released in %d" % ceili(s.timer - _since(s))
	elif s.state == "home" and game.running:
		_state_label.text = "You are home. Watching %s  (click: next player)" % spectating if spectating != "" else "You are home."
	_update_slots(s)
	_update_prompts(pl)


var _map_pin := false
var _timer_sig := ""
var _timer_at := 0.0

func _since(s: Dictionary) -> float:
	if game.hosting:
		return 0.0
	var sig := "%s%.2f" % [s.state, s.timer]
	if sig != _timer_sig:
		_timer_sig = sig
		_timer_at = game.clock
	return minf(game.clock - _timer_at, s.timer)


func _update_prompts(pl: Player) -> void:
	for c in _prompts.get_children():
		_prompts.remove_child(c)
		c.queue_free()
	for q in pl.prompts:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.INK, 8, Color(1, 1, 1, 0.12), 7))
		p.size_flags_horizontal = SIZE_SHRINK_CENTER
		var hb := HBoxContainer.new()
		p.add_child(hb)
		hb.add_child(UiStyle.label("[%s]" % q.key, 22, UiStyle.GOLD))
		hb.add_child(UiStyle.label(("Hold: " if q.hold > 0.0 else "") + q.text, 22))
		if q.hold > 0.0 and pl.hold_key == q.key and pl.hold_t > 0.0:
			var b := ProgressBar.new()
			b.custom_minimum_size = Vector2(110, 10)
			b.max_value = 1.0
			b.step = 0.01
			b.value = pl.hold_t
			b.show_percentage = false
			b.size_flags_vertical = SIZE_SHRINK_CENTER
			hb.add_child(b)
		_prompts.add_child(p)


func _update_slots(s: Dictionary) -> void:
	var sig := str(s.items) + str(selected)
	if sig == _slot_sig:
		return
	_slot_sig = sig
	for c in _slots.get_children():
		c.queue_free()
	for k in Items.MAX:
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(80, 68)
		p.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.INK, 8, UiStyle.GOLD if k == selected else Color(1, 1, 1, 0.1), 5))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -2)
		p.add_child(v)
		v.add_child(UiStyle.label(str(k + 1), 12, Color(1, 1, 1, 0.45)))
		if k < s.items.size():
			var it: Array = s.items[k]
			var info: Dictionary = Items.INFO[it[0]]
			var a := UiStyle.label(info.icon, 19, info.col)
			a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(a)
			var sub: String = info.name
			if it[0] == "house_key":
				sub = "Home" if it[1] == s.home else "No. %d" % game.layout.homes[it[1]].number
			var l := UiStyle.label(sub, 11, Color(1, 1, 1, 0.75))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(l)
		_slots.add_child(p)


func _draw_bars() -> void:
	var s: Dictionary = game.st.get(game.me, {})
	if s.is_empty():
		return
	var pl: Player = game.players[game.me]
	var rows := [["HEALTH", s.hp / 100.0, Color(0.9, 0.25, 0.3)], ["DRUNK", s.drunk / 100.0, Color(1, 0.7, 0.2)], ["STAMINA", pl.stamina, Color(0.35, 0.8, 1)]]
	for k in rows.size():
		var y := k * 25.0 + 4.0
		_bars.draw_rect(Rect2(0, y, 220, 18), Color(0, 0, 0, 0.6))
		_bars.draw_rect(Rect2(2, y + 2, 216 * clampf(rows[k][1], 0, 1), 14), rows[k][2])
		_bars.draw_string(get_theme_default_font(), Vector2(7, y + 14), rows[k][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func show_results(rows: Array) -> void:
	_results = PanelContainer.new()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_results.add_child(v)
	v.add_child(UiStyle.label("THE MORNING AFTER", 44, UiStyle.PINK))
	for k in rows.size():
		var r: Dictionary = rows[k]
		var l := UiStyle.label("%d.  %s   %d pts   -  %s%s,  £%.2f left%s" % [k + 1, r.name, r.score, ("home #%d, " % r.rank) if r.home else "", r.how, r.cash, ", arrested x%d" % r.arrests if r.arrests else ""], 22,
			UiStyle.GOLD if r.id == game.me else Color.WHITE)
		v.add_child(l)
	var b := Button.new()
	if Net.is_host():
		b.text = "Back to the lobby"
		b.pressed.connect(func() -> void: Net.end_match())
	else:
		b.text = "Wait for the host..."
		b.disabled = true
	v.add_child(b)
	add_child(_results)
	_results.set_anchors_and_offsets_preset(PRESET_CENTER)
	_results.grow_horizontal = GROW_DIRECTION_BOTH
	_results.grow_vertical = GROW_DIRECTION_BOTH
