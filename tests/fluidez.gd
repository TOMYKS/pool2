extends SceneTree

# Tiro recto a 30 actualizaciones/s. La entrega en orden simula el bloqueo
# de mensajes posteriores cuando un paquete tarda 175 ms extra.

const Estado = preload("res://online/estado.gd")
const Sala = preload("res://scenes/sala.tscn")

func _initialize():
	probar.call_deferred()

func probar():
	var sala = Sala.instantiate()
	root.add_child(sala)
	await process_frame
	var ui = sala.partida.configuracion
	ui.abrir_online()
	var cliente = ui.online
	ui._iniciar_partida(false, ["Uno","Dos"], false)
	sala.partida.asiento = 1
	sala.partida.red = cliente
	var base = Estado.capturar(sala).duplicate(true)
	base.turno = 1
	base.tiro = false
	var e_prueba = Estado.new()
	e_prueba.preparar(sala)
	cliente.replica = e_prueba
	e_prueba.actualizar(sala,base)
	var visual_prueba = e_prueba.mallas[0][0]
	var centro = sala.ball.global_position
	var inicio_visual = visual_prueba.position
	e_prueba.anticipar(sala,Vector3.LEFT * 30,300)
	assert(e_prueba.anticipo == 0)
	e_prueba.anticipar(sala,Vector3.LEFT,100)
	e_prueba.interpolar(0.03)
	assert(sala.ball.global_position == centro and visual_prueba.position != inicio_visual)
	cliente.pendiente = true
	cliente.recibir({"op":"rechazo"})
	assert(not cliente.pendiente and visual_prueba.position == inicio_visual)
	var mov = {"op":"mov","bolas":base.bolas,"ms":5000000000,"impactos":[[2,true,11.5],[7,false,3.0]]}
	var paquete_mov = Estado.empaquetar(mov)
	assert(paquete_mov.size() < var_to_bytes(mov).size())
	var copia = Estado.leer(paquete_mov)
	assert(copia.ms == mov.ms and copia.impactos == mov.impactos)
	assert(Estado.leer(paquete_mov.slice(0, -1)) == null)
	for n in base.bolas:
		assert(copia.bolas[n].origin == base.bolas[n].origin)
		assert(copia.bolas[n].basis.get_rotation_quaternion().angle_to(base.bolas[n].basis.get_rotation_quaternion()) < 0.002)
	for condicion in [[120,50],[120,100],[120,200],[120,300],[30,150],[60,150],[144,150],[240,150]]:
		var fps:int = condicion[0]
		var ping:int = condicion[1]
		for rafagas in [false,true]:
			var e = Estado.new()
			cliente.replica = e
			e.preparar(sala)
			e.actualizar(sala,base)
			var visual = e.mallas[0][0]
			e.anticipar(sala, Vector3.LEFT, ping)
			var previo := {}
			var idx := 0
			var x := 0.0
			var inicio := -1
			var pausas := 0
			var retrocesos := 0
			var bytes := 0
			var fin := 0.0
			var max_paso := 0.0
			for frame in (fps*6):
				var t:float = frame*1000.0/fps
				while idx<=120 and ping+idx*1000.0/30 + (175 if rafagas and idx%21==10 else 0) <= t:
					var d = base.duplicate(true)
					d.tiro = idx<120
					d.ms = 1000+roundi(idx*1000.0/30)
					d.impactos = []
					d.bolas[0].origin.x -= idx/30.0
					d.bolas[0].basis = Basis(Vector3.BACK,idx*0.23)
					var paquete = Estado.comprimir(d,previo)
					var datos = Estado.empaquetar(paquete)
					bytes += datos.size()
					previo = d
					e.actualizar(sala,e.decodificar(Estado.leer(datos)),roundi(t))
					idx += 1
				e.interpolar(1.0/fps)
				var pos:float = base.bolas[0].origin.x - visual.global_position.x
				if inicio < 0 and pos>0.0001:
					inicio = roundi(t+1000.0/fps)
				if x>0.001 and x<3.99 and absf(x-pos)<0.00001:
					pausas += 1
				if x>pos+0.0001:
					retrocesos += 1
				max_paso = maxf(max_paso,pos-x)
				x = pos
				if not e.reproduciendo and idx > 120:
					fin = t
					break
			print(ping," ms ",fps," fps rafagas=",rafagas," inicio=",inicio," pausas=",pausas," retrocesos=",retrocesos," paso=",max_paso," bytes=",bytes)
			assert(absf(x-4.0)<0.001 and not e.reproduciendo)
			assert(inicio == roundi(1000.0/fps) and pausas == 0 and retrocesos == 0)
			assert(max_paso < 1.3/fps and fin > 0 and fin < ping+4350)
			assert(sala.ball.global_transform == previo.bolas[0])
	quit()

