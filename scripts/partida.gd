extends Node

signal bola_retirada(bola: RigidBody3D, tronera: bool, jugador: int)

const Reglas = preload("res://scripts/reglas_pool.gd")
const Fisica = preload("res://scripts/fisica_bola.gd")
const ALTURA_PANO := Fisica.ALTURA_PANO
const MODOS := ["Clásico", "Caos", "Contrarreloj", "Desafíos"]
const Retos = preload("res://scripts/desafios.gd")
var modo := 0
var segundos := 180
var tiempo := [180.0, 180.0]
var reto
var red
var competitivo := false
var asiento := 0
var reglas = Reglas.new()
var bola_en_mano := false
var terminada := false
var reiniciando := false
var configurando := true
var jugador_2_cpu := false
var con_powerups := false
var nombres := ["Jugador 1", "Jugador 2"]
var impactos := []
var tutorial_completado := [false, false]
@onready var cpu: Node = $CPU
var configuracion: Control
var _retiradas: Dictionary = {}
var _salidas: Dictionary = {}
var _mensaje := "Jugador 1 realiza el saque. Mesa abierta."
var _clic_pendiente = null
var ultima_falta := ""
var _contactos := Fisica.Contactos.new()
var _bolas_tiro: Array[Node] = []
@onready var sala = get_parent()
@onready var guia: MeshInstance3D = $Guia
@onready var sonido_win = $SonidoWin
@onready var sonido_falta = $SonidoFalta

func _ready() -> void:
	if not sala.arbitro:
		# Texturas con margen de color: mipmaps suaves sin uniones negras.
		for cuerpo in preload("res://scripts/mesa_grupos.gd").obtener(self) + [sala.ball]:
			for visual in cuerpo.get_children():
				if visual is MeshInstance3D and visual.mesh != null:
					for superficie in range(visual.mesh.get_surface_count()):
						var material_bola = visual.mesh.surface_get_material(superficie)
						if material_bola is BaseMaterial3D:
							material_bola.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
							var original: String = material_bola.albedo_texture.resource_path
							var corregida = preload("res://scripts/texturas_bolas.gd").ALBEDOS.get(original)
							if corregida != null:
								material_bola.albedo_texture = corregida
	sala.tiro_iniciado.connect(_iniciar_tiro)
	sala.ball.contact_monitor = true
	sala.ball.max_contacts_reported = 16
	sala.ball.set_meta("puede_recoger", false)
	sala.ball.body_entered.connect(_contacto.bind(sala.ball))
	for bola in preload("res://scripts/mesa_grupos.gd").obtener(self):
		var numero := int(str(bola.name).trim_prefix("Ball"))
		for hijo in bola.get_children():
			if hijo is MeshInstance3D and hijo.mesh != null:
				var archivo: String = hijo.mesh.resource_path.get_file().get_basename()
				if archivo.begins_with("Ball"):
					numero = int(archivo.trim_prefix("Ball"))
					break
		bola.set_meta("numero", numero)
		bola.contact_monitor = true
		bola.max_contacts_reported = 16
		bola.body_entered.connect(_contacto.bind(bola))
	if sala.arbitro:
		$HUD.hide()
		$CPU.set_physics_process(false)
		_control_camara(false)
		return
	_actualizar_hud()
	configuracion = preload("res://scripts/configurar_partida.gd").new()
	$HUD.add_child(configuracion)
	$HUD.add_child(preload("res://scripts/tutorial_tiro.gd").new())
	_control_camara(false)


func comenzar_partida(usar_cpu: bool) -> void:
	if not configurando:
		return
	jugador_2_cpu = usar_cpu
	cpu.set_physics_process(usar_cpu)
	configurando = false
	tiempo = [float(segundos), float(segundos)]
	if modo == 3:
		reto.preparar(self)
	if not sala.arbitro:
		configuracion.hide()
	_control_camara(true)
	_actualizar_hud()


func es_turno_cpu() -> bool:
	return jugador_2_cpu and reglas.turno == 2


func permite_input_humano() -> bool:
	if sala.arbitro or (red != null and (reglas.turno != asiento or red.pendiente or reglas.en_tiro)):
		return false
	return not configurando and not terminada and not reiniciando and not es_turno_cpu()


