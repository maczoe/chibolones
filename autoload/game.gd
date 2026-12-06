extends Node
## Run state machine (autoload "Game"). M1: menu -> 20 boards in 5 blocks of
## 4 (boss every 4th) -> shop placeholder -> run summary -> endless opt-in.
## Money math lives in the Economy autoload; the board scene renders one
## board and reports win/loss here.

enum Phase { MENU, BOARD, SHOP, RESULT, GAME_OVER, WIN }

## The run is four blocks of five boards, closing with a boss board at the
## end of every block (rework S11: 4 bloques de 5, jefe al cerrar cada
## bloque). Block 5 exists only as endless content for boards 21+; the 20-
## board run lives inside blocks 1-4.
const BLOCKS := 5
const RUN_BLOCKS := 4
const BOARDS_PER_BLOCK := 5
const BOARDS_PER_RUN := RUN_BLOCKS * BOARDS_PER_BLOCK
## W4/T3 — the vertical slice: a demo run is FIVE boards. Cohete always opens,
## El Diablo (the block-1 boss) always closes, and the three in between are
## drawn from the slice pool. The 25 legacy boards leave the run roster and
## stay reachable from the debug picker only.
const SLICE_BOARDS := 5
## Theme names of the slice pool (Cohete opens, El Diablo closes, the rest are
## the draws). Resolved to def indices by name, so renaming a file never
## reorders the pool.
const SLICE_POOL := [
	"Cohete",
	"Guacamole",
	"El Fantasma",
	"El Espejo",
	"El Yoyo",
	"La Rana",
	"Orion",
	"Basquetbol de Feria",
	"El Diablo",
]
const SLICE_OPENER := "Cohete"
const SLICE_CLOSER := "El Diablo"
## Rising minimum per position inside a block (rework S2, Balatro-style
## sawtooth): normal boards climb, the boss closes high, and the next
## block's first board drops back under the boss.
const OBJECTIVE_STEPS := [60, 80, 110, 150]
const BOSS_OBJECTIVE_MULT := 2.0
## Difficulty factor per block, block 5 = endless (docs/gdd/content-plan.md
## §3, rescaled to the 4-block run).
const BLOCK_OBJECTIVE_FACTORS := [1.0, 1.5, 2.2, 3.0, 4.5]
const START_MONEY := 5
## W3 bag caps: marble slots per run (Carpa adds), prize shelf slots.
const MARBLE_CAP := 10
const PRIZE_CAP := 2
## D8/S10: consumable prizes the player carries and spends from the board.
## They never take a prize shelf slot; the shelf holds permanents only.
const CONSUMABLE_CAP := 3
## Endless mode pays one extra dollar per board won on top of the block-5
## rate (content-plan §2).
const ENDLESS_BONUS := 1

## Marbles a normal run owns from the start (S10, economy v1 in
## content-plan §2): five commons, no specials. Debug mode will pass its own
## picked loadout (S8).
const STARTING_MARBLES := ["common", "common", "common", "common", "common"]

signal phase_changed(phase: Phase)
signal money_changed(money: int)
signal run_started
signal board_won_sig(marbles_left: int, bonus: int)
signal board_lost_sig
signal run_won_sig
signal run_lost_sig
## S6: ids the profile unlocked this session (a milestone board or a run won),
## so a screen can announce them without reading the save file.
signal unlocked_sig(ids: Array)

var phase: Phase = Phase.BOARD
## Content board the scene renders when there is no run (headless tests):
## the first BoardDef. Inside a run the board renders its own def, so this
## stays 0.
var board_index := 0
var money := 0
## Marbles the player owns for the whole run (S4/S5): what the shop buys,
## what a board start restores into the ammo, and what only a broken marble
## leaves for good.
var inventory: Array[MarbleDef] = []
## The current board's ammo (S5/S9): one copy of the inventory taken when
## the board starts, and the throws the board has. A thrown marble leaves
## it when the throw resolves (S4); a refunded one stays (S7).
var ammo: Array[MarbleDef] = []
## Prizes owned this run: permanent effects (M2 hook contract).
var prizes: Array[PrizeDef] = []
## D8/S10: consumables carried this run, spent one at a time from the board
## with a key. Not in `prizes`, so the permanent hook contract never reads
## them and no shelf slot is taken.
var consumables: Array[PrizeDef] = []
## D8 cosmetics collected this run: no effect, collection only (S8). The
## library that persists them is D11/W4; here they are just recorded.
var cosmetics: Array[PrizeDef] = []
## S6: the single chest discovery of this run is already spent, so one chest
## per run may reveal a locked prize at most.
var discovery_used := false

