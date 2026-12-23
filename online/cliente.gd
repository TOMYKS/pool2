extends Node

const Estado = preload("res://online/estado.gd")
const LOCAL := "ws://127.0.0.1:9080"
const PUBLICO := "wss://simply-pool-tomyks.onrender.com"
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

func campo(pista: String, valor: String, largo: int) -> LineEdit:
	var entrada := LineEdit.new()
	entrada.placeholder_text = pista
	entrada.max_length = largo
	entrada.text = valor
	entrada.custom_minimum_size.y = 44
	entrada.add_theme_font_size_override("font_size", 19)
	ui.contenido.add_child(entrada)
	return entrada

func menu() -> void:
	cerrar()
	ui.limpiar("Online", "Tu cuenta guarda el Elo de cada modo. Como invitado podés jugar partidas normales y privadas.")
	nombre = campo("Usuario", perfil.get_value("datos", "nombre", ""), 18)
	destino = campo("Servidor", PUBLICO, 160)
	destino.hide()
	if get_tree().has_meta("sesion_pool"):
		nombre.text = get_tree().get_meta("sesion_pool").nombre
		nombre.editable = false
		ui.boton("Jugar online", opciones)
		ui.boton("Cerrar sesión", salir_cuenta)
	else:
		clave_usuario = campo("Contraseña", "", 96)
		clave_usuario.secret = true
		clave_usuario.text_submitted.connect(func(_texto): cuenta(false))
		ui.boton("Iniciar sesión", cuenta.bind(false))
		ui.boton("Crear cuenta", cuenta.bind(true))
		ui.texto("Usuario de 3 a 18 letras sin tildes, números o guion bajo. Contraseña de 12 a 96 caracteres. Guardala, no hay recuperación por correo.")
		ui.boton("Entrar como invitado", opciones)
	ui.boton("Red local", red_local)
	ui.boton("Volver", ui.principal)

func salir_cuenta() -> void:
	get_tree().remove_meta("sesion_pool")
	token = ""
	menu()

func cuenta(crear: bool) -> void:
	var usuario := nombre.text.strip_edges()
	if usuario.length() < 3 or clave_usuario.text.length() < 12:
		ui.limpiar("Revisá tus datos", "Usá al menos 3 caracteres para el usuario y 12 para la contraseña.")
		ui.boton("Volver", menu)
		return
	servidor = PUBLICO
	conectar({"op":"cuenta", "nombre":usuario, "clave":clave_usuario.text, "crear":crear})

func red_local() -> void:
	ui.limpiar("Red local", "Los puntos de esta red quedan separados del ranking online.")
	nombre = campo("Tu nombre", perfil.get_value("datos", "nombre", ""), 18)
	destino = campo("ws://IP:9080", perfil.get_value("datos", "lan", LOCAL), 160)
	ui.boton("Conectar", opciones)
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
	perfil.set_value("datos", "lan", LOCAL)
	red_local()
	if not nombre.text.strip_edges().is_empty():
		opciones()