func guia_permitida() -> bool:
	return not competitivo and configuracion != null and configuracion.guia_activa


func _process(delta: float) -> void:
	if modo != 2 or configurando or terminada or reglas.en_tiro or red != null:
		return
	var i: int = reglas.turno - 1
	var anterior := ceili(tiempo[i])
	tiempo[i] = maxf(0.0, tiempo[i] - delta)
	if tiempo[i] == 0.0:
		terminar(3 - reglas.turno, "Se agotó el tiempo de %s." % nombre_jugador(reglas.turno))
	elif not sala.arbitro and anterior != ceili(tiempo[i]):
		$HUD/Panel.actualizar_reloj()


func terminar(ganador: int, motivo: String) -> void:
	terminada = true
	reglas.ganador = ganador
	_mensaje = motivo
	if sala.arbitro:
		return
	sala.cancelar_apuntado()
	guia.hide()
	_control_camara(false)
	_actualizar_hud()
	configuracion.mostrar_resultado.call_deferred()


func puede_apuntar() -> bool:
	return not configurando and not bola_en_mano and not terminada and not reiniciando and not reglas.en_tiro


func _iniciar_tiro() -> void:
	if configurando or terminada or bola_en_mano or reiniciando:
		return
	if not es_turno_cpu():
		tutorial_completado[reglas.turno - 1] = true
	_bolas_tiro = preload("res://scripts/mesa_grupos.gd").obtener(self)
	_bolas_tiro.append(sala.ball)
	reglas.iniciar_tiro()
	if reto != null:
		reto.rebote_tres = false
	# Un contacto que ya existía al empezar no emite otro body_entered.
	for cuerpo in sala.ball.get_colliding_bodies():
		if cuerpo.is_in_group("bolas_color"):
			var hacia: Vector3 = cuerpo.global_position - sala.ball.global_position
			if sala.ball.linear_velocity.dot(hacia) > 0.0:
				reglas.contacto(int(cuerpo.get_meta("numero", 0)), bool(cuerpo.get_meta("ocho_mortal", false)))
				break
	_retiradas.clear()
	_salidas.clear()
	sala.ball.set_meta("puede_recoger", true)
	_actualizar_hud()


func _contacto(otro: Node, bola: RigidBody3D) -> void:
	if red != null or not reglas.en_tiro:
		return
	if sala.arbitro and otro is RigidBody3D and (otro == sala.ball or otro.is_in_group("bolas_color")):
		var n := int(bola.get_meta("numero", 0))
		var m := int(otro.get_meta("numero", 0))
		var intensidad: float = bola.linear_velocity.length() + otro.linear_velocity.length()
		if n > m and intensidad > 0.2:
			# En un saque denso, conservar el contacto con la blanca
			# y los impactos más audibles sin aumentar el límite.
			if impactos.size() < 4:
				impactos.append([n, m == 0, intensidad])
			else:
				var menor := -1
				for i in impactos.size():
					if not impactos[i][1] and (menor == -1 or impactos[i][2] < impactos[menor][2]):
						menor = i
				if menor >= 0 and (m == 0 or intensidad > impactos[menor][2]):
					impactos[menor] = [n, m == 0, intensidad]
	# Jolt puede avisar primero desde cualquiera de las dos bolas.
	if reglas.primer_contacto == -1 and (bola == sala.ball or otro == sala.ball):
		var color := otro if bola == sala.ball else bola
		if color.is_in_group("bolas_color"):
			reglas.contacto(int(color.get_meta("numero", 0)), bool(color.get_meta("ocho_mortal", false)))
	if otro == sala.get_node("Mesa/Bordes") or otro == sala.get_node("Mesa/Pockets") or otro.name == "Barrera" or otro.is_in_group("bandas_powerup"):
		var numero := int(bola.get_meta("numero", 0))
		reglas.banda(numero)
		# El labio de la tronera no cuenta como banda en el desafío.
		if reto != null and numero == 3 and reglas.primer_contacto != -1 and otro == sala.get_node("Mesa/Bordes"):
			reto.rebote_tres = true


