package abilities

import "../structs"

// -----------------------------------------------------------------------------
// Magical Ability: Mana Shield (Timed Damage-Absorbing Barrier)
// -----------------------------------------------------------------------------

MANA_SHIELD_DEF :: structs.Ability_Def {
	id                     = .Mana_Shield,
	name                   = "Mana Shield",
	short_desc             = "Barrier that absorbs damage for a short duration.",
	category               = .Magical,
	cooldown_time          = 5.0,
	mana_cost              = 18.0,
	default_focus          = .Duration,
	allowed_focuses        = {.Damage, .Duration},
	accepts_basic_elements = true,
}

MANA_SHIELD_BASE_HP       :: 12.0
MANA_SHIELD_HP_STEP       :: 0.15
MANA_SHIELD_DURATION      :: 1.75
MANA_SHIELD_DURATION_STEP :: 0.45
MANA_SHIELD_FREE_XP_LEVEL :: 2 // Levels 1-2 gain small XP on cast; level 3+ requires absorbing damage

cast_mana_shield :: proc(state: ^structs.Game_State, slot: int, aim_dir, move_input: [2]f32) {
	_ = aim_dir
	_ = move_input
	ability := &state.player.abilities[slot]
	hp_mult := 1.0 + f32(MANA_SHIELD_HP_STEP) * f32(ability.focus_ranks[.Damage])
	shield_amount := f32(MANA_SHIELD_BASE_HP) * hp_mult
	if ability.spec_type == .Earth {
		// Earthen Bulwark reinforces the barrier with +30% extra absorb per scale
		shield_amount *= 1.0 + 0.30 * min(spec_scale_of(ability^), 2.5)
	}
	duration := f32(MANA_SHIELD_DURATION) + f32(MANA_SHIELD_DURATION_STEP) * f32(ability.focus_ranks[.Duration])

	state.player.shield_hp = shield_amount
	state.player.shield_max_hp = shield_amount
	state.player.shield_timer = duration
	state.player.shield_slot = slot

	// Early levels grant a small amount of XP on cast; after a few levels it only gains XP on absorption
	if ability.level <= MANA_SHIELD_FREE_XP_LEVEL {
		grant_ability_xp(ability, 1.5)
	}
}

// Absorbs incoming damage with the active Mana Shield, returning any remaining overflow damage.
absorb_with_mana_shield :: proc(state: ^structs.Game_State, incoming_damage: f32) -> f32 {
	if state.player.shield_timer <= 0 || state.player.shield_hp <= 0 || incoming_damage <= 0 {
		return incoming_damage
	}

	absorbed := min(state.player.shield_hp, incoming_damage)
	state.player.shield_hp -= absorbed
	if state.player.shield_hp <= 0 {
		state.player.shield_hp = 0
		state.player.shield_timer = 0
	}

	slot := state.player.shield_slot
	if absorbed > 0 && slot >= 0 && slot < state.player.ability_count {
		ability := &state.player.abilities[slot]
		grant_ability_xp(ability, 3.0)

		// Elemental barrier retaliation on hit absorption
		if ability.spec_type != .None {
			scale := spec_scale_of(ability^)
			switch ability.spec_type {
			case .Fire:
				spawn_ground_hazard(state, .Fire_Trail, state.player.pos, 64.0, 9.0 * (1.0 + 0.25 * scale), 1.6, 0.40, slot, .Fire, false)
			case .Water:
				spawn_ground_hazard(state, .Water_Pool, state.player.pos, 72.0, 6.0 * (1.0 + 0.20 * scale), 2.0, 0.45, slot, .Water, false)
			case .Earth:
				spawn_ground_hazard(state, .Earth_Quake, state.player.pos, 78.0, 12.0 * (1.0 + 0.25 * scale), 0.40, 0.35, slot, .Earth, false)
			case .Wind:
				spawn_ground_hazard(state, .Wind_Gust, state.player.pos, 84.0, 7.0 * (1.0 + 0.20 * scale), 0.35, 0.30, slot, .Wind, false)
			case .None, .Blood, .Ice, .Storm:
			}
		}
	}

	return incoming_damage - absorbed
}
