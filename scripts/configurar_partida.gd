extends ColorRect

const Estilo = preload("res://scripts/estilo_menu.gd")
# El centro de los controles conserva el nivel de mezcla original.
const VOLUMEN_MUSICA_MAX := 2.0
const VOLUMEN_EFECTOS_MAX := 1.6

var contenido: VBoxContainer
var composicion: BoxContainer
var cartel: PanelContainer
var marca: VBoxContainer
var logo: TextureRect
var scroll: ScrollContainer
var _en_principal := false
var panel_poderes: PanelContainer
var partida: Node
var guia_activa := false
var metricas := false
var datos_red: Label
var proxima_medicion := 0
var brillo := 1.0
var volumen_musica := 1.0
var volumen_efectos := 0.8
var volumen_reacciones := 0.8
var camara_menu: Camera3D
var camara_anterior: Camera3D
var tiempo_menu := 0.0
var sensibilidad := 0.005
var filtro: ColorRect
var musica_menu: AudioStreamPlayer
var saliendo := false
var online
var modo := 0
var luz_online: Button
var minutos := 3

func _ready() -> void:
	get_tree().auto_accept_quit = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	partida = get_parent().get_parent()
	get_parent().layer = 10
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color.WHITE
	var fondo := ShaderMaterial.new()
	fondo.shader = preload("res://scripts/fondo_menu.gdshader")
	material = fondo
	var tema := Estilo.crear()
	theme = tema
	var margen := MarginContainer.new()
	margen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for lado in ["left", "right", "top", "bottom"]:
		margen.add_theme_constant_override("margin_" + lado, 24)
	add_child(margen)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margen.add_child(scroll)
	var centro := CenterContainer.new()
	centro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centro.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(centro)
	composicion = BoxContainer.new()
	composicion.alignment = BoxContainer.ALIGNMENT_CENTER
	composicion.add_theme_constant_override("separation", 48)
	centro.add_child(composicion)
	marca = VBoxContainer.new()
	marca.alignment = BoxContainer.ALIGNMENT_CENTER
	marca.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	marca.add_theme_constant_override("separation", 18)
	composicion.add_child(marca)
	var marco_logo := PanelContainer.new()
	var esquinas_logo := StyleBoxFlat.new()
	esquinas_logo.bg_color = Color.WHITE
	esquinas_logo.set_corner_radius_all(8)
	marco_logo.add_theme_stylebox_override("panel", esquinas_logo)
	marco_logo.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	marca.add_child(marco_logo)
	logo = TextureRect.new()
	logo.texture = preload("res://LogoNuevo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	marco_logo.add_child(logo)
	cartel = PanelContainer.new()
	cartel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cartel.add_theme_stylebox_override("panel", Estilo.cartel())
	composicion.add_child(cartel)
	var interior := VBoxContainer.new()
	interior.add_theme_constant_override("separation", 12)
	cartel.add_child(interior)
	contenido = VBoxContainer.new()
	contenido.add_theme_constant_override("separation", 10)
	interior.add_child(contenido)
	resized.connect(_ajustar_diseno)
	var capa := CanvasLayer.new()
	capa.layer = 90
	add_child(capa)
	filtro = ColorRect.new()
	filtro.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	filtro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	capa.add_child(filtro)
	var config := ConfigFile.new()
	if config.load("user://ajustes.cfg") == OK:
		metricas = config.get_value("ajustes", "metricas", false)
		guia_activa = config.get_value("ajustes", "guia", false)
		brillo = config.get_value("ajustes", "brillo", brillo)
		volumen_musica = config.get_value("ajustes", "musica", config.get_value("ajustes", "volumen", volumen_musica))
		volumen_efectos = config.get_value("ajustes", "efectos", config.get_value("ajustes", "volumen", 0.8))
		volumen_reacciones = config.get_value("ajustes", "reacciones", volumen_efectos)
		sensibilidad = config.get_value("ajustes", "sensibilidad", sensibilidad)
	_preparar_audio()
	visibility_changed.connect(func(): _cambiar_musica(visible))
	_aplicar()
	_preparar_fondo.call_deferred()
	var panel: Control = partida.get_node("HUD/Panel")
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	panel.offset_left = 0
	panel.offset_right = 0
	panel.offset_top = 0
	panel.offset_bottom = 0

	if get_tree().get_meta("abrir_nueva_partida", false):
		get_tree().remove_meta("abrir_nueva_partida")
		nuevo()
	else:
		principal()
	get_tree().paused = true
	if get_tree().has_meta("revancha_pool"):
		var revancha: Dictionary = get_tree().get_meta("revancha_pool")
		get_tree().remove_meta("revancha_pool")
		modo = revancha.modo
		minutos = revancha.minutos
		_iniciar_partida.call_deferred(revancha.cpu, revancha.nombres, revancha.poderes, revancha.perfil, revancha.permitidos)

	if get_tree().has_meta("reto"):
		var indice: int = get_tree().get_meta("reto")
		get_tree().remove_meta("reto")
		if indice < 0:
			desafios()
		else:
			iniciar_reto.call_deferred(indice)
	if get_tree().has_meta("volver_online"):
		get_tree().remove_meta("volver_online")
		abrir_online.call_deferred()


func limpiar(titulo: String, subtitulo := "", accion_titulo: Control = null) -> void:
	if is_instance_valid(panel_poderes):
		composicion.remove_child(panel_poderes)
		panel_poderes.queue_free()
		panel_poderes = null
	_en_principal = false
	_ajustar_diseno()
	contenido.add_theme_constant_override("separation", 10)
	scroll.scroll_vertical = 0
	for hijo in contenido.get_children():
		contenido.remove_child(hijo)
		hijo.queue_free()
	var etiqueta := Label.new()
	etiqueta.text = titulo
	etiqueta.visible = not titulo.is_empty()
	etiqueta.add_theme_color_override("font_color", Estilo.ROSA)
	etiqueta.add_theme_font_override("font", Estilo.FUENTE_TITULO)
	etiqueta.add_theme_color_override("font_shadow_color", Color(0.95, 0.2, 0.6, 0.35))
	etiqueta.add_theme_constant_override("shadow_outline_size", 5)
	etiqueta.add_theme_font_size_override("font_size", 44)
	etiqueta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if accion_titulo == null:
		contenido.add_child(etiqueta)
	else:
		var fila := HBoxContainer.new()
		etiqueta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fila.add_child(etiqueta)
		accion_titulo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		fila.add_child(accion_titulo)
		contenido.add_child(fila)
	if not subtitulo.is_empty():
		texto(subtitulo)

func texto(valor: String) -> void:
	var etiqueta := Label.new()
	etiqueta.text = valor
	etiqueta.add_theme_color_override("font_color", Estilo.SUAVE)
	etiqueta.add_theme_font_size_override("font_size", 16)
	etiqueta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contenido.add_child(etiqueta)

func boton(nombre: String, accion: Callable) -> void:
	var b := Button.new()
	b.text = nombre
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 50
	var icono := ""
	match nombre:
		"Ajustes": icono = "ajustes"
		"Cómo jugar": icono = "guia"
		"Volver al menú": icono = "salir"
		"Volver": icono = "volver"
		"Salir del juego": icono = "cerrar"
	if not icono.is_empty():
		b.icon = load("res://assets/menu/%s.svg" % icono)
		b.add_theme_constant_override("icon_max_width", 24)
	if nombre in ["Juego local", "Jugar", "Continuar", "Revancha"]:
		for estado in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(estado, Estilo.principal(estado))
			b.add_theme_color_override("font_" + estado + "_color", Color("#272518"))
			b.add_theme_color_override("icon_" + estado + "_color", Color("#272518"))
		b.add_theme_color_override("font_color", Color("#272518"))
		b.add_theme_color_override("font_focus_color", Color("#272518"))
		b.add_theme_color_override("icon_focus_color", Color("#272518"))
		b.custom_minimum_size.y = 56
	if nombre == "Salir del juego":
		b.add_theme_color_override("font_color", Estilo.SUAVE)
		b.add_theme_font_size_override("font_size", 23)
	b.pressed.connect(accion)
	contenido.add_child(b)
	if nombre in ["Juego local", "Jugar", "Continuar", "Volver", "Revancha"]:
		var enfocado := get_viewport().gui_get_focus_owner()
		if enfocado == null or not contenido.is_ancestor_of(enfocado):
			b.grab_focus()

func principal() -> void:
	show()
	limpiar("")
	_en_principal = true
	_ajustar_diseno()
	boton("Juego local", nuevo)
	if ProjectSettings.get_setting("pool/online_habilitado", false):
		boton("Online", abrir_online)
	boton("Desafíos", desafios)
	boton("Ajustes", ajustes)
	boton("Cómo jugar", informacion)
	boton("Salir del juego", confirmar_salida.bind(true, true))

func nuevo() -> void:
	limpiar("Juego local", "Jugá contra la CPU o con alguien en este equipo.")
	for i in 3:
		boton(partida.MODOS[i], configurar.bind(i))
		texto(["Bola 8 sin poderes.", "Bola 8 con poderes sorpresa a elección.", "Un reloj por jugador. Si llegás a cero, perdés."][i])
	boton("Volver", principal)


func abrir_online() -> void:
	if online == null:
		online = load("res://online/cliente.gd").new()
		add_child(online)
	online.menu()


func desafios() -> void:
	limpiar("Desafíos", "Resolvé cada mesa sin faltas. Tu mejor marca se guarda en este equipo.")
	var marcas := ConfigFile.new()
	marcas.load("user://desafios.cfg")
	for i in partida.Retos.NIVELES.size():
		var nivel: Dictionary = partida.Retos.NIVELES[i]
		var mejor: int = marcas.get_value("tiros", nivel.nombre, 0)
		var marca_reto := "   ·   Récord %d" % mejor if mejor > 0 else ""
		boton("%d. %s%s" % [i + 1, nivel.nombre, marca_reto], iniciar_reto.bind(i))
		contenido.get_child(-1).tooltip_text = nivel.meta
	boton("Volver", principal)


func iniciar_reto(indice: int) -> void:
	modo = 3
	partida.reto = partida.Retos.new(indice)
	_iniciar_partida(false, ["Vos", "Objetivo"], false)


func repetir_reto(indice: int) -> void:
	get_tree().set_meta("reto", indice)
	partida.reiniciar_partida()


func configurar(indice_modo: int) -> void:
	modo = indice_modo
	limpiar(partida.MODOS[modo])
	if modo == 2:
		var reloj := OptionButton.new()
		for m in [1, 3, 5, 10]:
			reloj.add_item("%d min por jugador" % m, m)
		reloj.select(reloj.get_item_index(minutos))
		reloj.item_selected.connect(func(i): minutos = reloj.get_item_id(i))
		contenido.add_child(reloj)
	contenido.add_theme_constant_override("separation", 6)
	var rival := OptionButton.new()
	rival.custom_minimum_size.y = 52
	rival.add_item("Dos jugadores locales")
	for persona in partida.cpu.RIVALES:
		rival.add_item("%s  ·  %s" % [persona.nombre, persona.estilo])
	rival.add_item("CPU aleatoria")
	rival.add_item("Sortear entre elegidos")
	contenido.add_child(rival)
	var jugadores := HBoxContainer.new()
	jugadores.add_theme_constant_override("separation", 12)
	contenido.add_child(jugadores)
	var nombre1 := LineEdit.new()
	nombre1.custom_minimum_size.y = 50
	nombre1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nombre1.placeholder_text = "Nombre del jugador 1"
	nombre1.max_length = 18
	nombre1.name = "NombreJugador1"
	jugadores.add_child(nombre1)
	var nombre2 := LineEdit.new()
	nombre2.custom_minimum_size.y = 50
	nombre2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nombre2.placeholder_text = "Nombre del jugador 2"
	nombre2.max_length = 18
	nombre2.name = "NombreJugador2"
	jugadores.add_child(nombre2)
	var descripcion := Label.new()
	descripcion.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	descripcion.add_theme_color_override("font_color", Estilo.ORO)
	descripcion.hide()
	contenido.add_child(descripcion)
	var perfiles: Array = partida.cpu.RIVALES
	var lista := _grilla()
	lista.hide()
	for persona in perfiles:
		_opcion(lista, persona.nombre + " · " + persona.estilo, persona.detalle)
	var poderes := modo == 1
	var editar := Button.new()
	editar.toggle_mode = true
	editar.text = "Elegir poderes"
	editar.add_theme_font_size_override("font_size", 20)
	contenido.add_child(editar)
	var opciones := _grilla()
	# A 720p las dos listas caben lado a lado sin desplazar el botón de inicio.
	if get_viewport_rect().size.x >= 1100:
		panel_poderes = PanelContainer.new()
		panel_poderes.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		panel_poderes.add_theme_stylebox_override("panel", Estilo.cartel())
		composicion.add_child(panel_poderes)
		var columna := VBoxContainer.new()
		panel_poderes.add_child(columna)
		var titulo := Label.new()
		titulo.text = "Poderes de esta partida"
		titulo.add_theme_color_override("font_color", Estilo.ORO)
		columna.add_child(titulo)
		opciones.reparent(columna)
		opciones.columns = 1
	opciones.hide()
	for poder in partida.sala.get_node("Powerups").PODERES.values():
		_opcion(opciones, poder.nombre, poder.nombre)
	var aviso := Label.new()
	aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	aviso.add_theme_font_size_override("font_size", 16)
	aviso.add_theme_color_override("font_color", Estilo.SUAVE)
	contenido.add_child(aviso)
	boton("Jugar", func():
		var nombres := [nombre1.text.strip_edges(), nombre2.text.strip_edges()]
		for i in range(nombres.size()):
			if nombres[i].is_empty():
				nombres[i] = "Jugador %d" % (i + 1)
		var perfil := maxi(0, rival.selected - 1)
		if perfil == perfiles.size():
			perfil = randi_range(0, perfiles.size() - 1)
		elif perfil > perfiles.size():
			perfil = _seleccion(lista).pick_random()
		_iniciar_partida(rival.selected != 0, nombres, poderes, perfil, _seleccion(opciones))
	)
	var jugar := contenido.get_child(-1) as Button
	var refrescar := func(_valor = null):
		var indice := rival.selected - 1
		nombre2.visible = indice < 0
		descripcion.visible = indice >= 0
		lista.visible = indice > perfiles.size()
		if lista.visible:
			descripcion.text = "Marcá los rivales que entran en el sorteo."
		elif indice == perfiles.size():
			descripcion.text = "Te toca uno de los seis rivales al azar."
		elif indice >= 0:
			descripcion.text = perfiles[indice].detalle
		editar.visible = poderes
		opciones.visible = editar.visible and editar.button_pressed
		if is_instance_valid(panel_poderes):
			panel_poderes.visible = opciones.visible
		var cantidad := _seleccion(opciones).size()
		editar.text = ("Ocultar poderes" if opciones.visible else "Elegir poderes") + "  ·  %d de 8" % cantidad
		var falta_cpu := lista.visible and _seleccion(lista).is_empty()
		var falta_poder := poderes and cantidad == 0
		jugar.disabled = falta_cpu or falta_poder
		aviso.text = "Los poderes aparecen tras un tiro de cada jugador con grupo asignado." if poderes else ("El reloj corre solo al apuntar o colocar la blanca." if modo == 2 else "Partida clásica sin poderes.")
		if falta_cpu:
			aviso.text = "Elegí al menos un rival."
		elif falta_poder:
			aviso.text = "Elegí al menos un poder para Caos."
	rival.item_selected.connect(refrescar)
	for control in [editar] + lista.get_children() + opciones.get_children():
		control.toggled.connect(refrescar)
	refrescar.call()
	boton("Volver", nuevo)


func _grilla() -> GridContainer:
	var grilla := GridContainer.new()
	grilla.columns = 2 if get_viewport_rect().size.x >= 640 else 1
	contenido.add_child(grilla)
	return grilla


func _opcion(grilla: GridContainer, nombre: String, detalle: String) -> void:
	var opcion := CheckBox.new()
	for estado in ["normal", "pressed", "hover", "hover_pressed"]:
		var estilo := Estilo.caja(Estilo.FONDO, Estilo.ROSA if "pressed" in estado else Estilo.SUAVE.darkened(0.45), 6, 5)
		opcion.add_theme_stylebox_override(estado, estilo)
	opcion.text = nombre
	opcion.button_pressed = true
	opcion.tooltip_text = detalle
	opcion.add_theme_font_size_override("font_size", 17)
	opcion.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opcion.custom_minimum_size.y = 32
	grilla.add_child(opcion)


func _seleccion(grilla: GridContainer) -> Array:
	var elegidos := []
	for boton_opcion in grilla.get_children():
		if boton_opcion.button_pressed:
			elegidos.append(boton_opcion.get_index())
	return elegidos


func _iniciar_partida(usar_cpu: bool, nombres: Array, con_poderes: bool, perfil := 0, permitidos: Array = []) -> void:
	partida.modo = modo
	partida.segundos = minutos * 60
	partida.cpu.perfil = perfil
	if not permitidos.is_empty():
		partida.sala.get_node("Powerups").permitidos = permitidos.duplicate()
	partida.sala.camera.make_current()
	partida.get_node("HUD/Panel").show()
	get_tree().paused = false
	partida.nombres = nombres
	partida.con_powerups = con_poderes
	partida.comenzar_partida(usar_cpu)
	var sistema = partida.sala.get_node_or_null("Powerups")
	if partida.red == null and sistema != null and sistema.habilitado != con_poderes:
		sistema.alternar_sistema()
	hide()

func mostrar_resultado() -> void:
	material = null
	color = Color.TRANSPARENT
	if partida.reto != null or partida.red != null:
		get_tree().paused = true
		show()
		partida.get_node("HUD/Panel").hide()
		if partida.reto != null:
			var i: int = partida.reto.indice
			var exito: bool = partida.reglas.ganador == 1
			limpiar("¡Desafío logrado!" if exito else "Intento fallido", partida._mensaje)
			if exito and i + 1 < partida.Retos.NIVELES.size():
				boton("Siguiente desafío", repetir_reto.bind(i + 1))
			boton("Reintentar", repetir_reto.bind(i))
			boton("Ver desafíos", repetir_reto.bind(-1))
		else:
			online.resultado()
		boton("Volver al menú", partida.reiniciar_partida)
		return
	limpiar("Ganó %s" % partida.nombre_jugador(partida.reglas.ganador))
	texto(partida._mensaje)
	boton("Revancha", func():
		get_tree().set_meta("revancha_pool", {
			"modo": modo, "minutos": minutos,
			"cpu": partida.jugador_2_cpu,
			"perfil": partida.cpu.perfil,
			"permitidos": partida.sala.get_node("Powerups").permitidos.duplicate(),
			"nombres": partida.nombres.duplicate(),
			"poderes": partida.con_powerups,
		})
		partida.reiniciar_partida()
	)
	boton("Nuevo juego", partida.nueva_partida)
	boton("Volver al menú", partida.reiniciar_partida)
	get_tree().paused = true
	show()

func abrir_pausa() -> void:
	if partida.configurando:
		return
	# El tween de la CPU se congela con el árbol; conservar su taco al reanudar.
	if not partida.cpu.animando_golpe:
		partida.sala.cancelar_apuntado()
	partida.sala.get_node("Camaras/Pivot").is_dragging_camera = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not get_tree().paused:
		camara_anterior = get_viewport().get_camera_3d()
	get_tree().paused = true
	partida.get_node("HUD/Panel").hide()
	show()
	var luces_bar: Node3D = partida.sala.get_node("Ambiente/Luces/LucesBar")
	var niebla_bar: Node3D = partida.sala.get_node("WorldEnvironment/NieblaBar")
	var interruptor := Button.new()
	luz_online = interruptor
	interruptor.icon = load("res://assets/menu/lamparita.svg")
	interruptor.add_theme_constant_override("icon_max_width", 24)
	interruptor.toggle_mode = true
	interruptor.button_pressed = luces_bar.visible
	interruptor.custom_minimum_size = Vector2(48, 44)
	interruptor.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interruptor.tooltip_text = "Luces del bar"
	interruptor.accessibility_name = "Luces del bar"
	interruptor.add_theme_color_override("icon_normal_color", Estilo.SUAVE)
	interruptor.add_theme_color_override("icon_pressed_color", Color("#ffe5a0"))
	interruptor.add_theme_color_override("icon_hover_pressed_color", Color("#ffe5a0"))
	interruptor.toggled.connect(func(encendidas: bool):
		luces_bar.visible = encendidas
		niebla_bar.visible = not encendidas
		if partida.red != null:
			partida.red.enviar({"op":"luces", "valor":encendidas})
	)
	limpiar("Pausa" if partida.red == null else "Partida en curso", "", interruptor)
	if partida.red != null:
		texto("La partida sigue en el servidor. Salir cuenta como derrota.")
	if not partida.ultima_falta.is_empty():
		texto("Última falta de " + partida.ultima_falta)
	boton("Continuar", continuar)
	if partida.reto != null:
		boton("Reintentar", repetir_reto.bind(partida.reto.indice))
		boton("Ver desafíos", repetir_reto.bind(-1))
	boton("Ajustes", ajustes)
	boton("Cómo jugar", informacion)
	boton("Volver al menú", confirmar_salida)
	boton("Salir del juego", confirmar_salida.bind(true))

func confirmar_salida(cerrar_juego: bool = false, desde_inicio: bool = false) -> void:
	var accion := "Salir del juego" if cerrar_juego else "Volver al menú"
	var aviso := "Se cerrará el juego." if desde_inicio else "Se perderá la partida actual."
	limpiar("¿%s?" % accion, aviso)
	boton(accion, func():
		if cerrar_juego:
			_salir()
			return
		get_tree().paused = false
		get_tree().reload_current_scene())
	boton("Volver", principal if desde_inicio else abrir_pausa)

func continuar() -> void:
	if partida.red != null:
		var sala = partida.sala
		if partida.reglas.turno != partida.asiento:
			partida.red.vista_espectador()
		else:
			sala.cambiar_camara(sala.camera if partida.permite_input_humano() and not partida.bola_en_mano else sala.camera_mesa, true)
	elif is_instance_valid(camara_anterior):
		camara_anterior.make_current()
	partida.get_node("HUD/Panel").show()
	hide()
	get_tree().paused = false

func volver() -> void:
	if partida.configurando:
		principal()
	else:
		abrir_pausa()

func ajustes() -> void:
	limpiar("Ajustes")
	var guia := CheckButton.new()
	guia.text = "Guía de trayectoria"
	guia.disabled = partida.competitivo
	guia.button_pressed = guia_activa and not partida.competitivo
	if partida.competitivo:
		guia.text = "Guía bloqueada en competitivo"
	guia.toggled.connect(func(valor: bool):
		guia_activa = valor
		_aplicar())
	contenido.add_child(guia)
	texto("Al retirar el taco, muestra el recorrido estimado de la blanca hasta el primer choque según la fuerza y el efecto.")
	var contador := CheckButton.new()
	contador.text = "Mostrar FPS y ping"
	contador.button_pressed = metricas
	contador.toggled.connect(func(valor: bool):
		metricas = valor
		_aplicar())
	contenido.add_child(contador)
	deslizador("Brillo", 0.5, 1.5, 0.05, brillo, func(v): brillo = v; _aplicar())
	deslizador("Música", 0.0, 1.0, 0.05, volumen_musica / VOLUMEN_MUSICA_MAX, func(v): volumen_musica = v * VOLUMEN_MUSICA_MAX; _aplicar())
	deslizador("Efectos de sonido", 0.0, 1.0, 0.05, volumen_efectos / VOLUMEN_EFECTOS_MAX, func(v): volumen_efectos = v * VOLUMEN_EFECTOS_MAX; _aplicar())
	deslizador("Reacciones", 0.0, 1.0, 0.05, volumen_reacciones / VOLUMEN_EFECTOS_MAX, func(v): volumen_reacciones = v * VOLUMEN_EFECTOS_MAX; _aplicar())
	boton("Volver", volver)

func deslizador(nombre: String, minimo: float, maximo: float, paso: float, valor: float, accion: Callable) -> void:
	var etiqueta := Label.new()
	etiqueta.text = _valor_ajuste(nombre, valor)
	etiqueta.add_theme_color_override("font_color", Estilo.ORO)
	etiqueta.add_theme_font_size_override("font_size", 16)
	contenido.add_child(etiqueta)
	var slider := HSlider.new()
	slider.min_value = minimo
	slider.max_value = maximo
	slider.step = paso
	slider.value = valor
	slider.custom_minimum_size.y = 36
	slider.value_changed.connect(func(v):
		etiqueta.text = _valor_ajuste(nombre, v)
		accion.call(v))
	contenido.add_child(slider)

func _valor_ajuste(nombre: String, valor: float) -> String:
	return "%s   ·   %d%%" % [nombre, roundi(valor * 100.0)]

func _ajustar_diseno() -> void:
	if not is_instance_valid(cartel):
		return
	var ancho := get_viewport_rect().size.x
	var alto := get_viewport_rect().size.y
	var horizontal := ancho >= 1000.0
	composicion.vertical = not horizontal
	composicion.add_theme_constant_override("separation", 48 if horizontal else 22)
	marca.visible = _en_principal
	var lado := clampf(alto * 0.63, 280.0, 480.0) if horizontal else 150.0
	logo.custom_minimum_size = Vector2(lado, lado)
	contenido.custom_minimum_size.x = minf(360.0 if _en_principal else 490.0, maxf(240.0, ancho - 120.0))

func _aplicar() -> void:
	AudioServer.set_bus_volume_linear(0, 1.0)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Musica"), volumen_musica)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Efectos"), volumen_efectos)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Reacciones"), volumen_reacciones)
	partida.sala.get_node("Camaras/Pivot").mouse_sensitivity = sensibilidad
	partida.sala.cue_mouse_travel = sensibilidad * 2.0
	# Corrección visual global: oscurecer o aclarar sin alterar las luces.
	filtro.color = Color(0, 0, 0, 1.0 - brillo) if brillo <= 1.0 else Color(1, 1, 1, (brillo - 1.0) * 0.5)
	var config := ConfigFile.new()
	config.set_value("ajustes", "metricas", metricas)
	config.set_value("ajustes", "guia", guia_activa)
	config.set_value("ajustes", "brillo", brillo)
	config.set_value("ajustes", "musica", volumen_musica)
	config.set_value("ajustes", "efectos", volumen_efectos)
	config.set_value("ajustes", "reacciones", volumen_reacciones)
	config.set_value("ajustes", "sensibilidad", sensibilidad)
	config.save("user://ajustes.cfg")

