extends RefCounted

# Consultar el volumen de la bola, incluyendo paredes y tapas. El paño
# sostiene la esfera y no debe contar como obstáculo horizontal.
static func consulta(sala, radio: float, objetivo: RigidBody3D = null, excluir_blanca := true) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	var esfera := SphereShape3D.new()
	esfera.radius = radio
	q.shape = esfera
	q.collision_mask = 3
	var excluir: Array[RID] = [sala.taco.get_rid(), sala.get_node("Mesa/Pano").get_rid()]
	if excluir_blanca:
		excluir.append(sala.ball.get_rid())
	if objetivo != null:
		excluir.append(objetivo.get_rid())
	for bola in preload("res://scripts/mesa_grupos.gd").obtener(sala):
		if bola.get_meta("bola_fantasma", false) or bola.is_queued_for_deletion():
			excluir.append(bola.get_rid())
	q.exclude = excluir
	return q


static func fraccion(espacio: PhysicsDirectSpaceState3D, q: PhysicsShapeQueryParameters3D, desde: Vector3, hasta: Vector3) -> float:
	q.transform = Transform3D(Basis.IDENTITY, desde)
	q.motion = hasta - desde
	return espacio.cast_motion(q)[0]
