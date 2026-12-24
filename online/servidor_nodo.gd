extends Node

# Ejecutable independiente. Cada partida comparte el motor con las demás,
# pero tiene su propio World3D y sus propias reglas.
const Sala = preload("res://scenes/sala.tscn")
const Estado = preload("res://online/estado.gd")
const LIMITE := 64
var max_mesas := 32
var drenando := false
var guardando := 0
var panel := false
var informe := ""
var entrada := TCPServer.new()
var clientes := {}
var privados := {}
var mesas := []
var perfiles := ConfigFile.new()
var archivo := "user://ranking.cfg"
var control := StreamPeerTCP.new()
var puerto_control := 0
var puerto := 9080
var ip := "*"
var api := ""
var lan := false
var descubrimiento := PacketPeerUDP.new()
const LAN_PUERTO := 9081
const LAN_DISCRETO := "SIMPLY_POOL_LAN_1"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg == "--lan":
			lan = true
			max_mesas = 1
		if arg == "--panel":
			panel = true
		if arg.begins_with("--api="):
			max_mesas = 4
			api = "http://127.0.0.1:" + arg.get_slice("=", 1)
		if arg.begins_with("--puerto="):
			puerto = arg.get_slice("=", 1).to_int()
		if arg.begins_with("--control="):
			puerto_control = arg.get_slice("=", 1).to_int()
		if arg.begins_with("--datos="):
			archivo = arg.trim_prefix("--datos=")
		if arg.begins_with("--ip="):
			ip = arg.trim_prefix("--ip=")
	if panel:
		max_mesas = 8
	var carga := perfiles.load(archivo)
	if carga != OK and carga != ERR_FILE_NOT_FOUND:
		push_error("No se pudo leer el ranking.")
		get_tree().quit(1)
		return
	if entrada.listen(puerto, ip) != OK:
		push_error("Puerto ocupado o dirección inválida.")
		get_tree().quit(1)
		return
	if puerto_control > 0 and control.connect_to_host("127.0.0.1", puerto_control) != OK:
		get_tree().quit(1)
		return
	if lan and descubrimiento.bind(LAN_PUERTO, "0.0.0.0") != OK:
		push_warning("LAN: descubrimiento no disponible; se puede ingresar la IP.")
	Engine.max_fps = 60
	print("Simply Pool en ", ip, " puerto ", puerto)

func resumen() -> Dictionary:
	var jugadores := 0
	for c in clientes.values():
		if not c.perfil.is_empty():
			jugadores += 1
	return {"op":"estado_servidor", "jugadores":jugadores, "mesas":mesas.size(),
		"maximo":max_mesas, "cierre":drenando, "guardando":guardando, "pid":OS.get_process_id()}

func actualizar_panel() -> void:
	# Sólo el socket de control saliente a localhost admite órdenes.
	while control.get_available_bytes() > 0:
		var orden := control.get_u8()
		if orden >= 1 and orden <= 32:
			max_mesas = orden
		elif orden == 100:
			drenando = true
		elif orden == 101:
			drenando = false
	var linea := JSON.stringify(resumen())
	if linea != informe:
		control.put_data((linea + "\n").to_utf8_buffer())
		informe = linea

