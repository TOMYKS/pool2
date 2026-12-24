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
var vista_final := false
var conectado := false
var limite := 0
var ping := 0
var enviado_ms := -1
var latencia := -1
var pase := ""
var recuperando := 0
var rival_ausente := false
var hasta_perfil := 0
var saludo := {}
var replica := Estado.new()
var balance := ""
var archivo := "user://online.cfg"
var token := ""
var filtro := -1
var grupos_historial := []
var resumen_historial: Label
var filas_historial: VBoxContainer
var lista_historial: ScrollContainer
var final_pendiente := {}
var sondas_lan: Array[PacketPeerUDP] = []
var lan_udp: PacketPeerUDP
var lan_lista: VBoxContainer
var lan_vistos := {}
var lan_envio := 0
var lan_fin := 0
var lan_estado: Label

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

	seleccionado = principal
	var activa: String = perfil.get_value("datos", "activa", "")
	var guardada: Dictionary = perfil.get_value("cuentas", activa, {})
	if not guardada.get("token", "").is_empty() and guardada.get("servidor", principal) == principal:
		get_tree().set_meta("sesion_pool", guardada)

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
	cerrar_busqueda_lan()
	if seleccionado != principal:
		cerrar_anfitrion()
	seleccionado = principal
	servidor = principal
	autenticado = servidor == principal and get_tree().has_meta("sesion_pool")
	var alias_jugador: String = perfil.get_value("datos", "nombre", "")
	if autenticado:
		alias_jugador = get_tree().get_meta("sesion_pool").nombre
	if alias_jugador.is_empty():
		alias_jugador = "Mi perfil"
	ui.limpiar("Online")
	var fila := HBoxContainer.new()
	ui.contenido.add_child(fila)
	var red := Label.new()
	red.text = "Internet"
	red.add_theme_font_size_override("font_size", 20)
	fila.add_child(red)
	var espacio := Control.new()
	espacio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(espacio)
	var perfil_boton := enlace(alias_jugador + "  ▾", editar_perfil, fila)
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
	var extras := HBoxContainer.new()
	ui.contenido.add_child(extras)
	var historial_boton := enlace("Historial y récord", mostrar_historial, extras)
	historial_boton.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	historial_boton.add_theme_color_override("font_color", Color("#ffe6a3"))
	var lan_boton := enlace("Red local (LAN)", red_local, extras)
	lan_boton.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enlace("Volver", ui.principal, ui.contenido)
	rapido.grab_focus()

func editar_perfil() -> void:
	ui.limpiar("Mi perfil", "Elegí una cuenta para guardar resultados y jugar en competitivo.")
	var lista := OptionButton.new()
	var claves := [""]
	lista.add_item("Invitado")
	if perfil.has_section("cuentas"):
		for id in perfil.get_section_keys("cuentas"):
			var guardada: Dictionary = perfil.get_value("cuentas", id)
			claves.append(id)
			lista.add_item(guardada.nombre)
	var activo: String = perfil.get_value("datos", "activa", "")
	lista.select(maxi(0, claves.find(activo)))
	ui.contenido.add_child(lista)
	lista.item_selected.connect(func(i): elegir_cuenta(claves[i]))
	if not autenticado:
		nombre = campo("Nombre de invitado", perfil.get_value("datos", "nombre", ""), 18)
		nombre.text_submitted.connect(func(_valor): guardar_nombre())
		ui.boton("Guardar nombre", guardar_nombre)
	else:
		ui.texto("Cuenta activa: " + get_tree().get_meta("sesion_pool").nombre)
		enlace("Cerrar sesión de esta cuenta", salir_cuenta, ui.contenido)
	ui.boton("Iniciar sesión en otra cuenta", acceso)
	enlace("Crear cuenta", acceso.bind(true), ui.contenido)
	enlace("Volver", menu, ui.contenido)

