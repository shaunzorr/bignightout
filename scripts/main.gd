extends Node
## Entry point. Shows the menu, builds and frees matches.

var menu: Menu
var game: Game
var hud: Hud
var layer: CanvasLayer
var pause: PanelContainer
var loading: Label


func _ready() -> void:
	_actions()
	layer = CanvasLayer.new()
	add_child(layer)
	menu = Menu.new()
	layer.add_child(menu)
	loading = UiStyle.label("Calling a night to remember...", 40, UiStyle.PINK)
	loading.visible = false
	layer.add_child(loading)
	loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu.settings_changed.connect(_apply)
	Net.match_started.connect(_start)
	Net.match_ended.connect(_stop)
	Net.left.connect(func(_r: String) -> void: _stop())
	Sfx.ambience("bar", -16.0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--auto="):
			var t: Node = load("res://tests/auto.gd").new()
			t.set("mode", a.trim_prefix("--auto="))
			t.set("main", self)
			add_child(t)


func _actions() -> void:
	var keys := {"forward": [KEY_W, KEY_UP], "back": [KEY_S, KEY_DOWN], "left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT], "jump": [KEY_SPACE], "sprint": [KEY_SHIFT],
		"interact": [KEY_E], "vehicle": [KEY_F], "rob": [KEY_R], "team": [KEY_T], "give": [KEY_G], "drop": [KEY_Q], "voice": [KEY_V], "map": [KEY_M, KEY_TAB], "camera": [KEY_C], "horn": [KEY_H], "menu": [KEY_ESCAPE],
		"slot1": [KEY_1], "slot2": [KEY_2], "slot3": [KEY_3], "slot4": [KEY_4], "slot5": [KEY_5], "slot6": [KEY_6]}
	for a: String in keys:
		InputMap.add_action(a)
		for k: Key in keys[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)
	InputMap.add_action("punch")
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("punch", m)


func _start(seed_value: int) -> void:
	_stop()
	menu.visible = false
	loading.visible = true
	Sfx.ambience("")
	await get_tree().process_frame
	await get_tree().process_frame
	if not Net.in_match:
		loading.visible = false
		menu.visible = true
		return
	game = Game.new()
	hud = Hud.new()
	game.hud = hud
	add_child(game)
	game.name = "Game"
	game.build(seed_value)
	hud.setup(game)
	layer.add_child(hud)
	layer.move_child(hud, 0)
	loading.visible = false
	_apply()


func _stop() -> void:
	_close_pause()
	if game:
		Voice.clear()
		game.name = "OldGame"
		game.queue_free()
		game = null
		hud.queue_free()
		hud = null
	Sfx.ambience("bar", -16.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.visible = true
	menu.refresh()


func _apply() -> void:
	if game:
		game.sky.set_quality(menu.settings.quality)
		game.players[game.me].sens = 0.0024 * float(menu.settings.sens)


func _input(e: InputEvent) -> void:
	if game and game.running and e.is_action_pressed("menu"):
		if pause:
			_close_pause()
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			_open_pause()
	elif game and game.running and pause == null and e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_pause() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause = PanelContainer.new()
	pause.theme = UiStyle.theme()
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 320
	pause.add_child(v)
	v.add_child(UiStyle.label("The night continues...", 24, UiStyle.PINK))
	var opts := [["Continue", func() -> void: _close_pause(); Input.mouse_mode = Input.MOUSE_MODE_CAPTURED],
		["Leave my team", func() -> void: game.req("team", [game.me]); _close_pause(); Input.mouse_mode = Input.MOUSE_MODE_CAPTURED],
		["Graphics quality", func() -> void:
			menu.settings.quality = (int(menu.settings.quality) + 1) % 3
			menu._changed()
			hud.toast("Graphics: %s" % ["low", "medium", "high"][menu.settings.quality], 0)],
		["Leave game", func() -> void: Net.leave()]]
	if Net.is_host() and Net.roster.size() > 1:
		opts.insert(3, ["End match for all", func() -> void: Net.end_match()])
	for o: Array in opts:
		var b := Button.new()
		b.text = o[0]
		b.pressed.connect(o[1])
		v.add_child(b)
	layer.add_child(pause)
	pause.set_anchors_and_offsets_preset(Control.PRESET_CENTER)


func _close_pause() -> void:
	if pause:
		pause.queue_free()
		pause = null