func _process(_delta: float) -> void:
	var ahora := Time.get_ticks_msec()
	if lan and descubrimiento.is_bound():
		for i in mini(8, descubrimiento.get_available_packet_count()):
			if descubrimiento.get_packet().get_string_from_utf8() != LAN_DISCRETO:
				continue
			var destino_ip := descubrimiento.get_packet_ip()
			var destino_puerto := descubrimiento.get_packet_port()
			for host in privados.values():
				if host.get("anfitrion", false) and not clientes.has(host.invitado):
					descubrimiento.set_dest_address(destino_ip, destino_puerto)
					descubrimiento.put_packet(JSON.stringify({"juego":LAN_DISCRETO, "nombre":host.nombre, "puerto":puerto}).to_utf8_buffer())
	if puerto_control > 0:
		control.poll()
		if control.get_status() not in [StreamPeerTCP.STATUS_CONNECTED, StreamPeerTCP.STATUS_CONNECTING]:
			get_tree().quit()
			return
	if panel and control.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		actualizar_panel()
	if entrada.is_connection_available():
		var tcp := entrada.take_connection()
		if clientes.size() < LIMITE:
			tcp.set_no_delay(true)
			var ws := WebSocketPeer.new()
			ws.inbound_buffer_size = 8192
			ws.heartbeat_interval = 5.0
			if ws.accept_stream(tcp) == OK:
				clientes[ws] = {"ws":ws, "perfil":"", "nombre":"", "codigo":"", "cola":"",
					"modo":0, "mesa":null, "ultimo":ahora, "paquetes":0, "ventana":ahora,
					"ocupado":false, "cuenta":false, "consulta":0}
	for ws in clientes.keys():
		if not clientes.has(ws):
			continue
		var c: Dictionary = clientes[ws]
		if c.has("hasta"):
			if c.mesa == null or ahora >= c.hasta:
				salir(c)
				clientes.erase(ws)
			continue
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or ahora - c.ultimo > 15000:
			if c.mesa != null and c.has("pase") and (ws.get_ready_state() != WebSocketPeer.STATE_CLOSED or ws.get_close_code() != 4001):
				c.hasta = ahora + 12000
				enviar(c.mesa.jugadores[2 - c.asiento], {"op":"ausente", "valor":true})
				continue
			salir(c)
			clientes.erase(ws)
			continue
		if ahora - c.ventana >= 1000:
			c.paquetes = 0
			c.ventana = ahora
		while clientes.has(ws) and ws.get_available_packet_count() > 0:
			var datos: PackedByteArray = ws.get_packet()
			c.paquetes += 1
			if c.paquetes > 30 or datos.size() > 2048 or not ws.was_string_packet():
				ws.close(1008)
				break
			var mensaje = JSON.parse_string(datos.get_string_from_utf8())
			if mensaje is Dictionary and mensaje.get("op") is String:
				c.ultimo = ahora
				recibir(c, mensaje)
				if mensaje.op == "recuperar":
					break
	for m in mesas.duplicate():
		var p = m.sala.partida
		if p.terminada:
			finalizar(m)
		elif ahora >= m.proximo or p.reglas.en_tiro != m.tirando or not p.impactos.is_empty():
			var cambio: bool = p.reglas.en_tiro != m.tirando
			m.tirando = p.reglas.en_tiro
			# Mantener el ritmo de 30 Hz sin acumular deriva ni enviar ráfagas.
			m.proximo = maxi(ahora + 1, m.proximo + 33) if m.tirando and not cambio and ahora >= m.proximo else ahora + (33 if m.tirando else 500)
			# Entre tiros solo cambia el reloj. Una reposición fuerza un estado completo.
			if not m.tirando and not cambio and m.has("anterior") and m.anterior.mano == p.bola_en_mano and ahora < m.refresco:
				if p.modo == 2:
					for jugador in m.jugadores:
						if jugador.recuperable:
							enviar(jugador, {"op":"reloj", "tiempo":p.tiempo})
						else:
							enviar(jugador, Estado.capturar(m.sala))
				continue
			m.refresco = ahora + 10000
			var estado := Estado.capturar(m.sala)
			estado.impactos = p.impactos
			estado.ms = roundi(Engine.get_physics_frames() * 1000.0 / Engine.physics_ticks_per_second)
			p.impactos = []
			var reducido := Estado.comprimir(estado, m.get("anterior", {}))
			# capturar ya crea un diccionario de transformaciones independiente.
			# Solo se aíslan las listas compartidas que las reglas modifican in situ.
			if m.tirando:
				estado.grupos = estado.grupos.duplicate()
				estado.tiempo = estado.tiempo.duplicate()
				estado.embocadas = estado.embocadas.duplicate()
				m.anterior = estado
			else:
				m.anterior = {"mano":estado.mano, "tiro":false}
			var binario := PackedByteArray()
			var clasico := PackedByteArray()
			for c in m.jugadores:
				if c.binario:
					if binario.is_empty():
						binario = Estado.empaquetar(reducido)
					enviar_bytes(c, binario)
				elif c.compacto:
					if clasico.is_empty():
						clasico = var_to_bytes(reducido)
					enviar_bytes(c, clasico)
				else:
					enviar(c, estado)

func enviar(c: Dictionary, datos: Dictionary) -> void:
	enviar_bytes(c, var_to_bytes(datos))

func enviar_bytes(c: Dictionary, paquete: PackedByteArray) -> void:
	if not c.has("hasta") and c.ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		if c.ws.get_current_outbound_buffered_amount() > 45000:
			c.ws.close(1008)
			return
		c.ws.send(paquete)

func error(c: Dictionary, texto: String) -> void:
	enviar(c, {"op":"error", "texto":texto})