func elegir_cuenta(id: String) -> void:
	if id.is_empty():
		get_tree().remove_meta("sesion_pool")
		perfil.set_value("datos", "activa", "")
		perfil.save(archivo)
		autenticado = false
		editar_perfil()
		return
	var guardada: Dictionary = perfil.get_value("cuentas", id, {})
	if guardada.get("token", "").is_empty() or guardada.get("servidor", principal) != principal:
		perfil.set_value("datos", "usuario", guardada.nombre)
		acceso()
		return
	# La siguiente petición autenticada valida la sesión seleccionada.
	recibir({"op":"cuenta", "token":guardada.token, "nombre":guardada.nombre})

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
		ui.texto("Usuario: 3 a 18 letras sin tildes, números o guion bajo. La contraseña no tiene mínimo.")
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
	var id: String = perfil.get_value("datos", "activa", "")
	if not id.is_empty():
		var guardada: Dictionary = perfil.get_value("cuentas", id, {})
		guardada.token = ""
		perfil.set_value("cuentas", id, guardada)
	elegir_cuenta("")

func cuenta(crear: bool) -> void:
	var usuario := nombre.text.strip_edges()
	if usuario.length() < 3:
		aviso.text = "Ingresá al menos 3 caracteres de usuario."
		aviso.show()
		return
	servidor = principal

	conectar({"op":"cuenta", "nombre":usuario, "clave":clave_usuario.text, "crear":crear})

func red_local() -> void:
	cerrar()
	cerrar_busqueda_lan()
	cerrar_anfitrion()
	seleccionado = LOCAL
	servidor = LOCAL
	autenticado = false
	ui.limpiar("Red local", "Jugá con alguien conectado a la misma red Wi-Fi o por cable. No usa el servidor de Internet ni cuenta para tu ranking.")
	nombre = campo("Tu nombre", perfil.get_value("datos", "nombre", ""), 18)
	ui.boton("Crear sala LAN", func():
		guardar_alias_lan()
		alojar())
	ui.boton("Buscar salas LAN", buscar_lan)
	enlace("Ingresar IP", lan_manual, ui.contenido)
	enlace("Volver", menu, ui.contenido)

func guardar_alias_lan() -> void:
	if is_instance_valid(nombre):
		perfil.set_value("datos", "nombre", nombre.text.strip_edges())
		perfil.save(archivo)

func buscar_lan() -> void:
	guardar_alias_lan()
	cerrar_busqueda_lan()
	ui.limpiar("Buscar salas LAN", "Pedile a tu amigo que cree una sala LAN desde su juego.")
	lan_estado = Label.new()
	lan_estado.text = "Buscando en tu red..."
	ui.contenido.add_child(lan_estado)
	lan_lista = VBoxContainer.new()
	ui.contenido.add_child(lan_lista)
	enlace("Volver a buscar", buscar_lan, ui.contenido)
	enlace("Ingresar IP", lan_manual, ui.contenido)
	enlace("Volver", red_local, ui.contenido)
	lan_udp = PacketPeerUDP.new()
	if lan_udp.bind(0, "0.0.0.0") != OK:
		lan_estado.text = "No se pudo buscar. Probá ingresar la IP."
		cerrar_busqueda_lan()
		return
	lan_udp.set_broadcast_enabled(true)
	sondas_lan.append(lan_udp)
	for ip in IP.get_local_addresses():
		if ":" in ip or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		var sonda_ip := PacketPeerUDP.new()
		if sonda_ip.bind(0, ip) == OK:
			sonda_ip.set_broadcast_enabled(true)
			sondas_lan.append(sonda_ip)
	lan_fin = Time.get_ticks_msec() + 6000
	lan_envio = 0

func consultar_lan() -> void:
	if lan_udp == null:
		return
	if not is_instance_valid(lan_lista) or not lan_lista.is_visible_in_tree():
		cerrar_busqueda_lan()
		return
	var ahora := Time.get_ticks_msec()
	if ahora >= lan_fin:
		lan_estado.text = "Elegí una sala." if not lan_vistos.is_empty() else "No se encontraron salas. Verificá la red o ingresá la IP."
		cerrar_busqueda_lan()
		return
	if ahora >= lan_envio:
		for canal in sondas_lan:
			canal.set_dest_address("255.255.255.255", 9081)
			canal.put_packet("SIMPLY_POOL_LAN_1".to_utf8_buffer())
		lan_envio = ahora + 800
	for canal in sondas_lan:
		leer_salas(canal)

