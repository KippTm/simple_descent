package abilities

import "core:math/linalg"
import "../structs"

// -----------------------------------------------------------------------------
// Utility Ability: Dash (Quick Directional Burst + I-Frames)
// -----------------------------------------------------------------------------

DASH_DEF :: structs.Ability_Def {
	id                     = .Dash,
	name                   = "Dash",
	short_desc             = "Quick burst of movement with brief invulnerability.",
	category               = .Utility,
	cooldown_time          = 2.0,
	default_focus          = .Range,
	allowed_focuses        = {.Range, .Duration},
	accepts_basic_elements = true,
}

DASH_RANGE_STEP    :: 0.10
DASH_DURATION_STEP :: 0.03
DASH_UTILITY_XP    :: 1.5 // Utility abilities gain XP on every cast, at a slower pace

cast_dash :: proc(state: ^structs.Game_State, slot: int, aim_dir, move_input: [2]f32) {
	ability := &state.player.abilities[slot]
	dash_dir := move_input if linalg.length2(move_input) > 0.001 else aim_dir
	if linalg.length2(dash_dir) > 0.0001 {
		dash_dir = linalg.normalize(dash_dir)
	} else {
		dash_dir = {1, 0}
	}

	dash_mult := 1.0 + f32(DASH_RANGE_STEP) * f32(ability.focus_ranks[.Range])
	iframe_dur := f32(structs.DASH_DURATION) + 0.15 + f32(DASH_DURATION_STEP) * f32(ability.focus_ranks[.Duration])
	scale := spec_scale_of(ability^)

	if ability.spec_type == .Wind {
		// Wind Dash rides a tailwind: +22% burst speed & brief swiftness after landing
		dash_mult *= 1.22
		if state.player.haste_timer < 0.85 {
			state.player.haste_timer = 0.85
			state.player.haste_mult = max(state.player.haste_mult, 1.25)
			state.player.haste_slot = -1
		}
	}

	state.player.dash_dir = dash_dir
	state.player.dash_speed = structs.DASH_SPEED * dash_mult
	state.player.dash_timer = structs.DASH_DURATION
	state.player.dash_slot = slot
	state.player.dash_trail_timer = 0.0
	state.player.invuln_timer = max(state.player.invuln_timer, iframe_dur)

	// Immediate elemental takeoff effect
	switch ability.spec_type {
	case .Fire:
		// Starts a blazing fire trail right from the dash origin
		spawn_ground_hazard(
			state,
			.Fire_Trail,
			state.player.pos,
			24.0 + 4.0 * min(scale, 3.0),
			7.0 * (1.0 + 0.25 * scale),
			2.5 + 0.35 * min(scale, 3.0),
			0.35,
			slot,
			.Fire,
			false,
		)
		state.player.dash_trail_timer = 0.032
	case .Water:
		// Starts a soaking slowing wake from the dash origin
		spawn_ground_hazard(
			state,
			.Water_Pool,
			state.player.pos,
			28.0 + 4.0 * min(scale, 3.0),
			4.0 * (1.0 + 0.20 * scale),
			2.8 + 0.40 * min(scale, 3.0),
			0.40,
			slot,
			.Water,
			false,
		)
		state.player.dash_trail_timer = 0.038
	case .Earth:
		// Seismic launch stomp (landing stomp also fires when dash finishes)
		spawn_ground_hazard(
			state,
			.Earth_Quake,
			state.player.pos,
			58.0 + 8.0 * min(scale, 3.0),
			10.0 * (1.0 + 0.25 * scale),
			0.40,
			0.35,
			slot,
			.Earth,
			false,
		)
	case .Wind:
		// Gale slipstream gust blasts nearby foes on takeoff
		spawn_ground_hazard(
			state,
			.Wind_Gust,
			state.player.pos,
			54.0 + 6.0 * min(scale, 3.0),
			6.0 * (1.0 + 0.22 * scale),
			0.35,
			0.30,
			slot,
			.Wind,
			false,
		)
		state.player.dash_trail_timer = 0.055
	case .None, .Blood, .Ice, .Storm:
	}

	grant_ability_xp(ability, DASH_UTILITY_XP)
}