func consultar(ruta: String, datos: Dictionary) -> Dictionary:
	var solicitud := HTTPRequest.new()
	add_child(solicitud)
	solicitud.timeout = 12.0
	var respuesta := {}
	if solicitud.request(api + ruta, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(datos)) == OK:
		var r: Array = await solicitud.request_completed
		if r[0] == HTTPRequest.RESULT_SUCCESS and r[1] == 200:
			var dato = JSON.parse_string(r[3].get_string_from_utf8())
			if dato is Dictionary:
				respuesta = dato
	solicitud.queue_free()
	if respuesta.is_empty():
		return {"error":"No se pudo consultar la base de datos. Volvé a intentar."}
	return respuesta

func recuperar(nuevo: Dictionary, pase: String) -> void:
	for c in clientes.values():
		if c.mesa == null or pase.is_empty() or c.get("pase") != pase:
			continue
		var m: Dictionary = c.mesa
		clientes.erase(c.ws)
		c.ws.close()
		c.ws = nuevo.ws
		clientes[c.ws] = c
		c.ultimo = Time.get_ticks_msec()
		c.erase("hasta")
		var estado := Estado.capturar(m.sala)
		estado.ms = roundi(Engine.get_physics_frames() * 1000.0 / Engine.physics_ticks_per_second)
		enviar(c, {"op":"recuperada", "estado":estado, "luces":m.get("luces", true),
			"ausente":m.jugadores[2 - c.asiento].has("hasta")})
		enviar(m.jugadores[2 - c.asiento], {"op":"ausente", "valor":false})
		m.erase("anterior")
		m.proximo = 0
		return
	error(nuevo, "La partida ya terminó o venció el tiempo de reconexión.")