func leer_salas(canal: PacketPeerUDP) -> void:
	for i in mini(16, canal.get_available_packet_count()):
		var d = JSON.parse_string(canal.get_packet().get_string_from_utf8())
		var ip := canal.get_packet_ip()
		if not d is Dictionary or d.get("juego") != "SIMPLY_POOL_LAN_1" or not d.get("nombre") is String or d.get("puerto") != 9080:
			continue
		var id: String = ip
		if lan_vistos.has(id):
			continue
		lan_vistos[id] = true
		var b := Button.new()
		b.text = "Unirme a " + d.nombre.left(30)
		b.custom_minimum_size.y = 48
		b.pressed.connect(unir_lan.bind(ip))
		lan_lista.add_child(b)
		lan_estado.text = "Salas disponibles"

func cerrar_busqueda_lan() -> void:
	for canal in sondas_lan:
		canal.close()
	sondas_lan.clear()
	lan_udp = null
	lan_vistos.clear()

func lan_manual() -> void:
	guardar_alias_lan()
	cerrar_busqueda_lan()
	ui.limpiar("Unirme por IP", "Ingresá la IP local que aparece en la sala de tu amigo.")
	destino = campo("IP local (ej. 192.168.1.10)", "", 45)
	ui.boton("Unirme", func(): unir_lan(destino.text.strip_edges()))
	destino.text_submitted.connect(func(ip): unir_lan(ip.strip_edges()))
	enlace("Volver", red_local, ui.contenido)

func unir_lan(ip: String) -> void:
	if not ip.is_valid_ip_address() or ":" in ip:
		if is_instance_valid(destino):
			destino.placeholder_text = "Revisá la IP local"
			destino.clear()
			destino.grab_focus()
		return
	cerrar_busqueda_lan()
	seleccionado = "ws://" + ip + ":9080"
	servidor = seleccionado
	autenticado = false
	buscar("unir_lan")

func anfitrion_activo() -> bool:
	if not get_tree().has_meta("control_servidor"):
		return false
	var control: StreamPeerTCP = get_tree().get_meta("control_servidor")
	control.poll()
	return control.get_status() == StreamPeerTCP.STATUS_CONNECTED

func alojar() -> void:
	if anfitrion_activo():
		usar_local()
		return
	# El canal de control local sigue vivo al cambiar de escena. Se cierra
	# al terminar el juego, incluso si la ventana se cierra inesperadamente.
	var control := TCPServer.new()
	if control.listen(0, "127.0.0.1") != OK:
		fallo("No se pudo crear el canal local del servidor.")
		return
	var args := PackedStringArray(["--headless"])
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://").trim_suffix("/")])
	args.append_array(["--audio-driver", "Dummy", "--", "--lan-host", "--control=" + str(control.get_local_port()), "--lan", "--ip=0.0.0.0", "--datos=user://ranking_lan.cfg"])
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

func cerrar_anfitrion() -> void:
	if anfitrion_activo():
		get_tree().get_meta("control_servidor").disconnect_from_host()
	get_tree().remove_meta("control_servidor")

func usar_local() -> void:
	seleccionado = LOCAL
	servidor = LOCAL
	autenticado = false
	buscar("crear")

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

