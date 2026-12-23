extends RefCounted

# Solamente el servidor integra la física. En las réplicas, los cuerpos
# congelados sirven para los rayos de apuntado y las consultas de colocación.
var cuerpos := {}
var destinos := {}
var origenes := {}
var progreso := 1.0
var anterior := []
var mallas := {}
var cola := []
var duracion := 0.033
var reloj := 0
var espera := 0.0

static func capturar(sala) -> Dictionary:
	var p = sala.partida
	var r = p.reglas
	var poder = sala.get_node("Powerups")
	var datos := {"op":"estado", "turno":r.turno, "saque":r.saque, "grupos":r.grupos,
		"tiro":r.en_tiro, "mano":p.bola_en_mano, "falta":p.ultima_falta, "tiempo":p.tiempo,
		"embocadas":r.embocadas_partida, "bolas":{}, "poder":poder.poder_actual,
		"duracion":poder.tiros_restantes, "activador":null, "negras":[], "falsas":[], "tapas":[]}
	for b in sala.get_node("Bolas").get_children():
		if b is RigidBody3D and b.visible and not b.is_queued_for_deletion():
			var n: int = b.get_meta("numero", 0)
			datos.bolas[n] = b.global_transform
			if b.get_meta("ocho_mortal", false):
				datos.negras.append(n)
			if b.get_meta("bola_fantasma", false):
				datos.falsas.append(n)
	if is_instance_valid(poder.activador):
		datos.activador = poder.activador.global_position
	if datos.poder == poder.TipoPoder.PARED:
		var pared = poder._controladores[datos.poder]
		datos.pared = [pared.pared.global_transform, pared.colision.shape.size]
	if datos.poder == poder.TipoPoder.TRONERAS:
		for tapa in poder._controladores[datos.poder]._tapas:
			if tapa.visible:
				datos.tapas.append(tapa.get_index())
	return datos

func preparar(sala) -> void:
	for b in sala.get_node("Bolas").get_children():
		if b is RigidBody3D:
			var n: int = b.get_meta("numero", 0)
			b.freeze = true
			b.set_physics_process(false)
			cuerpos[n] = b
			for hijo in b.get_children():
				if hijo is MeshInstance3D:
					mallas[n] = [hijo, hijo.mesh]
					break

func actualizar(sala, d: Dictionary) -> void:
	var p = sala.partida
	var r = p.reglas
	var inicio := anterior.is_empty()
	var cambio: bool = inicio or r.en_tiro != d.tiro or p.bola_en_mano != d.mano or r.turno != d.turno
	if not r.en_tiro and d.tiro:
		p.tutorial_completado[r.turno - 1] = true
		sala.cancelar_apuntado()
		if p.asiento != d.turno:
			sala.sonido_taco.volume_db = -4
			sala.sonido_taco.play()
		if p.asiento == d.turno:
			sala.mostrar_tiro()
	if d.embocadas.size() > r.embocadas_partida.size() or (sala.ball.visible and not d.bolas.has(0)):
		sala.sonido_pocket.play()
	r.turno = d.turno
	r.saque = d.saque
	r.en_tiro = d.tiro
	r.grupos = d.grupos
	r.embocadas_partida.assign(d.embocadas)
	p.bola_en_mano = d.mano
	p.ultima_falta = d.falta
	p.tiempo = d.tiempo
	var estado := [d.turno, d.tiro, d.mano, d.grupos, d.bolas.size(), d.poder, d.duracion, d.negras, d.falsas, d.tapas, d.activador]
	if estado != anterior:
		anterior = estado
		r.restantes.clear()
		for n in cuerpos.keys():
			if not d.bolas.has(n):
				if n == 0:
					p._ocultar_blanca()
				else:
					cuerpos[n].queue_free()
					cuerpos.erase(n)
					mallas.erase(n)
			elif n != 0:
				r.restantes.append(n)
			else:
				sala.ball.show()
				sala.ball.get_node("CollisionShape3D").disabled = false
		poderes(sala.get_node("Powerups"), d)
		p._actualizar_hud()
	elif p.modo == 2:
		p.get_node("HUD/Panel").actualizar_reloj()
	if d.tiro:
		if inicio or cambio:
			espera = 0.055
			reloj = 0
		cola.append(d)
		if cola.size() > 5:
			cola.pop_front()
	else:
		cola.clear()
		progreso = 1.0
		for n in d.bolas:
			cuerpos[n].global_transform = d.bolas[n]
	if cambio:
		p.guia.hide()
		p._control_camara(not d.tiro and not d.mano)
		if p.asiento != d.turno:
			sala.cancelar_apuntado()
			p.red.vista_espectador()
		elif not d.tiro:
			sala.cambiar_camara(sala.camera_mesa if d.mano else sala.camera, inicio)
		if not d.tiro and d.mano:
			p.sonido_falta.play()