func informacion() -> void:
	limpiar("Cómo jugar")
	var guia := preload("res://scripts/guia_juego.gd").new()
	contenido.add_child(guia)
	boton("Volver", volver)
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE and not partida.configurando and not partida.terminada:
		if visible:
			continuar()
		else:
			abrir_pausa()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		_salir()


func _salir() -> void:
	if saliendo:
		return
	saliendo = true
	if partida.red != null:
		partida.red.cerrar()
	get_tree().paused = true
	for reproductor in get_tree().get_nodes_in_group("audio_pool"):
		reproductor.stop()
	# Dejar que se vacíen los buffers de mezcla antes de cerrar el motor.
	var limite := Time.get_ticks_msec() + 180
	while Time.get_ticks_msec() < limite:
		await get_tree().process_frame
	get_tree().quit()


func _preparar_audio() -> void:
	for nombre in ["Musica", "Efectos", "Reacciones"]:
		if AudioServer.get_bus_index(nombre) == -1:
			AudioServer.add_bus()
			var indice := AudioServer.bus_count - 1
			AudioServer.set_bus_name(indice, nombre)
			AudioServer.set_bus_send(indice, "Master")
	_enrutar_arbol(partida.sala)
	get_tree().node_added.connect(_enrutar_audio)
	var musica_3d: AudioStreamPlayer3D = partida.sala.get_node("Audio/MusicaFondo")
	musica_menu = AudioStreamPlayer.new()
	musica_menu.name = "MusicaMenu"
	musica_menu.stream = musica_3d.stream
	musica_menu.volume_db = musica_3d.volume_db - 15.0
	musica_menu.pitch_scale = musica_3d.pitch_scale
	musica_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(musica_menu)
	_cambiar_musica(true)

