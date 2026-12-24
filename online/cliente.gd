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
var filtro := -1
var reanudando := ""
var final_pendiente := {}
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
	if not guardada.get("token", "").is_empty():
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
		alias_jugador = "Invitado"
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
	var perfil_boton := enlace("Mi perfil  ▾", editar_perfil, fila)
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
	get_tree().remove_meta("sesion_pool")
	perfil.set_value("datos", "activa", "")
	perfil.save(archivo)
	autenticado = false
	if id.is_empty():
		editar_perfil()
		return
	var guardada: Dictionary = perfil.get_value("cuentas", id, {})
	var llave: String = guardada.get("token", "")
	if llave.is_empty():
		perfil.set_value("datos", "usuario", guardada.nombre)
		acceso()
		return
	reanudando = id
	servidor = principal
	conectar({"op":"reanudar", "token":llave})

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
	reanudando = ""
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
	enlace("Ingresar IP y código", lan_manual, ui.contenido)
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
	enlace("Ingresar IP y código", lan_manual, ui.contenido)
	enlace("Volver", red_local, ui.contenido)
	lan_udp = PacketPeerUDP.new()
	if lan_udp.bind(0, "0.0.0.0") != OK:
		lan_estado.text = "No se pudo buscar. Probá ingresar la IP."
		cerrar_busqueda_lan()
		return
	lan_udp.set_broadcast_enabled(true)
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
		lan_udp.set_dest_address("255.255.255.255", 9081)
		lan_udp.put_packet("SIMPLY_POOL_LAN_1".to_utf8_buffer())
		lan_envio = ahora + 800
	for i in mini(16, lan_udp.get_available_packet_count()):
		var d = JSON.parse_string(lan_udp.get_packet().get_string_from_utf8())
		var ip := lan_udp.get_packet_ip()
		if not d is Dictionary or d.get("juego") != "SIMPLY_POOL_LAN_1" or not d.get("codigo") is String or d.codigo.length() != 6 or not d.codigo.is_valid_hex_number() or not d.get("nombre") is String or d.get("puerto") != 9080:
			continue
		var id: String = ip + d.codigo
		if lan_vistos.has(id):
			continue
		lan_vistos[id] = true
		var b := Button.new()
		b.text = "Unirme a " + d.nombre.left(30)
		b.custom_minimum_size.y = 48
		b.pressed.connect(unir_lan.bind(ip, d.codigo))
		lan_lista.add_child(b)
		lan_estado.text = "Salas disponibles"

func cerrar_busqueda_lan() -> void:
	if lan_udp != null:
		lan_udp.close()
		lan_udp = null
	lan_vistos.clear()

func lan_manual() -> void:
	guardar_alias_lan()
	cerrar_busqueda_lan()
	ui.limpiar("Unirme por IP", "Usá la IP local y el código que aparecen en la sala de tu amigo.")
	destino = campo("IP local (ej. 192.168.1.10)", "", 45)
	codigo = campo("Código de 6 caracteres", "", 6)
	ui.boton("Unirme", func(): unir_lan(destino.text.strip_edges(), codigo.text.strip_edges().to_upper()))
	enlace("Volver", red_local, ui.contenido)

func unir_lan(ip: String, sala_codigo: String) -> void:
	if not ip.is_valid_ip_address() or ":" in ip or sala_codigo.length() != 6:
		return
	cerrar_busqueda_lan()
	seleccionado = "ws://" + ip + ":9080"
	servidor = seleccionado
	autenticado = false
	buscar("unir", sala_codigo)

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
	copiar_codigo(d.codigo)
	if d.host:
		if servidor == LOCAL:
			var ips := []
			for ip in IP.get_local_addresses():
				if "." in ip and not ip.begins_with("127.") and not ip.begins_with("169.254."):
					ips.append(ip)
			ui.texto("IP local: " + " / ".join(ips))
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
		opcion.filtro = filtro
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
	consultar_lan()
	if partida.red != null:
		replica.interpolar(delta)
		if not final_pendiente.is_empty() and not replica.reproduciendo:
			var fin := final_pendiente
			final_pendiente = {}
			aplicar_fin(fin)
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
			actualizar_vista(delta, ahora)
	if not final_pendiente.is_empty():
		return
	if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not conectado and servidor == principal and ahora < limite:
		reintento = ahora + 3000
	elif ws != null and (ws.get_ready_state() == WebSocketPeer.STATE_CLOSED or ahora > limite):
		fallo("Se perdió la conexión. Revisá la dirección y que el servidor esté encendido.")

