extends RefCounted

# Cada mesa del servidor tiene su propio mundo de física, aunque comparta árbol.
static func obtener(nodo: Node, grupo: StringName = &"bolas_color") -> Array[Node]:
	var vista := nodo.get_viewport()
	var nodos := nodo.get_tree().get_nodes_in_group(grupo)
	if vista is SubViewport:
		return nodos.filter(func(b): return b.get_viewport() == vista)
	return nodos
