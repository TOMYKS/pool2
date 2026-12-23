extends Node

const Estado = preload("res://online/estado.gd")
const LOCAL := "ws://127.0.0.1:9080"
var principal := "wss://simply-pool-tomyks.onrender.com"
var seleccionado := principal
var indicador: Label
var sonda: WebSocketPeer
var proxima := 0
var vence := 0
var enviada := false
var direccion := ""

func observar(url: String) -> void:
	if sonda != null:
		sonda.close()
		sonda = null
	direccion = url.strip_edges().trim_suffix("/")
	if not direccion.contains("://"):
		direccion = "ws://" + direccion + ("" if ":" in direccion else ":9080")
	proxima = Time.get_ticks_msec() + 350
	mostrar_estado("Consultando servidor…", Color("#bbcadb"))

func mostrar_estado(texto: String, color: Color) -> void:
	indicador.text = texto
	indicador.add_theme_color_override("font_color", color)

func estado_menu(url: String) -> void:
	indicador = Label.new()
	indicador.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	indicador.add_theme_font_size_override("font_size", 17)
	ui.contenido.add_child(indicador)
	observar(url)

func consultar_estado() -> void:
	if not is_instance_valid(indicador) or not indicador.is_visible_in_tree():
		if sonda != null:
			sonda.close()
			sonda = null
		return
	var ahora := Time.get_ticks_msec()
	if sonda == null:
		if ahora < proxima:
			return
		sonda = WebSocketPeer.new()
		enviada = false
		vence = ahora + (90000 if direccion == principal else 5000)
		if sonda.connect_to_url(direccion) != OK:
			vence = ahora
	sonda.poll()
	if sonda.get_ready_state() == WebSocketPeer.STATE_OPEN and not enviada:
		sonda.send_text('{"op":"estado_servidor"}')
		enviada = true
	if sonda.get_available_packet_count() > 0:
		var r = bytes_to_var(sonda.get_packet())
		if r is Dictionary and r.get("op") == "estado_servidor" and r.get("mesas") is int and r.get("maximo") is int and r.get("jugadores") is int:
			var etiqueta := "En cierre" if r.get("cierre") else ("Completo" if r.mesas >= r.maximo else "Activo")
			mostrar_estado("%s   ·   Partidas %d/%d   ·   Jugadores %d" % [etiqueta, r.mesas, r.maximo, r.jugadores], Color("#66efcb") if etiqueta == "Activo" else Color("#ffcf72"))
		else:
			mostrar_estado("Servidor activo", Color("#66efcb"))
	elif ahora < vence and sonda.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		return
	else:
		mostrar_estado("Servidor sin conexión", Color("#ff879b"))
	sonda.close()
	sonda = null
	proxima = ahora + 4000

var clave_usuario: LineEdit
var solicitud := {}
var servidor := ""
var reintento := 0
var autenticado := false
var ws: WebSocketPeer
var opcion := {}
var perfil := ConfigFile.new()
var nombre: LineEdit
var destino: LineEdit
var codigo: LineEdit
var modo := 0
var pendiente := false
var conectado := false
var limite := 0
var ping := 0
var replica := Estado.new()
var balance := ""
var archivo := "user://online.cfg"
var token := ""
@onready var ui = get_parent()
@onready var partida = ui.partida

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	perfil.load(archivo)
	var ruta := OS.get_executable_path().get_base_dir().path_join("servidor.txt")
	if FileAccess.file_exists(ruta):
		var url := FileAccess.get_file_as_string(ruta).strip_edges().trim_suffix("/")
		if url.begins_with("wss://") or url == "ws://127.0.0.1:10000":
			principal = url
			seleccionado = url

	seleccionado = get_tree().get_meta("servidor_pool", seleccionado)

func campo(pista: String, valor: String, largo: int) -> LineEdit:
	var entrada := LineEdit.new()
	entrada.placeholder_text = pista
	entrada.max_length = largo
	entrada.text = valor
	entrada.custom_minimum_size.y = 44
	entrada.add_theme_font_size_override("font_size", 19)
	ui.contenido.add_child(entrada)
	return entrada

