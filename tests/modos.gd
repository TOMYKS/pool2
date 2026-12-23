extends SceneTree

const Sala := preload("res://scenes/sala.tscn")
var fallos := 0

func _initialize():
	probar.call_deferred()

func verificar(valor, mensaje):
	if not valor:
		push_error(mensaje)
		fallos += 1

func probar():
	for modo in 3:
		var sala = Sala.instantiate()
		root.add_child(sala)
		await process_frame
		var p = sala.partida
		var ui = p.configuracion
		ui.nuevo()
		ui.configurar(modo)
		var boton = ui.contenido.get_child(-2)
		verificar(boton.text == "Jugar" and not boton.disabled, "Configuración")
		boton.pressed.emit()
		await process_frame
		verificar(not paused and not p.configurando and p.modo == modo, "Inicio")
		verificar(sala.get_node("Powerups").habilitado == (modo == 1), "Caos")
		if modo == 2:
			verificar(p.tiempo[0] < 180 and p.tiempo[1] == 180, "Primer reloj")
			sala.tiro_iniciado.emit()
			var tiempo: float = p.tiempo[0]
			await process_frame
			verificar(tiempo == p.tiempo[0], "Reloj durante tiro")
			p.finalizar_tiro()
			await process_frame
			verificar(p.bola_en_mano and p.tiempo[1] < 180, "Reloj en mano")
			ui.abrir_pausa()
			tiempo = p.tiempo[1]
			await process_frame
			verificar(tiempo == p.tiempo[1], "Pausa")
			ui.continuar()
			p.tiempo[1] = 0.001
			await process_frame
			await process_frame
			verificar(p.terminada and p.reglas.ganador == 1, "Fin por tiempo")
		sala.queue_free()
		await process_frame
	for i in 6:
		var sala = Sala.instantiate()
		root.add_child(sala)
		await process_frame
		var p = sala.partida
		var ui = p.configuracion
		ui.desafios()
		ui.iniciar_reto(i)
		await process_frame
		await physics_frame
		verificar(p.reglas.restantes.size() == p.reto.nivel.bolas.size() - 1, "Objetivos")
		verificar(get_nodes_in_group("bolas_color").size() == p.reglas.restantes.size(), "Bolas en juego")
		if i == 0:
			p.reto.archivo_marcas = "res://.godot/marcas_prueba.cfg"
			sala.aplicar_golpe(Vector3.FORWARD, 5.0, sala.ball.global_position + Vector3.BACK * 0.14)
			sala.tiro_iniciado.emit()
			sala.is_waiting_for_ball = true
			for paso in 600:
				await process_frame
				if p.terminada:
					break
			verificar(p.terminada and p.reglas.ganador == 1, "Embocada real del primer reto")
			var marcas := ConfigFile.new()
			verificar(marcas.load(p.reto.archivo_marcas) == OK and marcas.get_value("tiros", p.reto.nivel.nombre, 0) == 1, "Récord")
			DirAccess.remove_absolute(p.reto.archivo_marcas)
		else:
			sala.tiro_iniciado.emit()
			p.finalizar_tiro()
			await process_frame
			verificar(p.terminada and p.reglas.ganador == 2, "Falta en reto")
		sala.queue_free()
		await process_frame
	print("Modos locales y seis desafíos. Fallos: ", fallos)
	quit(1 if fallos else 0)
