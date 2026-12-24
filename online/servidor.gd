extends SceneTree

# Entrada para servidores dedicados (Render, panel y pruebas).
func _initialize() -> void:
	root.add_child.call_deferred(load("res://online/servidor_nodo.gd").new())
