class_name ShopPanel
extends Control
## PBZ-129 (GAME.md §8.3, ECO-08, UI-01): the shop between rounds. Opens by itself when the shop
## phase starts (App: MatchPhases.phase_changed, ShopPanel.sync) and closes when it ends; it opens
## under a menu already open (scoreboard, Match Menu, settings) so nothing is pulled away.
## Layout: painted title with what comes next, the wallet, the time left, the ready count and the
## Ready button; the categories (SideTab) on the left; the category's upgrades as rows (name,
## level, price) in the middle, with the marker's firing summary; the selected upgrade's preview
## on the right (now, next, level, price, compatibility note, why it cannot be bought) with Buy.
## Nothing is spent without pressing Buy, and the host decides (Shop.request_purchase); its answer
## (Shop.purchase_result) shows as feedback. Ready toggles Shop.request_ready_state; buying stays
## possible after Ready until the shop ends. Keyboard, mouse and controller: categories, rows and
## Buy form one focus chain (left and right move between them); Tab opens the scoreboard on top.
## PBZ-142: LB/RB switch categories (as in the settings window); the hint names them while a
## controller is the active device.
## The panel only reads replicated state (Economy, Builds, Shop, MatchPhases): nothing of its own
## needs recovery, and after a host change it shows the new host's state.

const WIDTH := 1100.0
const CATEGORY_WIDTH := 190.0
const LIST_WIDTH := 440.0
const DETAIL_WIDTH := 400.0
const ROW_HEIGHT := 40.0
const REFRESH_SEC := 0.2
## A purchase without an answer (the host changed meanwhile) may be retried after this.
const PENDING_SEC := 3.0

static var _current: ShopPanel

var _subtitle: Label
var _money: Label
var _time: Label
var _ready_count: Label
var _ready_button: Button
var _tab_box: VBoxContainer
var _tabs: Array[Button] = []
var _fire: Label
var _list: VBoxContainer
var _rows: Dictionary = {}  # upgrade id -> {button, name, level, price}
var _detail_name: Label
var _detail_level: Label
var _detail_now: Label
var _detail_next: Label
var _detail_price: Label
var _detail_note: Label
var _detail_reason: Label
## PBZ-133: the marker after the selected equipment purchase (or the current one).
var _preview: MarkerPreview
var _preview_caption: Label
var _buy: Button
var _status: Label
var _hint: Label
var _categories: Array[Dictionary] = []
var _category := -1
var _selected := -1
var _pending := -1
var _pending_left := 0.0
var _refresh_left := 0.0
var _row_group := ButtonGroup.new()
var _tab_group := ButtonGroup.new()


## Opens the shop over the match (under any menu already open). Does nothing when it is open.
static func open() -> void:
	if is_open() or App.instance == null:
		return
	var panel := ShopPanel.new()
	var layer := App.instance.overlay_layer()
	layer.add_child(panel)
	layer.move_child(panel, 0)
	_current = panel


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


## The open shop panel, or null.
static func current() -> ShopPanel:
	return _current if is_open() else null


## App: the shop phase opens the panel (it closes itself when the phase ends).
static func sync() -> void:
	if Shop.is_open() and not is_open():
		open()


func _enter_tree() -> void:
	if App.instance:
		App.instance.push_modal_panel()


func _exit_tree() -> void:
	if App.instance:
		App.instance.pop_modal_panel()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.scrim(self)
	var box := UIKit.centered_panel(self, Vector2(WIDTH, 0), 10)
	box.add_child(_header())
	var body := UIKit.hbox(14)
	body.add_child(_category_column())
	body.add_child(_list_column())
	body.add_child(_detail_card())
	box.add_child(body)
	_status = UIKit.label("", &"FeedbackLabel", true)
	_status.custom_minimum_size.x = WIDTH - 20.0
	box.add_child(_status)
	_hint = UIKit.label("", &"DimLabel", true)
	_hint.custom_minimum_size.x = WIDTH - 20.0
	box.add_child(_hint)
	Shop.purchase_result.connect(_on_purchase_result)
	Builds.changed.connect(func(user_id: String) -> void:
		if user_id == Session.local_user_id():
			_refresh())
	_categories = ShopOffers.categories(Balance.active())
	for i in _categories.size():
		var tab := Button.new()
		tab.text = _categories[i].title
		tab.theme_type_variation = &"SideTab"
		tab.toggle_mode = true
		tab.button_group = _tab_group
		tab.custom_minimum_size = Vector2(CATEGORY_WIDTH, 44)
		tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
		tab.pressed.connect(func() -> void:
			Audio.play_ui(&"select")
			show_category(i)
			_focus_selected_row())
		_tab_box.add_child(tab)
		_tabs.append(tab)
	show_category(0)
	_refresh()
	_focus_selected_row.call_deferred()
	UIKit.reveal(self, box.get_children(), 0.04)


