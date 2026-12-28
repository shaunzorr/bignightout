class_name MapView
extends Control
## Draws the minimap or the full map.

var game: Game
var full := false
const COLS := {"downtown": Color(0.2, 0.2, 0.3), "midtown": Color(0.22, 0.17, 0.2), "suburb": Color(0.13, 0.2, 0.14), "industrial": Color(0.2, 0.19, 0.14), "estate": Color(0.22, 0.13, 0.11),
	"park": Color(0.1, 0.28, 0.13), "parade": Color(0.25, 0.2, 0.12), "club": Color(0.45, 0.08, 0.28), "bar": Color(0.4, 0.2, 0.05), "party": Color(0.35, 0.12, 0.35), "police": Color(0.1, 0.18, 0.5), "hospital": Color(0.5, 0.12, 0.12)}


func _process(_d: float) -> void:
	if visible and (Engine.get_process_frames() % 2 == 0):
		queue_redraw()


func _draw() -> void:
	if game == null or not game.players.has(game.me):
		return
	var s: Dictionary = game.st[game.me]
	var pl: Player = game.players[game.me]
	var c := size * 0.5
	var phone: bool = game.find_item(game.me, "phone") >= 0
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.05, 0.08, 0.93))
	if not phone:
		draw_string(get_theme_default_font(), Vector2(0, c.y), "NO PHONE = NO MAP", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color(1, 0.4, 0.4))
		return
	var xs := CityLayout.XS
	var zs := CityLayout.ZS
	var sc: float
	var off: Vector2
	if full:
		sc = minf(size.x / (xs[-1] - xs[0] + 60.0), size.y / (zs[-1] - zs[0] + 60.0))
		off = c - Vector2((xs[0] + xs[-1]) * 0.5, (zs[0] + zs[-1]) * 0.5) * sc
		draw_set_transform(off, 0.0, Vector2(sc, sc))
	else:
		sc = 0.55
		var p := Vector2(pl.global_position.x, pl.global_position.z)
		var tr := Transform2D(0, Vector2(sc, sc), 0, Vector2.ZERO).translated_local(-p)
		tr = Transform2D(pl.cam_yaw, c) * tr
		draw_set_transform_matrix(tr)
	draw_rect(Rect2(CityLayout.RIVER_X0, zs[0] - 200, 80, zs[-1] - zs[0] + 400), Color(0.08, 0.16, 0.3))
	for i in xs.size() - 1:
		if i == CityLayout.RIVER_COL:
			continue
		for j in zs.size() - 1:
			draw_rect(CityLayout.cell_rect(i, j), COLS[CityLayout.cell_type(i, j)])
	var road := Color(0.45, 0.46, 0.52)
	for j in zs.size():
		if j in CityLayout.BRIDGE_ROWS:
			draw_line(Vector2(xs[0], zs[j]), Vector2(xs[-1], zs[j]), road, 10.0)
		else:
			draw_line(Vector2(xs[0], zs[j]), Vector2(xs[8], zs[j]), road, 8.0)
			draw_line(Vector2(xs[9], zs[j]), Vector2(xs[-1], zs[j]), road, 8.0)
	for i in xs.size():
		draw_line(Vector2(xs[i], zs[0]), Vector2(xs[i], zs[-1]), road, 8.0)
	var rz := zs[CityLayout.RAIL_ROW]
	draw_line(Vector2(xs[0], rz), Vector2(xs[-1], rz), Color(0.1, 0.1, 0.12), 6.0)
	draw_dashed_line(Vector2(xs[0], rz), Vector2(xs[-1], rz), Color(1, 0.6, 0.15), 3.0, 14.0)
	var m := 1.0 / sc
	var br := PackedVector2Array()
	for n in CityLayout.BUS_ROUTE:
		br.append(Vector2(xs[n.x], zs[n.y]))
	br.append(br[0])
	draw_polyline(br, Color(1, 0.25, 0.2, 0.55), 3.0 * m if full else 4.0)
	for b in game.layout.bus_stops:
		draw_circle(Vector2(b.pos.x, b.pos.z), 4.0 * m, Color(1, 0.25, 0.2))
	for st: Array in CityLayout.STATIONS:
		draw_circle(Vector2(st[1], rz), 6.0 * m, Color(1, 0.6, 0.15))
		draw_circle(Vector2(st[1], rz), 3.0 * m, Color.BLACK)
	for sh in game.layout.shops:
		var col: Color = {"kebab": Color(1, 0.6, 0.3), "offy": Color(0.3, 0.9, 0.4), "atm": Color(0.4, 0.6, 1), "taxi": Color(1, 0.9, 0.2), "ticket": Color.TRANSPARENT}[sh.type]
		draw_circle(Vector2(sh.pos.x, sh.pos.z), 3.5 * m, col)
	for t in game.transit:
		var tp := Vector2(t.global_position.x, t.global_position.z)
		draw_circle(tp, 6.5 * m, Color.WHITE)
		draw_circle(tp, 5.0 * m, Color(0.9, 0.1, 0.1) if t.kind == "bus" else Color(1, 0.5, 0.0))
	for it: Array in s.items:
		if it[0] == "car_key" and game.cars.has(it[1]):
			var cp: Vector3 = game.cars[it[1]].node.global_position
			_square(Vector2(cp.x, cp.z), 5.5 * m, Color(0.5, 0.9, 1))
	for o: int in game.players:
		if o == game.me or game.st[o].state == "home":
			continue
		if game.same_team(o, game.me):
			var q: Vector3 = game.players[o].global_position
			draw_circle(Vector2(q.x, q.z), 6.0 * m, Game.TEAM_COLORS[(int(s.team) - 1) % 4])
	if s.wanted > 0:
		for e: CarEntry in game.cars.values():
			if e.style == "police" and e.mode != "parked":
				var q := e.node.global_position
				draw_circle(Vector2(q.x, q.z), 5.0 * m, Color(0.2, 0.4, 1) if Time.get_ticks_msec() % 500 < 250 else Color(1, 0.2, 0.2))
	var h: Vector3 = game.layout.homes[s.home].pos
	var hp := Vector2(h.x, h.z)
	if not full:
		# Keep the home marker on the edge of the minimap.
		var p := Vector2(pl.global_position.x, pl.global_position.z)
		var lim := (minf(size.x, size.y) * 0.5 - 12.0) / sc
		if hp.distance_to(p) > lim:
			hp = p + (hp - p).normalized() * lim
	draw_circle(hp, 9.0 * m, Color.BLACK)
	draw_circle(hp, 7.0 * m, UiStyle.GOLD)
	_square(hp, 3.0 * m, Color.BLACK)
	var me := Vector2(pl.global_position.x, pl.global_position.z)
	var fy := pl.cam_yaw
	var f := Vector2(-sin(fy), -cos(fy))
	var r := Vector2(-f.y, f.x)
	draw_colored_polygon(PackedVector2Array([me + f * 11.0 * m, me - f * 7.0 * m + r * 7.0 * m, me - f * 3.0 * m, me - f * 7.0 * m - r * 7.0 * m]), Color.WHITE)
	draw_set_transform(Vector2.ZERO)
	if full:
		var font := get_theme_default_font()
		for e: Array in [["DOWNTOWN", -40, -100], ["THE DOCKS", -450, -420], ["GASWORKS ESTATE", -450, 480], ["SUBURBIA", 860, -250], ["SUBURBIA", 860, 340], ["POLICE", -190, -215], ["HOSPITAL", 110, 220],
				[game.layout.venue_name().to_upper(), CityLayout.venue_centre(game.layout.venue).x, CityLayout.venue_centre(game.layout.venue).z - 30]]:
			draw_string_outline(font, off + Vector2(e[1], e[2]) * sc - Vector2(100, 0), e[0], HORIZONTAL_ALIGNMENT_CENTER, 200, 15, 5, Color.BLACK)
			draw_string(font, off + Vector2(e[1], e[2]) * sc - Vector2(100, 0), e[0], HORIZONTAL_ALIGNMENT_CENTER, 200, 15, Color(1, 1, 1, 0.85))
		for st: Array in CityLayout.STATIONS:
			draw_string_outline(font, off + Vector2(st[1], rz - 22) * sc - Vector2(100, 0), st[0], HORIZONTAL_ALIGNMENT_CENTER, 200, 13, 4, Color.BLACK)
			draw_string(font, off + Vector2(st[1], rz - 22) * sc - Vector2(100, 0), st[0], HORIZONTAL_ALIGNMENT_CENTER, 200, 13, Color(1, 0.7, 0.3))
		draw_string_outline(font, off + hp * sc + Vector2(-100, 28), "HOME: " + String(game.layout.homes[s.home].address), HORIZONTAL_ALIGNMENT_CENTER, 200, 14, 5, Color.BLACK)
		draw_string(font, off + hp * sc + Vector2(-100, 28), "HOME: " + String(game.layout.homes[s.home].address), HORIZONTAL_ALIGNMENT_CENTER, 200, 14, UiStyle.GOLD)
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.18), false, 2.0)


func _square(p: Vector2, r: float, col: Color) -> void:
	draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), col)