func _cambiar_musica(en_menu: bool) -> void:
	if saliendo or DisplayServer.get_name() == "headless":
		return
	if not is_instance_valid(musica_menu):
		return
	var musica_3d: AudioStreamPlayer3D = partida.sala.get_node("Audio/MusicaFondo")
	var origen: Node = musica_3d as Node if en_menu else musica_menu as Node
	var destino: Node = musica_menu as Node if en_menu else musica_3d as Node
	if destino.playing:
		return
	var posicion: float = origen.get_playback_position() if origen.playing else 0.0
	origen.stop()
	destino.play(posicion)

func _enrutar_arbol(nodo: Node) -> void:
	_enrutar_audio(nodo)
	for hijo in nodo.get_children():
		_enrutar_arbol(hijo)

func _enrutar_audio(nodo: Node) -> void:
	if nodo is AudioStreamPlayer or nodo is AudioStreamPlayer3D or nodo is AudioStreamPlayer2D:
		nodo.add_to_group("audio_pool")
		var es_musica := nodo.name in [&"MusicaFondo", &"MusicaMenu"]
		nodo.bus = "Musica" if es_musica else "Efectos"
		if nodo.name in [&"SonidoWin", &"SonidoFalta"]:
			nodo.bus = "Reacciones"
		if es_musica:
			nodo.process_mode = Node.PROCESS_MODE_ALWAYS

