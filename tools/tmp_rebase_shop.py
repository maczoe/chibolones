import io

p = "scripts/ui/shop_screen.gd"
s = io.open(p, encoding="utf-8").read()

# 1) Members + _ready: %refs instead of _build()
old = """var _label_money: Label
var _label_caps: Label
var _label_msg: Label
var _stock_box: GridContainer
var _inventory_list: VBoxContainer
var _info_panel: PanelContainer
var _abandon_confirm: ConfirmationDialog
var _buy_buttons: Array[Dictionary] = []
var _pack_button: Button
var _reroll_button: Button
var _continue_button: Button
var _msg_tween: Tween
var _orb_cache := {}


func _ready() -> void:
\t_build()
"""
new = """var _label_money: Label
var _label_caps: Label
var _label_subtitle: Label
var _label_pack_price: Label
var _label_reroll_price: Label
var _label_msg: Label
var _msg_strip: PanelContainer
var _stock_box: GridContainer
var _inventory_list: VBoxContainer
var _info_panel: PanelContainer
var _abandon_confirm: ConfirmationDialog
var _buy_buttons: Array[Dictionary] = []
var _pack_button: Button
var _reroll_button: Button
var _continue_button: Button
var _msg_tween: Tween
var _orb_cache := {}


func _ready() -> void:
\t# The fixed structure lives in scenes/shop/shop_ui.tscn (rework S6/S7):
\t# this _ready resolves the %Name references, wires the fixed buttons and
\t# refreshes the runtime content (stock cards, inventory rows, gates).
\t_label_money = %label_money
\t_label_caps = %label_caps
\t_label_subtitle = %label_subtitle
\t_stock_box = %stock_box
\t_inventory_list = %inventory_list
\t_msg_strip = %strip
\t_label_msg = %label_msg
\t_pack_button = %pack_button
\t_reroll_button = %reroll_button
\t_label_pack_price = %label_pack_price
\t_label_reroll_price = %label_reroll_price
\t_continue_button = %continue_button
\t%info_button.pressed.connect(_on_info_pressed)
\t%menu_button.pressed.connect(_on_menu_pressed)
\t%abandon_button.pressed.connect(_on_abandon_pressed)
\t_pack_button.pressed.connect(_on_pack_pressed)
\t_reroll_button.pressed.connect(_on_reroll_pressed)
\t_continue_button.pressed.connect(_on_continue_pressed)
\tGame.money_changed.connect(_on_money_changed)
\t_label_money.text = "$%d" % Game.money
\t_label_subtitle.text = _subtitle_text()
\t_refresh_services_prices()
\t_refresh_stock()
\t_refresh_inventory()
\t# Initial gate pass: with the money the shop opened at, buys may already
\t# be blocked (broke or full bags) and must render disabled.
\t_refresh_bottom()
\t# S3: the shop opens keyboard-first - the first enabled buy grabs focus
\t# one frame later, when the tree knows the buttons.
\t_focus_first.call_deferred()


## Service prices scale by block; the labels carry them (rework S9: the
## scene holds the row, the script owns the number).
func _refresh_services_prices() -> void:
\t_label_pack_price.text = "$%d" % Economy.extra_marble_pack_price(Game.block)
\t_label_reroll_price.text = "$%d" % Economy.reroll_price()
"""
start = s.index(old)
end = s.index("# --- Header: bunting", start)
s = s[:start] + new + "\n" + s[end:]

# 2) Drop the fixed builders: header, counter builder, bottom builder,
#    service row, option button factory, shelf factories, badge, plain.
def cut(s, a, b):
    i = s.index(a)
    j = s.index(b, i)
    return s[:i] + s[j:]

s = cut(
    s,
    "# --- Header: bunting + title + money/caps badges",
    "# --- Counter: the four stock cards",
)
s = cut(
    s,
    "func _build_counter(flow: VBoxContainer) -> void:",
    "func _refresh_stock() -> void:",
)
s = cut(s, "# --- Bottom: services + options | inventory", "# --- Info / menu / abandon")
s = cut(s, "func _service_row(", "## One rescue sale:")
s = cut(s, "func _option_button(", "func _build_inventory(shelf: PanelContainer) -> void:")
s = cut(s, "func _build_inventory(shelf: PanelContainer) -> void:", "func _refresh_inventory() -> void:")
# _build_inventory removed -> _refresh_inventory loses its caller; keep the
# call inside _ready only. Also remove now-unused helpers: _shelf, _shelf_title,
# _badge, _plain live in the cut regions already.

# 3) flash(): the strip is a %ref now
old_flash = """\tif _msg_tween and _msg_tween.is_valid():
\t\t_msg_tween.kill()
\t_label_msg.text = text
\t_label_msg.modulate.a = 1.0
\t_label_msg.get_parent().visible = true"""
new_flash = """\tif _msg_tween and _msg_tween.is_valid():
\t\t_msg_tween.kill()
\t_msg_strip.visible = true
\t_label_msg.text = text
\t_label_msg.modulate.a = 1.0"""
assert old_flash in s
s = s.replace(old_flash, new_flash, 1)

io.open(p, "w", encoding="utf-8", newline="\n").write(s)
print("shop_screen.gd rebased")
