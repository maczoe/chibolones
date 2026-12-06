extends SceneTree
func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	root.add_child(vp)
	await process_frame
	for path in ["res://scenes/run/result.tscn", "res://scenes/debug/debug_setup.tscn", "res://scenes/library/library.tscn", "res://scenes/pause/pause_menu.tscn", "res://scenes/run/chest_choice.tscn", "res://scenes/run/win.tscn", "res://scenes/shop/shop_ui.tscn"]:
		var inst = (load(path) as PackedScene).instantiate()
		vp.add_child(inst)
		await process_frame
		await process_frame
		if inst is Control:
			print(path.get_file(), " size: ", inst.size)
		inst.queue_free()
		await process_frame
	quit(0)