func recibir(c: Dictionary, d: Dictionary) -> void:
	if d.op == "recuperar" and c.perfil.is_empty() and not c.ocupado and d.get("pase") is String:
		recuperar(c, d.pase)
		return
	if d.op == "estado_servidor":
		var estado := resumen()
		estado.erase("pid")
		estado.erase("guardando")
		enviar(c, estado)
		return
	if d.op == "ping":
		enviar(c, {"op":"pong"})
		return
	if c.ocupado:
		return
	if c.mesa != null:
		jugar(c, d)
		return
	if c.perfil.is_empty():
		if d.op == "reanudar" and not api.is_empty():
			if not d.get("token") is String or d.token.length() != 64 or not d.token.is_valid_hex_number():
				error(c, "Sesión vencida. Volvé a iniciar sesión.")
				return
			c.ocupado = true
			var sesion := await consultar("/sesion", {"token":d.token})
			if sesion.has("error"):
				error(c, sesion.error)
			else:
				enviar(c, {"op":"cuenta", "token":d.token, "nombre":sesion.nombre})
			return
		if d.op == "cuenta" and not api.is_empty():
			c.ocupado = true
			var cuenta := await consultar("/cuenta", d)
			if cuenta.has("error"):
				error(c, cuenta.error)
			else:
				enviar(c, {"op":"cuenta", "token":cuenta.token, "nombre":cuenta.nombre})
			return
		if d.op != "hola" or not d.get("token") is String or d.token.length() != 64 or not d.token.is_valid_hex_number():
			error(c, "Perfil inválido.")
			return
		if not d.get("nombre") is String or d.nombre.strip_edges().is_empty():
			error(c, "Ingresá un nombre.")
			return
		var id: String = d.token.sha256_text()
		c.nombre = d.nombre.strip_escapes().strip_edges().left(18)
		if not api.is_empty():
			if d.get("cuenta") == true:
				c.ocupado = true
				var sesion := await consultar("/sesion", {"token":d.token})
				if not clientes.has(c.ws):
					return
				if sesion.has("error"):
					error(c, sesion.error)
					return
				c.ocupado = false
				c.cuenta = true
				id = sesion.perfil
				c.nombre = sesion.nombre
			else:
				id = "guest-" + id
				c.nombre += " (invitado)"
		for otro in clientes.values():
			if otro.perfil == id and otro.mesa == null and not otro.get("guardando", false):
				# Reemplazar sólo una sesión de menú del mismo titular.
				salir(otro)
				clientes.erase(otro.ws)
				otro.ws.close()
				continue
			if otro.perfil == id:
				if otro.mesa == null or otro.has("hasta") or Time.get_ticks_msec() - otro.ultimo > 6000:
					enviar(c, {"op":"ocupado"})
				else:
					error(c, "Ya hay una partida en curso con esta cuenta.")
				return
		c.perfil = id
		c.compacto = d.get("compacto") == true
		c.recuperable = d.get("recuperable") == true
		c.binario = d.get("binario") == 1 and c.compacto
		enviar(c, {"op":"listo", "version":7})
		return
	if not c.codigo.is_empty() and c.get("anfitrion", false):
		if d.op == "ajustes":
			if d.get("modo") not in [0.0,1.0,2.0] or d.get("minutos") not in [1.0,3.0,5.0,10.0]:
				return
			var lista = d.get("poderes")
			if not lista is Array or lista.is_empty() or lista.size() > 8:
				return
			var indices := []
			for n in lista:
				if not n is float or n != floor(n) or n < 0 or n > 7 or int(n) in indices:
					return
				indices.append(int(n))
			c.modo = int(d.modo)
			c.minutos = int(d.minutos)
			c.poderes = indices
			informar(c)
		elif d.op == "inicio_sala" and clientes.has(c.invitado):
			var b: Dictionary = clientes[c.invitado]
			liberar(c, b)
			empezar(c, b, false)
		return
	if not c.cola.is_empty() or not c.codigo.is_empty():
		return
	if lan and d.op == "unir_lan":
		if privados.size() != 1:
			error(c, "No hay una sala LAN libre en esa PC.")
			return
		d = {"op":"unir", "codigo":privados.keys()[0]}
	if lan and d.op == "crear" and not privados.is_empty():
		error(c, "Ya hay una sala en esta PC.")
		return
	if d.op in ["unir", "crear", "normal", "competitiva"] and (drenando or mesas.size() >= max_mesas):
		error(c, "Servidor en cierre." if drenando else "Todas las mesas están ocupadas.")
		return
	if d.op == "unir":
		if not d.get("codigo") is String or not privados.has(d.codigo):
			error(c, "El código no corresponde a una sala abierta.")
			return
		var host: Dictionary = privados[d.codigo]
		if host.get("anfitrion", false):
			if clientes.has(host.invitado):
				error(c, "La sala ya tiene dos jugadores.")
				return
			host.invitado = c.ws
			c.codigo = d.codigo
			informar(host)
			return
		privados.erase(d.codigo)
		host.codigo = ""
		empezar(host, c, false)
		return
	if d.op == "historial":
		if not c.cuenta or api.is_empty():
			error(c, "Iniciá sesión para ver tu historial.")
			return
		if d.get("filtro") not in [-1.0, 0.0, 1.0, 2.0]:
			return
		c.ocupado = true
		var datos := await consultar("/historial", {"perfil":c.perfil, "modo":int(d.filtro), "todos":d.get("todos") == true})
		if datos.has("error"):
			error(c, datos.error)
		else:
			datos.op = "historial"
			enviar(c, datos)
		c.ocupado = false
		return
	if d.get("modo") not in [0.0, 1.0, 2.0]:
		error(c, "Modo inválido.")
		return
	c.modo = int(d.modo)
	match d.op:
		"ranking":
			ranking(c)
		"crear":
			var codigo := ""
			while codigo.is_empty() or privados.has(codigo):
				codigo = Crypto.new().generate_random_bytes(3).hex_encode().to_upper()
			c.codigo = codigo
			privados[codigo] = c
			if d.get("lobby") == true:
				c.anfitrion = true
				c.invitado = null
				c.minutos = 3
				c.poderes = range(8)
				informar(c)
			else:
				enviar(c, {"op":"sala", "codigo":codigo})
		"normal", "competitiva":
			if d.op == "competitiva" and not api.is_empty() and not c.cuenta:
				error(c, "Iniciá sesión para jugar por Elo.")
				return
			for otro in clientes.values():
				if otro.cola == d.op and otro.modo == c.modo:
					empezar(otro, c, d.op == "competitiva")
					return
			c.cola = d.op
			enviar(c, {"op":"espera"})

func informar(host: Dictionary) -> void:
	var invitado = clientes.get(host.invitado)
	var datos := {"op":"lobby", "codigo":host.codigo, "host":true, "modo":host.modo,
		"minutos":host.minutos, "poderes":host.poderes, "rival":invitado.nombre if invitado != null else ""}
	enviar(host, datos)
	if invitado != null:
		datos.host = false
		datos.rival = host.nombre
		enviar(invitado, datos)

