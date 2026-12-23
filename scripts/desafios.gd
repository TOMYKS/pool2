extends RefCounted

const NIVELES := [
	{"nombre":"Al centro", "meta":"Embocá la 1 de un tiro.", "tiros":1, "bolas":{0:Vector2(0, 1.65), 1:Vector2(0, -1.35)}},
	{"nombre":"De punta a punta", "meta":"Embocá la 8 de un tiro largo.", "tiros":1, "bolas":{0:Vector2(3.8, 1.9), 8:Vector2(-2.65, -1.33)}},
	{"nombre":"A dos puntas", "meta":"Embocá las dos lisas en tres tiros.", "tiros":3, "bolas":{0:Vector2(1.8, 0), 2:Vector2(-3.95, -1.98), 4:Vector2(-3.95, 1.98)}},
	{"nombre":"A una banda", "meta":"La 3 debe rebotar en banda antes de entrar.", "tiros":2, "banda":true, "bolas":{0:Vector2(2.5, 0.7), 3:Vector2(-1, -0.6)}},
	{"nombre":"Cierre perfecto", "meta":"Meté la 5 y después la 8 en tiros separados.", "tiros":2, "bolas":{0:Vector2(2.7, 0), 5:Vector2(-3.35, -1.82), 8:Vector2(-3.87, 1.9)}},
	{"nombre":"Mesa limpia", "meta":"Meté las tres lisas y terminá con la 8.", "tiros":5, "bolas":{0:Vector2(2.6, 0), 1:Vector2(0, -1.85), 6:Vector2(-3.6, 1.7), 7:Vector2(3.8, -1.75), 8:Vector2(-3.5, -1.66)}}
]
var indice: int
var nivel: Dictionary
var usados := 0
var rebote_tres := false
var archivo_marcas := "user://desafios.cfg"

func _init(i: int):
	indice = i
	nivel = NIVELES[i]

func preparar(p) -> void:
	p.reglas.saque = false
	p.reglas.grupos = [1, 2]
	p.reglas.restantes.clear()
	p.nombres = ["Vos", "Objetivo"]
	for b in p.sala.get_node("Bolas").get_children():
		if not b is RigidBody3D:
			continue
		var n: int = b.get_meta("numero", 0)
		if not nivel.bolas.has(n):
			b.queue_free()
			continue
		if n != 0:
			p.reglas.restantes.append(n)
		var punto: Vector2 = nivel.bolas[n]
		b.global_position = p.sala.to_global(Vector3(punto.x, 4.328, punto.y))
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
	p.sala.pivote.global_position = p.sala.ball.global_position
	var objetivo: Vector2 = nivel.bolas[nivel.bolas.keys()[1]] - nivel.bolas[0]
	p.sala.pivote.rotation.y = atan2(-objetivo.x, -objetivo.y) + 0.16

func resolver(p) -> void:
	usados += 1
	var r = p.reglas
	var resultado: Dictionary = r.finalizar_tiro()
	r.turno = 1
	if resultado.get("bola_en_mano", false) or r.ganador == 2:
		p.terminar(2, resultado.mensaje)
	elif nivel.has("banda") and not r.embocadas.is_empty() and not rebote_tres:
		p.terminar(2, "La 3 entró sin tocar banda en ese tiro.")
	elif r.restantes.is_empty():
		var marcas := ConfigFile.new()
		marcas.load(archivo_marcas)
		var mejor: int = marcas.get_value("tiros", nivel.nombre, 99)
		if usados < mejor:
			marcas.set_value("tiros", nivel.nombre, usados)
			marcas.save(archivo_marcas)
		p.terminar(1, "%s  ·  %d de %d tiros" % [nivel.nombre, usados, nivel.tiros])
	elif usados >= nivel.tiros:
		p.terminar(2, "Te quedaste sin tiros.")
	else:
		p._camara_del_turno()
		p._actualizar_hud()