func _physics_process(delta: float) -> void:
	if bola_en_mano and permite_input_humano():
		_actualizar_guia()
		if _clic_pendiente != null:
			var clic: Vector2 = _clic_pendiente
			_clic_pendiente = null
			var punto = punto_desde_pantalla(clic)
			if punto != null:
				colocar_blanca(punto)
	if red != null or not reglas.en_tiro:
		return
	Fisica.anticipar_contactos(_contactos, delta, _bolas_tiro, _retiradas)
	for bola in _bolas_tiro:
		if not is_instance_valid(bola) or bola.is_queued_for_deletion() or _retiradas.has(bola.get_instance_id()):
			continue
		var p: Vector3 = sala.to_local(bola.global_position)
		if p.y > 4.43 and (absf(p.x) > 4.92 or absf(p.z) > 2.44) and p.y - _radio(bola) > 4.43:
			_salidas[bola.get_instance_id()] = true
		if absf(p.x) > 6.1 or absf(p.z) > 3.8 or p.y < 3.55:
			registrar_caida(bola)


func _radio(bola: RigidBody3D) -> float:
	for hijo in bola.get_children():
		if hijo is CollisionShape3D and hijo.shape is SphereShape3D:
			return hijo.shape.radius
	return 0.14


func _es_tronera(posicion: Vector3) -> bool:
	# Huecos de las seis troneras de mesa.tscn, bajo la superficie.
	if posicion.y >= ALTURA_PANO:
		return false
	var x := absf(posicion.x)
	var z := absf(posicion.z)
	return (x > 4.25 and x < 5.85 and z > 1.95 and z < 3.6) or (x < 0.48 and z > 2.4 and z < 3.6)


func registrar_caida(body: Node3D) -> void:
	if red != null or not reglas.en_tiro or not (body is RigidBody3D):
		return
	if not body.is_in_group("bolas_color") and body != sala.ball:
		return
	var id := body.get_instance_id()
	if _retiradas.has(id):
		return
	_retiradas[id] = true
	var tronera := not _salidas.has(id) and _es_tronera(sala.to_local(body.global_position))
	var numero := int(body.get_meta("numero", 0))
	reglas.retirar(numero, tronera, bool(body.get_meta("ocho_mortal", false)))
	bola_retirada.emit(body, tronera, reglas.turno)
	if tronera:
		sala.sonido_pocket.play()
	if body == sala.ball:
		body.set_meta("puede_recoger", false)
		_ocultar_blanca.call_deferred()
	else:
		body.queue_free()
	_actualizar_hud()


func _ocultar_blanca() -> void:
	sala.ball.linear_velocity = Vector3.ZERO
	sala.ball.angular_velocity = Vector3.ZERO
	sala.ball.freeze = true
	sala.ball.hide()
	sala.ball.get_node("CollisionShape3D").disabled = true


func finalizar_tiro() -> void:
	sala.ball.set_meta("puede_recoger", false)
	if reto != null:
		reto.resolver(self)
		return
	var jugador_que_tiro = reglas.turno
	var resultado: Dictionary = reglas.finalizar_tiro()
	if resultado.is_empty():
		return
	_mensaje = resultado["mensaje"]
	for i in [1, 2]:
		_mensaje = _mensaje.replace("El jugador %d" % i, nombre_jugador(i))
	if resultado.get("reiniciar", false):
		reiniciando = true
		_actualizar_hud()
		reiniciar_partida.call_deferred()
		return
	if resultado.has("ganador") and sala.arbitro:
		terminada = true
		return
	if resultado.has("ganador"):
		terminada = true
		if resultado["ganador"] == jugador_que_tiro:
			sonido_win.process_mode = Node.PROCESS_MODE_ALWAYS
			sonido_win.play()
		else:
			sonido_falta.process_mode = Node.PROCESS_MODE_ALWAYS
			sonido_falta.volume_db = -20.0
			sonido_falta.play()
		sala.camera_mesa.make_current()
		_control_camara(false)
		var poderes = sala.get_node_or_null("Powerups")
		if poderes != null and poderes.habilitado:
			poderes.alternar_sistema()
		configuracion.mostrar_resultado.call_deferred()
	elif resultado.get("bola_en_mano", false):
		bola_en_mano = true
		ultima_falta = "%s · %s" % [nombre_jugador(jugador_que_tiro), _mensaje]
		_ocultar_blanca()
		sala.cambiar_camara(sala.camera_mesa)
		_control_camara(false)
		sonido_falta.volume_db = -25.0
		sonido_falta.play()
	else:
		_camara_del_turno()
	_actualizar_hud()


