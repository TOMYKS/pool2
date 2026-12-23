extends Node

const Recorrido = preload("res://scripts/recorrido.gd")
enum Estilo { CLASICO, PODER, PRUDENTE, AUDAZ, PRO, NOVATO }
const RIVALES := [
	{"nombre": "Nico", "estilo": "Clásico", "detalle": "El de siempre. Va por la bola más cercana y juega por intuición."},
	{"nombre": "Lola", "estilo": "Cazapoderes", "detalle": "Si aparece el signo de pregunta, va por él aunque le cueste el turno."},
	{"nombre": "Inés", "estilo": "Cautelosa", "detalle": "Prefiere tiros cortos y suaves. Si el ángulo es malo, juega a defender."},
	{"nombre": "Bruno", "estilo": "Temerario", "detalle": "Elige cortes difíciles y tiros largos. Le sobra potencia."},
	{"nombre": "Valentina", "estilo": "Profesional", "detalle": "Estudia las seis troneras, evita obstáculos y mide cada golpe."},
	{"nombre": "Santi", "estilo": "Principiante", "detalle": "Todavía está aprendiendo. Le cuesta apuntar y suele pasarse de fuerza."},
]
var perfil := Estilo.CLASICO
var probabilidad_error := 0.40
var error_angulo_grados := 5.0
var error_fuerza := 0.10
var demora := 1.0
var distancia_colocacion := 1.0 # Separación detrás de la bola objetivo.
var variacion_colocacion := 0.25 # Variación máxima en metros alrededor del punto ideal.
var espera := 0.1
var animando_golpe := false
var _animacion_golpe: Tween
var azar := RandomNumberGenerator.new()
@onready var partida = get_parent()
@onready var sala = partida.get_parent()


func _ready() -> void:
	azar.randomize()


func _physics_process(delta: float) -> void:
	if animando_golpe:
		if partida.terminada or partida.reiniciando or not partida.es_turno_cpu():
			_cancelar_golpe()
		return
	if partida.configurando or partida.terminada or partida.reiniciando or not partida.es_turno_cpu() or partida.reglas.en_tiro or sala.is_waiting_for_ball or sala.camara_en_transicion():
		espera = 0.0
		return
	if not sala.todas_las_bolas_detenidas():
		espera = 0.0
		return
	espera += delta
	if espera < demora:
		return
	espera = 0.0
	partida._control_camara(false)
	sala.cambiar_camara(sala.camera_mesa)
	if partida.bola_en_mano:
		_colocar_blanca()
		return
	var objetivo := elegir_objetivo()
	if objetivo == null:
		return
	var tiro := planificar(objetivo)
	disparar(tiro.direccion, tiro.fuerza)


func _objetivos() -> Array[RigidBody3D]:
	var r = partida.reglas
	var pendientes: Array[int] = r.pendientes(2)
	var lista: Array[RigidBody3D] = []
	var fantasmas: Array[RigidBody3D] = []
	for bola in get_tree().get_nodes_in_group("bolas_color"):
		if bola.is_queued_for_deletion():
			continue
		var n := int(bola.get_meta("numero", 0))
		var negra := n == 8 or bool(bola.get_meta("ocho_mortal", false))
		if r.grupos[1] == 0:
			if negra:
				continue
		elif not (negra if pendientes.is_empty() else pendientes.has(n) and not negra):
			continue
		if bola.get_meta("bola_fantasma", false):
			fantasmas.append(bola)
		else:
			lista.append(bola)
	# Si todas son falsas el turno igual debe avanzar para que venza el efecto.
	return fantasmas if lista.is_empty() else lista


func elegir_objetivo() -> RigidBody3D:
	var mejor: RigidBody3D
	var distancia := INF
	for bola in _objetivos():
		var d := bola.global_position.distance_squared_to(sala.ball.global_position)
		if d < distancia:
			distancia = d
			mejor = bola
	return mejor


func _tronera_cercana(posicion: Vector3) -> Vector3:
	var tronera := Vector3.ZERO
	var distancia := INF
	for punto: Vector3 in sala.get_node("Powerups").troneras_libres():
		punto.y = posicion.y
		var d := posicion.distance_squared_to(punto)
		if d < distancia:
			distancia = d
			tronera = punto
	return tronera


func calcular_tiro(objetivo: RigidBody3D) -> Dictionary:
	var posicion := objetivo.global_position
	var tronera := _tronera_cercana(posicion)
	var contacto: Vector3 = posicion - posicion.direction_to(tronera) * (partida._radio(objetivo) + sala.ball_radius)
	var direccion: Vector3 = contacto - sala.ball.global_position
	direccion.y = 0
	if direccion.length_squared() < 0.0001:
		direccion = Vector3.RIGHT
	var potencia := clampf(2.5 + direccion.length() * 0.8 + posicion.distance_to(tronera) * 0.6, 2.5, 12.0)
	return aplicar_error(direccion.normalized(), potencia)


