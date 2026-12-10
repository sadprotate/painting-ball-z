class_name UpgradeSpec
extends Resource
## One purchasable entry of the balance catalogue (BALANCE.md §5, §6). Part of BalanceConfig;
## prices are fictional integer money. Effects are read only through BalanceConfig's derived-value
## functions, so the shop, the simulation and the tests share one definition.

## Stable wire code (BalanceIds.Upgrade); never reuse.
@export var id: BalanceIds.Upgrade = BalanceIds.Upgrade.NONE
## Stable text key for logs, records and documentation (e.g. &"move_speed").
@export var key: StringName = &""
## Player-facing name (shop).
@export var label := ""
## Price of the first purchase when the price follows the level formula
## (ceil(base_price × price_multiplier^level), BALANCE.md §6). Ignored when tier_prices is set.
@export_range(0, 1000000, 1) var base_price := 0
## Explicit price of each purchase in order (purchase i reaches level i + 1). Empty = formula.
@export var tier_prices: PackedInt32Array = []
## Highest level, or -1 for an uncapped (repeatable) statistic.
@export_range(-1, 1000, 1) var max_level := -1
## Effect of one level; its meaning depends on the entry (docs/features/progression.md):
## additive fraction of the base value, or a per-level multiplier (dodge cooldown).
@export var effect_per_level := 0.0


static func make(id_: BalanceIds.Upgrade, key_: StringName, label_: String, base_price_: int, max_level_: int,
		effect_: float = 0.0, tier_prices_: PackedInt32Array = PackedInt32Array()) -> UpgradeSpec:
	var spec := UpgradeSpec.new()
	spec.id = id_
	spec.key = key_
	spec.label = label_
	spec.base_price = base_price_
	spec.max_level = max_level_
	spec.effect_per_level = effect_
	spec.tier_prices = tier_prices_
	return spec


func uncapped() -> bool:
	return max_level < 0


## Canonical text of every stored property (BalanceConfig.fingerprint()).
func canonical() -> String:
	return "%d|%s|%s|%d|%s|%d|%s" % [id, key, label, base_price, var_to_str(tier_prices), max_level, var_to_str(effect_per_level)]