## True between start_run() and the end of that run (loss or back to menu).
## A board opened without a run (headless tests) keeps its POC behavior.
var run_active := false
## 1..20 in a run, 21+ in endless: the board the run is on.
var current_board_in_run := 0
## 1..BLOCKS, and stays BLOCKS in endless.
var block := 1


## Marble slots this run: the base cap plus every owned bag_slots prize
## (Carpa en Miniatura adds one each).
func marble_cap() -> int:
	var cap := MARBLE_CAP
	for prize in prizes:
		if prize != null and prize.effect == &"bag_slots":
			cap += int(prize.params.get("slots", 1))
	return cap


## Prize shelf slots this run (fixed in W3, no prize expands it).
func prize_cap() -> int:
	return PRIZE_CAP


## Move money through the one signal every HUD reads (instant consumables,
## chest rewards).
func add_money(amount: int) -> void:
	if amount == 0:
		return
	money += amount
	money_changed.emit(money)


## D8: can this def find a home right now? Permanents need a free shelf slot,
## consumables a free consumable slot, cosmetics always fit.
func can_add_prize(def: PrizeDef) -> bool:
	if def == null:
		return false
	match def.prize_class:
		PrizeDef.PrizeClass.CONSUMABLE:
			return consumables.size() < CONSUMABLE_CAP
		PrizeDef.PrizeClass.COSMETIC:
			return true
		_:
			return prizes.size() < prize_cap()


## D8: route one owned prize to the shelf its class belongs to. The one entry
## point for every acquisition source (shop, chests). Returns false and
## touches nothing when the class has no room.
func add_prize(def: PrizeDef) -> bool:
	if not can_add_prize(def):
		return false
	match def.prize_class:
		PrizeDef.PrizeClass.CONSUMABLE:
			consumables.append(def)
		PrizeDef.PrizeClass.COSMETIC:
			cosmetics.append(def)
		_:
			prizes.append(def)
	_collect("prizes", def.id)
	return true


## S11 (D10): drop one owned prize from the shelf its class declares, paying
## NOTHING. Selling pays rescue value and that stays the shop's rule; a chest
## discard must never become a money trick. Returns false and touches nothing
## when the run does not own the def.
func discard_prize(def: PrizeDef) -> bool:
	if def == null:
		return false
	match def.prize_class:
		PrizeDef.PrizeClass.CONSUMABLE:
			if not consumables.has(def):
				return false
			consumables.erase(def)
		PrizeDef.PrizeClass.COSMETIC:
			if not cosmetics.has(def):
				return false
			cosmetics.erase(def)
		_:
			if not prizes.has(def):
				return false
			prizes.erase(def)
	return true


## S10: spend one consumable by shelf index. The board applies the effect
## first and only then calls this, so a rejected use keeps the prize.
func take_consumable(index: int) -> PrizeDef:
	if index < 0 or index >= consumables.size():
		return null
	var taken: PrizeDef = consumables[index]
	consumables.remove_at(index)
	return taken


