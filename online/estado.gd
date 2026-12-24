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
var pico := 0.0
var objetivo := 0.095
var velocidades := {}
var adelantado := 0.0
var sin_datos := 0.0
var red_anterior := {}
var local := false

# Anticipo visual de la blanca. El cuerpo, las reglas y los impactos
# siempre pertenecen al estado confirmado por el servidor.
var anticipo := 0.0
var eje := Vector3.ZERO
var centro := Vector3.ZERO
var origen_visual := Vector3.ZERO
var transcurrido := 0.0
var ventana := 0.0

func anticipar(sala, impulso: Vector3, ping_ms: int) -> void:
	if reproduciendo or local or not mallas.has(0) or sala.get_node("Powerups").poder_actual != -1:
		return
	impulso.y = 0
	var rapidez: float = impulso.length() / sala.ball.mass
	if rapidez < 0.45:
		return
	eje = impulso.normalized()
	centro = sala.ball.global_position
	ventana = clampf(ping_ms*0.001 + objetivo + 0.033, 0.12, 0.44)
	# En un saque potente la confirmación puede llegar después del
	# primer choque. En ese caso anticipar solo cámara y sonido.
	if rapidez * ventana > 1.5:
		return
	var distancia := minf(rapidez * ventana * 0.55, 0.45)
	# Dejar recorrido para absorber la diferencia antes del primer contacto.
	var consulta := PhysicsShapeQueryParameters3D.new()
	consulta.shape = sala.ball.get_node("CollisionShape3D").shape
	consulta.exclude = [sala.ball.get_rid(), sala.get_node("Mesa/Pano").get_rid()]
	consulta.transform = Transform3D(Basis.IDENTITY, centro)
	consulta.motion = eje * (distancia * 3.0 + 0.04)
	var espacio: PhysicsDirectSpaceState3D = sala.get_world_3d().direct_space_state
	if not espacio.intersect_shape(consulta, 1).is_empty():
		return
	var libre := espacio.cast_motion(consulta)
	if libre.is_empty() or libre[0] < 0.999:
		return
	anticipo = distancia
	origen_visual = mallas[0][0].position
	transcurrido = 0.0

func cancelar_anticipo() -> void:
	if anticipo > 0.0:
		if is_instance_valid(mallas[0][0]):
			mallas[0][0].position = origen_visual
		anticipo = 0.0

func _animar_blanca(delta: float) -> void:
	var bola: RigidBody3D = cuerpos[0]
	var avance := (bola.global_position - centro).dot(eje)
	if not bola.visible or avance < -0.001 or avance >= anticipo * 2.0:
		cancelar_anticipo()
		return
	transcurrido += delta
	var t := minf(1.0, transcurrido / ventana)
	var distancia := anticipo * t * (2.0-t) * (1.0 - clampf(avance / (2.0*anticipo), 0.0, 1.0))
	mallas[0][0].position = origen_visual + bola.global_basis.inverse() * (eje * distancia)

# Solo los movimientos entre estados completos usan este formato.
# Cabecera + 21 bytes por bola (id, posición float32, cuaternión snorm16)
# + 6 bytes por sonido. Se conservan exactos los estados de inicio y reposo.
const MARCA := 0x53ff
const PASO := 21

static func empaquetar(d: Dictionary) -> PackedByteArray:
	if d.op != "mov" or d.bolas.size() > 255 or d.impactos.size() > 255:
		return var_to_bytes(d)
	var b := PackedByteArray()
	b.resize(12 + PASO*d.bolas.size() + 6*d.impactos.size())
	b.encode_u16(0, MARCA)
	b.encode_u64(2, d.ms)
	b[10] = d.bolas.size()
	b[11] = d.impactos.size()
	var i := 12
	for n in d.bolas:
		var t: Transform3D = d.bolas[n]
		if n < 0 or n > 255 or not t.basis.get_scale().is_equal_approx(Vector3.ONE):
			return var_to_bytes(d)
		var q := t.basis.get_rotation_quaternion()
		b[i] = n
		b.encode_float(i+1, t.origin.x)
		b.encode_float(i+5, t.origin.y)
		b.encode_float(i+9, t.origin.z)
		b.encode_s16(i+13, roundi(q.x*32767))
		b.encode_s16(i+15, roundi(q.y*32767))
		b.encode_s16(i+17, roundi(q.z*32767))
		b.encode_s16(i+19, roundi(q.w*32767))
		i += PASO
	for golpe in d.impactos:
		if golpe[0] < 0 or golpe[0] > 255:
			return var_to_bytes(d)
		b[i] = golpe[0]
		b[i+1] = int(golpe[1])
		b.encode_float(i+2, golpe[2])
		i += 6
	return b

static func leer(b: PackedByteArray) -> Variant:
	if b.size() < 2:
		return null
	if b.decode_u16(0) != MARCA:
		return bytes_to_var(b)
	if b.size() < 12 or b.size() != 12 + PASO*b[10] + 6*b[11]:
		return null
	var d := {"op":"mov", "ms":b.decode_u64(2), "bolas":{}, "impactos":[]}
	var i := 12
	for j in b[10]:
		var pos := Vector3(b.decode_float(i+1), b.decode_float(i+5), b.decode_float(i+9))
		var q := Quaternion(b.decode_s16(i+13), b.decode_s16(i+15), b.decode_s16(i+17), b.decode_s16(i+19))
		if not pos.is_finite() or q.length_squared() < 1:
			return null
		d.bolas[b[i]] = Transform3D(Basis(q.normalized()), pos)
		i += PASO
	for j in b[11]:
		d.impactos.append([b[i], b[i+1] != 0, b.decode_float(i+2)])
		i += 6
	return d