func _process(delta: float) -> void:
	if Session.state != Session.State.ACTIVE or MatchPhases.phase() != PhaseMachine.Phase.SHOP or MatchPhases.machine.endless:
		close()
		return
	if _pending >= 0:
		_pending_left -= delta
		if _pending_left <= 0.0:
			_pending = -1
			_status.text = "No answer from the host yet: try again."
			_refresh()
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_SEC
		_refresh()


func _input(event: InputEvent) -> void:
	if not _on_top():
		return
	if UIKit.menu_key(event, &"player_management"):
		get_viewport().set_input_as_handled()
		App.instance.open_player_panel()
	elif event.is_action_pressed("ui_category_next") or event.is_action_pressed("ui_category_prev"):
		get_viewport().set_input_as_handled()
		switch_category(1 if event.is_action_pressed("ui_category_next") else -1)


## PBZ-142: LB/RB: the next or previous category, its selected row focused.
func switch_category(step: int) -> void:
	if _categories.is_empty():
		return
	Audio.play_ui(&"select")
	show_category(posmod(_category + step, _categories.size()))
	_focus_selected_row()


## True while no menu, settings window or dialog lies over the shop.
func _on_top() -> bool:
	if App.instance == null or App.instance.dialog_layer().get_child_count() > 0:
		return false
	return get_parent() != null and get_index() == get_parent().get_child_count() - 1


func close() -> void:
	if not is_queued_for_deletion():
		queue_free()


# --- Layout ---------------------------------------------------------------------------------------

func _header() -> HBoxContainer:
	var header := UIKit.hbox(22)
	var title := UIKit.title_block("Shop", " ")
	_subtitle = title.get_child(2) as Label
	header.add_child(UIKit.expand(title))
	_money = _figure(header, "Money", &"MoneyLabel")
	_time = _figure(header, "Time left", &"MoneyLabel")
	var ready_box := UIKit.vbox(4)
	_ready_count = UIKit.label("", &"DimLabel")
	ready_box.add_child(_ready_count)
	_ready_button = UIKit.accent(UIKit.button("Ready", _toggle_ready, &"confirm"))
	_ready_button.custom_minimum_size.x = 150
	ready_box.add_child(_ready_button)
	header.add_child(ready_box)
	return header


static func _figure(parent: Control, caption: String, variation: StringName) -> Label:
	var column := UIKit.vbox(0)
	column.add_child(UIKit.label(caption, &"DimLabel"))
	var value := UIKit.label("", variation)
	column.add_child(value)
	parent.add_child(column)
	return value


func _category_column() -> VBoxContainer:
	_tab_box = UIKit.vbox(8)
	_tab_box.custom_minimum_size.x = CATEGORY_WIDTH
	return _tab_box


func _list_column() -> VBoxContainer:
	var column := UIKit.vbox(6)
	column.custom_minimum_size.x = LIST_WIDTH
	_fire = UIKit.label("", &"DimLabel", true)
	_fire.custom_minimum_size.x = LIST_WIDTH
	column.add_child(_fire)
	_list = UIKit.vbox(4)
	column.add_child(_list)
	return column


func _detail_card() -> PanelContainer:
	var card := UIKit.strip_panel()
	card.custom_minimum_size.x = DETAIL_WIDTH
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var box := UIKit.vbox(8)
	card.add_child(box)
	_detail_name = UIKit.label("", &"SectionLabel")
	box.add_child(_detail_name)
	_detail_level = UIKit.label("", &"DimLabel")
	box.add_child(_detail_level)
	_preview_caption = UIKit.label("", &"DimLabel")
	box.add_child(_preview_caption)
	_preview = MarkerPreview.new()
	_preview.name = "MarkerPreview"
	box.add_child(_preview)
	_detail_now = _value_line(box, "Now")
	_detail_next = _value_line(box, "Next")
	_detail_price = _value_line(box, "Price")
	_detail_note = UIKit.label("", &"DimLabel", true)
	_detail_note.custom_minimum_size.x = DETAIL_WIDTH - 32.0
	box.add_child(_detail_note)
	_detail_reason = UIKit.label("", &"FeedbackLabel", true)
	_detail_reason.custom_minimum_size.x = DETAIL_WIDTH - 32.0
	box.add_child(_detail_reason)
	_buy = UIKit.accent(UIKit.button("Buy", _buy_selected, &"confirm"))
	box.add_child(_buy)
	return card