var boards_cleared := 0
## Endless opt-in from the run-won screen (GDD D6).
var endless_mode := false
## Result-screen flag: true when the run reached board 20, false when lost.
var run_won := false
## Extra throws bought this run (the M3 shop pack; placeholder in M1).
var extra_throws := 0
## Debug match (S1, S8): one picked board played with a custom loadout, no
## economy, the block factor left at x1. True only between start_debug_run()
## and the end of that board, which returns to the menu.
var debug_mode := false
## El Diablo (W4): the boss silences ONE random permanent prize for the
## current board. The def stays on the shelf (the HUD shows it crossed out)
## but its effects do not apply: scoring and every board rule read
## active_prizes() instead of prizes. begin_board clears it.
var silenced_prize_id: String = ""
## W4 debug end menu: a finished debug board stays on screen with its score
## and opens the REPETIR / MODO DEBUG choice instead of leaving; true only
## between a debug board end and the player's pick.
var debug_end_active := false
## BoardDef index the debug match renders (0..ContentDB.board_count() - 1).
var debug_board_index := 0
## Debug setup screen: a finished debug match comes back here (user request,
## 2026-11-08), not to the title.
const DEBUG_SETUP_SCENE := "res://scenes/debug/debug_setup.tscn"


func _ready() -> void:
	# W3 on_event contract: the refund's money effect is run-level (money is
	# owned here), so the dispatcher listens on the bus instead of every
	# emitter wiring it by hand.
	EventBus.refund.connect(_on_refund_event)


## M3 hook contract dispatcher (architecture.md): one gameplay event to
## every interested run prize and, through ctx.board, the board's
## bonificadores. Effects edit ctx; the caller applies it.
func dispatch_event(event: StringName, ctx: Dictionary = {}) -> void:
	for prize in prizes:
		if prize != null and prize.interested_in().has(event):
			prize.on_event(event, ctx)
	var board_ref: Node = ctx.get("board")
	if board_ref != null and board_ref.has_method("active_modifiers"):
		for modifier in board_ref.active_modifiers():
			if modifier != null and modifier.interested_in().has(event):
				modifier.on_event(event, ctx)


## Refund moment: prizes fill money_delta (Billete de la Suerte), Game
## applies it once, through the same money_changed signal as every other
## money move.
func _on_refund_event() -> void:
	var ctx := {"money_delta": 0}
	dispatch_event(&"refund", ctx)
	var delta := int(ctx["money_delta"])
	if delta != 0:
		money += delta
		money_changed.emit(money)


## W3 shop purchases. Every buy validates money and cap, charges the
## block-scaled price and signals money_changed. Returns false and touches
## nothing when blocked.


## Buy one marble def into the run bag.
func buy_marble(def: MarbleDef) -> bool:
	if def == null or inventory.size() >= marble_cap():
		return false
	var price := Economy.marble_price(def.price, block)
	if money < price:
		return false
	money -= price
	inventory.append(def)
	_collect("marbles", def.id)
	money_changed.emit(money)
	return true


## Buy one prize def: the class decides where it lands (D8). A permanent
## needs a free shelf slot, a consumable a free consumable slot. Returns
## false and touches nothing when blocked or short of money.
func buy_prize(def: PrizeDef) -> bool:
	if not can_add_prize(def):
		return false
	var price := Economy.marble_price(def.price, block)
	if money < price:
		return false
	money -= price
	add_prize(def)
	money_changed.emit(money)
	return true


## Extra-throw pack: one more common marble for the rest of the run,
## subject to the same marble cap. The pack has its own price formula
## (EXTRA_PACK_BASE + block), not the common's list price.
func buy_extra_pack() -> bool:
	if inventory.size() >= marble_cap():
		return false
	var price := Economy.extra_marble_pack_price(block)
	if money < price:
		return false
	money -= price
	inventory.append(ContentDB.marble_def("common"))
	_collect("marbles", "common")
	money_changed.emit(money)
	return true


## Shop reroll (S5): one fresh stock for the flat price. The shop screen
## re-requests the stock when this returns true.
func reroll_shop() -> bool:
	var price := Economy.reroll_price()
	if money < price:
		return false
	money -= price
	money_changed.emit(money)
	return true


## A boleto-style replay returns a marble to the board ammo (it was already
## consumed by spend_ammo); the inventory is untouched.
func restore_ammo(def: MarbleDef) -> void:
	if def != null:
		ammo.append(def)