func planificar(cercana: RigidBody3D) -> Dictionary:
	if perfil in [Estilo.CLASICO, Estilo.NOVATO]:
		return calcular_tiro(cercana)
	var poderes = sala.get_node("Powerups")
	var desde: Vector3 = sala.ball.global_position
	var destinos: Array[Vector3] = poderes.troneras_libres()
	var busca: bool = perfil == Estilo.PODER and is_instance_valid(poderes.activador)
	if busca:
		destinos.push_front(poderes.activador.global_position)
	var espacio: PhysicsDirectSpaceState3D = sala.get_world_3d().direct_space_state
	var mejor := -INF
	var direccion := Vector3.ZERO
	var fuerza := 0.0
	for bola in _objetivos():
		var pos := bola.global_position
		pos.y = desde.y
		var radio: float = partida._radio(bola)
		var blanca := Recorrido.consulta(sala, sala.ball_radius, bola)
		var color := Recorrido.consulta(sala, radio, bola)
		var frontal := desde.direction_to(pos)
		var directo: Vector3 = pos - frontal * (radio + sala.ball_radius)
		if mejor < 0 and Recorrido.fraccion(espacio, blanca, desde, directo) >= 0.999:
			var defensa := -1.0 - desde.distance_to(pos)
			if defensa > mejor:
				mejor = defensa
				direccion = frontal
				fuerza = 2.0 + 0.55 * desde.distance_to(pos)
		for j in destinos.size():
			var destino := destinos[j]
			destino.y = desde.y
			var salida := pos.direction_to(destino)
			var contacto: Vector3 = pos - salida * (radio + sala.ball_radius)
			var entrada := desde.direction_to(contacto)
			var corte := entrada.dot(salida)
			if corte < (0.78 if perfil == Estilo.PRUDENTE else 0.20):
				continue
			var d1 := desde.distance_to(contacto)
			var d2 := pos.distance_to(destino)
			var premio := 100.0 if busca and j == 0 else 0.0
			var valor := 30.0 + premio + corte * 9.0 - d1 - d2 * 1.4
			if perfil == Estilo.AUDAZ:
				valor = 30.0 + d2 + d1 * 0.5 + (1.0 - corte) * 8.0
			if valor <= mejor:
				continue
			if Recorrido.fraccion(espacio, blanca, desde, contacto) < 0.999:
				continue
			# No contar el labio interior que queda después de la boca.
			if Recorrido.fraccion(espacio, color, pos, destino - salida * minf(0.16, d2)) < 0.999:
				continue
			mejor = valor
			direccion = entrada
			var transferencia: float = (sala.ball.mass + bola.mass) / (2.0 * sala.ball.mass)
			fuerza = (2.3 + d1 * 0.46 + d2 * 0.68) * transferencia / maxf(0.38, corte)
			if perfil == Estilo.PRUDENTE:
				fuerza *= 0.82
			elif perfil == Estilo.AUDAZ:
				fuerza *= 1.55
	if busca and mejor < 100.0:
		var punto := destinos[0]
		punto.y = desde.y
		var q := Recorrido.consulta(sala, sala.ball_radius)
		if Recorrido.fraccion(espacio, q, desde, punto) >= 0.999:
			return aplicar_error(desde.direction_to(punto), 4.0 + desde.distance_to(punto))
	if direccion.is_zero_approx():
		return calcular_tiro(cercana)
	return aplicar_error(direccion, fuerza)


func aplicar_error(direccion: Vector3, potencia: float) -> Dictionary:
	var error := Vector3(probabilidad_error, error_angulo_grados, error_fuerza)
	match perfil:
		Estilo.NOVATO: error = Vector3(0.94, 19.0, 0.65)
		Estilo.PRO: error = Vector3(0.08, 0.5, 0.03)
		Estilo.PRUDENTE: error = Vector3(0.25, 2.0, 0.08)
		Estilo.AUDAZ: error = Vector3(0.6, 6.0, 0.2)
		Estilo.PODER: error = Vector3(0.28, 3.0, 0.1)
	if azar.randf() < error.x:
		direccion = direccion.rotated(Vector3.UP, deg_to_rad(azar.randf_range(-error.y, error.y)))
		potencia *= 1.0 + azar.randf_range(-error.z, error.z)
	return {"direccion": direccion, "fuerza": clampf(potencia, 0.5, 20.0)}