func interpolar(delta: float) -> void:
	if espera > 0.0:
		espera -= delta
		return
	var tiempo := delta * (1.15 if cola.size() > 3 else 1.0)
	while tiempo > 0.0:
		if progreso >= 1.0:
			if cola.is_empty():
				return
			var d: Dictionary = cola.pop_front()
			var ms: int = d.get("ms", reloj + 33)
			duracion = clampf((ms - reloj) / 1000.0, 0.016, 0.065) if reloj else 0.033
			reloj = ms
			progreso = 0.0
			destinos = d.bolas
			origenes.clear()
			for n in destinos:
				if cuerpos.has(n):
					origenes[n] = cuerpos[n].global_transform
			for golpe in d.get("impactos", []):
				if cuerpos.has(golpe[0]):
					var audio = cuerpos[golpe[0]].get_node_or_null("SonidoChoqueBlanca" if golpe[1] else "SonidoChoque")
					if audio:
						audio.volume_db = lerpf(-15, 3, clampf(golpe[2]/20.0, 0, 1))
						audio.play()
		var restante := (1.0 - progreso) * duracion
		progreso = 1.0 if tiempo >= restante else progreso + tiempo / duracion
		tiempo -= restante
		for n in origenes:
			if cuerpos.has(n):
				cuerpos[n].global_transform = origenes[n].interpolate_with(destinos[n], progreso)

func poderes(s, d: Dictionary) -> void:
	if d.activador == null:
		s._quitar_activador()
	elif not is_instance_valid(s.activador):
		s.activador = s.ACTIVADOR.instantiate()
		s.activador.monitoring = false
		s.add_child(s.activador)
		s.activador.global_position = d.activador
	if d.poder != s.poder_actual:
		if s.poder_actual != -1:
			s._terminar_poder()
		s.poder_actual = d.poder
		if d.poder != -1:
			s.sonido_poder.play()
			if d.poder == s.TipoPoder.PARED:
				var pared = s._controladores[d.poder]
				pared.pared.global_transform = d.pared[0]
				pared.colision.shape.size = d.pared[1]
				pared.malla.mesh.size = d.pared[1]
				pared.colision.disabled = false
				pared.pared.show()
				pared.powerup_pared_activo = true
			elif d.poder not in [s.TipoPoder.OCHOS, s.TipoPoder.FANTASMAS, s.TipoPoder.TRONERAS]:
				s._guardar_originales()
				s._controladores[d.poder].call(s.PODERES[d.poder].activar)
	s.tiros_restantes = d.duracion
	for tapa in s._controladores[s.TipoPoder.TRONERAS]._tapas:
		tapa.visible = tapa.get_index() in d.tapas
		tapa.get_node("Colision").disabled = not tapa.visible
	for n in cuerpos:
		cuerpos[n].set_meta("bola_fantasma", n in d.falsas)
		if n != 0:
			mallas[n][0].mesh = preload("res://assets/Ball8.res") if n in d.negras else mallas[n][1]
