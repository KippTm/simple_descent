package entities

import "core:math"
import "core:math/linalg"
import "../abilities"
import "../structs"

// -----------------------------------------------------------------------------
// Ground Hazard Pool (Elemental Trails, Pools, Seismic Slams & Wind Gusts)
// -----------------------------------------------------------------------------

remove_hazard :: #force_inline proc(state: ^structs.Game_State, idx: int) {
	last := state.hazard_count - 1
	if idx != last {
		state.hazards[idx] = state.hazards[last]
	}
	state.hazard_count -= 1
}

update_hazards :: proc(state: ^structs.Game_State, dt: f32) {
	for i := state.hazard_count - 1; i >= 0; i -= 1 {
		state.hazards[i].lifetime -= dt
		if state.hazards[i].lifetime <= 0 {
			remove_hazard(state, i)
			continue
		}

		state.hazards[i].tick_timer -= dt
		if state.hazards[i].tick_timer > 0 {
			continue
		}
		state.hazards[i].tick_timer = state.hazards[i].tick_interval

		h_pos := state.hazards[i].pos
		h_rad := state.hazards[i].radius
		h_dmg := state.hazards[i].damage
		h_kind := state.hazards[i].kind
		h_slot := state.hazards[i].ability_slot

		if state.hazards[i].is_hostile {
			// Hostile elemental hazard (created by a Spire Guardian)
			diff := state.player.pos - h_pos
			d2 := linalg.length2(diff)
			max_d := h_rad + state.player.radius
			if d2 <= max_d * max_d {
				if h_kind == .Water_Pool {
					state.player.slowed_timer = max(state.player.slowed_timer, 0.85)
				}
				if h_dmg > 0 && state.player.invuln_timer <= 0 {
					remaining_dmg := abilities.absorb_with_mana_shield(state, h_dmg)
					if remaining_dmg > 0 {
						state.player.hp = max(0, state.player.hp - remaining_dmg)
					}
					state.player.invuln_timer = structs.PLAYER_IFRAME_DURATION
				}
				if (h_kind == .Earth_Quake || h_kind == .Wind_Gust) && d2 > 0.001 {
					push_dist: f32 = 28.0 if h_kind == .Earth_Quake else 36.0
					state.player.pos += (diff / math.sqrt(d2)) * push_dist
				}
			}
			continue
		}

		// Friendly player elemental hazard: query spatial grid for enemies in radius
		cx, cy := structs.world_to_cell(h_pos)
		cell_rad := i32(math.ceil((h_rad + 24.0) / structs.GRID_CELL_SIZE))
		state.query_stamp += 1
		stamp := state.query_stamp

		for dy in -cell_rad ..= cell_rad {
			for dx in -cell_rad ..= cell_rad {
				bucket := structs.hash_cell(cx + dx, cy + dy)
				e_idx := state.grid.cell_head[bucket]
				for e_idx != -1 {
					if state.enemies[e_idx].last_query_stamp != stamp {
						e_pos := state.enemies[e_idx].pos
						e_rad := state.enemies[e_idx].radius
						diff := e_pos - h_pos
						d2 := linalg.length2(diff)
						max_d := h_rad + e_rad
						if d2 <= max_d * max_d {
							state.enemies[e_idx].last_query_stamp = stamp
							if h_slot >= 0 && h_slot < state.player.ability_count {
								abilities.apply_ability_hit(state, h_slot, int(e_idx), h_dmg)
							} else {
								state.enemies[e_idx].hp -= h_dmg
								state.enemies[e_idx].hit_flash_timer = 0.08
							}
							// Extra outward impulse for seismic slams and wind gusts
							if (h_kind == .Earth_Quake || h_kind == .Wind_Gust) && d2 > 0.001 {
								impulse: f32 = 22.0 if h_kind == .Earth_Quake else 32.0
								state.enemies[e_idx].pos += (diff / math.sqrt(d2)) * impulse
							}
						}
					}
					e_idx = state.grid.next_in_cell[e_idx]
				}
			}
		}
	}
}
