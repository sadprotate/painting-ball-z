class_name BalanceConfig
extends Resource
## Central gameplay configuration of Painting Ball Z (BALANCE.md; docs/features/progression.md
## "Balance configuration"). Every gameplay number lives here, not in scenes, UI or network
## handlers. Default: res://game/balance/default_balance.tres (project setting
## game/balance_config); read it through Balance.active(). The host owns the active configuration;
## clients must run the same one (Balance.fingerprint() is checked in the join handshake).
##
## Units: seconds, metres, m/s, m/s², integer money and score. Base values are level 0; purchased
## levels change them only through the derived-value functions below; technical limits (the
## safety envelope) are separate from economic limits (prices). Values marked Fixed in BALANCE.md
## are owner rules: unit test test_balance_fixed_rules keeps the defaults on them; developer
## overrides belong in developer tools, never in this file.

## Human-readable revision of the BALANCE.md tables this configuration implements.
@export var revision := "BALANCE.md r2 (2026-12-07)"

@export_group("Session")
@export_range(2, 8, 1) var min_players := 2
@export_range(1, 100, 1) var maps_per_cycle := 10
@export_range(10.0, 3600.0, 1.0, "suffix:s") var round_seconds := 180.0
@export_range(0.0, 120.0, 0.5, "suffix:s") var overview_seconds := 20.0
@export_range(0.0, 30.0, 0.5, "suffix:s") var start_countdown_seconds := 3.0
@export_range(0.0, 600.0, 1.0, "suffix:s") var shop_max_seconds := 90.0
## PBZ-051: how long the frozen round result shows before the shop (or the cycle results).
@export_range(0.0, 60.0, 0.5, "suffix:s") var results_seconds := 8.0
@export_range(0.0, 30.0, 0.1, "suffix:s") var respawn_seconds := 3.0
@export_range(0.0, 30.0, 0.1, "suffix:s") var protection_seconds := 3.0
## Time on stable non-hazard ground that clears environmental attribution (BALANCE.md §7.1).
@export_range(0.1, 60.0, 0.1, "suffix:s") var stable_ground_seconds := 3.0
## Longest wait for every player to load an arena before the overview (GEN-17).
@export_range(5.0, 600.0, 1.0, "suffix:s") var arena_load_timeout_seconds := 45.0

@export_group("Movement")
@export_range(0.5, 50.0, 0.1, "suffix:m/s") var move_speed := 8.0
@export_range(0.5, 50.0, 0.1, "suffix:m/s") var crouch_speed := 5.0
@export_range(1.0, 500.0, 0.5, "suffix:m/s²") var ground_acceleration := 55.0
@export_range(1.0, 500.0, 0.5, "suffix:m/s²") var ground_braking := 65.0
@export_range(0.0, 200.0, 0.5, "suffix:m/s²") var air_acceleration := 18.0
@export_range(1.0, 100.0, 0.1, "suffix:m/s²") var gravity := 18.0
@export_range(0.5, 50.0, 0.1, "suffix:m/s") var jump_speed := 8.0
@export_range(0.5, 50.0, 0.1, "suffix:m/s") var dodge_impulse := 9.0
@export_range(0.05, 30.0, 0.05, "suffix:s") var dodge_cooldown := 2.0
@export_range(0.0, 2.0, 0.01, "suffix:s") var dodge_min_interval := 0.12
## Seconds after a dodge during which ordinary braking and acceleration leave the burst alone
## (PBZ-016; without it ground braking would cancel the impulse within a few frames).
@export_range(0.0, 1.0, 0.01, "suffix:s") var dodge_burst_seconds := 0.2
@export_range(1, 3, 1) var start_jump_charges := 1
@export_range(1, 3, 1) var start_dodge_charges := 1
## Downhill acceleration as a factor of gravity projected onto the slope (BALANCE.md §3).
@export_range(0.0, 5.0, 0.05) var slope_acceleration_factor := 1.0
@export_range(0.0, 45.0, 0.5, "suffix:°") var slide_min_slope_degrees := 8.0
## Share of horizontal speed kept at an eligible bunny-hop landing (outside the crouch rule).
@export_range(0.0, 1.0, 0.01) var bunny_hop_retention := 0.95
## Seconds after a landing during which a new jump is an eligible bunny hop (PBZ-021): ground
## braking waits and speed is capped at retention × landing speed.
@export_range(0.0, 1.0, 0.01, "suffix:s") var bunny_hop_window_seconds := 0.12
@export_range(0.0, 1.0, 0.01) var ice_friction_factor := 0.18
@export_range(0.0, 1.0, 0.01) var water_movement_factor := 0.65
## PBZ-022: in water, horizontal speed above the water gait decays by this rate (1/s, exponential)
## and falls are limited to water_sink_speed.
@export_range(0.0, 50.0, 0.1, "suffix:/s") var water_drag := 3.0
@export_range(0.5, 50.0, 0.1, "suffix:m/s") var water_sink_speed := 4.0

@export_group("Gravity and environment")
## Arena gravity multipliers and their selection weights in percent (BALANCE.md §3.2).
@export var gravity_multipliers: PackedFloat64Array = [0.1, 0.5, 1.0, 1.5, 2.5]
@export var gravity_weights: PackedFloat64Array = [5.0, 15.0, 60.0, 15.0, 5.0]
@export var launch_pad_speed_range := Vector2(12.0, 22.0)
## Runtime upward rise at normal gravity; independent of the approved generator's pad placement.
@export_range(0.1, 100.0, 0.01, "suffix:m") var launch_pad_vertical_rise := 15.24
@export var fan_acceleration_range := Vector2(3.0, 10.0)
@export var moving_platform_speed_range := Vector2(2.0, 5.0)
## PBZ-098: how long a breaking or collapsing bridge shakes before it gives way, and how long it
## stays down before it reappears (0: it never does). Part of the generation profile (the records
## carry them).
@export_range(0.0, 10.0, 0.1, "suffix:s") var collapse_warning_seconds := 0.8
@export_range(0.0, 120.0, 0.5, "suffix:s") var collapse_reset_seconds := 8.0

@export_group("Knockback")
## Velocity change of one impact at level 0, along the projectile's velocity at impact (§4).
@export_range(0.0, 100.0, 0.1, "suffix:m/s") var base_impact_delta_v := 10.0
## Seconds after an external impulse during which ground braking leaves the horizontal velocity
## alone (input still steers), so a grounded player is actually pushed (PBZ-024; like the dodge burst).
@export_range(0.0, 1.0, 0.01, "suffix:s") var knockback_burst_seconds := 0.25

@export_group("Safety envelope")
## Technical limits (MOV-12): not purchase caps. A velocity beyond max_safe_speed is scaled down
## (diagnostic logged by the caller); an upgrade whose next level would exceed a limit is refused
## without charge (BalanceIds.Refusal.SATURATED). Provisional until measured under stress (PBZ-026).
@export_range(10.0, 1000.0, 1.0, "suffix:m/s") var max_safe_speed := 100.0
@export_range(1.0, 1000.0, 1.0, "suffix:m/s") var max_impact_delta_v := 60.0
## Largest representable amount of money; prices above it are refused (UNREPRESENTABLE).
@export_range(1000, 1000000000000, 1) var money_limit := 1000000000

