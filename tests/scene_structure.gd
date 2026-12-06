extends SceneTree
## Scene structure regression (rework S7/S8): every scene loads and
## instantiates headless, scripted roots carry their script, all %Name
## refs resolve at runtime, and the board lays out one hole.tscn per
## BoardDef rows*cols notch. Run:
##   godot --headless --path . --script res://tests/scene_structure.gd

const SCENES := [
	"res://scenes/board/board.tscn", "res://scenes/board/hole.tscn",
	"res://scenes/board/marble.tscn", "res://scenes/board/hud.tscn",
	"res://scenes/debug/debug_setup.tscn", "res://scenes/library/library.tscn",
	"res://scenes/menu/menu.tscn", "res://scenes/pause/pause_menu.tscn",
	"res://scenes/run/chest_choice.tscn", "res://scenes/run/result.tscn",
	"res://scenes/run/win.tscn", "res://scenes/shop/shop_ui.tscn",
]
const ROOT_SCRIPTED := {
	"res://scenes/board/board.tscn": "board.gd",
	"res://scenes/board/hud.tscn": "hud.gd",
	"res://scenes/debug/debug_setup.tscn": "debug_setup.gd",
	"res://scenes/library/library.tscn": "library_screen.gd",
	"res://scenes/menu/menu.tscn": "menu.gd",
	"res://scenes/pause/pause_menu.tscn": "pause_menu.gd",
	"res://scenes/run/result.tscn": "result_screen.gd",
	"res://scenes/run/win.tscn": "win_screen.gd",
	"res://scenes/shop/shop_ui.tscn": "shop_screen.gd",
}
const REFS := {
	"res://scenes/board/hud.tscn": [
		"label_shots", "label_score", "label_target", "label_money",
		"label_breakdown", "label_timer", "label_board_title",
		"label_board_effects", "cue_panel", "prize_box", "consumable_box",
		"label_msg", "power_bar", "end_overlay", "label_final", "hand_orb",
		"hand_name", "hand_desc", "bag_list", "bonus_box", "strip_panel",
		"progress_bar", "label_shots_sub",
	],
	"res://scenes/shop/shop_ui.tscn": [
		"label_money", "label_caps", "label_subtitle", "stock_box",
		"inventory_list", "strip", "label_msg", "pack_button",
		"reroll_button", "label_pack_price", "label_reroll_price",
		"continue_button", "info_button", "menu_button", "abandon_button",
	],
	"res://scenes/menu/menu.tscn": ["play_button", "debug_button", "library_button"],
	"res://scenes/run/chest_choice.tscn": ["title_label", "hint_label", "slot_row", "choice_box"],
	"res://scenes/board/board.tscn": [
		"PlaySurface", "NotchRoot", "Marbles", "Chests", "Bulbs", "WindAnchor",
		"LaunchMarker", "ShotGuide", "Skirt", "Camera", "WorldEnvironment",
		"CabinetLight", "BackWall", "SideWallLeft", "SideWallRight", "Floor",
		"SurfaceCollider", "SurfaceMesh", "WallLeft", "WallLeftCollider",
		"WallLeftMesh", "WallRight", "WallRightCollider", "WallRightMesh",
		"WallBack", "WallBackCollider", "WallBackMesh", "DeckArt", "SideArtLeft",
		"SideArtRight", "GuideStick",
	],
}

var failures := 0


func _initialize() -> void:
	_ensure_autoloads()
	for path in SCENES:
		var ps := load(path) as PackedScene
		if ps == null:
			_fail("load failed: " + path)
			continue
		var inst := ps.instantiate()
		if inst == null:
			_fail("instantiate failed: " + path)
			continue
		if ROOT_SCRIPTED.has(path):
			var script: GDScript = inst.get_script()
			if script == null or not script.resource_path.ends_with(ROOT_SCRIPTED[path]):
				_fail("root script missing: " + path)
		# Screen roots must fill the viewport: a Control left at 0x0 takes its
		# anchored children with it and the player sees only the clear color
		# (the grey shop screen reported after winning board 1, 2026-12-06).
		if inst is Control:
			var root_control := inst as Control
			if (
				not is_equal_approx(root_control.anchor_right, 1.0)
				or not is_equal_approx(root_control.anchor_bottom, 1.0)
			):
				_fail(
					"screen root must fill the viewport: %s anchors (%.1f, %.1f)"
					% [path, root_control.anchor_right, root_control.anchor_bottom]
				)
		for ref in REFS.get(path, []):
			if inst.get_node_or_null("%" + ref) == null:
				_fail("%%ref unresolved: %s -> %s" % [path, ref])
		inst.free()
	await process_frame
	var board := (load("res://scenes/board/board.tscn") as PackedScene).instantiate()
	root.add_child(board)
	await process_frame
	await process_frame
	var def = board.board_def
	if board.holes.size() != def.rows * def.cols:
		_fail(
			"hole count %d != rows*cols %d" % [board.holes.size(), def.rows * def.cols]
		)
	for h in board.holes:
		var disc: Node = h.get("disc")
		var unit: Node = disc.owner if disc != null else null
		if unit == null or unit.scene_file_path != "res://scenes/board/hole.tscn":
			_fail("hole unit is not hole.tscn: " + str(unit))
			break
	if failures == 0:
		print("SCENE STRUCTURE OK")
	quit(1 if failures > 0 else 0)


func _ensure_autoloads() -> void:
	var autoloads := {
		"EventBus": "res://autoload/event_bus.gd",
		"ContentDB": "res://autoload/content_db.gd",
		"Game": "res://autoload/game.gd",
		"Economy": "res://autoload/economy.gd",
		"SaveGame": "res://autoload/save_game.gd",
	}
	for name in autoloads:
		if not root.has_node(name):
			var node: Node = (load(autoloads[name]) as GDScript).new()
			node.name = name
			root.add_child(node)


func _fail(msg: String) -> void:
	printerr("SCENE STRUCTURE FAIL: " + msg)
	failures += 1
