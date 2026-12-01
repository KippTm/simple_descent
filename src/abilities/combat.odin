package abilities

import "core:math"
import "core:math/linalg"
import "../structs"

// -----------------------------------------------------------------------------
// Shared Combat, Usage-Based Leveling ("Muscle Memory") & Specializations
// -----------------------------------------------------------------------------

// Gentle exponential scaling using Euler's number: 20 * e^(0.22 * (level - 1))
// Lv 1->2: 20.0, Lv 2->3: ~24.9, Lv 3->4: ~31.1, Lv 5->6: ~48.2, Lv 10->11: ~144.9
XP_BASE     :: 20.0
XP_EXPONENT :: 0.22

xp_for_next_level :: #force_inline proc(level: int) -> f32 {
	return XP_BASE * math.exp(f32(XP_EXPONENT) * f32(max(level - 1, 0)))
}

enemy_xp_reward :: proc(kind: structs.Enemy_Kind) -> f32 {
	return structs.ENEMY_DEFS[kind].xp_reward
}

grant_ability_xp :: proc(ability: ^structs.Ability, amount: f32) {
	if amount <= 0 do return
	ability.xp += amount
	req := xp_for_next_level(ability.level)
	for ability.xp >= req {
		ability.xp -= req
		ability.level += 1
		ability.focus_ranks[ability.upgrade_focus] += 1
		if ability.level % structs.UPGRADE_FOCUS_INTERVAL == 0 {
			ability.pending_focus_choice = true
		}
		req = xp_for_next_level(ability.level)
	}
}

can_accept_specialization :: proc(id: structs.Ability_Id, spec: structs.Spec_Type) -> bool {
	if id == .None || spec == .None do return false
	if structs.is_basic_element(spec) {
		return ABILITY_DEFS[id].accepts_basic_elements
	}
	return true
}

spec_scale_of :: #force_inline proc(ability: structs.Ability) -> f32 {
	if ability.spec_type == .None || ability.spec_tier <= 0 do return 0.0
	return f32(ability.spec_tier) * (1.0 + 0.1 * f32(ability.level))
}

// Spire / Monument interaction rule from spec.md:
// - Eligibility: abilities that reject basic elements (e.g. Mend on Layer 1) cannot take Fire/Water/Earth/Wind.
// - First specialization on an ability is free (tier = 1).
// - Subsequent specializations cost ability levels equal to tiers gained.
grant_specialization :: proc(ability: ^structs.Ability, spec: structs.Spec_Type, tiers_gained: int) -> bool {
	if !can_accept_specialization(ability.id, spec) {
		return false
	}

	if ability.spec_type == .None {
		ability.spec_type = spec
		ability.spec_tier = 1
		return true
	}

	if ability.level <= tiers_gained {
		return false // Not enough ability levels to pay the sacrifice cost
	}

	ability.level -= tiers_gained
	if ability.spec_type == spec {
		ability.spec_tier += tiers_gained
	} else {
		ability.spec_type = spec
		ability.spec_tier = tiers_gained
	}
	return true
}

spawn_ground_hazard :: proc(
	state: ^structs.Game_State,
	kind: structs.Hazard_Kind,
	pos: [2]f32,
	radius, damage, lifetime, tick_interval: f32,
	ability_slot: int,
	spec: structs.Spec_Type,
	is_hostile: bool,
) {
	if state.hazard_count >= structs.MAX_HAZARDS do return

	idx := state.hazard_count
	state.hazard_count += 1
	state.hazards[idx] = structs.Ground_Hazard {
		kind          = kind,
		pos           = pos,
		radius        = radius,
		damage        = damage,
		lifetime      = lifetime,
		max_lifetime  = max(lifetime, 0.01),
		tick_timer    = 0.01, // Trigger almost immediately on spawn
		tick_interval = max(tick_interval, 0.05),
		ability_slot  = ability_slot,
		spec_type     = spec,
		is_hostile    = is_hostile,
	}
}