func liberar(host: Dictionary, b: Dictionary) -> void:
	privados.erase(host.codigo)
	host.codigo = ""
	b.codigo = ""
	host.invitado = null

func empezar(a: Dictionary, b: Dictionary, ranked: bool) -> void:
	a.cola = ""
	b.cola = ""
	if drenando or mesas.size() >= max_mesas:
		for c in [a,b]:
			error(c, "Todas las mesas están ocupadas. Probá en unos minutos.")
		return
	b.modo = a.modo
	var jugadores := [a, b]
	jugadores.shuffle()
	var vista := SubViewport.new()
	vista.own_world_3d = true
	vista.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vista)
	var sala = Sala.instantiate()
	sala.arbitro = true
	for nodo in ["Ambiente", "Cartel Neon", "WorldEnvironment"]:
		sala.get_node(nodo).free()
	vista.add_child(sala)
	var p = sala.partida
	p.nombres = [jugadores[0].nombre, jugadores[1].nombre]
	if p.nombres[0] == p.nombres[1]:
		p.nombres[1] += " (2)"
	p.modo = a.modo
	p.segundos = a.get("minutos", 3) * 60
	if a.has("poderes"):
		sala.get_node("Powerups").permitidos = a.poderes.duplicate()
	p.competitivo = ranked
	p.con_powerups = p.modo == 1
	p.comenzar_partida(false)
	if p.con_powerups:
		sala.get_node("Powerups").alternar_sistema()
	var m := {"jugadores":jugadores, "sala":sala, "proximo":0, "tirando":false, "id":Crypto.new().generate_random_bytes(32).hex_encode()}
	mesas.append(m)
	for i in 2:
		var c: Dictionary = jugadores[i]
		c.mesa = m
		c.asiento = i + 1
		if c.recuperable:
			c.pase = Crypto.new().generate_random_bytes(32).hex_encode()
		enviar(c, {"op":"inicio", "pase":c.get("pase",""), "asiento":i + 1, "nombres":p.nombres, "modo":p.modo,
			"minutos":a.get("minutos", 3), "competitivo":ranked, "estado":Estado.capturar(sala)})

func vector(datos) -> Variant:
	if not datos is Array or datos.size() != 3:
		return null
	for n in datos:
		if not n is float or not is_finite(n) or absf(n) > 1000:
			return null
	return Vector3(datos[0], datos[1], datos[2])

func jugar(c: Dictionary, d: Dictionary) -> void:
	var sala = c.mesa.sala
	var p = sala.partida
	if d.op == "abandonar":
		c.erase("pase")
		salir(c)
		return
	if d.op == "luces" and d.get("valor") is bool:
		c.mesa.luces = d.valor
		for participante in c.mesa.jugadores:
			enviar(participante, {"op":"luces", "valor":d.valor})
		return
	if d.op == "vista":
		if p.terminada or p.reglas.turno != c.asiento:
			return
		var pose = d.get("pose")
		if not pose is Array or pose.size() not in [8,14]:
			return
		for n in pose:
			if not n is float or not is_finite(n) or absf(n) > 200:
				return
		enviar(c.mesa.jugadores[2 - c.asiento], {"op":"vista", "pose":pose})
		return
	if p.terminada or p.reglas.turno != c.asiento or p.reglas.en_tiro:
		enviar(c, {"op":"rechazo"})
		return
	if d.op == "colocar" and p.bola_en_mano:
		var punto = vector(d.get("punto"))
		if punto != null and p.colocar_blanca(punto):
			c.mesa.proximo = 0
			return
	elif d.op == "tiro" and p.puede_apuntar():
		var dir = vector(d.get("dir"))
		var contacto = vector(d.get("contacto"))
		var fuerza = d.get("fuerza")
		if dir != null and contacto != null and fuerza is float and fuerza > 0 and fuerza <= sala._limite_potencia_actual() + 0.001:
			if absf(dir.length() - 1) < 0.001 and absf(dir.y) < 0.001 and absf(contacto.length() - sala.ball_radius) < 0.005 and dir.dot(contacto) <= 0.001:
				var punto: Vector3 = sala.ball.global_position + contacto
				sala.taco.global_position = punto - dir * sala.cue_initial_distance
				sala.taco.look_at(punto, Vector3.UP)
				sala.taco.get_node("Visual").preparar(punto, sala.cue_initial_distance + sala.cue_max_pullback)
				sala.aplicar_golpe(dir, fuerza, punto)
				sala.cancelar_apuntado()
				sala.tiro_iniciado.emit()
				sala.is_waiting_for_ball = true
				sala.time_since_hit = 0.0
				return
	enviar(c, {"op":"rechazo"})

