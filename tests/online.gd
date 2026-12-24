extends SceneTree

# Corre contra un servidor de pruebas dedicado en loopback.
const Sala := preload("res://scenes/sala.tscn")
var fallos := 0
var prefijo := "res://.godot/test_%s_" % Time.get_ticks_usec()

func _initialize():
	probar.call_deferred()

func equipo(nombre, modo):
	var ventana := SubViewport.new()
	ventana.own_world_3d = true
	root.add_child(ventana)
	var sala = Sala.instantiate()
	ventana.add_child(sala)
	await process_frame
	var ui = sala.partida.configuracion
	ui.guia_activa = true
	ui.abrir_online()
	var c = ui.online
	c.archivo = prefijo + nombre + ".cfg"
	c.perfil.clear()
	c.perfil.load(c.archivo)
	c.modo = modo
	c.principal = "ws://127.0.0.1:19080"
	c.seleccionado = c.principal
	c.perfil.set_value("datos", "nombre", nombre)
	c.menu()
	return c

func verificar(valor, mensaje):
	if not valor:
		push_error(mensaje)
		fallos += 1

func esperar(condicion: Callable, segundos := 5.0) -> bool:
	var limite := Time.get_ticks_msec() + int(segundos * 1000)
	while not condicion.call():
		if Time.get_ticks_msec() > limite:
			return false
		await process_frame
	return true

func probar():
	for tipo in ["normal", "privada", "competitiva"]:
		for modo in 3:
			var a = await equipo("Ana", modo)
			var b = await equipo("Juan", modo)
			if tipo == "privada":
				a.buscar("crear")
				if not await esperar(func(): return not a.sala_privada.is_empty()):
					push_error("No se creó sala")
					quit(1)
					return
				b.privada()
				b.codigo.text = a.sala_privada.codigo
				b.buscar("unir")
				if not await esperar(func(): return not a.comenzar.disabled and not b.sala_privada.is_empty()):
					push_error("Lobby sin invitado")
					quit(1)
					return
				a.minutos = 5
				a.ajustar_sala()
				verificar(await esperar(func(): return b.minutos == 5), "Sincronización del lobby")
				a.comenzar.pressed.emit()
			else:
				a.buscar(tipo)
				b.buscar(tipo)
			if not await esperar(func(): return a.partida.red != null and b.partida.red != null):
				push_error("Fallo de conexión %s / %s" % [a.ui.contenido.get_child(1).text, b.ui.contenido.get_child(1).text])
				quit(1)
				return
			var t = a if a.partida.asiento == 1 else b
			var otro = a if t == b else b
			verificar(otro.partida.sala.camera_mesa.current, "Vista fija mientras apunta el rival")
			verificar(t.partida.permite_input_humano() and not otro.partida.permite_input_humano(), "Turno")
			for c in [a,b]:
				verificar(c.partida.guia_permitida() == (tipo != "competitiva"), "Guía")
				verificar(c.partida.modo == modo and c.replica.cuerpos.size() == 16, "Modo y bolas")
			if tipo == "normal" and modo == 0:
				var visor = await equipo("Visor", 0)
				verificar(await esperar(func(): return "1/32" in visor.indicador.text and "Jugadores 2" in visor.indicador.text), "Estado de mesa y jugadores sin contar al visor")
				print(visor.indicador.text)
				visor.get_viewport().queue_free()
				# El menú del tercer cliente pausa el SceneTree compartido de la prueba.
				paused = false
				verificar(await esperar(func(): return otro.remota != null), "Cámara recibida")
				t.partida.sala.taco.show()
				t.partida.sala.is_hitting_mode = true
				verificar(await esperar(func(): return otro.palo.visible), "Taco remoto")
				t.partida.sala.cancelar_apuntado()
				verificar(await esperar(func(): return not otro.palo.visible), "Cancelar taco remoto")
				otro.partida.get_node("HUD/SeguirRival").pressed.emit()
				verificar(otro.remota.current, "F sigue al rival")
				otro.partida.sala.alternar_cenital()
				verificar(otro.partida.sala.cenital.current, "V cenital")
				otro.partida.sala.alternar_cenital()
				otro.enviar({"op":"luces","valor":false})
				verificar(await esperar(func(): return not t.partida.sala.get_node("Ambiente/Luces/LucesBar").visible), "Luces compartidas")
				otro.golpear(Vector3.LEFT, 10.0, Vector3.RIGHT * 0.14)
				verificar(await esperar(func(): return not otro.pendiente and not t.partida.reglas.en_tiro), "Rechazo de tiro ajeno")
				t.golpear(Vector3.LEFT, 0.5, Vector3.RIGHT * 0.14)
				verificar(await esperar(func(): return t.partida.reglas.en_tiro and otro.partida.reglas.en_tiro), "Golpe")
				verificar(otro.partida.sala.camera_mesa.current and not otro.partida.sala.camara_en_transicion(), "Vista fija durante el tiro rival")
				verificar(await esperar(func(): return t.partida.bola_en_mano and otro.partida.bola_en_mano), "Falta")
				var posicion = t.partida.sala.to_global(Vector3(1, t.partida.ALTURA_PANO + 0.15, 1))
				otro.colocar(posicion)
				verificar(await esperar(func(): return not t.partida.bola_en_mano and t.partida.sala.ball.global_position.distance_to(posicion) < 0.01), "Reposición")
			if modo == 2:
				var segundos := 300 if tipo == "privada" else 180
				verificar(await esperar(func(): return a.partida.tiempo[0] < segundos and b.partida.tiempo[1] == segundos), "Reloj")
			b.cerrar()
			verificar(await esperar(func(): return a.partida.terminada), "Abandono")
			verificar(a.partida.reglas.ganador == a.partida.asiento, "Ganador")
			verificar(a.balance.begins_with("1016") if tipo == "competitiva" else a.balance.is_empty(), "Elo")
			print(tipo, " ", modo, " ", a.balance, " fallos: ", fallos)
			for c in [a,b]:
				c.get_viewport().queue_free()
			await process_frame
	var cliente = await equipo("Ana", 1)
	cliente.buscar("ranking")
	verificar(await esperar(func(): return cliente.ui.contenido.get_child(0).text == "Ranking"), "Ranking")
	var entradas := []
	for elemento in cliente.ui.contenido.get_children():
		if elemento is Label:
			entradas.append(elemento.text)
	verificar("1016" in " ".join(entradas), "Ranking persistido")
	cliente.get_viewport().queue_free()
	await process_frame
	for nombre in ["Ana", "Juan"]:
		DirAccess.remove_absolute(prefijo + nombre + ".cfg")
	print("Online terminado. Fallos: ", fallos)
	quit(1 if fallos else 0)