apply_ability_hit :: proc(state: ^structs.Game_State, ability_slot: int, enemy_idx: int, base_damage: f32) {
	ability := &state.player.abilities[ability_slot]

	// Remember which ability last damaged this enemy so kill XP is awarded on death
	state.enemies[enemy_idx].last_hit_ability_slot = ability_slot
	state.enemies[enemy_idx].hit_flash_timer = 0.09

	// Scale specialization magnitude by both tier and current ability level
	spec_scale := spec_scale_of(ability^)

	state.enemies[enemy_idx].hp -= base_damage

	switch ability.spec_type {
	case .None:
	case .Fire:
		state.enemies[enemy_idx].status_flags += {.Burn}
		state.enemies[enemy_idx].burn_timer = max(state.enemies[enemy_idx].burn_timer, 2.2 + 0.5 * spec_scale)
	case .Water:
		state.enemies[enemy_idx].status_flags += {.Slow}
		state.enemies[enemy_idx].slow_timer = max(state.enemies[enemy_idx].slow_timer, 1.8 + 0.45 * spec_scale)
		// Splash soaking wave onto adjacent enemies around the target
		target_pos := state.enemies[enemy_idx].pos
		splash_rad: f32 = 48.0
		splash_dmg := 2.5 * spec_scale
		cx, cy := structs.world_to_cell(target_pos)
		for dy in i32(-2) ..= 2 {
			for dx in i32(-2) ..= 2 {
				bucket := structs.hash_cell(cx + dx, cy + dy)
				other := state.grid.cell_head[bucket]
				for other != -1 {
					if int(other) != enemy_idx {
						diff := state.enemies[other].pos - target_pos
						max_d := splash_rad + state.enemies[other].radius
						if linalg.length2(diff) <= max_d * max_d {
							state.enemies[other].hp -= splash_dmg
							state.enemies[other].status_flags += {.Slow}
							state.enemies[other].slow_timer = max(state.enemies[other].slow_timer, 1.2 + 0.3 * spec_scale)
							state.enemies[other].last_hit_ability_slot = ability_slot
							state.enemies[other].hit_flash_timer = max(state.enemies[other].hit_flash_timer, 0.06)
						}
					}
					other = state.grid.next_in_cell[other]
				}
			}
		}
	case .Earth:
		// Heavy crushing force: bonus impact damage, brief heavy stagger, and outward knockback
		state.enemies[enemy_idx].hp -= 3.5 * spec_scale
		state.enemies[enemy_idx].status_flags += {.Crush}
		state.enemies[enemy_idx].crush_timer = max(state.enemies[enemy_idx].crush_timer, 0.65 + 0.20 * spec_scale)
		push := state.enemies[enemy_idx].pos - state.player.pos
		d2 := linalg.length2(push)
		if d2 > 0.001 {
			state.enemies[enemy_idx].pos += (push / math.sqrt(d2)) * (16.0 * min(spec_scale, 2.5))
		}
	case .Wind:
		// Shearing gale: extra wind damage, strong knockback, and brief cooldown refund
		state.enemies[enemy_idx].hp -= 2.5 * spec_scale
		push := state.enemies[enemy_idx].pos - state.player.pos
		d2 := linalg.length2(push)
		if d2 > 0.001 {
			state.enemies[enemy_idx].pos += (push / math.sqrt(d2)) * (24.0 * min(spec_scale, 2.2))
		}
		ability.cooldown = max(0, ability.cooldown - 0.04 * min(spec_scale, 3.0))
	case .Ice:
		state.enemies[enemy_idx].status_flags += {.Slow}
		state.enemies[enemy_idx].slow_timer = max(state.enemies[enemy_idx].slow_timer, 1.5 + 0.4 * spec_scale)
	case .Blood:
		heal := 0.5 * spec_scale
		state.player.hp = min(state.player.max_hp, state.player.hp + heal)
	case .Storm:
		state.enemies[enemy_idx].hp -= 4.0 * spec_scale
	}
}