func _preparar_fondo() -> void:
	if not partida.configurando:
		return
	partida.get_node("HUD/Panel").hide()
	camara_menu = Camera3D.new()
	camara_menu.name = "CamaraMenu"
	camara_menu.fov = 52.0
	camara_menu.near = 0.05
	partida.sala.get_node("Camaras").add_child(camara_menu)
	_actualizar_fondo()
	camara_menu.make_current()

func actualizar_metricas() -> void:
	var red = partida.red
	var aviso := ""
	if red != null:
		if red.recuperando > 0:
			aviso = "Reconectando…"
		elif red.rival_ausente:
			aviso = "Tu rival está reconectando…"
	if visible or partida.terminada or (not metricas and aviso.is_empty()):
		if datos_red != null:
			datos_red.hide()
		return
	if datos_red == null:
		datos_red = Label.new()
		datos_red.mouse_filter = Control.MOUSE_FILTER_IGNORE
		datos_red.add_theme_font_size_override("font_size", 16)
		datos_red.add_theme_constant_override("outline_size", 5)
		datos_red.add_theme_color_override("font_outline_color", Color.BLACK)
		get_parent().add_child(datos_red)
		datos_red.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		datos_red.position += Vector2(16, -18)
	if aviso.is_empty():
		aviso = "%d FPS" % Engine.get_frames_per_second()
		if red != null and red.latencia >= 0:
			aviso += "  ·  %d ms" % red.latencia
	datos_red.text = aviso
	datos_red.show()

func _process(delta: float) -> void:
	if partida != null and not partida.configurando and Time.get_ticks_msec() >= proxima_medicion:
		proxima_medicion = Time.get_ticks_msec() + 250
		actualizar_metricas()
	if partida != null and partida.configurando and visible and get_tree().paused and is_instance_valid(camara_menu):
		tiempo_menu += delta
		_actualizar_fondo()

func _actualizar_fondo() -> void:
	# Travelling orbital lento: alterna vistas laterales y diagonales sin cortes.
	var angulo := tiempo_menu * 0.055 + 0.65
	var posicion := Vector3(cos(angulo) * 7.5, 7.0 + sin(tiempo_menu * 0.12) * 0.6, sin(angulo) * 6.2)
	camara_menu.global_position = partida.sala.to_global(posicion)
	camara_menu.look_at(partida.sala.to_global(Vector3(0, 4.2, 0)), Vector3.UP)