func recibir(d: Dictionary) -> void:
	match d.op:
		"cuenta":
			var guardada := {"token":d.token, "nombre":d.nombre}
			get_tree().set_meta("sesion_pool", guardada)
			perfil.set_value("cuentas", d.nombre.to_lower(), guardada)
			perfil.set_value("datos", "activa", d.nombre.to_lower())
			reanudando = ""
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
			ui.limpiar("Sala privada", "%s  ·  Esperando a tu amigo en el mismo servidor." % partida.MODOS[modo])
			copiar_codigo(d.codigo)
			ui.boton("Cancelar", menu)
		"error":
			if d.texto.begins_with("Sesión vencida"):
				var id: String = reanudando if not reanudando.is_empty() else perfil.get_value("datos", "activa", "")
				var guardada: Dictionary = perfil.get_value("cuentas", id, {})
				if not guardada.is_empty():
					guardada.token = ""
					perfil.set_value("cuentas", id, guardada)
				perfil.set_value("datos", "activa", "")
				perfil.save(archivo)
				get_tree().remove_meta("sesion_pool")
				reanudando = ""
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
			final_pendiente = d
			if protocolo < 4 or not replica.reproduciendo:
				final_pendiente = {}
				aplicar_fin(d)

func aplicar_fin(d: Dictionary) -> void:
	replica.reproduciendo = false
	cerrar()
	if partida.competitivo:
		balance = "%d Elo  (%+d)" % [d.elo, d.delta]
		if not d.guardado:
			balance = "No se pudo confirmar el cambio de Elo."
	elif autenticado and not d.guardado:
		balance = "No se pudo guardar la partida en el historial."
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
	ui.limpiar("Historial", get_tree().get_meta("sesion_pool").nombre)
	var lista := OptionButton.new()
	lista.add_item("Todos los modos")
	for i in 3:
		lista.add_item(partida.MODOS[i])
	lista.select(filtro + 1)
	lista.item_selected.connect(func(i):
		filtro = i - 1
		mostrar_historial())
	ui.contenido.add_child(lista)
	var porcentaje := roundi(100.0 * d.victorias / maxi(1, int(d.partidas)))
	ui.texto("%d victorias  ·  %d derrotas  ·  %d%% de victorias" % [d.victorias, d.derrotas, porcentaje])
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 230
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ui.contenido.add_child(scroll)
	var filas := VBoxContainer.new()
	filas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(filas)
	for item in d.lista:
		var fila := Label.new()
		var cambio := "  ·  %+d Elo" % item.delta if item.competitiva and item.delta != null else ""
		fila.text = "%s · %s
%s · %s%s  ·  %s" % ["Victoria" if item.victoria else "Derrota", item.rival, partida.MODOS[int(item.modo)], "Competitiva" if item.competitiva else "Casual", cambio, str(item.fecha).left(10)]
		fila.add_theme_font_size_override("font_size", 17)
		fila.add_theme_color_override("font_color", Color("#66efcb") if item.victoria else Color("#ff9eaf"))
		fila.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		filas.add_child(fila)
	if d.lista.is_empty():
		ui.texto("Todavía no hay partidas registradas en este modo.")
	enlace("Volver", menu, ui.contenido)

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
