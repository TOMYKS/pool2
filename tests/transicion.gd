extends SceneTree
func _initialize():
	probar.call_deferred()

func probar():
	var s = load("res://scenes/sala.tscn").instantiate()
	root.add_child(s)
	await process_frame
	s.partida.configuracion._iniciar_partida(false, ["A","B"], false)
	var pruebas := 0
	for lado in [-1, 1]:
		for z in [-1.0, -0.01, 0.0, 0.01, 1.0]:
			for x in [-1, 1]:
				s.ball.freeze = true
				s.ball.position.z = lado * 1.6
				s.camera.make_current()
				s.camera.global_position = s.ball.global_position + Vector3(x, 1, z)
				s.camera.look_at(s.ball.global_position)
				var inicio: Vector3 = s.camera.global_basis.z.slide(Vector3.UP).normalized()
				s.mostrar_tiro()
				assert(s.camara_en_transicion())
				assert(signf(s.camera_mesa.position.z) == (signf(z) if z != 0 else lado))
				var anterior := 0.0
				for frame in 55:
					await process_frame
					var cam := root.get_camera_3d()
					var angulo := inicio.angle_to(cam.global_basis.z.slide(Vector3.UP).normalized())
					assert(angulo <= PI/2 + 0.0001 and angulo >= anterior - 0.0001)
					assert(angulo - anterior < 0.1)
					anterior = angulo
				assert(s.camera_mesa.current)
				var lado_fijo: float = signf(s.camera_mesa.position.z)
				s.cambiar_camara(s.cenital, true)
				assert(signf(s.cenital.position.z) == -lado_fijo)
				s.cambiar_camara(s.camera_mesa, true)
				assert(signf(s.camera_mesa.position.z) == lado_fijo)
				pruebas += 1
	print("Transiciones verificadas: ", pruebas)
	quit()