func ip_lan() -> String:
	var posibles := {}
	for interfaz in IP.get_local_interfaces():
		var nombre_red := str(interfaz.friendly).to_lower()
		for ip in interfaz.addresses:
			if ":" in ip or ip.begins_with("127.") or ip.begins_with("169.254.") or ip == "0.0.0.0":
				continue
			var peso := 0
			if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and int(ip.get_slice(".", 1)) in range(16,32)):
				peso += 10
			for virtual in ["virtual", "vethernet", "vmware", "vpn", "tailscale", "docker", "zerotier"]:
				if virtual in nombre_red:
					peso -= 200
					break
			posibles[ip] = peso
	# La ruta predeterminada distingue la interfaz activa de los adaptadores virtuales.
	if OS.get_name() == "Windows" and posibles.size() > 1:
		var salida := []
		if OS.execute(OS.get_environment("SystemRoot").path_join("System32/route.exe"), ["print", "-4", "0.0.0.0"], salida) == 0:
			for linea in str(salida[0]).split("\n"):
				var campos := linea.replace("\t", " ").split(" ", false)
				if campos.size() == 5 and campos[0] == "0.0.0.0" and campos[1] == "0.0.0.0" and posibles.has(campos[3]):
					posibles[campos[3]] += 100.0 + 1.0 / (1 + int(campos[4]))
	var mejor := ""
	for ip in posibles:
		if mejor.is_empty() or posibles[ip] > posibles[mejor]:
			mejor = ip
	return mejor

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
	ui.limpiar("Sala privada" if servidor == principal else "Sala LAN")
	if servidor == principal:
		copiar_codigo(d.codigo)
	if d.host:
		if servidor == LOCAL:
			var ip := ip_lan()
			ui.texto("IP para tu amigo: " + ip if not ip.is_empty() else "Conectate a la red local para compartir tu IP.")
		rival = Label.new()
		rival.text = "Esperando a tu amigo…" if d.rival.is_empty() else "Rival · " + d.rival
		ui.contenido.add_child(rival)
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

func copiar_codigo(valor: String) -> void:
	ui.boton("Copiar código · " + valor, func(): DisplayServer.clipboard_set(valor))
	var b: Button = ui.contenido.get_child(-1)
	b.add_theme_font_override("font", ThemeDB.fallback_font)
	b.add_theme_font_size_override("font_size", 22)

func ajustar_sala() -> void:
	comenzar.disabled = sala_privada.rival.is_empty() or (modo == 1 and poderes.is_empty())
	if modo != 1 or not poderes.is_empty():
		enviar({"op":"ajustes", "modo":modo, "minutos":minutos, "poderes":poderes if modo == 1 else range(8)})

func buscar(accion: String, sala_codigo := "") -> void:
	preparar_identidad()
	opcion = {"op":accion, "modo":modo, "lobby":true}
	if accion == "unir":
		opcion.codigo = sala_codigo if not sala_codigo.is_empty() else codigo.text.strip_edges().to_upper()
		if opcion.codigo.length() != 6:
			return
	if accion == "historial":
		opcion.filtro = -1
		opcion.todos = true
	var alias_jugador: String = perfil.get_value("datos", "nombre", "")
	if autenticado:
		alias_jugador = get_tree().get_meta("sesion_pool").nombre
	conectar({"op":"hola", "nombre":alias_jugador if not alias_jugador.is_empty() else "Invitado", "token":token, "cuenta":autenticado, "compacto":true, "recuperable":true, "binario":1})

func conectar(datos: Dictionary) -> void:
	cerrar()
	solicitud = datos
	saludo = datos if datos.op == "hola" else {}
	hasta_perfil = 0
	limite = Time.get_ticks_msec() + (100000 if servidor == principal else 10000)
	ui.limpiar("Conectando", "El primer inicio del servidor puede demorar un minuto." if servidor == principal else "")
	ui.boton("Cancelar", menu)
	abrir_socket()

func abrir_socket() -> void:
	reintento = 0
	conectado = false
	ping = 0
	enviado_ms = -1
	ws = WebSocketPeer.new()
	if ws.connect_to_url(servidor) != OK:
		fallo("Dirección inválida.")

func reintentar_perfil() -> void:
	var ahora := Time.get_ticks_msec()
	if hasta_perfil == 0:
		hasta_perfil = ahora + 18000
	if saludo.is_empty() or ahora >= hasta_perfil:
		fallo("La cuenta sigue ocupada en otro dispositivo.")
		return
	ws.close()
	conectado = false
	solicitud = saludo
	reintento = ahora + 900
	limite = hasta_perfil

func recuperar(ahora: int) -> void:
	if recuperando == 0:
		recuperando = ahora + 12000
		replica.cancelar_anticipo()
		pendiente = true
		partida.sala.cancelar_apuntado()
		partida._control_camara(false)
	ws.close()
	conectado = false
	solicitud = {"op":"recuperar", "pase":pase}
	reintento = ahora + 450
	limite = ahora + 3500