func opciones() -> void:
	var url := destino.text.strip_edges().trim_suffix("/")
	if not url.contains("://"):
		url = "ws://" + url + ("" if ":" in url else ":9080")
	if url == PUBLICO and nombre.text.strip_edges().is_empty():
		nombre.text = "Invitado"
	if nombre.text.strip_edges().is_empty() or not (url.begins_with("ws://") or url.begins_with("wss://")):
		ui.texto("Ingresá tu nombre y una dirección válida.")
		return
	perfil.set_value("datos", "nombre", nombre.text.strip_edges())
	servidor = url
	autenticado = url == PUBLICO and get_tree().has_meta("sesion_pool")
	if url != PUBLICO:
		perfil.set_value("datos", "lan", url)
	var clave := url.sha256_text()
	token = get_tree().get_meta("sesion_pool").token if autenticado else perfil.get_value("identidad", clave, "")
	if token.is_empty():
		token = Crypto.new().generate_random_bytes(32).hex_encode()
		perfil.set_value("identidad", clave, token)
	var guardado := perfil.save(archivo) == OK
	var tipo := ("Cuenta" if autenticado else "Invitado") if url == PUBLICO else url
	ui.limpiar("Jugar online", "%s  ·  %s" % [nombre.text, tipo])
	var lista := OptionButton.new()
	for i in 3:
		lista.add_item(partida.MODOS[i])
	lista.select(modo)
	lista.item_selected.connect(func(i): modo = i)
	lista.custom_minimum_size.y = 48
	ui.contenido.add_child(lista)
	ui.boton("Normal", buscar.bind("normal"))
	ui.texto("Con guía opcional y sin puntos.")
	if autenticado or url != PUBLICO:
		ui.boton("Competitiva", buscar.bind("competitiva"))
		ui.texto("Sin guía. Ganá Elo y subí en el ranking de este modo.")
	else:
		ui.texto("Iniciá sesión para jugar en Competitiva.")
	ui.boton("Ranking", buscar.bind("ranking"))
	ui.boton("Partida privada", privada)
	if not guardado:
		ui.texto("No se pudo guardar el perfil. El Elo puede perderse al cerrar.")
	ui.boton("Volver", menu)

func privada() -> void:
	ui.limpiar("Partida privada", "Creá una sala de %s o ingresá el código de tu amigo. La partida comienza al entrar el segundo jugador. Guía opcional, sin Elo." % partida.MODOS[modo])
	ui.boton("Crear sala de " + partida.MODOS[modo], buscar.bind("crear"))
	codigo = campo("Código de 6 caracteres", "", 6)
	ui.boton("Unirme con código", buscar.bind("unir"))
	ui.boton("Volver", menu)

func buscar(accion: String) -> void:
	opcion = {"op":accion, "modo":modo}
	if accion == "unir":
		opcion.codigo = codigo.text.strip_edges().to_upper()
	conectar({"op":"hola", "nombre":perfil.get_value("datos", "nombre"), "token":token, "cuenta":autenticado})

func conectar(datos: Dictionary) -> void:
	cerrar()
	solicitud = datos
	limite = Time.get_ticks_msec() + (100000 if servidor == PUBLICO else 10000)
	ui.limpiar("Conectando", "El primer inicio del servidor puede demorar un minuto." if servidor == PUBLICO else "")
	ui.boton("Cancelar", menu)
	abrir_socket()

func abrir_socket() -> void:
	reintento = 0
	ws = WebSocketPeer.new()
	if ws.connect_to_url(servidor) != OK:
		fallo("Dirección inválida.")

func _process(delta: float) -> void:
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
	if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not conectado and servidor == PUBLICO and ahora < limite:
		reintento = ahora + 3000
	elif ws != null and (ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or ahora > limite):
		fallo("Se perdió la conexión. Revisá la dirección y que el servidor esté encendido.")

func recibir(d: Dictionary) -> void:
	match d.op:
		"cuenta":
			get_tree().set_meta("sesion_pool", {"token":d.token, "nombre":d.nombre})
			menu()
			opciones()
		"listo":
			enviar(opcion)
		"espera":
			ui.limpiar("Buscando rival", "%s  ·  %s" % [partida.MODOS[modo], opcion.op.capitalize()])
			ui.boton("Cancelar", menu)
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
			ui.limpiar("Ranking", partida.MODOS[modo] + "  ·  " + ("Top 10" if servidor == PUBLICO and not autenticado else detalle))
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
			ui.minutos = 3
			replica.preparar(partida.sala)
			ui._iniciar_partida(false, d.nombres, d.modo == 1)
			replica.actualizar(partida.sala, d.estado)
		"estado":
			if d.tiro or not d.mano and partida.bola_en_mano:
				pendiente = false
			replica.actualizar(partida.sala, d)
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
	solicitud = {}
	reintento = 0
	if ws != null:
		ws.close()
		ws = null
	conectado = false
	pendiente = false

func _exit_tree() -> void:
	cerrar()