func _colocar_blanca() -> void:
	var objetivo := elegir_objetivo()
	if objetivo == null:
		return
	var hacia_tronera := objetivo.global_position.direction_to(_tronera_cercana(objetivo.global_position))
	var separacion: float = maxf(distancia_colocacion, partida._radio(objetivo) + sala.ball_radius + variacion_colocacion + 0.1)
	var ideal := objetivo.global_position - hacia_tronera * separacion
	ideal.y = sala.to_global(Vector3(0, partida.ALTURA_PANO + sala.ball_radius + 0.01, 0)).y
	# Cerca y detrás del objetivo, para empujarlo hacia su tronera.
	for intento in range(24):
		var punto := ideal + Vector3(azar.randf_range(-variacion_colocacion, variacion_colocacion), 0, azar.randf_range(-variacion_colocacion, variacion_colocacion))
		if partida.posicion_valida(punto) and _camino_libre(punto, objetivo):
			partida.colocar_blanca(punto)
			return
	# Si el punto ideal está ocupado, buscar el lugar libre más cercano a él.
	var mejor: Variant = null
	var mejor_puntaje := INF
	for x in range(-8, 9):
		for z in range(-4, 5):
			var punto: Vector3 = sala.to_global(Vector3(x * 0.5 + azar.randf_range(-0.1, 0.1), partida.ALTURA_PANO + sala.ball_radius + 0.01, z * 0.5 + azar.randf_range(-0.1, 0.1)))
			if partida.posicion_valida(punto):
				var puntaje := punto.distance_squared_to(ideal) + (0.0 if _camino_libre(punto, objetivo) else 100.0)
				if puntaje < mejor_puntaje:
					mejor = punto
					mejor_puntaje = puntaje
	if mejor != null:
		partida.colocar_blanca(mejor)


func _camino_libre(desde: Vector3, objetivo: RigidBody3D) -> bool:
	var consulta := PhysicsRayQueryParameters3D.create(desde, objetivo.global_position, 3)
	consulta.exclude = [sala.ball.get_rid(), sala.taco.get_rid()]
	var choque: Dictionary = sala.get_world_3d().direct_space_state.intersect_ray(consulta)
	return choque.is_empty() or choque.collider == objetivo


func disparar(direccion: Vector3, fuerza: float) -> void:
	if animando_golpe or not partida.es_turno_cpu() or not partida.puede_apuntar() or sala.is_waiting_for_ball:
		return
	direccion.y = 0.0
	if direccion.length_squared() < 0.0001:
		return
	direccion = direccion.normalized()
	animando_golpe = true
	sala.cancelar_apuntado()
	var punto: Vector3 = sala.ball.global_position - direccion * sala.ball_radius
	var retiro: float = lerpf(0.25, 1.0, clampf(fuerza / 20.0, 0.0, 1.0))
	sala.taco.global_position = punto - direccion * sala.cue_initial_distance
	sala.taco.look_at(punto, Vector3.UP)
	sala.taco.show()
	sala.taco.get_node("Visual").preparar(punto, sala.cue_initial_distance + retiro)
	var mover := func(distancia: float):
		sala.taco.global_position = punto - direccion * distancia
		sala.taco.get_node("Visual").actualizar()
	_animacion_golpe = create_tween()
	_animacion_golpe.tween_method(mover, sala.cue_initial_distance, sala.cue_initial_distance + retiro, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_animacion_golpe.tween_interval(0.12)
	_animacion_golpe.tween_method(mover, sala.cue_initial_distance + retiro, 0.114, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_animacion_golpe.tween_callback(_impactar.bind(direccion, fuerza))


func _cancelar_golpe() -> void:
	if _animacion_golpe != null:
		_animacion_golpe.kill()
	animando_golpe = false
	sala.cancelar_apuntado()


func _impactar(direccion: Vector3, fuerza: float) -> void:
	animando_golpe = false
	if not partida.es_turno_cpu() or not partida.puede_apuntar() or sala.is_waiting_for_ball:
		sala.cancelar_apuntado()
		return
	sala.is_hitting_mode = false
	sala.marker.hide()
	sala.taco.hide()
	sala.taco.global_position = Vector3(0, -1, 0)
	sala.ball.freeze = false
	sala.ball.sleeping = false
	var fuerza_real: float = sala.ajustar_fuerza_tiro(clampf(fuerza, 0.0, minf(20.0, sala.cue_max_force)))
	sala.aplicar_golpe(direccion, fuerza_real, sala.ball.global_position - direccion * sala.ball_radius)
	sala.sonido_taco.volume_db = lerpf(-14.0, 0.0, clampf(fuerza_real / sala.cue_max_force, 0.0, 1.0))
	sala.sonido_taco.play()
	sala.tiro_iniciado.emit()
	sala.is_waiting_for_ball = true
	sala.time_since_hit = 0.0
	sala._tiempo_en_reposo = 0.0
	sala.cambiar_camara(sala.camera_mesa)