func _process(delta: float) -> void:
	consultar_estado()
	consultar_lan()
	if ws == null:
		return
	var ahora := Time.get_ticks_msec()
	if recuperando > 0 and ahora >= recuperando:
		fallo("No se pudo recuperar la conexión a tiempo.")
		return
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
			limite = ahora + (3500 if recuperando > 0 else 20000)
		if ahora >= ping and (enviado_ms < 0 or ahora - enviado_ms > 6000):
			enviado_ms = ahora
			enviar({"op":"ping"})
			ping = ahora + 3000
		while ws != null and ws.get_available_packet_count() > 0:
			var mensaje = Estado.leer(ws.get_packet())
			if mensaje is Dictionary and mensaje.get("op") is String:
				limite = ahora + (7000 if not pase.is_empty() else 15000)
				recibir(mensaje)
		if partida.red != null and recuperando == 0:
			replica.interpolar(delta)
			actualizar_vista(delta, ahora)
			if not final_pendiente.is_empty() and not replica.reproduciendo:
				var fin := final_pendiente
				final_pendiente = {}
				aplicar_fin(fin)
	if not final_pendiente.is_empty():
		if ws != null and ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
			aplicar_fin(final_pendiente)
			final_pendiente = {}
		return
	if ws != null and not pase.is_empty() and not vista_final and (ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or ahora > limite):
		recuperar(ahora)
	elif ws != null and ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not conectado and servidor == principal and ahora < limite:
		reintento = ahora + 3000
	elif ws != null and (ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or ahora > limite):
		fallo("Se perdió la conexión. Revisá la dirección y que el servidor esté encendido.")

func recibir(d: Dictionary) -> void:
	match d.op:
		"pong":
			if enviado_ms >= 0:
				latencia = Time.get_ticks_msec() - enviado_ms
				enviado_ms = -1
		"ocupado":
			reintentar_perfil()
		"ausente":
			rival_ausente = d.valor
			ultima_pose = []
		"recuperada":
			recuperando = 0
			pendiente = false
			rival_ausente = d.ausente
			ultima_pose = []
			pose_rival = []
			if is_instance_valid(palo):
				palo.hide()
			replica = Estado.new()
			replica.local = servidor != principal
			replica.preparar(partida.sala)
			replica.actualizar(partida.sala, replica.decodificar(d.estado))
			recibir({"op":"luces", "valor":d.luces})
		"reloj":
			if not replica.reproduciendo:
				partida.tiempo = d.tiempo
				partida.get_node("HUD/Panel").actualizar_reloj()
		"cuenta":
			var guardada := {"token":d.token, "nombre":d.nombre, "servidor":principal}
			get_tree().set_meta("sesion_pool", guardada)
			perfil.set_value("cuentas", d.nombre.to_lower(), guardada)
			perfil.set_value("datos", "activa", d.nombre.to_lower())

			perfil.set_value("datos", "usuario", d.nombre)
			var guardado := perfil.save(archivo)
			menu()
			if guardado != OK:
				ui.texto("No se pudo recordar esta cuenta en la PC.")
		"listo":
			protocolo = d.get("version", 2)
			enviar(opcion)
		"espera":
			ui.limpiar("Buscando rival", "%s  ·  %s" % [partida.MODOS[modo], opcion.op.capitalize()])
			ui.boton("Cancelar", menu)
		"lobby":
			lobby(d)
		"sala":
			ui.limpiar("Sala privada", "%s  ·  Esperando a tu amigo en el mismo servidor." % partida.MODOS[modo])
			copiar_codigo(d.codigo)
			ui.boton("Cancelar", menu)
		"error":
			if partida.red == null and (d.texto == "Este perfil ya está conectado." or (d.texto == "Ya hay una partida en curso con esta cuenta." and hasta_perfil == 0)):
				reintentar_perfil()
				return
			if d.texto.begins_with("Sesión vencida"):
				var id: String = perfil.get_value("datos", "activa", "")
				var guardada: Dictionary = perfil.get_value("cuentas", id, {})
				if not guardada.is_empty():
					guardada.token = ""
					perfil.set_value("cuentas", id, guardada)
				perfil.set_value("datos", "activa", "")
				perfil.save(archivo)
				get_tree().remove_meta("sesion_pool")

			fallo(d.texto)
		"historial":
			cerrar()
			pantalla_historial(d)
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
			pase = d.get("pase", "")
			partida.asiento = d.asiento
			partida.competitivo = d.competitivo
			vista_final = false
			partida.red = self
			ui.modo = d.modo
			ui.minutos = d.get("minutos", 3)
			replica.local = servidor != principal
			replica.preparar(partida.sala)
			ui._iniciar_partida(false, d.nombres, d.modo == 1)
			replica.actualizar(partida.sala, d.estado)
		"estado", "mov":
			d = replica.decodificar(d)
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
			replica.cancelar_anticipo()
			if partida.permite_input_humano():
				partida._control_camara(not partida.bola_en_mano)
				partida.sala.cambiar_camara(partida.sala.camera_mesa if partida.bola_en_mano else partida.sala.camera)
		"fin":
			final_pendiente = d
			if protocolo < 4 or not replica.reproduciendo:
				final_pendiente = {}
				aplicar_fin(d)