@export_group("Marker, hopper, propellant, barrel")
## Shots per second per marker tier (tier 0 = starting marker).
@export var marker_rates: PackedFloat64Array = [1.0, 3.0, 5.0, 8.0, 10.0, 15.0, 20.0]
## Hopper capacity per capacity tier and its base reload duration.
@export var hopper_capacities: PackedInt32Array = [50, 100, 200]
@export var hopper_reload_seconds: PackedFloat64Array = [1.0, 1.5, 2.0]
@export_range(0.1, 100.0, 0.1, "suffix:/s") var gravity_feed_rate := 5.0
@export_range(0.1, 100.0, 0.1, "suffix:/s") var electric_feed_rate := 20.0
## Gas capacity in shots per capacity tier.
@export var gas_capacities: PackedInt32Array = [50, 100, 200]
@export_range(0.0, 5.0, 0.01, "suffix:s") var co2_puff_seconds := 0.35
## PBZ-036: one CO2 puff's obstruction at emission (fades to 0 over co2_puff_seconds) and the bound
## of the pooled cloud (VaporCloud): 1, 5 and 20 shots/s peak near 0.3, 0.43 and the bound.
@export_range(0.0, 1.0, 0.01) var co2_puff_intensity := 0.3
@export_range(0.0, 1.0, 0.01) var co2_cloud_max := 1.0
## Launch speed per barrel tier (Stock, Extended, Long, Advanced, Extreme-range).
@export var barrel_speeds: PackedFloat64Array = [24.0, 30.0, 38.0, 48.0, 60.0]
## Projectile gravity at arena multiplier 1.0 (multiplied by the arena's gravity multiplier).
@export_range(0.0, 100.0, 0.1, "suffix:m/s²") var projectile_gravity := 9.0
@export_range(0.5, 60.0, 0.5, "suffix:s") var projectile_lifetime := 8.0
## PBZ-037: muzzle height of the level shot over level ground that defines a barrel's effective range
## (Loadout.effective_range(); BALANCE.md §5.4 example: 1.5 m, so about 13.86 m stock to 34.64 m extreme-range).
@export_range(0.1, 10.0, 0.05, "suffix:m") var range_reference_height := 1.5
## PBZ-039: the paintball's radius against player volumes (0.68 in = 17.3 mm calibre); world
## geometry is tested with the ball's centre.
@export_range(0.0, 0.1, 0.0001, "suffix:m") var projectile_radius := 0.0086

@export_group("Upgrades")
## Multiplier of the level price formula ceil(base_price × multiplier^level).
@export_range(1.0, 10.0, 0.01) var price_multiplier := 1.5
## Purchasable catalogue (empty = the built-in BALANCE.md §5/§6 catalogue, see _init()).
@export var upgrades: Array[UpgradeSpec] = []

@export_group("Scoring")
@export_range(1, 20, 1) var hits_to_eliminate := 5
@export_range(1, 20, 1) var headshots_to_eliminate := 3
@export var score_hit := 1
@export var score_headshot_bonus := 2
@export var score_double_hit := 2
@export var score_triple_hit := 3
@export var score_double_headshot := 3
@export var score_direct_elimination := 15
@export var score_environmental_elimination := 20
@export var score_objective_removal := 8
@export var score_double_kill := 5
@export var score_triple_kill := 10
@export var score_objective_second := 1
@export_range(0.5, 60.0, 0.5, "suffix:s") var multi_kill_window := 5.0
## Objective removal: hit-to-exit window, minimum occupancy and per-pair debounce (§7.1).
@export_range(0.1, 10.0, 0.1, "suffix:s") var removal_hit_window := 2.0
@export_range(0.0, 10.0, 0.1, "suffix:s") var removal_min_occupancy := 0.5
@export_range(0.0, 10.0, 0.1, "suffix:s") var removal_debounce := 2.0
## PBZ-108 (objectives.md "Removals"): the widest angle between the last enemy push and the exit's
## outward direction that still credits a removal; a push pointing farther into the zone marks a
## voluntary exit (180 credits every direction).
@export_range(90.0, 180.0, 1.0, "suffix:°") var removal_max_push_angle := 120.0

@export_group("Aura")
@export var aura_hit := 1
@export var aura_headshot_bonus := 1
@export var aura_double_hit := 1
@export var aura_triple_hit := 2
@export var aura_elimination := 4
@export var aura_objective_removal := 3
@export var aura_double_kill := 2
@export var aura_triple_kill := 3
## One entry per BalanceIds.AuraTier, ascending.
@export var aura_tier_names: PackedStringArray = ["Normal", "Impressive!", "Fantastic!", "Majestic!", "Unstoppable!",
	"Super Strong Man!", "Super Strong Man 3!", "Super God Man!"]
@export var aura_thresholds: PackedInt32Array = [0, 5, 12, 22, 35, 50, 75, 110]
@export var aura_bounties: PackedInt32Array = [0, 3, 6, 10, 15, 22, 32, 50]
## First tier announced to everyone (BALANCE.md §8: Super Strong Man and above).
@export var aura_global_announcement_tier: BalanceIds.AuraTier = BalanceIds.AuraTier.SUPER_STRONG_MAN

@export_group("Objectives")
## Selection weights in percent per BalanceIds.ObjectiveMode (none, single, sequential, multiple).
## PBZ-105 (GenObjectiveStage, generation.md "Objective zones"): conditional on compatible
## geometry; a draw the arena cannot fit becomes fewer zones, a single hill or none.
@export var objective_mode_weights: PackedFloat64Array = [35.0, 30.0, 20.0, 15.0]
@export var multiple_zone_count := Vector2i(2, 3)
@export_range(2, 8, 1) var sequential_zone_count := 3
@export_range(5.0, 180.0, 1.0, "suffix:s") var sequential_zone_seconds := 60.0
@export_range(0.5, 12.0, 0.1, "suffix:m") var hill_radius := 3.5
## PBZ-105: radius added per player beyond two, the smallest radius narrow ground may shrink a
## zone to, and the chance that a zone seeks elevated ground (a roof, a plateau, a peak).
@export_range(0.0, 1.0, 0.05, "suffix:m") var hill_radius_per_player := 0.1
@export_range(0.5, 12.0, 0.1, "suffix:m") var hill_min_radius := 2.5
@export_range(0.0, 1.0, 0.01) var elevated_hill_chance := 0.25
## PBZ-107 (objectives.md "Relocation"): seconds before a moving hill's move during which its next
## location shows a faint preview (presentation only; 0 shows none).
@export_range(0.0, 60.0, 0.5, "suffix:s") var relocation_warning_seconds := 10.0

