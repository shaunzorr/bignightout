class_name Menu
extends Control
## Title screen, lobby and settings.

signal settings_changed

var settings := {"name": "", "quality": 1, "volume": 0.8, "voice": 1.0, "sens": 1.0, "ptt": true, "mic": true, "fullscreen": false}
var _left: VBoxContainer
var _lobby: VBoxContainer
var _status: Label
var _names: VBoxContainer
var _name: LineEdit
var _ip: LineEdit
var _start: Button
var _friends: VBoxContainer
var _friends_box: ScrollContainer
var _code: LineEdit
var _code_in: LineEdit
var _bg: ColorRect
var _steam_btns: Array[Button] = []
var _t := 0.0
var _level: ProgressBar
var _settings_box: PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UiStyle.theme()
	_load()
	_bg = ColorRect.new()
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/menu_bg.gdshader")
	_bg.material = m
	add_child(_bg)
	_bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE, PRESET_MODE_MINSIZE, 70)
	root.custom_minimum_size.x = 460
	root.add_theme_constant_override("separation", 12)
	var title := UiStyle.label("BIG NIGHT\nOUT", 92, Color(1.0, 0.25, 0.55))
	title.add_theme_constant_override("line_spacing", -22)
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_outline_color", Color(0.2, 0, 0.12))
	root.add_child(title)
	root.add_child(UiStyle.label("You got out. Now get home.", 22, UiStyle.CYAN))
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 9)
	root.add_child(_left)
	_name = LineEdit.new()
	_name.text = settings.name
	_name.max_length = 20
	_name.placeholder_text = "Your name"
	_left.add_child(_name)
	_steam_btns.append(_button(_left, "Host a Steam game", func() -> void: _apply_name(); Net.host_steam()))
	var row := HBoxContainer.new()
	_left.add_child(row)
	_code_in = LineEdit.new()
	_code_in.placeholder_text = "Steam lobby code"
	_code_in.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(_code_in)
	_steam_btns.append(_button(row, "Join", func() -> void:
		_apply_name()
		if _code_in.text.strip_edges().is_valid_int():
			_say("Joining...")
			SteamSvc.join_lobby(_code_in.text.strip_edges().to_int())
		else:
			_say("Type the lobby code from the host.")))
	_button(_left, "Play solo", func() -> void: _apply_name(); Net.solo())
	var row2 := HBoxContainer.new()
	_left.add_child(row2)
	_button(row2, "Host LAN", func() -> void: _apply_name(); Net.host_lan())
	_ip = LineEdit.new()
	_ip.placeholder_text = "127.0.0.1"
	_ip.size_flags_horizontal = SIZE_EXPAND_FILL
	row2.add_child(_ip)
	_button(row2, "Join LAN", func() -> void: _apply_name(); Net.join_lan(_ip.text if _ip.text != "" else "127.0.0.1"))
	_button(_left, "Settings", func() -> void: _settings_box.visible = not _settings_box.visible)
	_button(_left, "Quit", func() -> void: get_tree().quit())
	_lobby = VBoxContainer.new()
	_lobby.add_theme_constant_override("separation", 10)
	_lobby.visible = false
	root.add_child(_lobby)
	_lobby.add_child(UiStyle.label("WHO IS OUT TONIGHT", 20, UiStyle.GOLD))
	_names = VBoxContainer.new()
	_lobby.add_child(_names)
	_code = LineEdit.new()
	_code.editable = false
	_lobby.add_child(_code)
	_button(_lobby, "Invite Steam friends", func() -> void:
		if not SteamSvc.invite_friends():
			_say("Steam overlay is not active. Use the friend list, or send the lobby code.")
		_fill_friends())
	_friends_box = ScrollContainer.new()
	_friends_box.custom_minimum_size = Vector2(0, 150)
	_friends_box.visible = false
	_lobby.add_child(_friends_box)
	_friends = VBoxContainer.new()
	_friends.size_flags_horizontal = SIZE_EXPAND_FILL
	_friends_box.add_child(_friends)
	_start = _button(_lobby, "START THE NIGHT", func() -> void: Net.start_match())
	_button(_lobby, "Settings", func() -> void: _settings_box.visible = not _settings_box.visible)
	_button(_lobby, "Leave", func() -> void: Net.leave())
	_status = UiStyle.label("", 18, Color(1, 1, 1, 0.75))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 460
	root.add_child(_status)
	_make_help()
	_make_settings()
	Net.roster_changed.connect(refresh)
	Net.message.connect(_say)
	Net.left.connect(func(r: String) -> void:
		refresh()
		if r != "": _say(r))
	refresh()
	apply()


