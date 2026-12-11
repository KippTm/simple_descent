package structs

// -----------------------------------------------------------------------------
// Entities (Structure of Arrays Ready)
// -----------------------------------------------------------------------------

Enemy_Kind :: enum u8 {
	Basic_Chaser,   // Tier 1 (Base)
	Fast_Stalker,   // Tier 2
	Ranged_Shooter, // Tier 3
	Heavy_Brute,    // Tier 4
	Elite_Vanguard, // Tier 5
	Boss,           // Tier 6
}

Enemy_Def :: struct {
	kind:             Enemy_Kind,
	name:             cstring,
	tier:             int,
	base_hp:          f32,
	base_damage:      f32,
	base_speed:       f32,
	speed_jitter:     f32,
	radius:           f32,
	xp_reward:        f32,
	min_wave:         int,
	aggro_range:      f32, // Max distance at which the enemy detects and moves toward the player
	preferred_range:  f32, // > 0: ranged enemy tries to hold this distance
	attack_range:     f32, // Max distance to fire ranged bolts
	attack_cooldown:  f32, // Seconds between ranged attacks (0 = melee only)
	projectile_speed: f32,
	projectile_count: int,
}

ENEMY_DEFS := [Enemy_Kind]Enemy_Def {
	.Basic_Chaser = {
		kind             = .Basic_Chaser,
		name             = "Basic Chaser",
		tier             = 1,
		base_hp          = 40.0,
		base_damage      = 12.0,
		base_speed       = 145.0,
		speed_jitter     = 10.0,
		radius           = 16.0,
		xp_reward        = 2.0,
		min_wave         = 1,
		aggro_range      = 380.0,
	},
	.Fast_Stalker = {
		kind             = .Fast_Stalker,
		name             = "Fast Stalker",
		tier             = 2,
		base_hp          = 60.0,
		base_damage      = 15.0,
		base_speed       = 198.0,
		speed_jitter     = 8.0,
		radius           = 17.0,
		xp_reward        = 3.2,
		min_wave         = 2,
		aggro_range      = 440.0,
	},
	.Ranged_Shooter = {
		kind             = .Ranged_Shooter,
		name             = "Ranged Shooter",
		tier             = 3,
		base_hp          = 85.0,
		base_damage      = 18.0,
		base_speed       = 135.0,
		speed_jitter     = 8.0,
		radius           = 18.0,
		xp_reward        = 4.5,
		min_wave         = 3,
		aggro_range      = 440.0,
		preferred_range  = 220.0,
		attack_range     = 360.0,
		attack_cooldown  = 2.1,
		projectile_speed = 260.0,
		projectile_count = 1,
	},
	.Heavy_Brute = {
		kind             = .Heavy_Brute,
		name             = "Heavy Brute",
		tier             = 4,
		base_hp          = 150.0,
		base_damage      = 24.0,
		base_speed       = 115.0,
		speed_jitter     = 6.0,
		radius           = 27.0,
		xp_reward        = 7.5,
		min_wave         = 4,
		aggro_range      = 360.0,
	},
	.Elite_Vanguard = {
		kind             = .Elite_Vanguard,
		name             = "Elite Vanguard",
		tier             = 5,
		base_hp          = 240.0,
		base_damage      = 30.0,
		base_speed       = 168.0,
		speed_jitter     = 6.0,
		radius           = 24.0,
		xp_reward        = 12.5,
		min_wave         = 6,
		aggro_range      = 460.0,
	},
	.Boss = {
		kind             = .Boss,
		name             = "Stage Boss",
		tier             = 6,
		base_hp          = 550.0,
		base_damage      = 38.0,
		base_speed       = 132.0,
		speed_jitter     = 4.0,
		radius           = 36.0,
		xp_reward        = 28.0,
		min_wave         = 5,
		aggro_range      = 520.0,
		attack_range     = 420.0,
		attack_cooldown  = 2.6,
		projectile_speed = 240.0,
		projectile_count = 3,
	},
}

// Very gentle per-wave enemy scaling multiplier.
// Wave 1 (or <= 1) is 1.0x (exact base stats).
// Each subsequent wave adds +2% HP/damage, +0.5% speed (capped at 1.5x), +6% aggro range (capped at 2.2x),
// +12% wave-clear heal (capped at 3.5x), and gently dampens per-kill XP so dense high-wave hordes don't snowball.
WAVE_STRENGTH_STEP  :: 0.02
WAVE_SPEED_STEP     :: 0.005
WAVE_SPEED_MULT_CAP :: 1.50
WAVE_AGGRO_STEP     :: 0.06
WAVE_AGGRO_MULT_CAP :: 2.20
WAVE_HEAL_STEP      :: 0.12
WAVE_HEAL_MULT_CAP  :: 3.50
WAVE_XP_DECAY_STEP  :: 0.075
WAVE_XP_MULT_FLOOR  :: 0.40

wave_strength_multiplier :: #force_inline proc(wave: int) -> f32 {
	return 1.0 + f32(WAVE_STRENGTH_STEP) * f32(max(wave - 1, 0))
}

wave_speed_multiplier :: #force_inline proc(wave: int) -> f32 {
	return min(1.0 + f32(WAVE_SPEED_STEP) * f32(max(wave - 1, 0)), f32(WAVE_SPEED_MULT_CAP))
}

wave_aggro_multiplier :: #force_inline proc(wave: int) -> f32 {
	return min(1.0 + f32(WAVE_AGGRO_STEP) * f32(max(wave - 1, 0)), f32(WAVE_AGGRO_MULT_CAP))
}

wave_heal_multiplier :: #force_inline proc(wave: int) -> f32 {
	return min(1.0 + f32(WAVE_HEAL_STEP) * f32(max(wave - 1, 0)), f32(WAVE_HEAL_MULT_CAP))
}