static func _value_line(parent: Control, caption: String) -> Label:
	var row := UIKit.hbox(10)
	var name := UIKit.label(caption, &"DimLabel")
	name.custom_minimum_size.x = 54
	row.add_child(name)
	var value := UIKit.label("", &"FeedbackLabel", true)
	value.custom_minimum_size.x = DETAIL_WIDTH - 100.0
	row.add_child(value)
	parent.add_child(row)
	return value


## Shows category `index`: one row per upgrade; the selection stays when it is in the category.
func show_category(index: int) -> void:
	if index < 0 or index >= _categories.size():
		return
	_category = index
	_tabs[index].set_pressed_no_signal(true)
	for child in _list.get_children():
		child.queue_free()
	_rows.clear()
	var ids: Array[int] = _categories[index].ids
	for id in ids:
		var button := Button.new()
		button.theme_type_variation = &"ShopRow"
		button.toggle_mode = true
		button.button_group = _row_group
		button.custom_minimum_size = Vector2(LIST_WIDTH, ROW_HEIGHT)
		var line := UIKit.hbox(10)
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.offset_left = 14
		line.offset_right = -14
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name := _row_label(&"")
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.clip_text = true
		var level := _row_label(&"DimLabel")
		level.custom_minimum_size.x = 64
		level.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var price := _row_label(&"PriceLabel")
		price.custom_minimum_size.x = 84
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		for label in [name, level, price]:
			line.add_child(label)
		button.add_child(line)
		button.focus_entered.connect(func() -> void: select(id))
		button.pressed.connect(func() -> void:
			Audio.play_ui(&"select")
			select(id)
			if not _buy.disabled:
				_buy.grab_focus())
		_list.add_child(button)
		_rows[id] = {button = button, name = name, level = level, price = price}
	_fire.visible = _categories[index].title == "Marker"
	select(_selected if _rows.has(_selected) else (ids[0] if not ids.is_empty() else -1))
	_link_focus()


static func _row_label(variation: StringName) -> Label:
	var label := UIKit.label("", variation)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Left from a row: its category; right: Buy; left from Buy: the selected row; right from a category: the selected row.
func _link_focus() -> void:
	var tab := _tabs[_category]
	for id: int in _rows:
		var button := _rows[id].button as Button
		button.focus_neighbor_left = button.get_path_to(tab)
		button.focus_neighbor_right = button.get_path_to(_buy)
	if _rows.has(_selected):
		var row := _rows[_selected].button as Button
		_buy.focus_neighbor_left = _buy.get_path_to(row)
		for t in _tabs:
			t.focus_neighbor_right = t.get_path_to(row)


func _focus_selected_row() -> void:
	if _rows.has(_selected):
		(_rows[_selected].button as Button).grab_focus()


## Previews upgrade `id` (nothing is bought).
func select(id: int) -> void:
	_selected = id
	if _rows.has(id):
		(_rows[id].button as Button).set_pressed_no_signal(true)
	_link_focus()
	_refresh()


# --- State ----------------------------------------------------------------------------------------

func _levels() -> Dictionary:
	return Builds.levels_of(Session.local_user_id())


func _wallet() -> int:
	return Economy.money(Session.local_user_id())


