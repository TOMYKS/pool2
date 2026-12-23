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
	c.nombre.text = nombre
	c.destino.text = "ws://127.0.0.1:19080"
	c.opciones()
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
				if not await esperar(func(): return a.ui.contenido.get_child(0).text.begins_with("Sala ")):
					push_error("No se creó sala")
					quit(1)
					return
				b.privada()
				b.codigo.text = a.ui.contenido.get_child(0).text.trim_prefix("Sala ")
				b.buscar("unir")
			else:
				a.buscar(tipo)
				b.buscar(tipo)
			if not await esperar(func(): return a.partida.red != null and b.partida.red != null):
				push_error("Fallo de conexión %s / %s" % [a.ui.contenido.get_child(1).text, b.ui.contenido.get_child(1).text])
				quit(1)
				return
			var t = a if a.partida.asiento == 1 else b
			var otro = a if t == b else b
			verificar(t.partida.permite_input_humano() and not otro.partida.permite_input_humano(), "Turno")
			for c in [a,b]:
				verificar(c.partida.guia_permitida() == (tipo != "competitiva"), "Guía")
				verificar(c.partida.modo == modo and c.replica.cuerpos.size() == 16, "Modo y bolas")
			if tipo == "normal" and modo == 0:
				otro.golpear(Vector3.LEFT, 10.0, Vector3.RIGHT * 0.14)
				verificar(await esperar(func(): return not otro.pendiente and not t.partida.reglas.en_tiro), "Rechazo de tiro ajeno")
				t.golpear(Vector3.LEFT, 0.5, Vector3.RIGHT * 0.14)
				verificar(await esperar(func(): return t.partida.reglas.en_tiro and otro.partida.reglas.en_tiro), "Golpe")
				verificar(await esperar(func(): return t.partida.bola_en_mano and otro.partida.bola_en_mano), "Falta")
				var posicion = t.partida.sala.to_global(Vector3(1, t.partida.ALTURA_PANO + 0.15, 1))
				otro.colocar(posicion)
				verificar(await esperar(func(): return not t.partida.bola_en_mano and t.partida.sala.ball.global_position.distance_to(posicion) < 0.01), "Reposición")
			if modo == 2:
				verificar(await esperar(func(): return a.partida.tiempo[0] < 180 and b.partida.tiempo[1] == 180), "Reloj")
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
	verificar("1016" in cliente.ui.contenido.get_child(1).text, "Ranking persistido")
	cliente.get_viewport().queue_free()
	await process_frame
	for nombre in ["Ana", "Juan"]:
		DirAccess.remove_absolute(prefijo + nombre + ".cfg")
	print("Online terminado. Fallos: ", fallos)
	quit(1 if fallos else 0)