@export_group("Generation")
## PBZ-074 (PROCEDURAL_GENERATION.md §2.3): deterministic candidate attempts before the validated
## fallback derived from the same seed.
@export_range(1, 32, 1) var generation_attempts := 8
## PBZ-076: work units one candidate may spend (stages spend them in content-dependent loops), so a
## pathological seed is rejected instead of hanging generation.
@export_range(10000, 50000000, 10000) var generation_work_budget := 1000000
## PBZ-077 (PROCEDURAL_GENERATION.md §4.1, BALANCE.md §9): size class weights in percent per
## BalanceIds.SizeClass (small, medium, large, huge) for each generation player-count band.
@export var size_weights_2: PackedFloat64Array = [65.0, 25.0, 9.0, 1.0]
@export var size_weights_3_4: PackedFloat64Array = [40.0, 40.0, 17.0, 3.0]
@export var size_weights_5_6: PackedFloat64Array = [20.0, 45.0, 30.0, 5.0]
@export var size_weights_7_8: PackedFloat64Array = [10.0, 30.0, 45.0, 15.0]
## Effective traversal diameter boundaries in metres: size class i spans entries i and i + 1
## (small 35–55, medium 55–85, large 85–125, huge 125–180; trial ranges).
@export var size_diameters: PackedFloat64Array = [35.0, 55.0, 85.0, 125.0, 180.0]
## Diameters are drawn in steps of this many metres.
@export_range(0.1, 10.0, 0.1, "suffix:m") var size_diameter_step := 0.5
## Biome selection weights per BalanceIds.Biome (grassland, snow, rocky, alien, cloud).
@export var biome_weights: PackedFloat64Array = [1.0, 1.0, 1.0, 1.0, 1.0]
## PBZ-079 (PROCEDURAL_GENERATION.md §4.2): topology family weights per BalanceIds.Topology (open,
## irregular, donut, islands, soft mountains, rough mountains, temple, city); families not yet
## implemented are skipped.
@export var topology_weights: PackedFloat64Array = [14.0, 12.0, 12.0, 14.0, 12.0, 12.0, 12.0, 12.0]
## PBZ-084 (PROCEDURAL_GENERATION.md §6, BALANCE.md §9): chance that an arena has lethal lava
## pools at all, and the most pools one arena may have (fewer when the terrain has no suitable
## flat ground; GenHazardStage).
@export_range(0.0, 1.0, 0.01) var lava_chance := 0.35
@export_range(0, 16, 1) var lava_max_pools := 4
## PBZ-094 (PROCEDURAL_GENERATION.md §6 "Ice" and "Water", BALANCE.md §9): chance that an arena has
## ice sheets (snow biome: ice_snow_chance) and water basins at all, and the most of each one arena
## may have (fewer when the terrain has no suitable flat ground; GenFeatureStage).
@export_range(0.0, 1.0, 0.01) var ice_chance := 0.25
@export_range(0.0, 1.0, 0.01) var ice_snow_chance := 0.7
@export_range(0, 16, 1) var ice_max_patches := 3
@export_range(0.0, 1.0, 0.01) var water_chance := 0.3
@export_range(0, 16, 1) var water_max_pools := 2
## PBZ-095 (PROCEDURAL_GENERATION.md §6 "Wind" and "Fans", BALANCE.md §9): chance that an arena has
## wind zones and fans at all, and the most of each one arena may have (fewer without suitable flat
## ground; no fans at gravities where they would lift standing players or barely help;
## GenFeatureStage). Their strengths come from fan_acceleration_range.
@export_range(0.0, 1.0, 0.01) var wind_chance := 0.25
@export_range(0, 16, 1) var wind_max_zones := 2
@export_range(0.0, 1.0, 0.01) var fan_chance := 0.3
@export_range(0, 16, 1) var fan_max_units := 3
## PBZ-096 (PROCEDURAL_GENERATION.md §6 "Launch pads", BALANCE.md §9): chance that an arena has
## directional launch pads at all and the most one arena may have (fewer without a valid pad site
## and destination; GenPadStage). Their launch speeds come from launch_pad_speed_range.
@export_range(0.0, 1.0, 0.01) var pad_chance := 0.35
@export_range(0, 16, 1) var pad_max_units := 2
## PBZ-097 (PROCEDURAL_GENERATION.md §6 "Moving platforms", BALANCE.md §9): chance that an arena has
## moving platforms at all, the most one arena may have (fewer without two docks across a clear
## gap; GenPlatformStage) and how long each rests at either end of its path. Their peak speeds come
## from moving_platform_speed_range.
@export_range(0.0, 1.0, 0.01) var platform_chance := 0.4
@export_range(0, 16, 1) var platform_max_units := 2
@export_range(0.0, 10.0, 0.1, "suffix:s") var platform_dwell_seconds := 1.5
## PBZ-098 (PROCEDURAL_GENERATION.md §6 "Breaking platforms" and "Collapsing platforms", BALANCE.md
## §9): chance that an arena has collapse bridges at all, the most one arena may have (fewer without
## two docks across a clear, gentle gap; GenCollapseStage), the share of them that collapse on a
## fixed schedule rather than under a player's step, and the seconds a scheduled bridge stands
## before its first collapse and between collapses. Warning and reset: collapse_warning_seconds and
## collapse_reset_seconds.
@export_range(0.0, 1.0, 0.01) var collapse_chance := 0.35
@export_range(0, 16, 1) var collapse_max_units := 2
@export_range(0.0, 1.0, 0.01) var collapse_timer_share := 0.4
@export var collapse_up_range := Vector2(6.0, 14.0)
## PBZ-100 (PROCEDURAL_GENERATION.md §7, BALANCE.md §9): chance that an arena has portals at all,
## the most portal groups one arena may have (fewer where sites lack: GenPortalStage) and the share
## of groups that are rings of three rather than pairs.
@export_range(0.0, 1.0, 0.01) var portal_chance := 0.3
@export_range(0, 8, 1) var portal_max_groups := 2
@export_range(0.0, 1.0, 0.01) var portal_ring_share := 0.25
## PBZ-104: chance that an arena with portals is portal-heavy, and the most groups such an arena
## may have (GenPortalStage: dense networks over the whole arena).
@export_range(0.0, 1.0, 0.01) var portal_heavy_chance := 0.2
@export_range(0, 8, 1) var portal_heavy_groups := 6

@export_group("Economy")
@export var participation_reward := 120
@export var winner_reward := 80
## Fighter income = floor(eligible combat score / fighter_score_divisor), at most fighter_reward_cap.
@export_range(1, 1000, 1) var fighter_score_divisor := 20
@export var fighter_reward_cap := 40
@export var loot_loose_value := 15
@export var loot_chest_value := 40
@export var loot_stash_value := 65
@export var loot_treasure_value := 100
## Per-arena loot budget = (loot_budget_base + loot_budget_per_player × players) × (1 ± variation).
@export var loot_budget_base := 80
@export var loot_budget_per_player := 30
@export_range(0.0, 0.9, 0.01) var loot_budget_variation := 0.25
## PBZ-109 (generation.md "Loot"): an arena's planned special items before the loose pickups fill
## its budget: a parkour treasure with this chance, up to this many hidden stashes, one to this many
## chests (or lockers).
@export_range(0.0, 1.0, 0.01) var loot_treasure_chance := 0.6
@export_range(0, 8, 1) var loot_max_stashes := 2
@export_range(0, 8, 1) var loot_max_chests := 2

@export_group("Presentation")
@export_range(0.01, 2.0, 0.01, "suffix:s") var hitmarker_seconds := 0.15
@export_range(0.1, 10.0, 0.1, "suffix:s") var announcement_seconds := 1.5
@export_range(1.0, 600.0, 1.0, "suffix:s") var decal_hold_seconds := 30.0
@export_range(1.0, 600.0, 1.0, "suffix:s") var decal_fade_end_seconds := 60.0
## Active paint decal budget per graphics quality (low, medium, high).
@export var decal_budgets: PackedInt32Array = [256, 512, 1024]