func elo(c: Dictionary) -> int:
	return perfiles.get_value(str(c.modo), c.perfil, {}).get("elo", 1000)

func ranking(c: Dictionary) -> void:
	if not api.is_empty():
		c.ocupado = true
		var datos := await consultar("/ranking", {"modo":c.modo, "perfil":c.perfil})
		if datos.has("error"):
			error(c, datos.error)
		else:
			datos.op = "ranking"
			enviar(c, datos)
		return
	var lista := []
	var clave := str(c.modo)
	if perfiles.has_section(clave):
		for id in perfiles.get_section_keys(clave):
			var dato: Dictionary = perfiles.get_value(clave, id)
			lista.append({"nombre":dato.nombre, "elo":dato.elo, "yo":id == c.perfil})
	lista.sort_custom(func(a,b): return a.elo > b.elo)
	var puesto := lista.find_custom(func(item): return item.yo) + 1
	enviar(c, {"op":"ranking", "lista":lista.slice(0, 10), "puesto":puesto, "elo":elo(c)})

func finalizar(m: Dictionary) -> void:
	var p = m.sala.partida
	var gana: Dictionary = m.jugadores[p.reglas.ganador - 1]
	var pierde: Dictionary = m.jugadores[2 - p.reglas.ganador]
	var puntos := 0
	var guardado := true
	mesas.erase(m)
	var final := Estado.capturar(m.sala)
	final.tiro = false
	final.terminada = true
	final.ms = roundi(Engine.get_physics_frames() * 1000.0 / Engine.physics_ticks_per_second)
	final.impactos = p.impactos
	for c in m.jugadores:
		# Ignorar poses en tránsito mientras los clientes reproducen el último tiro.
		c.ocupado = true
		enviar(c, final)
	if not api.is_empty() and (gana.cuenta or pierde.cuenta):
		var ganador: int = p.reglas.ganador
		var mensaje: String = p._mensaje
		var datos := {"modo":p.modo, "id":m.id, "competitivo":p.competitivo,
			"gana":{"perfil":gana.perfil, "nombre":gana.nombre, "cuenta":gana.cuenta},
			"pierde":{"perfil":pierde.perfil, "nombre":pierde.nombre, "cuenta":pierde.cuenta}}
		for c in m.jugadores:
			c.mesa = null
			c.guardando = true
		m.sala.get_parent().queue_free()
		guardando += 1
		var res := await consultar("/resultado", datos)
		guardando -= 1
		for c in m.jugadores:
			c.guardando = false
			var victoria: bool = c.asiento == ganador
			enviar(c, {"op":"fin", "ganador":ganador, "texto":mensaje,
				"elo":res.get("ganador" if victoria else "perdedor", 0),
				"delta":int(res.get("delta", 0)) * (1 if victoria else -1), "guardado":not res.has("error")})
		return
	if p.competitivo:
		puntos = maxi(1, roundi(32.0 / (1.0 + pow(10.0, (elo(gana) - elo(pierde)) / 400.0))))
		for c in m.jugadores:
			var nuevo := elo(c) + (puntos if c.asiento == p.reglas.ganador else -puntos)
			perfiles.set_value(str(p.modo), c.perfil, {"nombre":c.nombre, "elo":nuevo})
		guardado = perfiles.save(archivo) == OK
	for c in m.jugadores:
		c.mesa = null
		enviar(c, {"op":"fin", "ganador":p.reglas.ganador, "texto":p._mensaje, "elo":elo(c),
			"delta":puntos if c.asiento == p.reglas.ganador else -puntos, "guardado":guardado})
	m.sala.get_parent().queue_free()

func salir(c: Dictionary) -> void:
	if privados.has(c.codigo):
		var host: Dictionary = privados[c.codigo]
		if host.ws == c.ws:
			privados.erase(c.codigo)
			if clientes.has(c.get("invitado")):
				var invitado: Dictionary = clientes[c.invitado]
				invitado.codigo = ""
				error(invitado, "El anfitrión cerró la sala.")
		else:
			host.invitado = null
			informar(host)
	c.cola = ""
	if c.mesa != null:
		var p = c.mesa.sala.partida
		if not p.terminada:
			p.terminar(3 - c.asiento, "%s abandonó la partida." % c.nombre)
		finalizar(c.mesa)