## W3b shop sales. Rescue value = half the current list price (Economy),
## paid through money_changed. The last marble in the bag cannot be sold
## (a run without ammo is unplayable); prizes sell freely.


## Sell one copy of a marble def from the run bag.
func sell_marble(def: MarbleDef) -> bool:
	if def == null or inventory.size() <= 1:
		return false
	if not _take_marble(inventory, def):
		return false
	var rescue := Economy.rescue_price(def.price, block)
	money += rescue
	money_changed.emit(money)
	return true


## Sell one owned prize from the run shelf.
func sell_prize(def: PrizeDef) -> bool:
	if def == null or not prizes.has(def):
		return false
	prizes.erase(def)
	var rescue := Economy.rescue_price(def.price, block)
	money += rescue
	money_changed.emit(money)
	return true


func start_run() -> void:
	debug_mode = false
	board_index = 0
	current_board_in_run = 1
	block = 1
	boards_cleared = 0
	money = START_MONEY
	inventory.clear()
	prizes.clear()
	consumables.clear()
	cosmetics.clear()
	discovery_used = false
	for marble_id in STARTING_MARBLES:
		var marble: MarbleDef = ContentDB.marble_def(marble_id)
		if marble != null:
			inventory.append(marble)
	# S19: the prize shelf starts empty. Every prize the run holds comes from the
	# shop or a chest, so the two slots are free loot space from board 1.
	extra_throws = 0
	endless_mode = false
	run_won = false
	run_active = true
	_draw_board_order()
	begin_board()
	_enter(Phase.BOARD)
	run_started.emit()
	money_changed.emit(money)
	change_to_current_scene()


## Start a single-board debug match (S1, S3, S8): `config` carries the
## picked BoardDef index, the active prizes and the starting marbles, i.e.
## what the debug setup screen builds. The board renders its own def with the
## block factor at x1, the match has no money, and its end returns to the
## menu. Returns false when the loadout has no marble: a match needs at least
## one throw, and a rejected launch never touches the run state.
func start_debug_run(config: Dictionary) -> bool:
	var marbles: Array[MarbleDef] = []
	for def in config.get("marbles", []):
		if def is MarbleDef:
			marbles.append(def)
	if marbles.is_empty() or ContentDB.board_count() <= 0:
		return false
	debug_mode = true
	debug_board_index = clampi(int(config.get("board_index", 0)), 0, ContentDB.board_count() - 1)
	current_board_in_run = 1
	block = 1
	boards_cleared = 0
	# No money economy in a debug match (S8): the board HUD reads $0 and the
	# shop never opens.
	money = 0
	inventory.clear()
	inventory.assign(marbles)
	prizes.clear()
	consumables.clear()
	cosmetics.clear()
	# A debug loadout bypasses the shelf caps (picking the loadout is the point)
	# but never the class routing: a consumable must not sit on the prize shelf,
	# which is exactly the bug the shop path cannot have.
	for def in config.get("prizes", []) + config.get("consumables", []):
		if not (def is PrizeDef):
			continue
		match def.prize_class:
			PrizeDef.PrizeClass.CONSUMABLE:
				if not consumables.has(def):
					consumables.append(def)
			PrizeDef.PrizeClass.COSMETIC:
				if not cosmetics.has(def):
					cosmetics.append(def)
			_:
				if not prizes.has(def):
					prizes.append(def)
	extra_throws = 0
	endless_mode = false
	run_won = false
	run_active = true
	begin_board()
	_enter(Phase.BOARD)
	run_started.emit()
	money_changed.emit(money)
	change_to_current_scene()
	return true


func restart_board() -> void:
	get_tree().reload_current_scene()


## A board is starting: its ammo is the whole run inventory again (S5). The
## board calls this when it renders, so both the next board and a restart
## get the full loadout back, while a broken marble stays lost because it
## already left the inventory.
func begin_board() -> void:
	debug_end_active = false
	silenced_prize_id = ""
	ammo.assign(inventory)