func _camara_del_turno() -> void:
	if sala.arbitro:
		return
	if es_turno_cpu() or (red != null and reglas.turno != asiento):
		sala.cambiar_camara(sala.camera_mesa)
	else:
		sala.cambiar_camara(sala.camera)
	_control_camara(true)


func _control_camara(permitir: bool) -> void:
	permitir = permitir and permite_input_humano()
	var pivote = sala.get_node("Camaras/Pivot")
	pivote.set_process(permitir)
	pivote.set_process_unhandled_input(permitir)
	pivote.is_dragging_camera = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func solicitar_colocacion(pantalla: Vector2) -> void:
	if bola_en_mano and permite_input_humano() and not sala.camara_en_transicion():
		_clic_pendiente = pantalla


func punto_desde_pantalla(pantalla: Vector2) -> Variant:
	var camara: Camera3D = sala.cenital if sala.cenital.current else sala.camera_mesa
	var plano := Plane(Vector3.UP, sala.to_global(Vector3(0, ALTURA_PANO + sala.ball_radius + 0.01, 0)).y)
	return plano.intersects_ray(camara.project_ray_origin(pantalla), camara.project_ray_normal(pantalla))


func posicion_valida(punto: Vector3) -> bool:
	var local: Vector3 = sala.to_local(punto)
	var radio: float = sala.ball_radius
	if absf(local.y - (ALTURA_PANO + radio + 0.01)) > 0.03:
		return false
	# Basta con apoyo bajo el centro; permitir colocarla pegada a las bandas.
	var rayo := PhysicsRayQueryParameters3D.create(
		punto, punto + Vector3.DOWN * (radio + 0.03), 1,
		[sala.ball.get_rid(), sala.taco.get_rid()]
	)
	var apoyo: Dictionary = sala.get_world_3d().direct_space_state.intersect_ray(rayo)
	if apoyo.is_empty() or apoyo.collider != sala.get_node("Mesa/Pano") or apoyo.normal.y < 0.9:
		return false
	var consulta := PhysicsShapeQueryParameters3D.new()
	var esfera := SphereShape3D.new()
	esfera.radius = radio
	consulta.shape = esfera
	consulta.transform = Transform3D(Basis.IDENTITY, punto)
	consulta.collision_mask = 3
	consulta.exclude = [sala.ball.get_rid(), sala.taco.get_rid()]
	consulta.margin = 0.001
	return sala.get_world_3d().direct_space_state.intersect_shape(consulta, 1).is_empty()


func colocar_blanca(punto: Vector3) -> bool:
	if not bola_en_mano or not posicion_valida(punto):
		return false
	if red != null:
		red.colocar(punto)
		return true
	sala.ball.global_position = punto
	sala.ball.linear_velocity = Vector3.ZERO
	sala.ball.angular_velocity = Vector3.ZERO
	sala.ball.get_node("CollisionShape3D").disabled = false
	sala.ball.show()
	# Mantener la posición elegida, incluso en el labio de una tronera.
	# El golpe humano o de CPU la libera justo antes de aplicar el impulso.
	sala.ball.freeze = true
	sala.ball.sleeping = false
	bola_en_mano = false
	guia.hide()
	_camara_del_turno()
	_actualizar_hud()
	return true


func _actualizar_guia() -> void:
	var punto = punto_desde_pantalla(sala.get_viewport().get_mouse_position())
	guia.visible = punto != null
	if punto == null:
		return
	guia.global_position = punto
	guia.material_override.albedo_color = Color(0.25, 1, 0.55, 0.45) if posicion_valida(punto) else Color(1, 0.2, 0.2, 0.45)


func _actualizar_hud() -> void:
	if not sala.arbitro:
		get_node("HUD/Panel").actualizar()


func nueva_partida() -> void:
	# La escena nueva limpia la mesa y abre directamente la selección de reglas.
	get_tree().set_meta("abrir_nueva_partida", true)
	reiniciar_partida()


func reiniciar_partida() -> void:
	get_tree().reload_current_scene()

func nombre_jugador(jugador: int) -> String:
	return cpu.RIVALES[cpu.perfil].nombre if jugador == 2 and jugador_2_cpu else nombres[jugador - 1]
