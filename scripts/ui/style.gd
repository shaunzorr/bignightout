class_name UiStyle
extends RefCounted
const PINK := Color(1, 0.18, 0.5)
const CYAN := Color(0.2, 0.85, 1)
const GOLD := Color(1, 0.8, 0.25)
const INK := Color(0.03, 0.03, 0.06, 0.82)

static func box(c: Color, r := 8, border := Color.TRANSPARENT, pad := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.set_content_margin_all(pad)
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(2)
	return s

static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 20
	t.set_stylebox("normal", "Button", box(Color(0.1, 0.09, 0.16, 0.92), 8, Color(1, 1, 1, 0.08), 12))
	t.set_stylebox("hover", "Button", box(Color(0.35, 0.06, 0.2, 0.95), 8, PINK, 12))
	t.set_stylebox("pressed", "Button", box(PINK.darkened(0.3), 8, PINK, 12))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 8, CYAN, 12))
	t.set_stylebox("disabled", "Button", box(Color(0.08, 0.08, 0.1, 0.6), 8, Color.TRANSPARENT, 12))
	t.set_stylebox("panel", "PanelContainer", box(INK, 12, Color(1, 1, 1, 0.07), 18))
	t.set_stylebox("normal", "LineEdit", box(Color(0.06, 0.06, 0.1, 0.95), 8, Color(1, 1, 1, 0.12), 10))
	return t

static func label(text: String, size := 20, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l