## PBZ-074: every configuration value that changes what the generator builds, for the generation
## profile digest (GenProfile): a saved seed reproduces only while it matches (GEN-03). Each
## generation task that reads a configuration value adds it here.
func generation_values() -> Dictionary:
	return {attempts = generation_attempts, work_budget = generation_work_budget,
		size_weights = [size_weights_2, size_weights_3_4, size_weights_5_6, size_weights_7_8],
		size_diameters = size_diameters, size_diameter_step = size_diameter_step, biome_weights = biome_weights,
		topology_weights = topology_weights, lava_chance = lava_chance, lava_max_pools = lava_max_pools,
		ice_chance = ice_chance, ice_snow_chance = ice_snow_chance, ice_max_patches = ice_max_patches,
		water_chance = water_chance, water_max_pools = water_max_pools,
		wind_chance = wind_chance, wind_max_zones = wind_max_zones, fan_chance = fan_chance, fan_max_units = fan_max_units,
		force_range = fan_acceleration_range, pad_chance = pad_chance, pad_max_units = pad_max_units,
		pad_speed_range = launch_pad_speed_range, platform_chance = platform_chance, platform_max_units = platform_max_units,
		platform_speed_range = moving_platform_speed_range, platform_dwell = platform_dwell_seconds,
		collapse_chance = collapse_chance, collapse_max_units = collapse_max_units, collapse_timer_share = collapse_timer_share,
		collapse_up_range = collapse_up_range, collapse_warning = collapse_warning_seconds, collapse_reset = collapse_reset_seconds,
		portal_chance = portal_chance, portal_max_groups = portal_max_groups, portal_ring_share = portal_ring_share,
		portal_heavy_chance = portal_heavy_chance, portal_heavy_groups = portal_heavy_groups,
		objective_mode_weights = objective_mode_weights, multiple_zone_count = [multiple_zone_count.x, multiple_zone_count.y],
		sequential_zone_count = sequential_zone_count, sequential_zone_seconds = sequential_zone_seconds, hill_radius = hill_radius,
		hill_radius_per_player = hill_radius_per_player, hill_min_radius = hill_min_radius, elevated_hill_chance = elevated_hill_chance,
		gravity_multipliers = gravity_multipliers, gravity_weights = gravity_weights, movement = reach_movement(),
		loot_values = [loot_loose_value, loot_chest_value, loot_stash_value, loot_treasure_value],
		loot_budget = [loot_budget_base, loot_budget_per_player, loot_budget_variation], loot_treasure_chance = loot_treasure_chance,
		loot_max_stashes = loot_max_stashes, loot_max_chests = loot_max_chests}


## PBZ-086: the movement the reachability model assumes (GenReach): base gait, gravity, jump and
## dodge, and the purchasable maximum (every jump and dodge charge at the highest jump height and
## the longest dodge). Part of the generation profile: route validation decides which candidate passes.
func reach_movement() -> Dictionary:
	const TOP := 1000  # beyond every capped level: the capped upgrades' maximum
	return {move_speed = move_speed, gravity = gravity, jump_speed = jump_speed, dodge_impulse = dodge_impulse,
		upgrade_jumps = jump_charges_at(TOP), upgrade_jump_speed = jump_speed_at(TOP),
		upgrade_dodges = dodge_charges_at(TOP), upgrade_dodge_impulse = dodge_impulse_at(TOP)}


func _init() -> void:
	if upgrades.is_empty():
		upgrades = default_upgrades()


## The BALANCE.md §5/§6 catalogue. Effects: MOVE_SPEED, KNOCKBACK, RESISTANCE, JUMP_HEIGHT,
## DODGE_DISTANCE, AIR_CONTROL, SLIDE_ACCELERATION and RELOAD_SPEED add effect_per_level × level
## to a factor of 1; DODGE_COOLDOWN multiplies by effect_per_level per level; charges add one per
## level; equipment levels index the equipment tables.
static func default_upgrades() -> Array[UpgradeSpec]:
	return [
		UpgradeSpec.make(BalanceIds.Upgrade.MOVE_SPEED, &"move_speed", "Movement Speed", 100, -1, 0.08),
		UpgradeSpec.make(BalanceIds.Upgrade.KNOCKBACK, &"knockback", "Knockback", 100, -1, 0.25),
		UpgradeSpec.make(BalanceIds.Upgrade.RESISTANCE, &"resistance", "Knockback Resistance", 100, -1, 0.25),
		UpgradeSpec.make(BalanceIds.Upgrade.JUMP_HEIGHT, &"jump_height", "Jump Height", 110, 4, 0.15),
		UpgradeSpec.make(BalanceIds.Upgrade.JUMP_CHARGES, &"jump_charges", "Extra Jump", 0, 2, 1.0, PackedInt32Array([180, 320])),
		UpgradeSpec.make(BalanceIds.Upgrade.DODGE_CHARGES, &"dodge_charges", "Extra Dodge", 0, 2, 1.0, PackedInt32Array([180, 320])),
		UpgradeSpec.make(BalanceIds.Upgrade.DODGE_DISTANCE, &"dodge_distance", "Dodge Distance", 100, 4, 0.12),
		UpgradeSpec.make(BalanceIds.Upgrade.DODGE_COOLDOWN, &"dodge_cooldown", "Dodge Recovery", 110, 4, 0.85),
		UpgradeSpec.make(BalanceIds.Upgrade.AIR_CONTROL, &"air_control", "Air Control", 80, 4, 0.15),
		UpgradeSpec.make(BalanceIds.Upgrade.SLIDE_ACCELERATION, &"slide_acceleration", "Slide Acceleration", 90, 4, 0.10),
		UpgradeSpec.make(BalanceIds.Upgrade.RELOAD_SPEED, &"reload_speed", "Reload Speed", 80, 4, 0.20),
		UpgradeSpec.make(BalanceIds.Upgrade.MARKER_TIER, &"marker_tier", "Marker", 0, 6, 0.0, PackedInt32Array([120, 200, 320, 480, 720, 1080])),
		UpgradeSpec.make(BalanceIds.Upgrade.HOPPER_CAPACITY, &"hopper_capacity", "Hopper Capacity", 0, 2, 0.0, PackedInt32Array([90, 160])),
		UpgradeSpec.make(BalanceIds.Upgrade.ELECTRIC_FEED, &"electric_feed", "Electric Hopper", 0, 1, 0.0, PackedInt32Array([220])),
		UpgradeSpec.make(BalanceIds.Upgrade.GAS_CAPACITY, &"gas_capacity", "Gas Tank", 0, 2, 0.0, PackedInt32Array([100, 180])),
		UpgradeSpec.make(BalanceIds.Upgrade.COMPRESSED_AIR, &"compressed_air", "Compressed Air", 0, 1, 0.0, PackedInt32Array([200])),
		UpgradeSpec.make(BalanceIds.Upgrade.BARREL_TIER, &"barrel_tier", "Barrel", 0, 4, 0.0, PackedInt32Array([80, 140, 230, 360])),
	]


func spec(id: BalanceIds.Upgrade) -> UpgradeSpec:
	for s in upgrades:
		if s != null and s.id == id:
			return s
	return null


func spec_by_key(key: StringName) -> UpgradeSpec:
	for s in upgrades:
		if s != null and s.key == key:
			return s
	return null


# --- Prices and purchase validation -----------------------------------------------------------

## Price of the purchase that raises `level` to level + 1 with the level formula
## ceil(base × multiplier^level), or -1 when it is not representable (negative level, nonfinite,
## above `limit`). PBZ-064 (ECO-09, safe arithmetic): exact by an integer recurrence
## (_exact_formula_price) whenever the multiplier has at most two decimals and every intermediate
## fits 64-bit integers, which covers every priceable level of the default configuration (1.5 up to
## the 10^9 money limit). Otherwise (a money limit far above the default with a long fraction) the
## checked floating-point value is used: within a relative 1e-12 of an integer it counts as that
## integer, else its ceiling, so it may differ from the exact ceiling by one at such magnitudes.
## BALANCE.md §6 example: 100, 150, 225, 338, 507, 760. Never negative, overflowed or nonfinite.
static func formula_price(base: int, multiplier: float, level: int, limit: int) -> int:
	if level < 0 or base < 0 or limit < 0 or not is_finite(multiplier) or multiplier < 1.0:
		return -1
	if base == 0:
		return 0
	if multiplier > 1.0 and log(float(base)) + float(level) * log(multiplier) > log(float(limit)) + 1e-9:
		return -1
	var exact := _exact_formula_price(base, multiplier, level, limit)
	if exact != PRICE_NOT_EXACT:
		return exact
	var value := float(base) * pow(multiplier, float(level))
	if not is_finite(value) or value > float(limit):
		return -1
	var nearest := roundf(value)
	if absf(value - nearest) <= 1e-12 * maxf(1.0, value):
		return int(nearest)
	return ceili(value)


