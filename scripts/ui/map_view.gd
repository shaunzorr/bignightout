class_name MapView
extends Control
## Draws the minimap (turns with the camera) or the full map. The picture is world/map.png, baked with the world.

const WORLD := Rect2(-1200, -920, 2400, 1840)
const LAND := Rect2(-985, -790, 2070, 1560)      # what the full map shows
const SHOP_COLS := {"kebab": Color(1, 0.6, 0.3), "offy": Color(0.3, 0.9, 0.4), "atm": Color(0.4, 0.6, 1), "taxi": Color(1, 0.9, 0.2)}
const SHOP_NAMES := {"kebab": "Kebab", "offy": "Off-licence", "atm": "Cash machine", "taxi": "Taxi rank"}
const AREAS := [["DOWNTOWN", -205, -205], ["MIDTOWN", -250, -505], ["OLD TOWN", -335, -330], ["THE DOCKS", -730, -430], ["GASWORKS ESTATE", -735, 215], ["SEAFRONT", -390, 560],
	["EASTBANK", 235, -300], ["SUBURBIA", 690, 215], ["BEACON HILL", 700, -480]]
const BUS := Color(1, 0.3, 0.25)
const RAIL := Color(1, 0.62, 0.15)

var game: Game
var full := false
var _tex: Texture2D
var _bus := PackedVector2Array()
var _rail := PackedVector2Array()


func _ready() -> void:
	_tex = load("res://world/map.png")
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var path := Roads.bus()
	for k in range(0, path.pts.size(), 3):
		_bus.append(_v(path.pts[k]))
	_bus.append(_bus[0])
	for k in range(0, CityLayout.rail_pts.size(), 3):
		_rail.append(_v(CityLayout.rail_pts[k]))
	_rail.append(_v(CityLayout.rail_pts[-1]))


func _process(_d: float) -> void:
	if visible and (Engine.get_process_frames() % 2 == 0):
		queue_redraw()