## The prizes whose effects DO apply this board: every owned one minus the
## prize the boss silenced. Display code keeps reading `prizes`.
func active_prizes() -> Array[PrizeDef]:
	var out: Array[PrizeDef] = []
	for prize in prizes:
		if prize == null:
			continue
		if silenced_prize_id != "" and prize.id == silenced_prize_id:
			continue
		out.append(prize)
	return out


## The silenced prize left the shelf (a chest discard): the silence has to
## land on a prize the player still owns, never evaporate. Returns the new
## target when it had to re-pick, null when the current one still stands.
func revalidate_silence() -> PrizeDef:
	if silenced_prize_id == "":
		return null
	for prize in prizes:
		if prize != null and prize.id == silenced_prize_id:
			return null
	return silence_random_prize()


## Silence one random permanent prize (El Diablo). Returns the priced def it
## silenced, or null when the shelf holds no permanent prize.
func silence_random_prize() -> PrizeDef:
	var candidates: Array[PrizeDef] = []
	for prize in prizes:
		if prize != null and prize.prize_class == PrizeDef.PrizeClass.PERMANENT:
			candidates.append(prize)
	if candidates.is_empty():
		silenced_prize_id = ""
		return null
	var picked: PrizeDef = candidates[randi() % candidates.size()]
	silenced_prize_id = picked.id
	return picked


## A thrown marble resolved without a refund (S4): it leaves the board ammo
## only, so the next board restores it from the inventory. Returns the spent
## def, or null when the ammo had no such marble.
func spend_ammo(def: MarbleDef) -> MarbleDef:
	var spent := _take_marble(ammo, def)
	if spent == null:
		return null
	EventBus.marble_removed.emit(spent.id, &"thrown")
	return spent


## A marble broke on the durability roll (S5): it leaves the board ammo and
## the run inventory for good, so the next board does not restore it.
## Returns the lost def, or null when the ammo had no such marble.
func break_ammo(def: MarbleDef) -> MarbleDef:
	var lost := _take_marble(ammo, def)
	if lost == null:
		return null
	_take_marble(inventory, def)
	EventBus.marble_removed.emit(lost.id, &"broke")
	return lost


## Remove the first entry with this def id from a marble list (ammo or
## inventory hold defs, never instances of the marble in flight).
func _take_marble(list: Array[MarbleDef], def: MarbleDef) -> MarbleDef:
	if def == null:
		return null
	for i in list.size():
		if list[i].id == def.id:
			var taken: MarbleDef = list[i]
			list.remove_at(i)
			return taken
	return null


## The board scene is on screen; the run plays board by board.
func in_run() -> bool:
	return run_active


## Block a board belongs to: ceil(n / 5), clamped so endless boards (21+)
## keep running as block 5.
func block_of(n: int) -> int:
	return clampi(ceili(n / float(BOARDS_PER_BLOCK)), 1, BLOCKS)


## Boss boards close every block: 5, 10, 15, 20 (25... in endless).
func is_boss(n: int) -> bool:
	return n % BOARDS_PER_BLOCK == 0


## BoardDef index of run board `n`. W3b (S5): board 1 is always the basic
## board, bosses keep their own def and difficulty tier, and every other
## board rolls a random no-repeat permutation of its block's non-boss defs.
## The order is drawn once per run and stays stable for the whole run.
## Endless boards (21+) roll a random boss-tier def. A debug match renders
## the picked board, whatever run board the single-board match is on.
var run_board_order := {}


## Boards a run plays before it is won: the slice's five, or the legacy
## twenty when the slice roster is off.
func run_boards() -> int:
	return SLICE_BOARDS


## Def index of a slice pool board by its theme name (-1 when the catalog
## does not carry it).
func pool_index(theme_name: String) -> int:
	for i in ContentDB.board_count():
		var def: BoardDef = ContentDB.board_def(i)
		if def != null and def.theme_name == theme_name:
			return i
	return -1


