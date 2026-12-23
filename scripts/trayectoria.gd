extends Node2D

const Fisica = preload("res://scripts/fisica_bola.gd")
const Recorrido = preload("res://scripts/recorrido.gd")
var sala
var impulso := Vector3.ZERO
var brazo := Vector3.ZERO
var pendiente := false
var puntos := PackedVector3Array()


func prever(datos: Dictionary) -> void:
	if visible and impulso.is_equal_approx(datos.impulso) and brazo.is_equal_approx(datos.brazo):
		return
	impulso = datos.impulso
	brazo = datos.brazo
	pendiente = true


func _physics_process(_delta: float) -> void:
	if not sala.is_hitting_mode or not sala.partida.guia_permitida():
		hide()
		pendiente = false
		return
	if pendiente:
		pendiente = false
		calcular()
		show()
		queue_redraw()


func calcular() -> void:
	var bola: RigidBody3D = sala.ball
	var radio := Fisica.radio_de(bola)
	var pos := bola.global_position
	puntos = PackedVector3Array([pos])
	var v := impulso / bola.mass
	v.y = 0
	var w := brazo.cross(impulso) * (2.5 / (bola.mass * radio * radio))
	var dt := 1.0 / Engine.physics_ticks_per_second
	var consulta := Recorrido.consulta(sala, radio)
	var espacio: PhysicsDirectSpaceState3D = sala.get_world_3d().direct_space_state
	# Integrar al ritmo de la simulación y barrer tramos cortos hasta el primer contacto.
	for i in range(1200):
		var factor := clampf((0.65 - i * dt) / 0.2, 0.0, 1.0)
		var estado := Fisica.paso_pano(v, w, radio, dt, bola.desaceleracion_rodadura, bola.roce_velocidad, factor)
		v = estado[0]
		w = estado[1]
		pos += v * dt
		var anterior := puntos[-1]
		var fin := v.length_squared() < 0.0004 or i == 1199
		if not fin and anterior.distance_squared_to(pos) < 0.012:
			continue
		var fraccion := Recorrido.fraccion(espacio, consulta, anterior, pos)
		puntos.append(anterior.lerp(pos, fraccion))
		var local: Vector3 = sala.to_local(pos)
		if fin or fraccion < 1.0 or absf(local.x) > 4.78 or absf(local.z) > 2.48:
			break


func _draw() -> void:
	if puntos.size() < 2 or not sala.is_hitting_mode:
		return
	var cam: Camera3D = sala.camera
	var linea := PackedVector2Array()
	for p in puntos:
		linea.append(cam.unproject_position(p))
	var color := Color(0.82, 1.0, 0.94, 0.9)
	draw_polyline(linea, Color(0.02, 0.1, 0.08, 0.65), 4.0, true)
	draw_polyline(linea, color, 1.8, true)
	var borde := cam.unproject_position(puntos[-1] + cam.global_basis.x * sala.ball_radius)
	draw_arc(linea[-1], maxf(3.0, borde.distance_to(linea[-1])), 0, TAU, 48, color, 1.8, true)