# Cada delta se refiere al último paquete, nunca al cuadro que se está dibujando.
func decodificar(d: Dictionary) -> Dictionary:
	if d.op == "mov":
		var completo := red_anterior.duplicate()
		completo.bolas = red_anterior.bolas.duplicate()
		completo.bolas.merge(d.bolas, true)
		completo.continuo = true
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
func actualizar(sala, d: Dictionary, ahora: int = Time.get_ticks_msec()) -> void:
	if not reproduciendo and not d.tiro:
		_aplicar_estado(sala, d)
		return
	var ms: int = d.get("ms", ultimo_ms + 33)
	if reproduciendo and ultimo_ms > 0 and d.tiro:
		var variacion := absf(float((ahora - llegada) - (ms - ultimo_ms)))
		jitter = lerpf(jitter, variacion, 0.1)
		# Una ráfaga corta se diluye en el promedio. Mantener un margen
		# unos segundos y soltarlo de forma gradual al estabilizarse la red.
		pico = maxf(pico * 0.985, minf(variacion, 180.0))
		objetivo = 0.04 if local else clampf(0.08 + maxf(jitter*0.0015, (pico-25)*0.00065), 0.08, 0.18)
	llegada = ahora
	ultimo_ms = ms
	if not reproduciendo:
		reproduciendo = true
		sala_reproducida = sala
		reloj = ms - 33
		progreso = 1.0
		espera = 0.035 if local else minf(objetivo, 0.11)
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
	# El resultado puede tardar en guardarse. No iniciar otro turno.
	if d.get("terminada", false):
		p.red.fijar_vista_final()
		return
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

func _tramo_adelantado() -> bool:
	for n in cuadro.bolas:
		if not destinos.has(n) or not cuerpos.has(n):
			return false
		var avance: Vector3 = cuadro.bolas[n].origin - destinos[n].origin
		if avance.is_zero_approx():
			continue
		if not velocidades.has(n) or avance.dot(velocidades[n]) <= 0:
			return false
		var restante: Vector3 = cuadro.bolas[n].origin - cuerpos[n].global_position
		if restante.dot(avance) > 0.000001:
			return false
	return true

func interpolar(delta: float) -> void:
	_interpolar_mesa(delta)
	if anticipo > 0.0:
		_animar_blanca(delta)

func _interpolar_mesa(delta: float) -> void:
	if not reproduciendo:
		return
	if espera > 0.0:
		espera -= delta
		if espera > 0.0:
			return
		delta = -espera
	var disponible := float(ultimo_ms - reloj) / 1000.0 + (1.0 - progreso) * duracion
	var ritmo := clampf(1.0 + (disponible - objetivo) * 0.5, 0.95, 1.06)
	if not local and disponible < 0.055 and cola.is_empty():
		ritmo = 0.90
	if disponible > 0.32:
		ritmo = 1.25
	# Continuar brevemente con la última velocidad, sin inventar impactos.
	if progreso >= 1.0 and cola.is_empty():
		# Distribuir el mismo máximo de 50 ms de recorrido en una
		# desaceleración suave de 100 ms cuando se vacía la cola.
		sin_datos = minf(0.10, sin_datos + delta)
		var paso := sin_datos * (1.0 - 5.0*sin_datos) - adelantado
		if paso > 0.0:
			for n in velocidades:
				if cuerpos.has(n):
					cuerpos[n].global_position += velocidades[n] * paso
			adelantado += paso
		return
	sin_datos = 0.0
	var tiempo := delta * ritmo
	while tiempo > 0.0:
		if progreso >= 1.0:
			if cola.is_empty():
				return
			cuadro = cola.pop_front()
			var ms: int = cuadro.get("ms", reloj + 33)
			duracion = clampf((ms - reloj) / 1000.0, 0.008, 0.10)
			# Si ya se dibujó este tramo, no volver hacia atrás al llegar
			# varios paquetes juntos. Nunca saltar impactos ni cambios de reglas.
			if adelantado >= duracion and not cola.is_empty() and cuadro.get("continuo", false) and cuadro.impactos.is_empty() and _tramo_adelantado():
				adelantado -= duracion
				reloj = ms
				destinos = cuadro.bolas
				continue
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
				if golpe[1]:
					cancelar_anticipo()
				if cuerpos.has(golpe[0]):
					var sonido = cuerpos[golpe[0]].get_node_or_null("SonidoChoqueBlanca" if golpe[1] else "SonidoChoque")
					if sonido:
						sonido.volume_db = lerpf(-15, 3, clampf(golpe[2]/20.0, 0, 1))
						sonido.play()
			_aplicar_estado(sala_reproducida, cuadro, false)
			if not cuadro.tiro:
				cancelar_anticipo()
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