// Updates continuous elemental effects for utility abilities (Dash trails/landing slam, Haste wakes/pulses).
update_player_elemental_buffs :: proc(state: ^structs.Game_State, dt: f32, dash_just_ended: bool) {
	// Active elemental Dash trail / landing shockwave
	if state.player.dash_slot >= 0 && state.player.dash_slot < state.player.ability_count {
		dash_ab := state.player.abilities[state.player.dash_slot]
		if dash_ab.id == .Dash && dash_ab.spec_type != .None {
			scale := spec_scale_of(dash_ab)
			if state.player.dash_timer > 0 {
				state.player.dash_trail_timer -= dt
				if state.player.dash_trail_timer <= 0 {
					switch dash_ab.spec_type {
					case .Fire:
						state.player.dash_trail_timer = 0.032
						spawn_ground_hazard(
							state,
							.Fire_Trail,
							state.player.pos,
							24.0 + 4.0 * min(scale, 3.0),
							7.0 * (1.0 + 0.25 * scale),
							2.5 + 0.35 * min(scale, 3.0),
							0.35,
							state.player.dash_slot,
							.Fire,
							false,
						)
					case .Water:
						state.player.dash_trail_timer = 0.038
						spawn_ground_hazard(
							state,
							.Water_Pool,
							state.player.pos,
							28.0 + 4.0 * min(scale, 3.0),
							4.0 * (1.0 + 0.20 * scale),
							2.8 + 0.40 * min(scale, 3.0),
							0.40,
							state.player.dash_slot,
							.Water,
							false,
						)
					case .Wind:
						state.player.dash_trail_timer = 0.055
						spawn_ground_hazard(
							state,
							.Wind_Gust,
							state.player.pos,
							44.0 + 5.0 * min(scale, 3.0),
							5.5 * (1.0 + 0.22 * scale),
							0.35,
							0.30,
							state.player.dash_slot,
							.Wind,
							false,
						)
					case .Earth, .None, .Blood, .Ice, .Storm:
						state.player.dash_trail_timer = 0.10
					}
				}
			}

			// Earth Dash lands with a heavy seismic shockwave stomp
			if dash_just_ended && dash_ab.spec_type == .Earth {
				spawn_ground_hazard(
					state,
					.Earth_Quake,
					state.player.pos,
					72.0 + 10.0 * min(scale, 3.0),
					14.0 * (1.0 + 0.25 * scale),
					0.45,
					0.40,
					state.player.dash_slot,
					.Earth,
					false,
				)
			}
		}
	}

	// Active elemental Haste footprints / wakes / pulses
	if state.player.haste_timer > 0 && state.player.haste_slot >= 0 && state.player.haste_slot < state.player.ability_count {
		haste_ab := state.player.abilities[state.player.haste_slot]
		if haste_ab.id == .Haste && haste_ab.spec_type != .None {
			scale := spec_scale_of(haste_ab)
			moving := linalg.length2(state.player.vel) > 100.0
			state.player.haste_pulse_timer -= dt
			if state.player.haste_pulse_timer <= 0 {
				switch haste_ab.spec_type {
				case .Fire:
					if moving {
						state.player.haste_pulse_timer = 0.22
						spawn_ground_hazard(
							state,
							.Fire_Trail,
							state.player.pos,
							20.0 + 3.0 * min(scale, 3.0),
							6.0 * (1.0 + 0.22 * scale),
							2.0 + 0.30 * min(scale, 3.0),
							0.35,
							state.player.haste_slot,
							.Fire,
							false,
						)
					} else {
						state.player.haste_pulse_timer = 0.08
					}
				case .Water:
					if moving {
						state.player.haste_pulse_timer = 0.26
						spawn_ground_hazard(
							state,
							.Water_Pool,
							state.player.pos,
							26.0 + 3.5 * min(scale, 3.0),
							3.5 * (1.0 + 0.20 * scale),
							2.4 + 0.35 * min(scale, 3.0),
							0.40,
							state.player.haste_slot,
							.Water,
							false,
						)
					} else {
						state.player.haste_pulse_timer = 0.08
					}
				case .Earth:
					state.player.haste_pulse_timer = 0.55
					spawn_ground_hazard(
						state,
						.Earth_Quake,
						state.player.pos,
						62.0 + 8.0 * min(scale, 3.0),
						9.0 * (1.0 + 0.22 * scale),
						0.35,
						0.32,
						state.player.haste_slot,
						.Earth,
						false,
					)
				case .Wind:
					state.player.haste_pulse_timer = 0.42
					spawn_ground_hazard(
						state,
						.Wind_Gust,
						state.player.pos,
						64.0 + 8.0 * min(scale, 3.0),
						6.5 * (1.0 + 0.22 * scale),
						0.32,
						0.30,
						state.player.haste_slot,
						.Wind,
						false,
					)
				case .None, .Blood, .Ice, .Storm:
					state.player.haste_pulse_timer = 0.50
				}
			}
		}
	}
}

spawn_bolt_projectile :: proc(
	state: ^structs.Game_State,
	pos, dir: [2]f32,
	speed, radius, damage, lifetime: f32,
	ability_slot: int,
) {
	if state.projectile_count >= structs.MAX_PROJECTILES do return

	idx := state.projectile_count
	state.projectile_count += 1

	state.projectiles[idx] = structs.Projectile {
		kind           = .Bolt,
		pos            = pos,
		vel            = dir * speed,
		radius         = radius,
		damage         = damage,
		lifetime       = lifetime,
		ability_slot   = ability_slot,
		last_hit_enemy = -1,
	}
}