func _refresh() -> void:
	if not is_inside_tree():
		return
	var balance := Balance.active()
	var levels := _levels()
	var wallet := _wallet()
	var left := MatchPhases.left_ms()
	var seconds := int(ceilf(left / 1000.0)) if is_finite(left) else 0
	_time.text = "%d:%02d" % [seconds / 60, seconds % 60]
	_subtitle.text = "Upgrades for the next %s: permanent for this session, no selling or refunds." % ("cycle" if MatchPhases.continues_cycle() else "round")
	_money.text = ShopOffers.money_text(wallet)
	var counts := Shop.ready_counts()
	_ready_count.text = "Ready %d of %d" % [counts.x, counts.y]
	var ready := Shop.is_ready()
	_ready_button.text = "Not Ready" if ready else "Ready"
	_ready_button.theme_type_variation = &"Button" if ready else &"AccentButton"
	_fire.text = ShopOffers.fire_summary(levels, balance)
	for id: int in _rows:
		var o := ShopOffers.offer(id, levels, wallet, balance)
		var widgets: Dictionary = _rows[id]
		(widgets.name as Label).text = o.label
		(widgets.level as Label).text = ("%d/%d" % [o.level, o.max_level]) if o.max_level >= 0 else ("Lv %d" % o.level)
		var price := widgets.price as Label
		match o.state:
			ShopOffers.State.BUY:
				price.text = o.price_text
				price.theme_type_variation = &"PriceLabel"
			ShopOffers.State.POOR:
				price.text = o.price_text
				price.theme_type_variation = &"DimLabel"
			ShopOffers.State.MAX:
				price.text = "MAX"
				price.theme_type_variation = &"DimLabel"
			_:
				price.text = "LIMIT"
				price.theme_type_variation = &"DimLabel"
		(widgets.button as Button).tooltip_text = o.reason
	_refresh_detail(levels, wallet, balance)
	var affordable := ShopOffers.anything_affordable(levels, wallet, balance)
	_hint.text = ("Nothing more you can afford: press Ready whenever you like. " if not affordable else "") \
		+ ("%s/%s: category · " % [PlayerInput.action_label(&"ui_category_prev"), PlayerInput.action_label(&"ui_category_next")] if InputDevices.using_controller else "") \
		+ "%s: scoreboard · Buying stays possible after Ready until the shop ends." % PlayerInput.action_label(&"player_management")


func _refresh_detail(levels: Dictionary, wallet: int, balance: BalanceConfig) -> void:
	if _selected < 0:
		_detail_name.text = ""
		_buy.disabled = true
		return
	var o := ShopOffers.offer(_selected, levels, wallet, balance)
	_detail_name.text = o.label
	_detail_level.text = o.level_text + ("" if o.max_level >= 0 else " · no level limit")
	_detail_now.text = o.current
	_detail_next.text = o.next if o.next != "" else "—"
	_detail_price.text = o.price_text if o.price >= 0 else "—"
	_detail_note.text = o.note
	var after: bool = o.next != "" and MarkerPreview.EQUIPMENT.has(_selected)
	_preview_caption.text = "YOUR MARKER AFTER THIS PURCHASE" if after else "YOUR MARKER"
	_preview.show_loadout(Loadout.from_levels(MarkerPreview.preview_levels(_selected, levels, str(o.next) != ""), balance),
		Groups.skin_color(Session.local_user_id()))
	var closed := not Shop.is_open()
	_detail_reason.text = "The shop is closed right now." if closed and o.reason == "" else o.reason
	_buy.disabled = o.state != ShopOffers.State.BUY or _pending >= 0 or closed
	_buy.text = "Buying…" if _pending == _selected else ("Buy for %s" % o.price_text if o.price >= 0 else "Buy")


# --- Actions --------------------------------------------------------------------------------------

## Buys the next level of the selected upgrade (the host decides; the answer comes back as
## Shop.purchase_result). Only the Buy button calls this: selecting never spends.
func _buy_selected() -> void:
	if _selected < 0 or _pending >= 0 or _buy.disabled:
		return
	_pending = _selected
	_pending_left = PENDING_SEC
	_status.text = ""
	var error := Shop.request_purchase(_selected)  # a host answers at once (purchase_result before this returns)
	if error != "":
		_pending = -1
		_status.text = error
		Audio.play_ui(&"error")
	_refresh()


func _on_purchase_result(id: int, _from_level: int, code: int) -> void:
	_pending = -1
	var spec := Balance.active().spec(id as BalanceIds.Upgrade)
	var label := spec.label if spec else "Upgrade"
	if code == BalanceIds.Refusal.OK:
		_status.text = "Bought %s: %s." % [label, ShopOffers.value_text(id, _levels(), Balance.active())]
		Audio.play_ui(&"purchase")  # PBZ-149: the register's 'ka-ching'
		UIKit.flash(_money)
		if _rows.has(id):
			UIKit.flash(_rows[id].button)
	else:
		_status.text = "%s not bought: %s" % [label, BalanceIds.reason_text(code)]
		Audio.play_ui(&"error")
	_refresh()
	if _buy.disabled and _rows.has(_selected) and get_viewport().gui_get_focus_owner() == _buy:
		_focus_selected_row()


func _toggle_ready() -> void:
	var error := Shop.request_ready_state(not Shop.is_ready())
	_status.text = error
	if error != "":
		Audio.play_ui(&"error")
	_refresh()