wave_clear_heal_amount :: #force_inline proc(wave: int) -> f32 {
	return f32(WAVE_CLEAR_HEAL) * wave_heal_multiplier(wave)
}

wave_xp_multiplier :: #force_inline proc(wave: int) -> f32 {
	w := max(wave - 1, 0)
	return max(1.0 / (1.0 + f32(WAVE_XP_DECAY_STEP) * f32(w)), f32(WAVE_XP_MULT_FLOOR))
}

Enemy :: struct {
	pos:                   [2]f32,
	vel:                   [2]f32,
	home_pos:              [2]f32,
	hp:                    f32,
	max_hp:                f32,
	damage:                f32,
	speed:                 f32,
	radius:                f32,
	kind:                  Enemy_Kind,
	spec_type:             Spec_Type,
	is_spire_guardian:     bool,
	spire_idx:             int, // Index into Game_State.spires (-1 if not a guardian)
	attack_timer:          f32,
	special_timer:         f32, // Primary elemental ability cooldown for specialized guardians
	utility_timer:         f32, // Secondary utility ability cooldown for specialized guardians
	dash_timer:            f32, // Active duration of guardian mobility utility (e.g. Fire Flame Dash)
	dash_dir:              [2]f32,
	dash_trail_timer:      f32,
	status_flags:          Status_Flags,
	burn_timer:            f32,
	slow_timer:            f32,
	crush_timer:           f32,
	hit_flash_timer:       f32,
	attack_anim_timer:     f32,
	facing_left:           bool,
	last_hit_ability_slot: int,
	last_query_stamp:      u32,
}

Hazard_Kind :: enum u8 {
	Fire_Trail,
	Fire_Blast,
	Water_Pool,
	Earth_Quake,
	Wind_Gust,
}

Ground_Hazard :: struct {
	kind:          Hazard_Kind,
	pos:           [2]f32,
	radius:        f32,
	damage:        f32,
	lifetime:      f32,
	max_lifetime:  f32,
	tick_timer:    f32,
	tick_interval: f32,
	ability_slot:  int, // >= 0 for player hazard, -1 for enemy hazard
	spec_type:     Spec_Type,
	is_hostile:    bool,
}

Element_Spire :: struct {
	pos:               [2]f32,
	radius:            f32,
	element:           Spec_Type,
	guardian_defeated: bool,
	claimed:           bool,
	discovered:        bool,
	deplete_timer:     f32,
}

Projectile_Kind :: enum u8 {
	Bolt,
	Returning_Knife,
	Mana_Orb,
	Enemy_Bolt,
	Enemy_Fireball,
}

Projectile :: struct {
	kind:           Projectile_Kind,
	pos:            [2]f32,
	vel:            [2]f32,
	radius:         f32,
	damage:         f32,
	lifetime:       f32,
	ability_slot:   int,
	spec_type:      Spec_Type,
	blast_radius:   f32,
	// Returning knife state
	returning:      bool,
	out_timer:      f32,
	return_speed:   f32,
	last_hit_enemy: i32,
	// Mana orb pulsing aura state
	aura_radius:    f32,
	pulse_timer:    f32,
	pulse_interval: f32,
}

Facing_Dir :: enum u8 {
	Right,
	Left,
	Down,
	Up,
}

Weapon_Kind :: enum u8 {
	Sword,
	Wand,
	Dagger,
}

Player :: struct {
	pos:                    [2]f32,
	vel:                    [2]f32,
	aim_dir:                [2]f32,
	facing_dir:             Facing_Dir,
	active_weapon:          Weapon_Kind,
	cast_anim_timer:        f32,
	melee_anim_timer:       f32,
	hurt_anim_timer:        f32,
	hp:                     f32,
	max_hp:                 f32,
	hp_regen:               f32,
	mana:                   f32,
	max_mana:               f32,
	mana_regen:             f32,
	speed:                  f32,
	radius:                 f32,
	invuln_timer:           f32,
	melee_swing_timer:      f32,
	melee_swing_pos:        [2]f32,
	melee_swing_dir:        [2]f32,
	melee_swing_range:      f32,
	melee_swing_half_angle: f32,
	melee_swing_slot:       int,
	stab_visual_timer:      f32,
	stab_origin:            [2]f32,
	stab_dir:               [2]f32,
	stab_range:             f32,
	stab_slot:              int,
	reflect_timer:          f32,
	reflect_slot:           int,
	lunge_timer:            f32,
	lunge_visual_timer:     f32,
	lunge_visual_pos:       [2]f32,
	lunge_dir:              [2]f32,
	lunge_speed:            f32,
	lunge_damage:           f32,
	lunge_range:            f32,
	lunge_slot:             int,
	lunge_hit_timer:        f32,
	nova_visual_timer:      f32,
	nova_visual_pos:        [2]f32,
	nova_visual_radius:     f32,
	nova_slot:              int,
	shield_hp:              f32,
	shield_max_hp:          f32,
	shield_timer:           f32,
	shield_slot:            int,
	dash_timer:             f32,
	dash_dir:               [2]f32,
	dash_speed:             f32,
	dash_slot:              int,
	dash_trail_timer:       f32,
	haste_timer:            f32,
	haste_mult:             f32,
	haste_slot:             int,
	haste_pulse_timer:      f32,
	mend_timer:             f32,
	mend_hps:               f32,
	mend_slot:              int,
	mend_healed_total:      f32,
	mend_burst_timer:       f32,
	mend_burst_pos:         [2]f32,
	mend_burst_radius:      f32,
	mend_burst_spec:        Spec_Type,
	slowed_timer:           f32,
	abilities:              [MAX_ABILITIES]Ability,
	ability_count:          int,
}