func enlace(titulo: String, accion: Callable, padre: Control) -> Button:
	var b := Button.new()
	b.text = titulo
	b.flat = true
	b.custom_minimum_size.y = 38
	b.add_theme_font_size_override("font_size", 21)
	b.add_theme_color_override("font_color", Color("#bcd2c5"))
	for estado in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(estado, StyleBoxEmpty.new())
	b.pressed.connect(accion)
	padre.add_child(b)
	return b

func menu() -> void:
	cerrar()
	servidor = seleccionado
	autenticado = servidor == principal and get_tree().has_meta("sesion_pool")
	var alias_jugador: String = perfil.get_value("datos", "nombre", "")
	if autenticado:
		alias_jugador = get_tree().get_meta("sesion_pool").nombre
	if alias_jugador.is_empty():
		alias_jugador = "Invitado"
	ui.limpiar("Online")
	var fila := HBoxContainer.new()
	ui.contenido.add_child(fila)
	var red := "Internet" if servidor == principal else ("Esta PC" if servidor == LOCAL else "Red local")
	var cambiar := enlace("Servidor · " + red + "  ▾", servidores, fila)
	cambiar.tooltip_text = servidor
	var espacio := Control.new()
	espacio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(espacio)
	var perfil_boton := enlace(alias_jugador + "  ▾", editar_perfil, fila)
	perfil_boton.clip_text = true
	perfil_boton.custom_minimum_size.x = 136
	perfil_boton.tooltip_text = alias_jugador
	estado_menu(servidor)
	var lista := OptionButton.new()
	for i in 3:
		lista.add_item("Modo · " + partida.MODOS[i])
	lista.select(modo)
	lista.item_selected.connect(func(i): modo = i)
	ui.contenido.add_child(lista)
	ui.boton("Partida rápida", buscar.bind("normal"))
	var rapido: Button = ui.contenido.get_child(-1)
	for estado in ["normal", "hover", "pressed", "hover_pressed"]:
		rapido.add_theme_stylebox_override(estado, ui.Estilo.principal(estado))
		rapido.add_theme_color_override("font_" + estado + "_color", Color("#272518"))
	rapido.add_theme_color_override("font_color", Color("#272518"))
	rapido.add_theme_color_override("font_focus_color", Color("#272518"))
	ui.boton("Competitiva", competitiva)
	ui.boton("Jugar con amigos", privada)
	enlace("Volver", ui.principal, ui.contenido)
	rapido.grab_focus()

func servidores() -> void:
	ui.limpiar("Servidor", "Para jugar desde casas distintas, elijan Internet los dos. Esta PC busca el servidor en tu propia computadora.")
	ui.boton("Internet", elegir.bind(principal))
	ui.boton("Esta PC · servidor propio", elegir.bind(LOCAL))
	ui.boton("Red local · misma red Wi-Fi o cable", red_local)
	enlace("Volver", menu, ui.contenido)

func elegir(url: String) -> void:
	seleccionado = url
	get_tree().set_meta("servidor_pool", url)
	menu()

func editar_perfil() -> void:
	if autenticado:
		ui.limpiar("Mi cuenta", get_tree().get_meta("sesion_pool").nombre)
		ui.boton("Cerrar sesión", salir_cuenta)
	else:
		ui.limpiar("Mi perfil")
		nombre = campo("Nombre para jugar", perfil.get_value("datos", "nombre", ""), 18)
		nombre.text_submitted.connect(func(_valor): guardar_nombre())
		ui.boton("Guardar nombre", guardar_nombre)
		if servidor == principal:
			ui.boton("Iniciar sesión", acceso)
			enlace("Crear cuenta", acceso.bind(true), ui.contenido)
	enlace("Volver", menu, ui.contenido)

func guardar_nombre() -> void:
	perfil.set_value("datos", "nombre", nombre.text.strip_edges())
	perfil.save(archivo)
	menu()

func competitiva() -> void:
	ui.limpiar("Competitiva", partida.MODOS[modo] + " · Sin guía. El resultado afecta tu ranking." if servidor == principal else partida.MODOS[modo] + " · Sin guía. Solo cuenta para el ranking local.")
	if servidor == principal and not autenticado:
		ui.boton("Iniciar sesión para jugar", acceso)
		enlace("Crear cuenta", acceso.bind(true), ui.contenido)
	else:
		ui.boton("Buscar rival", buscar.bind("competitiva"))
	ui.boton("Ver ranking", buscar.bind("ranking"))
	enlace("Volver", menu, ui.contenido)