func _button(p: Node, text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(func() -> void:
		Sfx.play("ui_click", -10.0)
		f.call())
	p.add_child(b)
	return b


func _say(t: String) -> void:
	_status.text = t


func _apply_name() -> void:
	settings.name = _name.text.strip_edges()
	Net.my_name = settings.name if settings.name != "" else (SteamSvc.persona if SteamSvc.persona != "" else "Player")
	_save()


func refresh() -> void:
	var inside := Net.mode != "" and not Net.roster.is_empty()
	_left.visible = not inside
	_lobby.visible = inside
	for c in _names.get_children():
		c.queue_free()
	for id: int in Net.roster:
		_names.add_child(UiStyle.label("  %s%s" % [Net.roster[id], "  (host)" if id == 1 else ""], 24))
	_start.disabled = not Net.is_host()
	_start.text = "START THE NIGHT" if Net.is_host() else "Wait for the host"
	_code.visible = Net.mode == "steam"
	_code.text = "Lobby code: %d" % SteamSvc.lobby_id
	(_lobby.get_child(3) as Button).visible = Net.mode == "steam"
	if not inside:
		_friends_box.visible = false
	elif Net.mode == "lan" and Net.is_host():
		_say("LAN game on port %d. Friends join with your IP address." % Net.PORT)


func _fill_friends() -> void:
	for c in _friends.get_children():
		c.queue_free()
	var l := SteamSvc.online_friends()
	_friends_box.visible = true
	if l.is_empty():
		_friends.add_child(UiStyle.label("No friends online.", 18))
	for f: Variant in l:
		var fid: int = int(f.id) if f is Dictionary else int(f)
		var nm: String = String(f.get("name", "")) if f is Dictionary else ""
		_button(_friends, nm if nm != "" else SteamSvc.persona_of(fid), func() -> void:
			_say("Invite sent." if SteamSvc.invite_friend(fid) else "Invite failed."))


func _process(delta: float) -> void:
	if not visible:
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	for b in _steam_btns:
		b.disabled = not SteamSvc.available
	if _status.text == "" and not SteamSvc.available:
		_say(SteamSvc.status)
	if settings.name == "" and _name.text == "" and SteamSvc.persona != "":
		_name.placeholder_text = SteamSvc.persona


func _make_help() -> void:
	var p := PanelContainer.new()
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 26)
	p.add_child(g)
	for e: Array in [["WASD / mouse", "Move, drive / look"], ["Shift", "Sprint"], ["Space", "Jump / handbrake"], ["Left click", "Punch"], ["E", "Use, take, buy"], ["F", "Car, bus, train"], ["R", "Rob a knocked-out player"],
			["T", "Team up (look at a player)"], ["G", "Give £2"], ["1-6 / Q", "Use item / drop selected"], ["V", "Talk (hold)"], ["M", "Map (hold)"], ["C", "Camera"], ["H", "Horn / siren"], ["Esc", "Menu"]]:
		g.add_child(UiStyle.label(e[0], 18, UiStyle.GOLD))
		g.add_child(UiStyle.label(e[1], 18))
	add_child(p)
	p.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT, PRESET_MODE_MINSIZE, 50)
	p.grow_horizontal = GROW_DIRECTION_BEGIN
	p.grow_vertical = GROW_DIRECTION_BEGIN


func _make_settings() -> void:
	_settings_box = PanelContainer.new()
	_settings_box.visible = false
	add_child(_settings_box)
	_settings_box.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT, PRESET_MODE_MINSIZE, 60)
	_settings_box.grow_horizontal = GROW_DIRECTION_BEGIN
	_settings_box.grow_vertical = GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 380
	_settings_box.add_child(v)
	v.add_child(UiStyle.label("SETTINGS", 24, UiStyle.GOLD))
	var q := OptionButton.new()
	for n: String in ["Graphics: low", "Graphics: medium", "Graphics: high"]:
		q.add_item(n)
	q.selected = settings.quality
	q.item_selected.connect(func(k: int) -> void: settings.quality = k; _changed())
	v.add_child(q)
	_slider(v, "Game volume", "volume", 0.0, 1.0)
	_slider(v, "Voice volume", "voice", 0.0, 2.0)
	_slider(v, "Mouse speed", "sens", 0.2, 3.0)
	_check(v, "Microphone on", "mic")
	_check(v, "Push to talk [V]", "ptt")
	_check(v, "Fullscreen", "fullscreen")
	v.add_child(UiStyle.label("Microphone level (in a match)", 16, Color(1, 1, 1, 0.6)))
	_level = ProgressBar.new()
	_level.max_value = 1.0
	_level.show_percentage = false
	v.add_child(_level)


func _slider(p: Node, text: String, key: String, a: float, b: float) -> void:
	p.add_child(UiStyle.label(text, 18))
	var s := HSlider.new()
	s.min_value = a; s.max_value = b; s.step = 0.05; s.value = settings[key]
	s.value_changed.connect(func(x: float) -> void: settings[key] = x; _changed())
	p.add_child(s)


func _check(p: Node, text: String, key: String) -> void:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = settings[key]
	c.toggled.connect(func(x: bool) -> void: settings[key] = x; _changed())
	p.add_child(c)


func _changed() -> void:
	apply()
	_save()


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, settings.volume)))
	Voice.volume_db = linear_to_db(maxf(0.0001, settings.voice))
	Voice.enabled = settings.mic
	Voice.push_to_talk = settings.ptt
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN) != settings.fullscreen:
			DisplayServer.window_set_mode(want)
	settings_changed.emit()


func _load() -> void:
	var c := ConfigFile.new()
	if c.load("user://settings.cfg") == OK:
		for k: String in settings:
			var x: Variant = c.get_value("s", k, settings[k])
			if typeof(x) == typeof(settings[k]):
				settings[k] = x


func _save() -> void:
	var c := ConfigFile.new()
	for k: String in settings:
		c.set_value("s", k, settings[k])
	c.save("user://settings.cfg")