static func _v(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _draw() -> void:
	if game == null or not game.players.has(game.me):
		return
	var s: Dictionary = game.st[game.me]
	var pl: Player = game.players[game.me]
	var c := size * 0.5
	var phone: bool = game.find_item(game.me, "phone") >= 0
	draw_rect(Rect2(Vector2.ZERO, size), Color("1a2b4d") if phone else Color(0.04, 0.05, 0.08, 0.93))
	if not phone:
		draw_string(get_theme_default_font(), Vector2(0, c.y), "NO PHONE = NO MAP", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color(1, 0.4, 0.4))
		return
	var me := _v(pl.global_position)
	var sc: float
	var off := Vector2.ZERO
	if full:
		sc = minf(size.x / LAND.size.x, size.y / LAND.size.y)
		off = c - LAND.get_center() * sc
		draw_set_transform(off, 0.0, Vector2(sc, sc))
	else:
		sc = 0.6
		draw_set_transform_matrix(Transform2D(pl.cam_yaw, c) * Transform2D(0, Vector2(sc, sc), 0, Vector2.ZERO).translated_local(-me))
	draw_texture_rect(_tex, WORLD, false)
	var m := 1.0 / sc
	draw_polyline(_bus, Color(BUS, 0.6), 2.5 * m)
	draw_polyline(_rail, Color(0.08, 0.08, 0.1), 5.0 * m)
	draw_polyline(_rail, RAIL, 2.0 * m)
	for b in CityLayout.bus_stops:
		_dot(_v(b.pos), 3.5 * m, BUS)
	for t in CityLayout.stations:
		_dot(_v(t.pos), 6.0 * m, RAIL)
		draw_circle(_v(t.pos), 2.5 * m, Color.BLACK)
	for sh in CityLayout.shops:
		if SHOP_COLS.has(sh.type):
			_dot(_v(sh.pos), 3.5 * m, SHOP_COLS[sh.type])
	_square(_v(CityLayout.places[3].pos), 5.0 * m, Color(0.3, 0.5, 1))
	_square(_v(CityLayout.places[4].pos), 5.0 * m, Color(1, 0.3, 0.35))
	_square(_v(CityLayout.places[game.layout.venue].pos), 5.0 * m, UiStyle.PINK)
	for t in game.transit:
		_dot(_v(t.global_position), 5.0 * m, BUS if t.kind == "bus" else RAIL, Color.WHITE)
	for it: Array in s.items:
		if it[0] == "car_key" and game.cars.has(it[1]):
			_square(_v(game.cars[it[1]].node.global_position), 5.0 * m, Color(0.5, 0.9, 1))
	for o: int in game.players:
		if o != game.me and game.st[o].state != "home" and game.same_team(o, game.me):
			_dot(_v(game.players[o].global_position), 6.0 * m, Game.TEAM_COLORS[(int(s.team) - 1) % 4])
	if s.wanted > 0:
		for e: CarEntry in game.cars.values():
			if e.style == "police" and e.mode != "parked":
				_dot(_v(e.node.global_position), 5.0 * m, Color(0.2, 0.4, 1) if Time.get_ticks_msec() % 500 < 250 else Color(1, 0.2, 0.2))
	var home: Dictionary = game.layout.homes[s.home]
	var hp := _v(home.door)
	if not full:
		# Keep the home marker on the edge of the minimap.
		var lim := (minf(size.x, size.y) * 0.5 - 12.0) / sc
		if hp.distance_to(me) > lim:
			hp = me + (hp - me).normalized() * lim
	_dot(hp, 7.5 * m, UiStyle.GOLD)
	draw_rect(Rect2(hp - Vector2(3, 3) * m, Vector2(6, 6) * m), Color.BLACK)
	var f := Vector2(-sin(pl.cam_yaw), -cos(pl.cam_yaw))
	_arrow(me, f, 1.35 * m, Color.BLACK)
	_arrow(me, f, m, Color.WHITE)
	draw_set_transform(Vector2.ZERO)
	if not full:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.18), false, 2.0)
		return
	for a: Array in AREAS:
		_text(off + Vector2(a[1], a[2]) * sc, a[0], 19, Color(1, 1, 1, 0.8))
	for e in CityLayout.edges:
		if e.bridge:
			_text(off + _v(e.at(e.length * 0.5)) * sc + Vector2(0, -9), e.name, 12, Color(0.8, 0.9, 1))
	_text(off + _v(CityLayout.places[3].pos) * sc + Vector2(0, 20), "Police", 13, Color(0.6, 0.75, 1))
	_text(off + _v(CityLayout.places[4].pos) * sc + Vector2(0, 20), "Hospital", 13, Color(1, 0.6, 0.6))
	_text(off + _v(CityLayout.places[5].pos) * sc + Vector2(0, 5), "Church", 12, Color(0.9, 0.9, 0.9))
	_text(off + _v(CityLayout.places[game.layout.venue].pos) * sc + Vector2(0, 20), game.layout.venue_name(), 14, Color(1, 0.6, 0.85))
	for t in CityLayout.stations:
		_text(off + _v(t.pos) * sc + Vector2(0, -11), t.name, 13, Color(1, 0.78, 0.4))
	_text(off + hp * sc + Vector2(0, 24), "HOME: " + String(home.address), 15, UiStyle.GOLD)
	# Key.
	var y := size.y - 24.0
	for k: Array in [["Station", RAIL], ["Bus stop", BUS], [SHOP_NAMES.kebab, SHOP_COLS.kebab], [SHOP_NAMES.offy, SHOP_COLS.offy], [SHOP_NAMES.atm, SHOP_COLS.atm], [SHOP_NAMES.taxi, SHOP_COLS.taxi], ["Your car", Color(0.5, 0.9, 1)]]:
		_dot(Vector2(24, y), 5.0, k[1])
		var font := get_theme_default_font()
		draw_string_outline(font, Vector2(38, y + 5), k[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color.BLACK)
		draw_string(font, Vector2(38, y + 5), k[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		y -= 22.0


func _text(p: Vector2, t: String, fs: int, col: Color) -> void:
	var font := get_theme_default_font()
	draw_string_outline(font, p - Vector2(150, 0), t, HORIZONTAL_ALIGNMENT_CENTER, 300, fs, 6, Color(0, 0, 0, 0.85))
	draw_string(font, p - Vector2(150, 0), t, HORIZONTAL_ALIGNMENT_CENTER, 300, fs, col)


func _dot(p: Vector2, r: float, col: Color, rim := Color.BLACK) -> void:
	draw_circle(p, r * 1.35, rim)
	draw_circle(p, r, col)


func _arrow(p: Vector2, f: Vector2, k: float, col: Color) -> void:
	var r := Vector2(-f.y, f.x)
	draw_colored_polygon(PackedVector2Array([p + f * 11.0 * k, p - f * 7.0 * k + r * 7.0 * k, p - f * 3.0 * k, p - f * 7.0 * k - r * 7.0 * k]), col)


func _square(p: Vector2, r: float, col: Color) -> void:
	draw_rect(Rect2(p - Vector2(r, r) * 1.3, Vector2(r, r) * 2.6), Color.BLACK)
	draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), col)