func board_def_index(n: int) -> int:
	if debug_mode:
		# A debug match renders the picked board (S2), whatever run board the
		# single-board match is on.
		return clampi(debug_board_index, 0, maxi(ContentDB.board_count() - 1, 0))
	if run_board_order.has(n):
		# Slice roster (W4/T3): the run's five boards are drawn once, so the
		# opener, the three draws and the closer stay put for the whole run.
		return int(run_board_order[n])
	var opener: int = pool_index(SLICE_OPENER)
	if n <= 1:
		return maxi(opener, 0)
	if n > BOARDS_PER_RUN:
		# Endless: a random boss-tier def. Checked before the boss branch: an
		# endless boss number (e.g. 24) must never resolve a def index past
		# the catalog (n - 1), only boss tiers.
		# Endless draws a boss-tier def among the RUN's four boss boards
		# (Espejo/Iman/Mil Voces/Quinto Cinco); block 5 holds no boss of its
		# own, so the draw pool stays inside the run's tiers.
		var boss_tiers: Array = []
		for block in range(1, RUN_BLOCKS + 1):
			boss_tiers.append(block * BOARDS_PER_BLOCK - 1)
		return boss_tiers[randi() % boss_tiers.size()]
	if is_boss(n):
		return n - 1
	return int(run_board_order.get(n, n - 1))


## Draw the run's board order at run start: one shuffled permutation of the
## non-boss defs inside every run block (1..RUN_BLOCKS; block 5 is endless
## content that rolls boss tiers per board). Board 1 always renders the
## basic def (0), so block 1's draw pool excludes it.
func _draw_board_order() -> void:
	run_board_order.clear()
	_draw_slice_order()
	for block in range(1, RUN_BLOCKS + 1):
		var first: int = (block - 1) * BOARDS_PER_BLOCK + 1
		var normals: Array = []
		for n in range(first, first + BOARDS_PER_BLOCK):
			if not is_boss(n) and n > 1:
				normals.append(n - 1)
		normals.shuffle()
		var cursor := 0
		for n in range(first, first + BOARDS_PER_BLOCK):
			# The slice owns 1..SLICE_BOARDS: the legacy block draw only fills
			# from there on (endless / legacy numbers).
			if is_boss(n) or n <= SLICE_BOARDS:
				continue
			run_board_order[n] = normals[cursor]
			cursor += 1


## W4/T3: the demo run's five boards — opener, three distinct pool draws,
## closer. Legacy boards are never drawn here; the debug picker reaches them.
func _draw_slice_order() -> void:
	var opener: int = pool_index(SLICE_OPENER)
	var closer: int = pool_index(SLICE_CLOSER)
	var draws: Array = []
	for name in SLICE_POOL:
		if name == SLICE_OPENER or name == SLICE_CLOSER:
			continue
		var idx: int = pool_index(name)
		if idx >= 0:
			draws.append(idx)
	draws.shuffle()
	run_board_order[1] = maxi(opener, 0)
	for slot in range(2, SLICE_BOARDS):
		run_board_order[slot] = int(draws[slot - 2]) if slot - 2 < draws.size() else maxi(opener, 0)
	run_board_order[SLICE_BOARDS] = maxi(closer, maxi(opener, 0))


## Bonificadores of board `n`. Since M2.5 the list comes from the board's
## own BoardDef (`modifiers`), i.e. the assignment is content: a board with
## no modifiers simply has none.
func board_modifiers(n: int) -> Array[BoardModifierDef]:
	var result: Array[BoardModifierDef] = []
	for id in modifier_ids(n):
		var def: BoardModifierDef = ContentDB.modifier_def(id)
		if def != null:
			result.append(def)
	return result


## Ids behind board_modifiers(), without loading the defs: the run board
## asks here and the tests check the assignment cheaply.
func modifier_ids(n: int) -> Array[StringName]:
	var board: BoardDef = ContentDB.board_def(board_def_index(n))
	if board == null:
		return []
	return board.modifiers.duplicate()