const PRICE_NOT_EXACT := -2
const _INT_MAX := 9223372036854775807


## PBZ-064: ceil(base × (num/den)^level) for a multiplier of at most two decimals (num/den reduced
## from multiplier × 100), by the recurrence whole + frac/den^k → (whole + frac/den^k) × num/den
## with exact integers; -1 above `limit`; PRICE_NOT_EXACT when the multiplier has more decimals or
## an intermediate would leave 64-bit integers. At most ~62 steps (den^k doubles at least) or ~50
## (den = 1: whole grows past the limit), so the loop is bounded.
static func _exact_formula_price(base: int, multiplier: float, level: int, limit: int) -> int:
	var num := roundi(multiplier * 100.0)
	if absf(float(num) / 100.0 - multiplier) > 1e-9 or num < 100:
		return PRICE_NOT_EXACT
	var den := 100
	var divisor := _gcd(num, den)
	num /= divisor
	den /= divisor
	if num == den:
		return base if base <= limit else -1
	var whole := base
	var frac := 0  # the fractional part is frac / scale, scale = den^k
	var scale := 1
	for _k in level:
		if scale > _INT_MAX / (den + num) or whole > _INT_MAX / num:
			return PRICE_NOT_EXACT
		var product := whole * num
		var next_scale := scale * den
		var f := (product % den) * scale + frac * num
		whole = product / den + f / next_scale
		frac = f % next_scale
		scale = next_scale
		if whole > limit:
			return -1
	if whole > limit or (whole == limit and frac > 0):
		return -1
	return whole + (1 if frac > 0 else 0)


static func _gcd(a: int, b: int) -> int:
	while b != 0:
		var t := a % b
		a = b
		b = t
	return absi(a)


## Price of the next purchase of `id` from `level`, or -1 (unknown, maxed or unrepresentable).
func next_price(id: BalanceIds.Upgrade, level: int) -> int:
	var s := spec(id)
	if s == null or level < 0 or (not s.uncapped() and level >= s.max_level):
		return -1
	if not s.tier_prices.is_empty():
		return s.tier_prices[level] if level < s.tier_prices.size() else -1
	return formula_price(s.base_price, price_multiplier, level, money_limit)


## Host-side check of one purchase (EQ-11): the requested upgrade, the buyer's current level and
## wallet. Returns BalanceIds.Refusal.OK or the reason; never changes anything.
func purchase_refusal(id: int, level: int, wallet: int) -> BalanceIds.Refusal:
	var s := spec(id as BalanceIds.Upgrade)
	if s == null or id == BalanceIds.Upgrade.NONE:
		return BalanceIds.Refusal.UNKNOWN_UPGRADE
	if level < 0:
		return BalanceIds.Refusal.INVALID_LEVEL
	if not s.uncapped() and level >= s.max_level:
		return BalanceIds.Refusal.MAXED
	var price := next_price(s.id, level)
	if price < 0:
		return BalanceIds.Refusal.UNREPRESENTABLE
	if saturated(s.id, level + 1):
		return BalanceIds.Refusal.SATURATED
	if wallet < price:
		return BalanceIds.Refusal.UNAFFORDABLE
	return BalanceIds.Refusal.OK


## Host-side check of one purchase request (PBZ-063, ECO-10, EQ-11). The buyer names the level it
## buys from (`from_level`, what its shop showed); the host compares it with the buyer's
## authoritative `owned_level`. Purchases are sequential: only the next level of an upgrade can be
## bought, one at a time, so a skipped tier and a stale or repeated request (the level has already
## moved) are refused (NOT_NEXT_LEVEL) before the catalogue limit and the price (purchase_refusal).
## There are no prerequisites across upgrades: BALANCE.md §5 makes capacity, feed and propellant
## purchases independent ("capacity can be increased before or after conversion"); the marker and
## feed bottleneck is shown by the shop (fire_rate), not enforced. Never changes anything.
func request_refusal(id: int, owned_level: int, from_level: int, wallet: int) -> BalanceIds.Refusal:
	var s := spec(id as BalanceIds.Upgrade)
	if s == null or id == BalanceIds.Upgrade.NONE:
		return BalanceIds.Refusal.UNKNOWN_UPGRADE
	if owned_level < 0 or from_level < 0:
		return BalanceIds.Refusal.INVALID_LEVEL
	if from_level != owned_level:
		return BalanceIds.Refusal.NOT_NEXT_LEVEL
	return purchase_refusal(id, owned_level, wallet)


## True when `level` of an uncapped statistic would exceed the safety envelope (MOV-12).
func saturated(id: BalanceIds.Upgrade, level: int) -> bool:
	match id:
		BalanceIds.Upgrade.MOVE_SPEED:
			return not is_finite(move_speed_at(level)) or move_speed_at(level) > max_safe_speed
		BalanceIds.Upgrade.KNOCKBACK:
			return not is_finite(impact_delta_v(level, 0)) or impact_delta_v(level, 0) > max_impact_delta_v
		BalanceIds.Upgrade.RESISTANCE:
			return not is_finite(resistance_factor(level)) or resistance_factor(level) <= 0.0
	return false


# --- Derived values (one definition for simulation, shop and tests) ---------------------------

func _effect(id: BalanceIds.Upgrade) -> float:
	var s := spec(id)
	return s.effect_per_level if s != null else 0.0


func _capped_level(id: BalanceIds.Upgrade, level: int) -> int:
	var s := spec(id)
	var l := maxi(level, 0)
	return mini(l, s.max_level) if s != null and not s.uncapped() else l


## Ground speed at a movement speed level: move_speed × (1 + effect × level). Uncapped.
func move_speed_at(level: int) -> float:
	return move_speed * (1.0 + _effect(BalanceIds.Upgrade.MOVE_SPEED) * float(maxi(level, 0)))


func outgoing_factor(level: int) -> float:
	return 1.0 + _effect(BalanceIds.Upgrade.KNOCKBACK) * float(maxi(level, 0))


## Never zero: resistance gives diminishing reductions, never immunity (BALANCE.md §4).
func resistance_factor(level: int) -> float:
	return 1.0 / (1.0 + _effect(BalanceIds.Upgrade.RESISTANCE) * float(maxi(level, 0)))


## Velocity change of one impact: base × outgoing(attacker) × resistance(defender), before the
## safety envelope (safe_impact_delta_v).
func impact_delta_v(attacker_level: int, defender_level: int) -> float:
	return base_impact_delta_v * outgoing_factor(attacker_level) * resistance_factor(defender_level)


func safe_impact_delta_v(attacker_level: int, defender_level: int) -> float:
	var v := impact_delta_v(attacker_level, defender_level)
	return clampf(v, 0.0, max_impact_delta_v) if is_finite(v) else 0.0


## PBZ-024: the velocity change of one impact: the normalized actual incoming direction (3D, never
## replaced by camera facing) × safe_impact_delta_v. Zero for an invalid direction.
func impact_velocity(direction: Vector3, attacker_level: int, defender_level: int) -> Vector3:
	if not direction.is_finite() or direction.length_squared() < 0.000001:
		return Vector3.ZERO
	return direction.normalized() * safe_impact_delta_v(attacker_level, defender_level)


## Jump launch speed: jump_speed × sqrt(1 + effect × level) (height grows by effect per level).
func jump_speed_at(level: int) -> float:
	return jump_speed * sqrt(1.0 + _effect(BalanceIds.Upgrade.JUMP_HEIGHT) * float(_capped_level(BalanceIds.Upgrade.JUMP_HEIGHT, level)))


func jump_charges_at(level: int) -> int:
	return start_jump_charges + _capped_level(BalanceIds.Upgrade.JUMP_CHARGES, level)


