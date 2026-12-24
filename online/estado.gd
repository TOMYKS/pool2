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
var reproduciendo := false
var sala_reproducida
var cuadro := {}
var llegada := 0
var ultimo_ms := 0
var jitter := 0.0
var objetivo := 0.095
var velocidades := {}
var adelantado := 0.0
var red_anterior := {}
var local := false

# Cada delta se refiere al último paquete, nunca al cuadro que se está dibujando.
func decodificar(d: Dictionary) -> Dictionary:
	if d.op == "mov":
		var completo := red_anterior.duplicate()
		completo.bolas = red_anterior.bolas.duplicate()
		completo.bolas.merge(d.bolas, true)
		completo.ms = d.ms
		completo.impactos = d.get("impactos", [])
		red_anterior = completo
	else:
		red_anterior = d
	return red_anterior

static func comprimir(d: Dictionary, previo: Dictionary) -> Dictionary:
	if not d.tiro or previo.is_empty() or not previo.tiro or d.bolas.size() != previo.bolas.size():
		return d
	for k in d:
		if k not in ["ms","impactos","bolas"] and d[k] != previo.get(k):
			return d
	var cambios := {}
	for n in d.bolas:
		if not previo.bolas.has(n):
			return d
		if d.bolas[n] != previo.bolas[n]:
			cambios[n] = d.bolas[n]
	return {"op":"mov","ms":d.ms,"bolas":cambios,"impactos":d.impactos}


# Separar el tiempo de red del tiempo de render: los eventos y la física
# se presentan juntos en una línea de tiempo ligeramente retrasada.
func actualizar(sala, d: Dictionary) -> void:
	if not reproduciendo and not d.tiro:
		_aplicar_estado(sala, d)
		return
	var ahora := Time.get_ticks_msec()
	var ms: int = d.get("ms", ultimo_ms + 33)
	if reproduciendo and ultimo_ms > 0 and d.tiro:
		var variacion := absf(float((ahora - llegada) - (ms - ultimo_ms)))
		jitter = lerpf(jitter, variacion, 0.1)
		objetivo = 0.04 if local else clampf(0.08 + jitter * 0.0015, 0.08, 0.15)
	llegada = ahora
	ultimo_ms = ms
	if not reproduciendo:
		reproduciendo = true
		sala_reproducida = sala
		reloj = ms - 33
		progreso = 1.0
		espera = 0.035 if local else objetivo
		velocidades.clear()
		adelantado = 0.0
		# Bloquear controles y comenzar la transición en cuanto el tiro llega.
		_aplicar_estado(sala, d, false)
	cola.append(d)
	# Evitar reproducir varios segundos atrasados después de minimizar.
	while cola.size() > 18:
		var antiguo: Dictionary = cola.pop_front()
		_aplicar_estado(sala, antiguo)
		reloj = antiguo.ms
		progreso = 1.0
		velocidades.clear()
		adelantado = 0.0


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

func _aplicar_estado(sala, d: Dictionary, mover := true) -> void:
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
	if mover:
		for n in d.bolas:
			if cuerpos.has(n):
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
	if not reproduciendo:
		return
	if espera > 0.0:
		espera -= delta
		if espera > 0.0:
			return
		delta = -espera
	var disponible := float(ultimo_ms - reloj) / 1000.0 + (1.0 - progreso) * duracion
	var ritmo := clampf(1.0 + (disponible - objetivo) * 0.5, 0.95, 1.06)
	if disponible > 0.32:
		ritmo = 1.25
	# Continuar brevemente con la última velocidad, sin inventar impactos.
	if progreso >= 1.0 and cola.is_empty():
		var paso := minf(delta, 0.05 - adelantado)
		if paso > 0.0:
			for n in velocidades:
				if cuerpos.has(n):
					cuerpos[n].global_position += velocidades[n] * paso
			adelantado += paso
		return
	var tiempo := delta * ritmo
	while tiempo > 0.0:
		if progreso >= 1.0:
			if cola.is_empty():
				return
			cuadro = cola.pop_front()
			var ms: int = cuadro.get("ms", reloj + 33)
			duracion = clampf((ms - reloj) / 1000.0, 0.008, 0.10)
			velocidades.clear()
			if adelantado > 0.0:
				duracion = maxf(0.012, duracion - adelantado)
				adelantado = 0.0
			reloj = ms
			progreso = 0.0
			destinos = cuadro.bolas
			origenes.clear()
			for n in destinos:
				if cuerpos.has(n) and cuerpos[n].global_transform != destinos[n]:
					origenes[n] = cuerpos[n].global_transform
					if cuadro.get("impactos", []).is_empty():
						velocidades[n] = ((destinos[n].origin - origenes[n].origin) / duracion).limit_length(3.0)
		var restante := (1.0 - progreso) * duracion
		var paso := minf(tiempo, restante)
		progreso = minf(1.0, progreso + paso / duracion)
		tiempo -= paso
		for n in origenes:
			if cuerpos.has(n):
				cuerpos[n].global_transform = origenes[n].interpolate_with(destinos[n], progreso)
		if progreso >= 0.99999:
			progreso = 1.0
			for golpe in cuadro.get("impactos", []):
				if cuerpos.has(golpe[0]):
					var sonido = cuerpos[golpe[0]].get_node_or_null("SonidoChoqueBlanca" if golpe[1] else "SonidoChoque")
					if sonido:
						sonido.volume_db = lerpf(-15, 3, clampf(golpe[2]/20.0, 0, 1))
						sonido.play()
			_aplicar_estado(sala_reproducida, cuadro, false)
			if not cuadro.tiro:
				reproduciendo = false
				for d in cola:
					_aplicar_estado(sala_reproducida, d)
				cola.clear()
				return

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