## Score a board must reach: bosses use their own base target, then the
## block difficulty factor scales it for every board.
func objective_for_board(n: int, target_base: int) -> int:
	if debug_mode:
		# Debug matches keep the block factor at x1 (S8): the board asks
		# exactly its own BoardDef base target, with no boss override.
		return maxi(target_base, 0)
	if is_boss(n):
		var pos: int = (n - 1) % BOARDS_PER_BLOCK + 1
		var base: int = OBJECTIVE_STEPS[OBJECTIVE_STEPS.size() - 1] * BOSS_OBJECTIVE_MULT
		var factor: float = BLOCK_OBJECTIVE_FACTORS[block_of(n) - 1]
		return roundi(float(base) * factor)
	var pos2: int = (n - 1) % BOARDS_PER_BLOCK
	var base2: int = OBJECTIVE_STEPS[mini(pos2, OBJECTIVE_STEPS.size() - 1)]
	var factor2: float = BLOCK_OBJECTIVE_FACTORS[block_of(n) - 1]
	return roundi(float(base2) * factor2)


## Stats of the last won board, for the win interstitial: puntuación,
## canicas restantes and the reward paid (placeholder until the juice
## pass). Empty until the first board_won.
var last_win_stats := {}


## The board was cleared. Guarded by phase so the board's deferred call and
## any duplicate never pay the reward twice.
func board_won(marbles_left: int, bonus: int, score: int = 0) -> void:
	if not run_active or phase != Phase.BOARD:
		return
	boards_cleared += 1
	if debug_mode:
		# S8 + W4: the debug board ends on the live board — the HUD end
		# overlay keeps the final score readable, and the debug end menu lets
		# the player_repeat or go back to the debug setup (user request,
		# 2026-11-08: replay from the board, never bury the score).
		if debug_end_active:
			return
		debug_end_active = true
		board_won_sig.emit(marbles_left, bonus)
		return
	var reward: int = Economy.reward_for_block_win(block, marbles_left, bonus)
	if endless_mode:
		reward += ENDLESS_BONUS
	money += reward
	money_changed.emit(money)
	board_won_sig.emit(marbles_left, bonus)
	# Win interstitial (user request, 2026-11-08): every won board first
	# plays the GANADOR sequence, then CONTINUAR routes on: the shop in the
	# normal flow, the run summary after board 20 (run_won set below).
	last_win_stats = {
		"score": maxi(score, 0),
		"marbles_left": maxi(marbles_left, 0),
		"reward": reward,
	}
	_note_board_cleared()
	if current_board_in_run >= run_boards() and not endless_mode:
		run_won = true
		run_won_sig.emit()
		# S7: the run is over the moment board 20 falls, so the summary can
		# read a profile that already has this run in it.
		_finish_profile_run(true)
	_enter(Phase.WIN)
	# Win over the live board (user request, 2026-11-08): the board hosts the
	# win screen as a translucent overlay so the game stays visible and alive
	# behind GANADOR and the resumen. A scene that cannot host (or a headless
	# test with no current scene) falls back to the plain scene switch.
	if not _host_overlay(&"host_win_overlay"):
		change_to_current_scene()


## Offer the current scene the chance to host a screen overlay in place
## (win sequence, run summary). Returns false when there is no host OR the host
## did not take it, so the caller keeps the old scene switch: a refusing host
## must never be mistaken for one that showed the screen, or the phase moves
## while nothing is on it (reported softlock, 2026-11-21).
func _host_overlay(host_method: StringName) -> bool:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return false
	var scene := tree.current_scene
	if not scene.has_method(host_method):
		return false
	return bool(scene.call(host_method))


## CONTINUAR on the win interstitial: back to the run flow — the shop after
## every normal board, the run summary once the run itself is won. Guarded
## by phase like every other screen transition.
func win_screen_continue() -> void:
	if phase != Phase.WIN:
		return
	if run_won:
		# The run summary also plays over the live board (user request,
		# 2026-11-08): the board hosts it in place of the win overlay.
		_enter(Phase.RESULT)
		if not _host_overlay(&"host_result_overlay"):
			change_to_current_scene()
	else:
		_enter(Phase.SHOP)
		change_to_current_scene()