var aviso: Label
var ojo: Button

func acceso(crear := false) -> void:
	var titulo := "Crear cuenta" if crear else "Iniciar sesión"
	ui.limpiar(titulo)
	nombre = campo("Usuario", perfil.get_value("datos", "usuario", ""), 18)
	if crear:
		ui.texto("Usuario de 3 a 18 letras sin tildes, números o guion bajo.")
	var fila := HBoxContainer.new()
	ui.contenido.add_child(fila)
	clave_usuario = campo("Contraseña", "", 96)
	clave_usuario.reparent(fila)
	clave_usuario.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clave_usuario.secret = true
	clave_usuario.text_submitted.connect(func(_texto): cuenta(crear))
	nombre.text_submitted.connect(func(_texto): clave_usuario.grab_focus())
	ojo = Button.new()
	ojo.custom_minimum_size = Vector2(48, 44)
	ojo.toggle_mode = true
	ojo.tooltip_text = "Mostrar contraseña"
	ojo.toggled.connect(alternar_clave)
	ojo.draw.connect(dibujar_ojo)
	fila.add_child(ojo)
	aviso = Label.new()
	aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	aviso.add_theme_color_override("font_color", Color("#ff9eaf"))
	aviso.hide()
	ui.contenido.add_child(aviso)
	ui.boton(titulo, cuenta.bind(crear))
	enlace("Ya tengo cuenta" if crear else "Crear cuenta", acceso.bind(not crear), ui.contenido)
	enlace("Volver", menu, ui.contenido)
	nombre.grab_focus()

func dibujar_ojo() -> void:
	var centro := ojo.size / 2.0
	var tinta := Color("#ffe6a3") if ojo.button_pressed else Color("#f4eee2")
	for lado in [-1, 1]:
		ojo.draw_arc(centro + Vector2(0, lado * 6), 13, -lado * 0.5, -lado * (PI - 0.5), 24, tinta, 2, true)
	ojo.draw_circle(centro, 3.4, tinta, true, -1, true)
	if ojo.button_pressed:
		ojo.draw_line(centro - Vector2(10, 10), centro + Vector2(10, 10), tinta, 2, true)

func alternar_clave(visible_clave: bool) -> void:
	var posicion := clave_usuario.caret_column
	clave_usuario.secret = not visible_clave
	ojo.tooltip_text = "Ocultar contraseña" if visible_clave else "Mostrar contraseña"
	ojo.queue_redraw()
	clave_usuario.grab_focus()
	clave_usuario.caret_column = posicion

func salir_cuenta() -> void:
	get_tree().remove_meta("sesion_pool")
	token = ""
	menu()

func cuenta(crear: bool) -> void:
	var usuario := nombre.text.strip_edges()
	if usuario.length() < 3 or clave_usuario.text.is_empty():
		aviso.text = "Ingresá al menos 3 caracteres de usuario." if usuario.length() < 3 else "Ingresá tu contraseña."
		aviso.show()
		return
	servidor = principal
	conectar({"op":"cuenta", "nombre":usuario, "clave":clave_usuario.text, "crear":crear})

func red_local() -> void:
	ui.limpiar("Red local", "Los puntos de esta red quedan separados del ranking online.")
	nombre = campo("Tu nombre", perfil.get_value("datos", "nombre", ""), 18)
	destino = campo("ws://IP:9080", perfil.get_value("datos", "lan", LOCAL), 160)
	estado_menu(destino.text)
	destino.text_changed.connect(observar)
	ui.boton("Usar este servidor", opciones)
	ui.boton("Alojar en esta PC", alojar_menu)
	ui.boton("Volver", menu)

