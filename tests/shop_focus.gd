extends SceneTree
## Shop focus test (user request, 2026-11-08): the shop must open with the
## CONTINUAR button already focused, so the run is playable without a mouse
## (same fix the main menu and the pause menu got).
## Run: godot --headless --path . --script res://tests/shop_focus.gd

var failed := false


func _initialize() -> void:
	_ensure_autoloads()
	_run()


## In --script mode Godot does not register project autoloads (same as
## tests/pause.gd).
func _ensure_autoloads() -> void:
	var autoloads := [
		["EventBus", "res://autoload/event_bus.gd"],
		["ContentDB", "res://autoload/content_db.gd"],
		["Economy", "res://autoload/economy.gd"],
		["Game", "res://autoload/game.gd"],
	]
	for entry in autoloads:
		if not root.has_node(entry[0]):
			var node: Node = (load(entry[1]) as GDScript).new()
			node.name = entry[0]
			root.add_child(node)


func _run() -> void:
	await process_frame
	await _test_continue_focus()
	await _test_buttons_keyboard_reachable()
	await _test_buy_flow()
	await _test_effect_descriptions()
	await _test_inventory_section()
	print("SHOP_FOCUS FAIL" if failed else "SHOP_FOCUS OK")
	quit(1 if failed else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	failed = true
	push_error("SHOP_FOCUS FAIL: " + label)
	print("SHOP_FOCUS FAIL: " + label)


func _open_shop() -> Control:
	var shop: Control = (load("res://scenes/shop/shop_ui.tscn") as PackedScene).instantiate()
	root.add_child(shop)
	return shop


func _continue_button(shop: Control) -> Button:
	# The only enabled button named CONTINUAR on the shop.
	var found: Button = null
	for button in _find_buttons(shop):
		if button.text.begins_with("CONTINUAR") and not button.disabled:
			found = button
	return found


func _find_buttons(node: Node) -> Array[Button]:
	var out: Array[Button] = []
	if node is Button:
		out.append(node)
	for child in node.get_children():
		out.append_array(_find_buttons(child))
	return out


## W3: buy buttons charge through Game, mark bought, respect money and
## caps, and the reroll charges its price.
func _test_buy_flow() -> void:
	var game := root.get_node("Game")
	game.start_run()
	game.money = 50
	var shop := _open_shop()
	await process_frame
	await process_frame
	var buys := _find_buy_buttons(shop)
	_check(
		buys.size() >= 4, "the shop should offer buy buttons for the stock, got %d" % buys.size()
	)
	var inventory_before: int = game.inventory.size()
	var prizes_before: int = game.prizes.size()
	var money_before: int = game.money
	buys[0].pressed.emit()
	_check(
		game.inventory.size() + game.prizes.size() == inventory_before + prizes_before + 1,
		"a buy should add exactly one item to the run"
	)
	_check(game.money < money_before, "a buy should charge money")
	_check(buys[0].disabled, "a bought card's buy button should disable")
	# W3b (spec S4): focus must survive the purchase.
	await process_frame
	var owner_node := root.gui_get_focus_owner()
	_check(
		owner_node != null and owner_node is Button and not (owner_node as Button).disabled,
		"focus should return to an enabled control after buying, owner is %s" % owner_node
	)
	# Unaffordable: no money, every buy button disabled.
	game.money = 0
	var shop_broke := _open_shop()
	await process_frame
	await process_frame
	for button in _find_buy_buttons(shop_broke):
		_check(button.disabled, "a buy without money must be disabled")
	shop_broke.queue_free()
	# Reroll: an enabled row that charges the flat price (money restored:
	# the broke-shop leg spent it).
	game.money = 50
	var reroll: Button = null
	for button in _find_buttons(shop):
		if button.text == "REROLL":
			reroll = button
	_check(reroll != null, "the shop should have a reroll button")
	if reroll != null:
		_check(not reroll.disabled, "an affordable reroll should be enabled")
		var before: int = game.money
		reroll.pressed.emit()
		_check(game.money == before - 2, "the reroll should charge $2")
	# Over-cap: a full bag disables the marble buys.
	game.money = 50
	while game.inventory.size() < game.marble_cap():
		game.inventory.append(root.get_node("ContentDB").marble_def("common"))
	var shop_full := _open_shop()
	await process_frame
	await process_frame
	_check(
		_find_buy_buttons(shop_full).any(func(b: Button): return b.disabled),
		"a full bag should disable at least one buy"
	)
	shop_full.queue_free()
	shop.queue_free()
	await process_frame


## W3b (spec S3): every shop card shows what the item does.
func _test_effect_descriptions() -> void:
	var content := root.get_node("ContentDB")
	# Def level: every effect id has a readable description.
	for def in content.marbles() + content.prizes():
		var text: String = def.effect_description()
		_check(
			text != "", "%s (%s) should describe its effect, got ''" % [def.id, def.display_name]
		)
		_check(text != def.display_name, "%s description must not repeat the name" % def.id)
	# The cards carry the description text: with a random draw we ask for
	# any known effect line, which every drawn def produces.
	var possible: Array = []
	for def in content.marbles() + content.prizes():
		possible.append(def.effect_description())
	var shop_game := root.get_node("Game")
	shop_game.start_run()
	shop_game.money = 30
	var shop := _open_shop()
	await process_frame
	await process_frame
	var descriptions: String = ""
	for label in shop.find_children("*", "Label", true, false):
		descriptions += (label as Label).text + "\n"
	var shown := false
	for text in possible:
		if descriptions.contains(text):
			shown = true
	_check(shown, "the shop cards should show effect descriptions, screen has:\n%s" % descriptions)
	shop.queue_free()
	await process_frame


## W3b (spec S2): the shop lists the run's inventory with a VENDER action
## per item, and selling pays the rescue value through Game.
func _test_inventory_section() -> void:
	var game := root.get_node("Game")
	game.start_run()
	game.money = 0
	# The shelf starts empty (S19), so the run owns the prize it lists here.
	game.prizes.append(root.get_node("ContentDB").prize_def("carpa"))
	var shop := _open_shop()
	await process_frame
	await process_frame
	var sellers := _find_buttons(shop).filter(func(b: Button): return b.text == "VENDER")
	_check(
		sellers.size() >= 2,
		"the inventory should offer VENDER for marbles and prizes, got %d" % sellers.size()
	)
	if sellers.is_empty():
		shop.queue_free()
		await process_frame
		return
	var money_before: int = game.money
	sellers[0].pressed.emit()
	_check(game.money > money_before, "selling from the shop should pay the rescue value")
	shop.queue_free()
	await process_frame


## Buttons labeled COMPRAR, the buy action of a stock card.
func _find_buy_buttons(shop: Control) -> Array[Button]:
	var out: Array[Button] = []
	for button in _find_buttons(shop):
		if button.text == "COMPRAR":
			out.append(button)
	return out


func _test_continue_focus() -> void:
	var shop := _open_shop()
	await process_frame
	await process_frame
	var expected := _continue_button(shop)
	_check(expected != null, "the shop should build an enabled CONTINUAR button")
	var owner_node := root.gui_get_focus_owner()
	# W3d S3: the shop opens focused on the first enabled buy button (the
	# keyboard-first flow), no longer on CONTINUAR.
	_check(
		owner_node != null and owner_node is Button and not (owner_node as Button).disabled,
		"the shop should open with an enabled button focused, owner is %s" % owner_node
	)
	shop.queue_free()
	await process_frame


func _test_buttons_keyboard_reachable() -> void:
	var shop := _open_shop()
	await process_frame
	for button in _find_buttons(shop):
		if button.disabled:
			_check(
				button.focus_mode == Control.FOCUS_NONE,
				"a disabled shop row should not grab focus while cycling"
			)
		else:
			_check(
				button.focus_mode == Control.FOCUS_ALL,
				"an enabled shop button should be keyboard reachable"
			)
	shop.queue_free()
	await process_frame