## The shots ran out without reaching the objective: the run is over.
## Guarded by run_active only, so a repeated report never ends a finished
## run twice.
func board_lost() -> void:
	if not run_active:
		return
	run_won = false
	if debug_mode:
		# S8 + W4: same the win path — the defeat overlay holds the score and
		# the debug end menu picks between replying and the debug setup.
		if debug_end_active:
			return
		debug_end_active = true
		board_lost_sig.emit()
		return
	run_active = false
	board_lost_sig.emit()
	_enter(Phase.RESULT)
	run_lost_sig.emit()
	# S7: a lost run writes its depth and collection to the profile before the
	# result screen reads it.
	_finish_profile_run(false)
	# The defeat screen plays over the live board too, like the win sequence
	# (user request, 2026-11-08).
	if not _host_overlay(&"host_result_overlay"):
		change_to_current_scene()


## S7/D3: everything the run obtains joins the profile collection, so the
## library can show it after this run. The file is written when a board is
## cleared, when a milestone unlocks and when the run ends — never on every
## purchase.
func _collect(kind: String, id: String) -> void:
	if SaveGame == null:
		return
	SaveGame.collect(kind, id)


## S6/S7: clearing a board is when a milestone may unlock content, so the
## profile is written here: a crash after the win never loses the unlock.
func _note_board_cleared() -> void:
	if SaveGame == null:
		return
	var newly := SaveGame.unlock_for_board(current_board_in_run)
	SaveGame.save_profile()
	if not newly.is_empty():
		unlocked_sig.emit(newly)


## S7: the run is over — record how deep it got and, on a win, the last tier
## of unlocks.
func _finish_profile_run(won: bool) -> void:
	if SaveGame == null:
		return
	if won:
		var newly := SaveGame.unlock_for_run_won()
		if not newly.is_empty():
			unlocked_sig.emit(newly)
	(
		SaveGame
		. record_run(
			{
				"board": boards_cleared,
				"won": won,
				"score": int(last_win_stats.get("score", 0)),
			}
		)
	)
	SaveGame.save_profile()


## Leave the shop for the next board; endless boards keep block 5.
func shop_continue() -> void:
	if phase != Phase.SHOP or not run_active:
		return
	current_board_in_run += 1
	block = block_of(current_board_in_run)
	_enter(Phase.BOARD)
	change_to_current_scene()


## Endless opt-in from the run-won screen (GDD D6): back to the shop, then
## every further board is board 21+ at the block-5 rate.
func start_endless() -> void:
	if not run_active:
		return
	endless_mode = true
	_enter(Phase.SHOP)
	change_to_current_scene()


## Back to the title screen; the current run is abandoned.
func enter_menu() -> void:
	run_active = false
	run_won = false
	debug_mode = false
	_enter(Phase.MENU)
	change_to_current_scene()


## A debug match ended: clean the run state like the menu would, but load
## the debug setup screen again (S8, user request) instead of the title.
func _return_to_debug_setup() -> void:
	run_active = false
	run_won = false
	debug_end_active = false
	debug_mode = false
	_enter(Phase.MENU)
	_open_debug_setup()


## W4 debug end menu: the MODO DEBUG pick on a finished debug board. Public
## so the board HUD can route the button through Game like every screen.
func debug_back_to_setup() -> void:
	_return_to_debug_setup()


## Load the debug setup screen. Headless runs have no current scene; the
## same guard as change_to_current_scene keeps tests quiet.
func _open_debug_setup() -> void:
	if get_tree().current_scene == null:
		return
	get_tree().change_scene_to_file(DEBUG_SETUP_SCENE)


## Show the scene that renders the current phase. Headless tests run with no
## current scene, so the switch is skipped there and state stays inspectable.
func change_to_current_scene() -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	tree.change_scene_to_file(RunFlow.scene_path_for(phase))


func _enter(next_phase: Phase) -> void:
	phase = next_phase
	phase_changed.emit(phase)