func alojar_menu() -> void:
	perfil.set_value("datos", "nombre", nombre.text)
	ui.limpiar("Servidor local", "El servidor acepta conexiones en el puerto 9080 mientras el juego esté abierto. Compartí con tu amigo la dirección de tu red y después el código de la sala.")
	for ip in IP.get_local_addresses():
		if ip.is_valid_ip_address() and "." in ip and not ip.begins_with("127.") and not ip.begins_with("169.254.") and ":" not in ip:
			ui.texto("ws://%s:9080" % ip)
	if anfitrion_activo():
		ui.boton("Usar este servidor", usar_local)
		ui.boton("Cerrar servidor", detener)
	else:
		ui.boton("Iniciar servidor", alojar)
	ui.boton("Volver", menu)

func anfitrion_activo() -> bool:
	if not get_tree().has_meta("control_servidor"):
		return false
	var control: StreamPeerTCP = get_tree().get_meta("control_servidor")
	control.poll()
	return control.get_status() == StreamPeerTCP.STATUS_CONNECTED

func alojar() -> void:
	# El canal de control local sigue vivo al cambiar de escena. Se cierra
	# al terminar el juego, incluso si la ventana se cierra inesperadamente.
	var control := TCPServer.new()
	if control.listen(0, "127.0.0.1") != OK:
		fallo("No se pudo crear el canal local del servidor.")
		return
	var args := PackedStringArray(["--headless"])
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://").trim_suffix("/")])
	args.append_array(["--script", "res://online/servidor.gd", "--", "--control=" + str(control.get_local_port())])
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		fallo("No se pudo abrir el servidor.")
		return
	ui.limpiar("Iniciando servidor")
	for intento in 100:
		await get_tree().create_timer(0.15).timeout
		if control.is_connection_available():
			get_tree().set_meta("control_servidor", control.take_connection())
			control.stop()
			usar_local()
			return
	fallo("No se pudo iniciar. Revisá si el puerto 9080 ya está en uso.")

func detener() -> void:
	if anfitrion_activo():
		get_tree().get_meta("control_servidor").disconnect_from_host()
	get_tree().remove_meta("control_servidor")
	menu()

func usar_local() -> void:
	elegir(LOCAL)

func opciones() -> void:
	var url := destino.text.strip_edges().trim_suffix("/")
	if url.is_empty():
		destino.grab_focus()
		return
	if not url.contains("://"):
		url = "ws://" + url + ("" if ":" in url else ":9080")
	if not (url.begins_with("ws://") or url.begins_with("wss://")):
		destino.grab_focus()
		return
	perfil.set_value("datos", "nombre", nombre.text.strip_edges())
	perfil.set_value("datos", "lan", url)
	perfil.save(archivo)
	elegir(url)

func preparar_identidad() -> void:
	var clave := servidor.sha256_text()
	token = get_tree().get_meta("sesion_pool").token if autenticado else perfil.get_value("identidad", clave, "")
	if token.is_empty():
		token = Crypto.new().generate_random_bytes(32).hex_encode()
		perfil.set_value("identidad", clave, token)
		perfil.save(archivo)

func privada() -> void:
	ui.limpiar("Con amigos", "Compartí el código de tu sala o ingresá el que te pasaron.")
	estado_menu(servidor)
	ui.boton("Crear sala", buscar.bind("crear"))
	codigo = campo("Código de 6 caracteres", "", 6)
	ui.boton("Unirme a la sala", buscar.bind("unir"))
	var unir: Button = ui.contenido.get_child(-1)
	unir.disabled = true
	codigo.text_changed.connect(func(valor): unir.disabled = valor.strip_edges().length() != 6)
	codigo.text_submitted.connect(func(_valor): buscar("unir"))
	enlace("Volver", menu, ui.contenido)

var sala_privada := {}
var comenzar: Button
var rival: Label
var minutos := 3
var poderes := range(8)