func fijar_vista_final() -> void:
	replica.cancelar_anticipo()
	vista_final = true
	pendiente = true
	pose_rival = []
	if is_instance_valid(palo):
		palo.hide()
	var sala = partida.sala
	sala.cancelar_apuntado()
	partida.guia.hide()
	partida._control_camara(false)
	sala.cambiar_camara(sala.camera_mesa, true)

func aplicar_fin(d: Dictionary) -> void:
	# También cubre servidores anteriores que solo avisan con fin.
	if not vista_final:
		fijar_vista_final()
	replica.reproduciendo = false
	cerrar()
	if partida.competitivo:
		balance = "%d Elo  (%+d)" % [d.elo, d.delta]
		if not d.guardado:
			balance = "No se pudo confirmar el cambio de Elo."
	elif autenticado and not d.guardado:
		balance = "No se pudo guardar la partida en el historial."
	if d.ganador == partida.asiento:
		partida.sonido_win.process_mode = PROCESS_MODE_ALWAYS
		partida.sonido_win.play()
	elif d.ganador != 0:
		partida.sonido_falta.process_mode = PROCESS_MODE_ALWAYS
		partida.sonido_falta.volume_db = -20.0
		partida.sonido_falta.play()
	partida.terminar(d.ganador, d.texto)

func mostrar_historial() -> void:
	if not autenticado:
		ui.limpiar("Historial", "Iniciá sesión para guardar tus partidas y consultar tu récord.")
		ui.boton("Iniciar sesión", acceso)
		enlace("Crear cuenta", acceso.bind(true), ui.contenido)
		enlace("Volver", menu, ui.contenido)
		return
	buscar("historial")

func pantalla_historial(d: Dictionary) -> void:
	grupos_historial = d.get("grupos", [d])
	ui.limpiar("Historial", get_tree().get_meta("sesion_pool").nombre)
	var lista := OptionButton.new()
	lista.add_item("Todos los modos")
	if grupos_historial.size() == 4:
		for i in 3:
			lista.add_item(partida.MODOS[i])
	else:
		filtro = -1
	lista.select(filtro + 1)
	lista.item_selected.connect(filtrar_historial)
	ui.contenido.add_child(lista)
	resumen_historial = Label.new()
	resumen_historial.add_theme_font_size_override("font_size", 18)
	resumen_historial.add_theme_color_override("font_color", Color("#ffe6a3"))
	resumen_historial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui.contenido.add_child(resumen_historial)
	lista_historial = ScrollContainer.new()
	lista_historial.custom_minimum_size.y = 245
	ui.contenido.add_child(lista_historial)
	filas_historial = VBoxContainer.new()
	filas_historial.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lista_historial.add_child(filas_historial)
	enlace("Volver", menu, ui.contenido)
	filtrar_historial(filtro + 1)

func celda(fila: HBoxContainer, valor: String, ancho: int, tinta: Color) -> void:
	var l := Label.new()
	l.text = valor.replace("\n"," ").replace("\r"," ")
	l.tooltip_text = l.text
	l.custom_minimum_size.x = ancho
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if ancho == 88:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", tinta)
	fila.add_child(l)

