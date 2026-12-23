extends Button

const Estilo = preload("res://scripts/estilo_menu.gd")
var sala
var arriba := false
var seguir := false


func _ready() -> void:
	name = "SeguirRival" if seguir else "VistaCenital"
	process_mode = Node.PROCESS_MODE_ALWAYS
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -96
	offset_top = -112 if seguir else -60
	offset_right = -20
	offset_bottom = -70 if seguir else -18
	for estado in ["normal", "hover", "pressed", "hover_pressed"]:
		var borde := Estilo.ROSA if estado == "normal" else Estilo.ORO
		add_theme_stylebox_override(estado, Estilo.caja(Color(Estilo.FONDO, 0.91), borde, 10, 0))
	_actualizar()


func _process(_delta: float) -> void:
	_actualizar()


func _actualizar() -> void:
	var partida = sala.partida
	if partida.red != null and partida.red.espectador():
		visible = not get_tree().paused and (not seguir or partida.red.protocolo >= 3)
		arriba = partida.red.vista == (2 if seguir else 1)
		tooltip_text = "Seguir al rival (F)" if seguir else "Vista cenital (V)"
		accessibility_name = tooltip_text
		queue_redraw()
		return
	if seguir:
		hide()
		return
	visible = not get_tree().paused and partida.permite_input_humano() and not partida.reglas.en_tiro and not sala.camara_en_transicion() and not sala.is_hitting_mode and not sala.pivote.is_dragging_camera
	if visible and (arriba != sala.cenital.current or tooltip_text.is_empty()):
		arriba = sala.cenital.current
		tooltip_text = "Volver a la vista anterior (V)" if arriba else "Vista cenital (V)"
		accessibility_name = tooltip_text
		queue_redraw()


func _draw() -> void:
	var tinta := Estilo.ORO if arriba or is_hovered() else Estilo.TEXTO
	if seguir:
		draw_circle(Vector2(24, 14), 5, tinta, false, 2, true)
		draw_arc(Vector2(24, 32), 10, PI, TAU, 24, tinta, 2, true)
		draw_rect(Rect2(45, 10, 22, 23), tinta, false, 1.5, true)
		draw_string(Estilo.FUENTE_BOTON, Vector2(45, 28), "F", HORIZONTAL_ALIGNMENT_CENTER, 22, 19, tinta)
		return
	var cuerpo := PackedVector2Array([
		Vector2(10, 15), Vector2(17, 15), Vector2(20, 11), Vector2(28, 11),
		Vector2(31, 15), Vector2(38, 15), Vector2(38, 32), Vector2(10, 32),
		Vector2(10, 15)])
	draw_polyline(cuerpo, tinta, 2, true)
	draw_arc(Vector2(24, 23), 5.3, 0, TAU, 32, tinta, 2, true)
	draw_rect(Rect2(45, 10, 22, 23), tinta, false, 1.5, true)
	draw_string(Estilo.FUENTE_BOTON, Vector2(45, 28), "V", HORIZONTAL_ALIGNMENT_CENTER, 22, 19, tinta)