func lobby(d: Dictionary) -> void:
	var nueva: bool = sala_privada.is_empty()
	sala_privada = d
	if d.host and not nueva:
		rival.text = "Esperando a tu amigo…" if d.rival.is_empty() else "Rival · " + d.rival
		comenzar.disabled = d.rival.is_empty() or (modo == 1 and poderes.is_empty())
		return
	modo = d.modo
	minutos = d.minutos
	poderes = d.poderes
	ui.limpiar("Sala " + d.codigo)
	if d.host:
		rival = Label.new()
		rival.text = "Esperando a tu amigo…" if d.rival.is_empty() else "Rival · " + d.rival
		ui.contenido.add_child(rival)
		ui.boton("Copiar código", func(): DisplayServer.clipboard_set(d.codigo))
		var lista := OptionButton.new()
		for i in 3:
			lista.add_item(partida.MODOS[i])
		lista.select(modo)
		ui.contenido.add_child(lista)
		var reloj := OptionButton.new()
		for n in [1,3,5,10]:
			reloj.add_item("%d min por jugador" % n, n)
		reloj.select(reloj.get_item_index(minutos))
		reloj.visible = modo == 2
		ui.contenido.add_child(reloj)
		reloj.item_selected.connect(func(i):
			minutos = reloj.get_item_id(i)
			ajustar_sala())
		var grilla = ui._grilla()
		grilla.visible = modo == 1
		for poder in partida.sala.get_node("Powerups").PODERES.values():
			ui._opcion(grilla, poder.nombre, poder.nombre)
		for boton in grilla.get_children():
			boton.toggled.connect(func(_valor):
				poderes = ui._seleccion(grilla)
				ajustar_sala())
		lista.item_selected.connect(func(i):
			modo = i
			reloj.visible = modo == 2
			grilla.visible = modo == 1
			ajustar_sala())
		ui.boton("Empezar partida", func(): enviar({"op":"inicio_sala"}))
		comenzar = ui.contenido.get_child(-1)
		comenzar.disabled = d.rival.is_empty()
	else:
		ui.texto("Anfitrión · " + d.rival)
		ui.texto(partida.MODOS[modo] + (" · %d min por jugador" % minutos if modo == 2 else ""))
		if modo == 1:
			var nombres := []
			for i in poderes:
				nombres.append(partida.sala.get_node("Powerups").PODERES.values()[i].nombre)
			ui.texto(", ".join(nombres))
		ui.texto("Esperando a que el anfitrión inicie la partida…")
	enlace("Salir de la sala", menu, ui.contenido)

func ajustar_sala() -> void:
	comenzar.disabled = sala_privada.rival.is_empty() or (modo == 1 and poderes.is_empty())
	if modo != 1 or not poderes.is_empty():
		enviar({"op":"ajustes", "modo":modo, "minutos":minutos, "poderes":poderes if modo == 1 else range(8)})

func buscar(accion: String) -> void:
	preparar_identidad()
	opcion = {"op":accion, "modo":modo, "lobby":true}
	if accion == "unir":
		opcion.codigo = codigo.text.strip_edges().to_upper()
		if opcion.codigo.length() != 6:
			return
	var alias_jugador: String = perfil.get_value("datos", "nombre", "")
	if autenticado:
		alias_jugador = get_tree().get_meta("sesion_pool").nombre
	conectar({"op":"hola", "nombre":alias_jugador if not alias_jugador.is_empty() else "Invitado", "token":token, "cuenta":autenticado})

func conectar(datos: Dictionary) -> void:
	cerrar()
	solicitud = datos
	limite = Time.get_ticks_msec() + (100000 if servidor == principal else 10000)
	ui.limpiar("Conectando", "El primer inicio del servidor puede demorar un minuto." if servidor == principal else "")
	ui.boton("Cancelar", menu)
	abrir_socket()

func abrir_socket() -> void:
	reintento = 0
	ws = WebSocketPeer.new()
	if ws.connect_to_url(servidor) != OK:
		fallo("Dirección inválida.")

func _process(delta: float) -> void:
	consultar_estado()
	if ws == null:
		return
	var ahora := Time.get_ticks_msec()
	if reintento > 0:
		if ahora >= reintento:
			abrir_socket()
		return
	ws.poll()
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		if not conectado:
			conectado = true
			enviar(solicitud)
			solicitud = {}
			limite = ahora + 20000
		if ahora >= ping:
			enviar({"op":"ping"})
			ping = ahora + 3000
		while ws != null and ws.get_available_packet_count() > 0:
			var mensaje = bytes_to_var(ws.get_packet())
			if mensaje is Dictionary and mensaje.get("op") is String:
				limite = ahora + 15000
				recibir(mensaje)
		if partida.red != null:
			replica.interpolar(delta)
			actualizar_vista(delta, ahora)
	if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not conectado and servidor == principal and ahora < limite:
		reintento = ahora + 3000
	elif ws != null and (ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or ahora > limite):
		fallo("Se perdió la conexión. Revisá la dirección y que el servidor esté encendido.")

