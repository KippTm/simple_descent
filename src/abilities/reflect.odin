package abilities

import "core:math"
import "core:math/linalg"
import "../structs"

// -----------------------------------------------------------------------------
// Physical Ability: Reflect (Brief Damage-Reflecting Parry Window)
// -----------------------------------------------------------------------------

REFLECT_DEF :: structs.Ability_Def {
	id                     = .Reflect,
	name                   = "Reflect",
	short_desc             = "Parry window that reflects incoming damage back.",
	category               = .Physical,
	cooldown_time          = 1.80,
	default_focus          = .Duration,
	allowed_focuses        = {.Damage, .Duration},
	accepts_basic_elements = true,
}

REFLECT_BASE_DURATION :: 0.22
REFLECT_DURATION_STEP :: 0.04
REFLECT_DAMAGE_MULT   :: 2.0
REFLECT_DAMAGE_STEP   :: 0.15
REFLECT_KNOCKBACK     :: 36.0
REFLECT_PARRY_XP      :: 1.5

cast_reflect :: proc(state: ^structs.Game_State, slot: int, aim_dir, move_input: [2]f32) {
	_ = aim_dir
	_ = move_input
	ability := state.player.abilities[slot]
	duration := f32(REFLECT_BASE_DURATION) + f32(REFLECT_DURATION_STEP) * f32(ability.focus_ranks[.Duration])

	state.player.reflect_timer = duration
	state.player.reflect_slot = slot
}

// Invoked when an enemy attempts to damage the player while reflect_timer > 0.
// Reflects scaled damage back to the attacker, grants parry XP, and pushes enemy away.
on_player_reflect_hit :: proc(state: ^structs.Game_State, enemy_idx: int, incoming_damage: f32) {
	slot := state.player.reflect_slot
	if slot < 0 || slot >= state.player.ability_count do return

	ability := &state.player.abilities[slot]
	dmg_mult := 1.0 + f32(REFLECT_DAMAGE_STEP) * f32(ability.focus_ranks[.Damage])
	reflected_damage := incoming_damage * f32(REFLECT_DAMAGE_MULT) * dmg_mult

	apply_ability_hit(state, slot, enemy_idx, reflected_damage)
	grant_ability_xp(ability, REFLECT_PARRY_XP)

	// Push attacker away strongly on parry
	diff := state.enemies[enemy_idx].pos - state.player.pos
	d2 := linalg.length2(diff)
	if d2 > 0.0001 {
		state.enemies[enemy_idx].pos += (diff / math.sqrt(d2)) * REFLECT_KNOCKBACK
	}

	// Elemental counter-burst erupts around the player on melee parry
	if ability.spec_type != .None {
		scale := spec_scale_of(ability^)
		switch ability.spec_type {
		case .Fire:
			spawn_ground_hazard(state, .Fire_Trail, state.player.pos, 58.0, 8.0 * (1.0 + 0.25 * scale), 1.8, 0.40, slot, .Fire, false)
		case .Water:
			spawn_ground_hazard(state, .Water_Pool, state.player.pos, 66.0, 5.5 * (1.0 + 0.20 * scale), 2.0, 0.45, slot, .Water, false)
		case .Earth:
			spawn_ground_hazard(state, .Earth_Quake, state.player.pos, 74.0, 11.0 * (1.0 + 0.25 * scale), 0.40, 0.35, slot, .Earth, false)
		case .Wind:
			spawn_ground_hazard(state, .Wind_Gust, state.player.pos, 80.0, 6.5 * (1.0 + 0.20 * scale), 0.35, 0.30, slot, .Wind, false)
		case .None, .Blood, .Ice, .Storm:
		}
	}

	// Brief post-parry i-frames so multi-enemy contact on the same frame doesn't chip the player
	state.player.invuln_timer = max(state.player.invuln_timer, 0.20)
}

// Invoked when an enemy projectile hits the player while reflect_timer > 0.
// Converts the incoming bolt into a faster, scaled player bolt flying back at enemies.
// When specialized, the reflected bolt carries Reflect's element on impact (and Wind accelerates it further).
on_player_reflect_projectile :: proc(state: ^structs.Game_State, proj_idx: int) {
	slot := state.player.reflect_slot
	if slot < 0 || slot >= state.player.ability_count do return

	ability := &state.player.abilities[slot]
	dmg_mult := 1.0 + f32(REFLECT_DAMAGE_STEP) * f32(ability.focus_ranks[.Damage])
	reflected_damage := state.projectiles[proj_idx].damage * f32(REFLECT_DAMAGE_MULT) * dmg_mult
	return_speed_mult: f32 = 1.65 if ability.spec_type == .Wind else 1.4

	state.projectiles[proj_idx].kind = .Bolt
	state.projectiles[proj_idx].vel = -state.projectiles[proj_idx].vel * return_speed_mult
	state.projectiles[proj_idx].damage = reflected_damage
	state.projectiles[proj_idx].ability_slot = slot
	state.projectiles[proj_idx].lifetime = max(state.projectiles[proj_idx].lifetime, 1.5)
	state.projectiles[proj_idx].last_hit_enemy = -1

	if ability.spec_type == .Wind {
		ability.cooldown = max(0, ability.cooldown - 0.12 * min(spec_scale_of(ability^), 2.5))
	}

	grant_ability_xp(ability, REFLECT_PARRY_XP)
	state.player.invuln_timer = max(state.player.invuln_timer, 0.20)
}
