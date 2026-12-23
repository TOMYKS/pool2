extends SceneTree
# Ejecutar desde el proyecto con godot --headless --fixed-fps 60 --script res://tests/mesa.gd
const Fisica = preload("res://scripts/fisica_bola.gd")
var blanca: RigidBody3D
var pruebas := 0
var errores := 0


func _initialize() -> void:
	probar.call_deferred()


func probar() -> void:
	var mesa := preload("res://scenes/mesa.tscn").instantiate()
	root.add_child(mesa)
	Fisica.preparar_mesa(mesa)
	blanca = preload("res://scenes/Ball0.tscn").instantiate()
	root.add_child(blanca)
	blanca.desaceleracion_rodadura = Fisica.PERFIL.friccion_rodadura * Fisica.gravedad()
	var bocas := [Vector3(0, 0, 2.67), Vector3(5.01, 0, 2.53), Vector3(-5.01, 0, 2.53)]
	for velocidad in [3.5, 10.0, 28.0, 48.0]:
		for signo in [-1, 1]:
			for boca in bocas:
				await lanzar(boca * signo, velocidad, true)
			await lanzar(Vector3.RIGHT * signo, velocidad, false)
			await lanzar(Vector3(1, 0, 2.46) * signo, velocidad, false)
	for velocidad in [8.0, 28.0, 48.0]:
		for angulo in 120:
			await lanzar(Vector3.RIGHT.rotated(Vector3.UP, angulo * TAU / 120.0), velocidad, null)
	print("Mesa: %d pruebas, %d fallos" % [pruebas, errores])
	quit(1 if errores else 0)


func lanzar(destino: Vector3, velocidad: float, embocar: Variant) -> void:
	pruebas += 1
	blanca.freeze = true
	blanca.position = Vector3(0, Fisica.ALTURA_PANO + 0.141, 0)
	blanca.linear_velocity = Vector3.ZERO
	blanca.angular_velocity = Vector3.ZERO
	await physics_frame
	await physics_frame
	blanca.freeze = false
	blanca.sleeping = false
	var direccion := destino.normalized()
	blanca.linear_velocity = direccion * velocidad
	for i in 500:
		await physics_frame
		var p := blanca.position.abs()
		var boca := (p.x > 4.5 and p.z > 2.05) or (p.x < 0.38 and p.z > 2.4)
		if p.y > 4.6 or p.x > 5.5 or p.z > 3.05:
			break
		if p.y < 4.3 and not boca:
			break
		if p.z < 2.04 and p.x + 0.14 > 4.91:
			break
		if p.x > 0.43 and p.x < 4.4 and p.z + 0.14 > 2.47:
			break
		if p.y < 3.55:
			if boca and embocar != false and (embocar == null or blanca.position.distance_to(Vector3(destino.x, blanca.position.y, destino.z)) < 0.45):
				return
			break
		if embocar != true and blanca.linear_velocity.dot(direccion) < -0.1:
			return
	errores += 1
	push_error("Dirección %s a %.1f, posición %s" % [direccion, velocidad, blanca.position])