func recibir(d: Dictionary) -> void:
	match d.op:
		"cuenta":
			get_tree().set_meta("sesion_pool", {"token":d.token, "nombre":d.nombre})
			perfil.set_value("datos", "usuario", d.nombre)
			perfil.save(archivo)
			menu()
		"listo":
			protocolo = d.get("version", 2)
			enviar(opcion)
		"espera":
			ui.limpiar("Buscando rival", "%s  ·  %s" % [partida.MODOS[modo], opcion.op.capitalize()])
			ui.boton("Cancelar", menu)
		"lobby":
			lobby(d)
		"sala":
			ui.limpiar("Sala " + d.codigo, "%s  ·  Esperando a tu amigo en el mismo servidor." % partida.MODOS[modo])
			ui.boton("Copiar código", func(): DisplayServer.clipboard_set(d.codigo))
			ui.boton("Cancelar", menu)
		"error":
			if autenticado and d.texto.begins_with("Sesión vencida"):
				get_tree().remove_meta("sesion_pool")
			fallo(d.texto)
		"ranking":
			cerrar()
			var detalle := "%d Elo  ·  %s" % [d.elo, "Puesto %d" % d.puesto if d.puesto else "Sin clasificar"]
			ui.limpiar("Ranking", partida.MODOS[modo] + "  ·  " + ("Top 10" if servidor == principal and not autenticado else detalle))
			if d.lista.is_empty():
				ui.texto("Todavía no se completaron partidas competitivas.")
			for i in d.lista.size():
				var dato: Dictionary = d.lista[i]
				ui.texto("%d.  %s%s    ·    %d Elo" % [i+1, dato.nombre, " (vos)" if dato.yo else "", dato.elo])
			ui.boton("Volver", menu)
		"inicio":
			partida.asiento = d.asiento
			partida.competitivo = d.competitivo
			partida.red = self
			ui.modo = d.modo
			ui.minutos = d.get("minutos", 3)
			replica.preparar(partida.sala)
			ui._iniciar_partida(false, d.nombres, d.modo == 1)
			replica.actualizar(partida.sala, d.estado)
		"estado":
			if d.tiro or not d.mano and partida.bola_en_mano:
				pendiente = false
			replica.actualizar(partida.sala, d)
		"vista":
			recibir_vista(d.pose)
		"luces":
			partida.sala.get_node("Ambiente/Luces/LucesBar").visible = d.valor
			partida.sala.get_node("WorldEnvironment/NieblaBar").visible = not d.valor
			if is_instance_valid(ui.luz_online):
				ui.luz_online.set_pressed_no_signal(d.valor)
		"rechazo":
			pendiente = false
		"fin":
			cerrar()
			if partida.competitivo:
				balance = "%d Elo  (%+d)" % [d.elo, d.delta]
				if not d.guardado:
					balance = "No se pudo confirmar el cambio de Elo."
			partida.terminar(d.ganador, d.texto)

func resultado() -> void:
	var titulo := "Conexión perdida"
	if partida.reglas.ganador != 0:
		titulo = "¡Ganaste!" if partida.reglas.ganador == partida.asiento else "Perdiste"
	ui.limpiar(titulo, partida._mensaje)
	if not balance.is_empty():
		ui.texto(balance)
	ui.boton("Volver a Online", func():
		get_tree().set_meta("volver_online", true)
		partida.reiniciar_partida())

func enviar(d: Dictionary) -> void:
	ws.send_text(JSON.stringify(d))

func golpear(dir: Vector3, fuerza: float, contacto: Vector3) -> void:
	partida.sala.sonido_taco.volume_db = lerpf(-14, 0, clampf(fuerza / partida.sala.cue_max_force, 0, 1))
	partida.sala.sonido_taco.play()
	pendiente = true
	enviar({"op":"tiro", "dir":[dir.x, dir.y, dir.z], "fuerza":fuerza, "contacto":[contacto.x, contacto.y, contacto.z]})

