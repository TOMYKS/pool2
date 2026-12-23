extends Control

const Estilo = preload("res://scripts/estilo_menu.gd")

var numero := 0:
	set(valor):
		if numero == valor:
			return
		numero = valor
		if is_node_ready():
			queue_redraw()
var atlas: Texture2D
const LADO := 96

func _ready() -> void:
	custom_minimum_size = Vector2(26, 26)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

# Las 15 miniaturas se iluminan de una vez al cargar el menú. Embocar
# solo cambia la región dibujada, sin crear mundos 3D durante el tiro.
static func crear_atlas(panel: Control) -> Texture2D:
	var vista := SubViewport.new()
	vista.size = Vector2i(5, 3) * LADO
	vista.transparent_bg = true
	vista.own_world_3d = true
	vista.render_target_update_mode = SubViewport.UPDATE_ONCE
	panel.add_child(vista)
	var entorno := WorldEnvironment.new()
	entorno.environment = Environment.new()
	entorno.environment.background_mode = Environment.BG_COLOR
	entorno.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	entorno.environment.ambient_light_color = Color.WHITE
	entorno.environment.ambient_light_energy = 0.65
	vista.add_child(entorno)
	var luz := DirectionalLight3D.new()
	luz.rotation_degrees = Vector3(-35, -30, 0)
	luz.light_energy = 1.3
	vista.add_child(luz)
	var camara := Camera3D.new()
	camara.projection = Camera3D.PROJECTION_ORTHOGONAL
	camara.size = 2.25 * 3
	camara.position = Vector3(0, 0, 4)
	vista.add_child(camara)
	camara.make_current()
	for i in 15:
		var modelo := MeshInstance3D.new()
		modelo.mesh = load("res://assets/Ball%d.res" % (i + 1))
		var limites := modelo.mesh.get_aabb()
		var escala := 2.0 / limites.size[limites.size.max_axis_index()]
		modelo.basis = Basis.IDENTITY * escala
		modelo.position = Vector3(i % 5 - 2, 1 - floori(i / 5.0), 0) * 2.25 - modelo.basis * limites.get_center()
		vista.add_child(modelo)
	return vista.get_texture()

func _draw() -> void:
	if numero == 0:
		var centro := size * 0.5
		var radio := minf(size.x, size.y) * 0.44
		draw_circle(centro, radio, Estilo.FONDO.darkened(0.35))
		draw_arc(centro, radio, 0, TAU, 48, Estilo.SUAVE.darkened(0.4), 1.2, true)
	elif atlas != null:
		var celda := Vector2((numero - 1) % 5, floorf((numero - 1) / 5.0))
		draw_texture_rect_region(atlas, Rect2(Vector2.ZERO, size), Rect2(celda * LADO, Vector2.ONE * LADO))