func dodge_charges_at(level: int) -> int:
	return start_dodge_charges + _capped_level(BalanceIds.Upgrade.DODGE_CHARGES, level)


func dodge_impulse_at(level: int) -> float:
	return dodge_impulse * (1.0 + _effect(BalanceIds.Upgrade.DODGE_DISTANCE) * float(_capped_level(BalanceIds.Upgrade.DODGE_DISTANCE, level)))


## Seconds to recover one dodge charge: dodge_cooldown × effect^level.
func dodge_cooldown_at(level: int) -> float:
	return dodge_cooldown * pow(_effect(BalanceIds.Upgrade.DODGE_COOLDOWN), float(_capped_level(BalanceIds.Upgrade.DODGE_COOLDOWN, level)))


func air_acceleration_at(level: int) -> float:
	return air_acceleration * (1.0 + _effect(BalanceIds.Upgrade.AIR_CONTROL) * float(_capped_level(BalanceIds.Upgrade.AIR_CONTROL, level)))


func slope_factor_at(level: int) -> float:
	return slope_acceleration_factor * (1.0 + _effect(BalanceIds.Upgrade.SLIDE_ACCELERATION) * float(_capped_level(BalanceIds.Upgrade.SLIDE_ACCELERATION, level)))


## Reload duration of a hopper capacity tier at a reload speed level: base / (1 + effect × level).
func reload_seconds_at(capacity_tier: int, level: int) -> float:
	var base := hopper_reload_seconds[clampi(capacity_tier, 0, hopper_reload_seconds.size() - 1)]
	return base / (1.0 + _effect(BalanceIds.Upgrade.RELOAD_SPEED) * float(_capped_level(BalanceIds.Upgrade.RELOAD_SPEED, level)))


func hopper_capacity_at(tier: int) -> int:
	return hopper_capacities[clampi(tier, 0, hopper_capacities.size() - 1)]


func gas_capacity_at(tier: int) -> int:
	return gas_capacities[clampi(tier, 0, gas_capacities.size() - 1)]


func barrel_speed_at(tier: int) -> float:
	return barrel_speeds[clampi(tier, 0, barrel_speeds.size() - 1)]


func marker_rate_at(tier: int) -> float:
	return marker_rates[clampi(tier, 0, marker_rates.size() - 1)]


## Effective shots per second: the lower of the marker rate and the hopper feed rate.
func fire_rate(marker_tier: int, electric: bool) -> float:
	return minf(marker_rate_at(marker_tier), electric_feed_rate if electric else gravity_feed_rate)


## A velocity inside the safety envelope: nonfinite becomes zero, longer than max_safe_speed is
## scaled to it (the caller logs a diagnostic when the result differs).
func safe_velocity(v: Vector3) -> Vector3:
	if not v.is_finite():
		return Vector3.ZERO
	var length := v.length()
	return v * (max_safe_speed / length) if length > max_safe_speed else v


func aura_tier_for(units: int) -> BalanceIds.AuraTier:
	var tier := 0
	for i in aura_thresholds.size():
		if units >= aura_thresholds[i]:
			tier = i
	return tier as BalanceIds.AuraTier


func aura_tier_name(tier: int) -> String:
	return aura_tier_names[clampi(tier, 0, aura_tier_names.size() - 1)]


func bounty_for(tier: int) -> int:
	return aura_bounties[clampi(tier, 0, aura_bounties.size() - 1)]


func score_for(event: BalanceIds.ScoreEvent) -> int:
	match event:
		BalanceIds.ScoreEvent.HIT: return score_hit
		BalanceIds.ScoreEvent.HEADSHOT_BONUS: return score_headshot_bonus
		BalanceIds.ScoreEvent.DOUBLE_HIT: return score_double_hit
		BalanceIds.ScoreEvent.TRIPLE_HIT: return score_triple_hit
		BalanceIds.ScoreEvent.DOUBLE_HEADSHOT: return score_double_headshot
		BalanceIds.ScoreEvent.DIRECT_ELIMINATION: return score_direct_elimination
		BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION: return score_environmental_elimination
		BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL: return score_objective_removal
		BalanceIds.ScoreEvent.DOUBLE_KILL: return score_double_kill
		BalanceIds.ScoreEvent.TRIPLE_KILL: return score_triple_kill
		BalanceIds.ScoreEvent.OBJECTIVE_SECOND: return score_objective_second
	return 0  # SHUTDOWN depends on the victim's tier: bounty_for()


func loot_value(source: BalanceIds.Reward) -> int:
	match source:
		BalanceIds.Reward.LOOT_LOOSE: return loot_loose_value
		BalanceIds.Reward.LOOT_CHEST: return loot_chest_value
		BalanceIds.Reward.LOOT_STASH: return loot_stash_value
		BalanceIds.Reward.LOOT_TREASURE: return loot_treasure_value
	return 0


## Loot budget of one arena; `unit` in [0, 1] comes from the arena's deterministic generator.
func loot_budget(players: int, unit: float) -> int:
	return loot_budget_for(loot_budget_base, loot_budget_per_player, loot_budget_variation, players, unit)


## PBZ-109: the loot budget's formula for the generator (which reads its profile values, not this
## resource): (base + per_player × players) × (1 + variation × (2 × unit − 1)), never negative.
static func loot_budget_for(base: int, per_player: int, variation: float, players: int, unit: float) -> int:
	var sum := float(base + per_player * maxi(players, 0))
	return maxi(0, roundi(sum * (1.0 + variation * (2.0 * clampf(unit, 0.0, 1.0) - 1.0))))


func fighter_reward(eligible_combat_score: int) -> int:
	return clampi(maxi(eligible_combat_score, 0) / fighter_score_divisor, 0, fighter_reward_cap)


# --- Validation and identity -------------------------------------------------------------------