func filtrar_historial(indice: int) -> void:
	filtro = indice - 1
	var d: Dictionary = grupos_historial[indice]
	var porcentaje := roundi(100.0 * d.victorias / maxi(1, int(d.partidas)))
	resumen_historial.text = "%d victorias   ·   %d derrotas   ·   %d%%" % [d.victorias, d.derrotas, porcentaje]
	for hijo in filas_historial.get_children():
		filas_historial.remove_child(hijo)
		hijo.queue_free()
	lista_historial.scroll_vertical = 0
	if d.lista.is_empty():
		var vacio := Label.new()
		vacio.text = "Sin partidas en este modo"
		vacio.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		filas_historial.add_child(vacio)
	for item in d.lista:
		var color := Color("#75edbf") if item.victoria else Color("#ff94ab")
		var panel := PanelContainer.new()
		var fondo := StyleBoxFlat.new()
		fondo.bg_color = Color("#16352c") if item.victoria else Color("#38212a")
		fondo.border_color = color
		fondo.border_width_left = 3
		fondo.set_corner_radius_all(6)
		fondo.set_content_margin_all(7)
		panel.add_theme_stylebox_override("panel", fondo)
		filas_historial.add_child(panel)
		var fila := HBoxContainer.new()
		fila.add_theme_constant_override("separation", 6)
		panel.add_child(fila)
		celda(fila, "Victoria" if item.victoria else "Derrota", 64, color)
		celda(fila, item.rival, 88, Color("#fff8ed"))
		celda(fila, partida.MODOS[int(item.modo)], 104, Color("#c1d7ff"))
		celda(fila, "%+d Elo" % item.delta if item.competitiva and item.delta != null else "Casual", 69, Color("#ffe6a3"))
		var fecha := str(item.fecha)
		celda(fila, fecha.substr(8,2) + "/" + fecha.substr(5,2) + "/" + fecha.substr(2,2), 75, Color("#c2d1cb"))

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
	if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(d))

func golpear(dir: Vector3, fuerza: float, contacto: Vector3) -> void:
	partida.sala.sonido_taco.volume_db = lerpf(-14, 0, clampf(fuerza / partida.sala.cue_max_force, 0, 1))
	partida.sala.sonido_taco.play()
	if partida.permite_input_humano() and not partida.bola_en_mano:
		var sala = partida.sala
		var datos: Dictionary = sala.datos_golpe(dir, fuerza, sala.ball.global_position + contacto)
		partida._control_camara(false)
		sala.mostrar_tiro()
		replica.anticipar(sala, datos.impulso, latencia)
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

# Mantener el socket vivo al cambiar de escena hasta que salga el abandono.
static func despachar_salida(canal: WebSocketPeer, arbol: SceneTree) -> void:
	canal.send_text(JSON.stringify({"op":"abandonar"}))
	var fin := Time.get_ticks_msec() + 350
	while canal.get_ready_state() == WebSocketPeer.STATE_OPEN and Time.get_ticks_msec() < fin:
		canal.poll()
		if canal.get_available_packet_count() > 0:
			var dato = Estado.leer(canal.get_packet())
			if dato is Dictionary and dato.get("op") == "fin":
				break
		await arbol.process_frame
	canal.close(4001)

func cerrar() -> void:
	replica.cancelar_anticipo()
	if not pase.is_empty() and not vista_final and recuperando == 0 and ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		despachar_salida(ws, get_tree())
		ws = null
	pase = ""
	recuperando = 0
	rival_ausente = false
	saludo = {}
	sala_privada = {}
	solicitud = {}
	reintento = 0
	if ws != null:
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.close()
		ws = null
	conectado = false
	pendiente = false

func _exit_tree() -> void:
	cerrar()
	cerrar_busqueda_lan()
	cerrar_anfitrion()

var protocolo := 2
var siguiente := 0
var vista := 0
var remota: Camera3D
var palo: Node3D
var pose_rival := []
var ultima_pose := []

func espectador() -> bool:
	return partida.red == self and not vista_final and not partida.terminada and partida.asiento != partida.reglas.turno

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
	if protocolo < 3 or vista_final or partida.terminada:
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