func colocar(punto: Vector3) -> void:
	pendiente = true
	enviar({"op":"colocar", "punto":[punto.x, punto.y, punto.z]})

func fallo(motivo: String) -> void:
	cerrar()
	if partida.red != null:
		partida.terminar(0, motivo)
	else:
		ui.limpiar("Online", motivo)
		ui.boton("Volver", menu)

func cerrar() -> void:
	sala_privada = {}
	solicitud = {}
	reintento = 0
	if ws != null:
		ws.close()
		ws = null
	conectado = false
	pendiente = false

func _exit_tree() -> void:
	cerrar()

var protocolo := 2
var siguiente := 0
var vista := 0
var remota: Camera3D
var palo: Node3D
var pose_rival := []
var ultima_pose := []

func espectador() -> bool:
	return partida.red == self and not partida.terminada and partida.asiento != partida.reglas.turno

func _unhandled_input(event: InputEvent) -> void:
	if not espectador() or get_tree().paused or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode in [KEY_V, KEY_F]:
		var opcion_vista := 1 if event.keycode == KEY_V else 2
		vista = 0 if vista == opcion_vista else opcion_vista
		vista_espectador()
		get_viewport().set_input_as_handled()

func vista_espectador() -> void:
	var s = partida.sala
	var camara = s.cenital if vista == 1 else s.camera_mesa
	if vista == 2 and remota != null and not pose_rival.is_empty():
		camara = remota
	s.cambiar_camara(camara, true)

func agregar_pose(datos: Array, nodo: Node3D) -> void:
	var pos := nodo.global_position
	var ang := nodo.global_basis.get_euler()
	datos.append_array([pos.x,pos.y,pos.z,ang.x,ang.y,ang.z])

func transformar(datos: Array, i: int) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(datos[i+3],datos[i+4],datos[i+5])),Vector3(datos[i],datos[i+1],datos[i+2]))

func recibir_vista(datos: Array) -> void:
	if not espectador() or datos.size() not in [8,14]:
		return
	var s = partida.sala
	if remota == null:
		remota = Camera3D.new()
		s.add_child(remota)
		remota.near = s.camera.near
		remota.cull_mask = s.camera.cull_mask
		palo = Node3D.new()
		s.add_child(palo)
		palo.add_child(s.taco.get_node("Visual").get_child(0).duplicate())
		palo.hide()
	if pose_rival.is_empty() or bool(datos[6]) != bool(pose_rival[6]):
		remota.global_transform = transformar(datos, 0)
	pose_rival = datos
	if datos[6] > 0:
		remota.set_orthogonal(clampf(datos[7], 1, 60), 0.05, 100)
	else:
		remota.set_perspective(clampf(datos[7], 10, 150), s.camera.near, s.camera.far)
	if datos.size() == 14 and not palo.visible:
		palo.global_transform = transformar(datos, 8)
	if vista == 2 and not get_tree().paused and not remota.current:
		vista_espectador()

func actualizar_vista(delta: float, ahora: int) -> void:
	if protocolo < 3 or partida.terminada:
		return
	var s = partida.sala
	if espectador():
		ultima_pose = []
		if pose_rival.is_empty():
			return
		var peso := 1.0 - exp(-32.0 * delta)
		remota.global_transform = remota.global_transform.interpolate_with(transformar(pose_rival, 0), peso)
		palo.visible = pose_rival.size() == 14 and not partida.reglas.en_tiro
		if palo.visible:
			palo.global_transform = palo.global_transform.interpolate_with(transformar(pose_rival, 8), peso)
		return
	if palo != null:
		palo.hide()
	pose_rival = []
	vista = 0
	if ahora < siguiente or get_tree().paused:
		return
	siguiente = ahora + 52
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var datos := []
	agregar_pose(datos, cam)
	datos.append_array([int(cam == s.cenital), cam.size if cam == s.cenital else cam.fov])
	if s.is_hitting_mode and s.taco.visible:
		agregar_pose(datos, s.taco.get_node("Visual"))
	if datos != ultima_pose:
		enviar({"op":"vista", "pose":datos})
		ultima_pose = datos