## Every problem of this configuration (empty = valid). Checked at load (Balance.active()) and by
## unit tests; an invalid file falls back to the built-in defaults with an error.
func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	for prop in get_property_list():
		if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (prop.usage & PROPERTY_USAGE_STORAGE):
			continue
		var value: Variant = get(prop.name)
		if value is float and not is_finite(value):
			errors.append("%s is not finite" % prop.name)
		elif (value is float or value is int) and value < 0:
			errors.append("%s is negative" % prop.name)
		elif value is PackedFloat64Array:
			for x: float in value:
				if not is_finite(x) or x < 0.0:
					errors.append("%s has an invalid entry" % prop.name)
					break
		elif value is PackedInt32Array:
			for x: int in value:
				if x < 0:
					errors.append("%s has a negative entry" % prop.name)
					break
		elif value is Vector2 and (not (value as Vector2).is_finite() or value.x < 0.0 or value.x > value.y):
			errors.append("%s is not a valid range" % prop.name)
		elif value is Vector2i and (value.x < 1 or value.x > value.y):
			errors.append("%s is not a valid range" % prop.name)
	if round_seconds <= 0.0 or move_speed <= 0.0 or gravity <= 0.0 or jump_speed <= 0.0 or dodge_cooldown <= 0.0:
		errors.append("round, speed, gravity, jump and dodge cooldown must be positive")
	if launch_pad_vertical_rise <= 0.0 or sqrt(2.0 * gravity * launch_pad_vertical_rise) > FeatureKit.MAX_LAUNCH:
		errors.append("launch_pad_vertical_rise must give a positive upward speed within the launch safety limit")
	if crouch_speed > move_speed:
		errors.append("crouch_speed above move_speed")
	var fastest_projectile := barrel_speeds[barrel_speeds.size() - 1] if not barrel_speeds.is_empty() else 0.0
	if max_safe_speed <= move_speed or max_safe_speed <= fastest_projectile:
		errors.append("max_safe_speed must exceed the base movement and projectile speeds")
	if max_impact_delta_v < base_impact_delta_v:
		errors.append("max_impact_delta_v below base_impact_delta_v")
	if money_limit < 1000 or money_limit > 1000000000000000:
		errors.append("money_limit out of range")
	if decal_fade_end_seconds < decal_hold_seconds:
		errors.append("decal fade ends before the hold")
	if decal_budgets.size() != 3 or Array(decal_budgets).any(func(n: int) -> bool: return n < 1 or n > 4096):
		errors.append("decal_budgets needs three budgets (low, medium, high) between 1 and 4096")
	if co2_puff_seconds <= 0.0 or co2_puff_intensity > 1.0 or co2_cloud_max > 1.0:
		errors.append("CO2 puff duration must be positive, puff and cloud intensities at most 1")
	if not is_finite(projectile_radius) or projectile_radius < 0.0 or projectile_radius > 0.1:
		errors.append("projectile_radius must be between 0 and 0.1 m")
	_check_table(errors, "gravity", gravity_multipliers.size(), gravity_weights.size())
	_check_weights(errors, "gravity_weights", gravity_weights)
	if not gravity_multipliers.has(1.0):
		errors.append("gravity_multipliers must include 1.0")
	_check_weights(errors, "objective_mode_weights", objective_mode_weights)
	for table: Array in [["size_weights_2", size_weights_2], ["size_weights_3_4", size_weights_3_4],
			["size_weights_5_6", size_weights_5_6], ["size_weights_7_8", size_weights_7_8]]:
		_check_weights(errors, table[0], table[1])
		if (table[1] as PackedFloat64Array).size() != BalanceIds.SizeClass.size():
			errors.append("%s needs one weight per size class" % table[0])
	_check_ascending(errors, "size_diameters", size_diameters, true)
	if size_diameters.size() != BalanceIds.SizeClass.size() + 1:
		errors.append("size_diameters needs one boundary more than there are size classes")
	if size_diameter_step <= 0.0:
		errors.append("size_diameter_step must be positive")
	_check_weights(errors, "biome_weights", biome_weights)
	if biome_weights.size() != BalanceIds.Biome.size():
		errors.append("biome_weights needs one weight per biome")
	_check_weights(errors, "topology_weights", topology_weights)
	if topology_weights.size() != BalanceIds.Topology.size():
		errors.append("topology_weights needs one weight per topology family")
	if not is_finite(lava_chance) or lava_chance < 0.0 or lava_chance > 1.0:
		errors.append("lava_chance must be between 0 and 1")
	if lava_max_pools < 0 or lava_max_pools > 16:
		errors.append("lava_max_pools must be between 0 and 16")
	for chance_key: String in ["ice_chance", "ice_snow_chance", "water_chance", "wind_chance", "fan_chance", "pad_chance", "platform_chance",
			"collapse_chance", "collapse_timer_share", "portal_chance", "portal_ring_share", "portal_heavy_chance", "elevated_hill_chance"]:
		var value := float(get(chance_key))
		if not is_finite(value) or value < 0.0 or value > 1.0:
			errors.append("%s must be between 0 and 1" % chance_key)
	if (not fan_acceleration_range.is_finite() or fan_acceleration_range.x <= 0.0 or fan_acceleration_range.y < fan_acceleration_range.x
			or fan_acceleration_range.y > FeatureKit.MAX_STRENGTH):
		errors.append("fan_acceleration_range must be finite with 0 < minimum <= maximum <= %d" % int(FeatureKit.MAX_STRENGTH))
	if (not launch_pad_speed_range.is_finite() or launch_pad_speed_range.x <= 0.0 or launch_pad_speed_range.y < launch_pad_speed_range.x
			or launch_pad_speed_range.y > FeatureKit.MAX_LAUNCH):
		errors.append("launch_pad_speed_range must be finite with 0 < minimum <= maximum <= %d" % int(FeatureKit.MAX_LAUNCH))
	if (not moving_platform_speed_range.is_finite() or moving_platform_speed_range.x <= 0.0
			or moving_platform_speed_range.y < moving_platform_speed_range.x or moving_platform_speed_range.y > FeatureKit.MAX_PLATFORM_SPEED):
		errors.append("moving_platform_speed_range must be finite with 0 < minimum <= maximum <= %d" % int(FeatureKit.MAX_PLATFORM_SPEED))
	if portal_max_groups < 0 or portal_max_groups * GenPortalStage.RING_SIZE > FeatureKit.MAX_PORTALS:
		errors.append("portal_max_groups must be between 0 and %d" % floori(float(FeatureKit.MAX_PORTALS) / GenPortalStage.RING_SIZE))
	if portal_heavy_groups < 0 or portal_heavy_groups * GenPortalStage.RING_SIZE > FeatureKit.MAX_PORTALS:
		errors.append("portal_heavy_groups must be between 0 and %d" % floori(float(FeatureKit.MAX_PORTALS) / GenPortalStage.RING_SIZE))
	if not is_finite(platform_dwell_seconds) or platform_dwell_seconds < 0.0 or platform_dwell_seconds > 10.0:
		errors.append("platform_dwell_seconds must be between 0 and 10")
	if not is_finite(collapse_warning_seconds) or collapse_warning_seconds < 0.0 or collapse_warning_seconds > FeatureKit.MAX_COLLAPSE_WARNING:
		errors.append("collapse_warning_seconds must be between 0 and %d" % int(FeatureKit.MAX_COLLAPSE_WARNING))
	if not is_finite(collapse_reset_seconds) or collapse_reset_seconds < 0.0 or collapse_reset_seconds > FeatureKit.MAX_COLLAPSE_RESET:
		errors.append("collapse_reset_seconds must be between 0 and %d" % int(FeatureKit.MAX_COLLAPSE_RESET))
	if (not collapse_up_range.is_finite() or collapse_up_range.x < FeatureKit.MIN_COLLAPSE_UP or collapse_up_range.y < collapse_up_range.x
			or collapse_up_range.y > FeatureKit.MAX_COLLAPSE_TIME):
		errors.append("collapse_up_range must be finite with %.1f <= minimum <= maximum <= %d" % [FeatureKit.MIN_COLLAPSE_UP,
			int(FeatureKit.MAX_COLLAPSE_TIME)])
	for count_key: String in ["ice_max_patches", "water_max_pools", "wind_max_zones", "fan_max_units", "pad_max_units", "platform_max_units",
			"collapse_max_units"]:
		var count := int(get(count_key))
		if count < 0 or count > 16:
			errors.append("%s must be between 0 and 16" % count_key)
	if objective_mode_weights.size() != BalanceIds.ObjectiveMode.size():
		errors.append("objective_mode_weights needs one weight per objective mode")
	if multiple_zone_count.x < 2 or multiple_zone_count.y < multiple_zone_count.x or multiple_zone_count.y > ObjectiveKit.MAX_ZONES:
		errors.append("multiple_zone_count must satisfy 2 <= minimum <= maximum <= %d" % ObjectiveKit.MAX_ZONES)
	if sequential_zone_count < 2 or sequential_zone_count > ObjectiveKit.MAX_ZONES:
		errors.append("sequential_zone_count must be between 2 and %d" % ObjectiveKit.MAX_ZONES)
	if not is_finite(sequential_zone_seconds) or sequential_zone_seconds < 5.0 or sequential_zone_seconds > ObjectiveKit.MAX_PERIOD:
		errors.append("sequential_zone_seconds must be between 5 and %d" % int(ObjectiveKit.MAX_PERIOD))
	if not is_finite(removal_max_push_angle) or removal_max_push_angle < 90.0 or removal_max_push_angle > 180.0:
		errors.append("removal_max_push_angle must be between 90 and 180")
	if not is_finite(relocation_warning_seconds) or relocation_warning_seconds < 0.0 or relocation_warning_seconds > ObjectiveKit.MAX_PERIOD:
		errors.append("relocation_warning_seconds must be between 0 and %d" % int(ObjectiveKit.MAX_PERIOD))
	if (not is_finite(loot_treasure_chance) or loot_treasure_chance < 0.0 or loot_treasure_chance > 1.0 or loot_max_stashes < 0
			or loot_max_stashes > 8 or loot_max_chests < 0 or loot_max_chests > 8 or not is_finite(loot_budget_variation)
			or loot_budget_variation < 0.0 or loot_budget_variation > 0.9 or loot_budget_base < 0 or loot_budget_per_player < 0
			or mini(mini(loot_loose_value, loot_chest_value), mini(loot_stash_value, loot_treasure_value)) < 0
			or maxi(maxi(loot_loose_value, loot_chest_value), maxi(loot_stash_value, loot_treasure_value)) > LootKit.MAX_VALUE):
		errors.append("loot plan out of range (treasure chance 0–1, 0–8 stashes and chests, budget variation 0–0.9, no negative budget, values 0–%d)"
			% LootKit.MAX_VALUE)
	if (not is_finite(hill_radius) or not is_finite(hill_min_radius) or not is_finite(hill_radius_per_player) or hill_min_radius < 0.5
			or hill_radius < hill_min_radius or hill_radius_per_player < 0.0
			or hill_radius + hill_radius_per_player * 6.0 > ObjectiveKit.MAX_RADIUS):  # eight players: six beyond two
		errors.append("hill radii must satisfy 0.5 <= hill_min_radius <= hill_radius, a non-negative growth per player and at most %d m"
			% int(ObjectiveKit.MAX_RADIUS))
	_check_ascending(errors, "marker_rates", marker_rates, true)
	_check_ascending(errors, "barrel_speeds", barrel_speeds, true)
	_check_ascending_int(errors, "hopper_capacities", hopper_capacities)
	_check_ascending_int(errors, "gas_capacities", gas_capacities)
	_check_table(errors, "hopper reload", hopper_capacities.size(), hopper_reload_seconds.size())
	if electric_feed_rate < gravity_feed_rate:
		errors.append("electric feed slower than gravity feed")
	if aura_tier_names.size() != BalanceIds.AuraTier.size() or aura_thresholds.size() != BalanceIds.AuraTier.size() \
			or aura_bounties.size() != BalanceIds.AuraTier.size():
		errors.append("aura tables need one entry per aura tier")
	elif aura_thresholds[0] != 0:
		errors.append("aura_thresholds must start at 0")
	_check_ascending_int(errors, "aura_thresholds", aura_thresholds)
	if fighter_score_divisor < 1:
		errors.append("fighter_score_divisor must be at least 1")
	_validate_upgrades(errors)
	return errors


func _validate_upgrades(errors: PackedStringArray) -> void:
	var ids := {}
	var keys := {}
	for s in upgrades:
		if s == null or s.id == BalanceIds.Upgrade.NONE or s.key == &"":
			errors.append("upgrade entry without id or key")
			continue
		if ids.has(s.id) or keys.has(s.key):
			errors.append("duplicate upgrade %s" % s.key)
		ids[s.id] = true
		keys[s.key] = true
		if s.base_price < 0 or not is_finite(s.effect_per_level) or s.effect_per_level < 0.0:
			errors.append("upgrade %s has a negative price or effect" % s.key)
		if s.uncapped() and not s.tier_prices.is_empty():
			errors.append("uncapped upgrade %s cannot use tier prices" % s.key)
		if not s.uncapped() and not s.tier_prices.is_empty() and s.tier_prices.size() != s.max_level:
			errors.append("upgrade %s needs one tier price per level" % s.key)
		for p in s.tier_prices:
			if p <= 0:
				errors.append("upgrade %s has a non-positive tier price" % s.key)
				break
		if s.tier_prices.is_empty() and s.base_price <= 0:
			errors.append("upgrade %s has no price" % s.key)
	for id: int in BalanceIds.Upgrade.values():
		if id != BalanceIds.Upgrade.NONE and not ids.has(id):
			errors.append("upgrade %s missing from the catalogue" % BalanceIds.Upgrade.find_key(id))
	var tables := {
		BalanceIds.Upgrade.MARKER_TIER: marker_rates.size(), BalanceIds.Upgrade.HOPPER_CAPACITY: hopper_capacities.size(),
		BalanceIds.Upgrade.GAS_CAPACITY: gas_capacities.size(), BalanceIds.Upgrade.BARREL_TIER: barrel_speeds.size(),
	}
	for id: BalanceIds.Upgrade in tables:
		var s := spec(id)
		if s != null and s.max_level + 1 != int(tables[id]):
			errors.append("upgrade %s levels do not match its equipment table" % s.key)
	for id: BalanceIds.Upgrade in [BalanceIds.Upgrade.JUMP_CHARGES, BalanceIds.Upgrade.DODGE_CHARGES]:
		var s := spec(id)
		var start := start_jump_charges if id == BalanceIds.Upgrade.JUMP_CHARGES else start_dodge_charges
		if s != null and start + s.max_level > 3:
			errors.append("%s would exceed three charges" % s.key)
	var cooldown := spec(BalanceIds.Upgrade.DODGE_COOLDOWN)
	if cooldown != null and (cooldown.effect_per_level <= 0.0 or cooldown.effect_per_level > 1.0):
		errors.append("dodge cooldown multiplier must be in (0, 1]")


static func _check_table(errors: PackedStringArray, label: String, a: int, b: int) -> void:
	if a == 0 or a != b:
		errors.append("%s tables differ in length or are empty" % label)


static func _check_weights(errors: PackedStringArray, label: String, weights: PackedFloat64Array) -> void:
	var total := 0.0
	for w in weights:
		total += w
	if weights.is_empty() or total <= 0.0:
		errors.append("%s must have a positive total" % label)


static func _check_ascending(errors: PackedStringArray, label: String, values: PackedFloat64Array, positive: bool) -> void:
	if values.is_empty():
		errors.append("%s is empty" % label)
		return
	for i in values.size():
		if (positive and values[i] <= 0.0) or (i > 0 and values[i] <= values[i - 1]):
			errors.append("%s must be positive and strictly ascending" % label)
			return


static func _check_ascending_int(errors: PackedStringArray, label: String, values: PackedInt32Array) -> void:
	if values.is_empty():
		errors.append("%s is empty" % label)
		return
	for i in range(1, values.size()):
		if values[i] <= values[i - 1]:
			errors.append("%s must be strictly ascending" % label)
			return


## Canonical text of every stored value, in name order (fingerprint input).
func canonical() -> String:
	var parts := PackedStringArray()
	var names := PackedStringArray()
	for prop in get_property_list():
		if (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) and (prop.usage & PROPERTY_USAGE_STORAGE):
			names.append(prop.name)
	names.sort()
	for name in names:
		var value: Variant = get(name)
		if name == "upgrades":
			var specs := PackedStringArray()
			for s in upgrades:
				specs.append(s.canonical() if s != null else "null")
			parts.append("upgrades=[%s]" % ";".join(specs))
		else:
			parts.append("%s=%s" % [name, var_to_str(value)])
	return "\n".join(parts)


## Stable 12-hex-digit identity of this configuration's values. Builds with different balance
## values refuse each other in the join handshake even when their network protocol matches.
func fingerprint() -> String:
	return canonical().sha256_text().left(12)
