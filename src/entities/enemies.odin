package entities

import "core:math"
import "core:math/linalg"
import "core:math/rand"
import "../abilities"
import "../structs"

// -----------------------------------------------------------------------------
// Enemy Pool Management & Simulation
// -----------------------------------------------------------------------------

ENEMY_SPREAD_STEP       :: 0.24 // Radians between bolts when an enemy fires multiple projectiles
ENEMY_BOLT_RADIUS       :: 5.0
ENEMY_BOLT_LIFE         :: 2.4
FIREBALL_SPEED          :: 235.0
FIREBALL_RADIUS         :: 10.5
FIREBALL_BLAST_RADIUS   :: 68.0
FIRE_GUARDIAN_DASH_DUR  :: 0.36
FIRE_GUARDIAN_DASH_MULT :: 2.45

spawn_enemy :: proc(state: ^structs.Game_State, pos: [2]f32, kind: structs.Enemy_Kind) {
	if state.enemy_count >= structs.MAX_ENEMIES do return

	idx := state.enemy_count
	state.enemy_count += 1

	def := structs.ENEMY_DEFS[kind]
	strength_mult := structs.wave_strength_multiplier(state.wave)
	speed_mult := structs.wave_speed_multiplier(state.wave)

	scaled_hp := def.base_hp * strength_mult
	scaled_damage := def.base_damage * strength_mult
	jitter: f32 = 0.0
	if def.speed_jitter > 0 {
		jitter = rand.float32_range(-def.speed_jitter, def.speed_jitter)
	}
	scaled_speed := (def.base_speed + jitter) * speed_mult

	initial_attack_timer: f32 = 0.0
	if def.attack_cooldown > 0 {
		initial_attack_timer = def.attack_cooldown * rand.float32_range(0.55, 1.0)
	}

	state.enemies[idx] = structs.Enemy {
		pos                   = pos,
		vel                   = {0, 0},
		home_pos              = pos,
		hp                    = scaled_hp,
		max_hp                = scaled_hp,
		damage                = scaled_damage,
		speed                 = scaled_speed,
		radius                = def.radius,
		kind                  = kind,
		spec_type             = .None,
		is_spire_guardian     = false,
		spire_idx             = -1,
		attack_timer          = initial_attack_timer,
		special_timer         = 0.0,
		status_flags          = {},
		last_hit_ability_slot = -1,
	}
}

// Spawn a specialized Spire Guardian defending a Layer 1 Element Spire.
// Significantly harder to kill than normal mobs and actively wields its Spire's element.
spawn_spire_guardian :: proc(
	state: ^structs.Game_State,
	pos: [2]f32,
	element: structs.Spec_Type,
	spire_idx: int,
) -> int {
	if state.enemy_count >= structs.MAX_ENEMIES do return -1

	idx := state.enemy_count
	state.enemy_count += 1

	def := structs.ENEMY_DEFS[.Elite_Vanguard]
	strength_mult := structs.wave_strength_multiplier(state.wave)
	speed_mult := structs.wave_speed_multiplier(state.wave)

	hp_mult: f32 = f32(structs.SPIRE_GUARDIAN_HP_MULT)
	spd_mult: f32 = 1.0
	if element == .Earth {
		hp_mult *= 1.25 // Earth Guardians are extra fortified
	} else if element == .Wind {
		spd_mult *= 1.20 // Wind Guardians are swifter
	}

	scaled_hp := def.base_hp * strength_mult * hp_mult
	scaled_damage := def.base_damage * strength_mult * f32(structs.SPIRE_GUARDIAN_DMG_MULT)
	scaled_speed := def.base_speed * speed_mult * spd_mult

	state.enemies[idx] = structs.Enemy {
		pos                   = pos,
		vel                   = {0, 0},
		home_pos              = pos,
		hp                    = scaled_hp,
		max_hp                = scaled_hp,
		damage                = scaled_damage,
		speed                 = scaled_speed,
		radius                = 19.5,
		kind                  = .Elite_Vanguard,
		spec_type             = element,
		is_spire_guardian     = true,
		spire_idx             = spire_idx,
		attack_timer          = 1.2,
		special_timer         = 1.1,
		utility_timer         = 2.8,
		dash_timer            = 0.0,
		dash_dir              = {0, 0},
		dash_trail_timer      = 0.0,
		status_flags          = {},
		last_hit_ability_slot = -1,
	}
	return idx
}

// O(1) swap-and-pop removal keeps active enemies contiguous [0 ..< enemy_count]
remove_enemy :: #force_inline proc(state: ^structs.Game_State, idx: int) {
	last := state.enemy_count - 1
	if idx != last {
		state.enemies[idx] = state.enemies[last]
	}
	state.enemy_count -= 1
}

update_enemies :: proc(state: ^structs.Game_State, dt: f32) {
	player_pos := state.player.pos
	player_rad := state.player.radius

	for i := state.enemy_count - 1; i >= 0; i -= 1 {
		if state.enemies[i].hp <= 0 {
			if state.enemies[i].is_spire_guardian {
				s_idx := state.enemies[i].spire_idx
				if s_idx >= 0 && s_idx < state.spire_count {
					state.spires[s_idx].guardian_defeated = true
				}
			}
			killer_slot := state.enemies[i].last_hit_ability_slot
			if killer_slot >= 0 && killer_slot < state.player.ability_count {
				xp_reward := abilities.enemy_xp_reward(state.enemies[i].kind) * structs.wave_xp_multiplier(state.wave)
				if state.enemies[i].is_spire_guardian {
					xp_reward *= 2.0
				}
				abilities.grant_ability_xp(&state.player.abilities[killer_slot], xp_reward)
			}
			was_guardian := state.enemies[i].is_spire_guardian
			remove_enemy(state, i)
			state.kill_count += 1
			if !was_guardian {
				state.wave_kills += 1
			}
			continue
		}

		// Tick status effects, hit-flash & attack animation timers
		if state.enemies[i].hit_flash_timer > 0 {
			state.enemies[i].hit_flash_timer = max(0, state.enemies[i].hit_flash_timer - dt)
		}
		if state.enemies[i].attack_anim_timer > 0 {
			state.enemies[i].attack_anim_timer = max(0, state.enemies[i].attack_anim_timer - dt)
		}
		flags := state.enemies[i].status_flags
		speed_mult: f32 = 1.0

		if .Burn in flags {
			state.enemies[i].hp -= 8.0 * dt
			state.enemies[i].burn_timer -= dt
			if state.enemies[i].burn_timer <= 0 {
				state.enemies[i].status_flags -= {.Burn}
			}
		}
		if .Slow in flags {
			speed_mult = min(speed_mult, 0.5)
			state.enemies[i].slow_timer -= dt
			if state.enemies[i].slow_timer <= 0 {
				state.enemies[i].status_flags -= {.Slow}
			}
		}
		if .Crush in flags {
			speed_mult = min(speed_mult, 0.25)
			state.enemies[i].crush_timer -= dt
			if state.enemies[i].crush_timer <= 0 {
				state.enemies[i].status_flags -= {.Crush}
			}
		}

		def := structs.ENEMY_DEFS[state.enemies[i].kind]
		e_pos := state.enemies[i].pos
		to_player := player_pos - e_pos
		dist_sq := linalg.length2(to_player)
		dist: f32 = 0.0
		dir_to_player: [2]f32
		if dist_sq > 0.001 {
			dist = math.sqrt(dist_sq)
			dir_to_player = to_player / dist
		}

		effective_aggro := def.aggro_range * structs.wave_aggro_multiplier(state.wave)
		in_aggro_range := def.aggro_range <= 0 || dist <= effective_aggro

		steer: [2]f32
		if in_aggro_range {
			if def.preferred_range > 0 {
				// Ranged enemies approach until preferred range, and back off if the player closes in
				if dist > def.preferred_range + 30.0 {
					steer = dir_to_player
				} else if dist < def.preferred_range - 40.0 {
					steer = -dir_to_player * 0.65
				}
			} else {
				steer = dir_to_player
			}
		} else if state.enemies[i].is_spire_guardian {
			// Idle guardians patrol back to their Spire if pulled away and disengaged
			to_home := state.enemies[i].home_pos - e_pos
			home_d2 := linalg.length2(to_home)
			if home_d2 > 55.0 * 55.0 {
				steer = (to_home / math.sqrt(home_d2)) * 0.65
			}
		}

		// Specialized Spire Guardian elemental attacks
		if in_aggro_range && state.enemies[i].is_spire_guardian && state.enemies[i].spec_type != .None {
			g_spec := state.enemies[i].spec_type
			g_dmg := state.enemies[i].damage

			// Primary elemental attack (special_timer)
			state.enemies[i].special_timer -= dt
			if state.enemies[i].special_timer <= 0 && dist_sq > 0.001 {
				state.enemies[i].attack_anim_timer = 0.45
				state.enemies[i].facing_left = dir_to_player.x < 0
				base_angle := math.atan2(dir_to_player.y, dir_to_player.x)
				switch g_spec {
				case .Fire:
					// Ability 1 (Ranged): Exploding Fireball that blasts on impact or at target range
					state.enemies[i].special_timer = 2.25
					flight_time := clamp(dist / f32(FIREBALL_SPEED), f32(0.35), f32(1.80))
					spawn_enemy_fireball(
						state,
						e_pos + dir_to_player * (state.enemies[i].radius + 6.0),
						dir_to_player,
						FIREBALL_SPEED,
						FIREBALL_RADIUS,
						FIREBALL_BLAST_RADIUS,
						g_dmg * 0.90,
						flight_time,
					)
				case .Water:
					state.enemies[i].special_timer = 2.15
					abilities.spawn_ground_hazard(state, .Water_Pool, e_pos + dir_to_player * 56.0, 48.0, g_dmg * 0.35, 3.4, 0.60, -1, .Water, true)
					for p in -1 ..= 1 {
						angle := base_angle + f32(p) * 0.26
						shot_dir := [2]f32{math.cos(angle), math.sin(angle)}
						spawn_enemy_projectile(state, e_pos + shot_dir * 22.0, shot_dir, 240.0, ENEMY_BOLT_RADIUS + 1.0, g_dmg * 0.65, ENEMY_BOLT_LIFE, .Water)
					}
				case .Earth:
					state.enemies[i].special_timer = 2.35
					abilities.spawn_ground_hazard(state, .Earth_Quake, e_pos, 92.0, g_dmg * 0.85, 0.50, 0.45, -1, .Earth, true)
				case .Wind:
					state.enemies[i].special_timer = 1.60
					abilities.spawn_ground_hazard(state, .Wind_Gust, e_pos, 72.0, g_dmg * 0.45, 0.40, 0.35, -1, .Wind, true)
					for p in -1 ..= 1 {
						angle := base_angle + f32(p) * 0.20
						shot_dir := [2]f32{math.cos(angle), math.sin(angle)}
						spawn_enemy_projectile(state, e_pos + shot_dir * 22.0, shot_dir, 310.0, ENEMY_BOLT_RADIUS, g_dmg * 0.60, ENEMY_BOLT_LIFE, .Wind)
					}
				case .None, .Blood, .Ice, .Storm:
					state.enemies[i].special_timer = 2.0
				}
			}

			// Ability 2 (Layer 1 Utility): Fire Guardian Flame Dash repositions swiftly and leaves a fire trail
			if g_spec == .Fire && state.enemies[i].dash_timer <= 0 {
				state.enemies[i].utility_timer -= dt
				if state.enemies[i].utility_timer <= 0 && dist_sq > 0.001 {
					state.enemies[i].utility_timer = 4.20
					base_angle := math.atan2(dir_to_player.y, dir_to_player.x)
					side: f32 = 1.0 if rand.float32() < 0.5 else -1.0
					flank_offset: f32 = (0.65 if dist <= 140.0 else 0.22) * side
					dash_angle := base_angle + flank_offset
					state.enemies[i].dash_dir = {math.cos(dash_angle), math.sin(dash_angle)}
					state.enemies[i].dash_timer = FIRE_GUARDIAN_DASH_DUR
					state.enemies[i].dash_trail_timer = 0.0
				}
			}
		}

		// Tick active Flame Dash utility (burst movement + trailing fire patches)
		is_dashing := false
		if state.enemies[i].dash_timer > 0 {
			is_dashing = true
			state.enemies[i].dash_timer = max(0, state.enemies[i].dash_timer - dt)
			state.enemies[i].dash_trail_timer -= dt
			if state.enemies[i].dash_trail_timer <= 0 {
				state.enemies[i].dash_trail_timer = 0.09
				abilities.spawn_ground_hazard(
					state,
					.Fire_Trail,
					e_pos,
					28.0,
					state.enemies[i].damage * 0.35,
					2.6,
					0.50,
					-1,
					.Fire,
					true,
				)
			}
		}

		// Ranged / Boss projectile attacks (only when the player is within aggro & attack range)
		if in_aggro_range && def.attack_cooldown > 0 && def.projectile_count > 0 {
			state.enemies[i].attack_timer -= dt
			if state.enemies[i].attack_timer <= 0 && dist_sq > 0.001 && dist <= def.attack_range {
				state.enemies[i].attack_timer = def.attack_cooldown
				state.enemies[i].attack_anim_timer = 0.42
				state.enemies[i].facing_left = dir_to_player.x < 0
				base_angle := math.atan2(dir_to_player.y, dir_to_player.x)
				count := def.projectile_count
				half_spread := f32(count - 1) * f32(ENEMY_SPREAD_STEP) * 0.5
				for p in 0 ..< count {
					angle := base_angle - half_spread + f32(p) * f32(ENEMY_SPREAD_STEP)
					shot_dir := [2]f32{math.cos(angle), math.sin(angle)}
					spawn_enemy_projectile(
						state,
						e_pos + shot_dir * (state.enemies[i].radius + 4.0),
						shot_dir,
						def.projectile_speed,
						ENEMY_BOLT_RADIUS,
						state.enemies[i].damage,
						ENEMY_BOLT_LIFE,
					)
				}
			}
		}

		// Query 3x3 neighborhood in spatial hash for soft separation
		separation: [2]f32
		cx, cy := structs.world_to_cell(e_pos)
		e_rad := state.enemies[i].radius

		for dy in i32(-1) ..= 1 {
			for dx in i32(-1) ..= 1 {
				bucket := structs.hash_cell(cx + dx, cy + dy)
				other := state.grid.cell_head[bucket]
				for other != -1 {
					if int(other) != i {
						diff := e_pos - state.enemies[other].pos
						d2 := linalg.length2(diff)
						sep_diam := e_rad + state.enemies[other].radius
						sep_diam_sq := sep_diam * sep_diam
						if d2 > 0.0001 && d2 < sep_diam_sq {
							d := math.sqrt(d2)
							separation += (diff / d) * ((sep_diam - d) / sep_diam)
						}
					}
					other = state.grid.next_in_cell[other]
				}
			}
		}

		vel := (state.enemies[i].dash_dir * f32(FIRE_GUARDIAN_DASH_MULT) if is_dashing else (steer + separation * 1.65)) * state.enemies[i].speed * speed_mult
		new_pos := e_pos + vel * dt

		// Player contact damage & collision response
		hit_diff := player_pos - new_pos
		hit_dist_sq := linalg.length2(hit_diff)
		contact_dist := player_rad + e_rad
		if hit_dist_sq <= contact_dist * contact_dist {
			// Ranged enemies (preferred_range > 0) deal damage via projectiles only, not on collision
			if def.preferred_range <= 0 {
				state.enemies[i].attack_anim_timer = 0.34
				contact_dmg := state.enemies[i].damage
				if state.player.reflect_timer > 0 {
					state.enemies[i].pos = new_pos
					abilities.on_player_reflect_hit(state, i, contact_dmg)
					new_pos = state.enemies[i].pos
				} else if state.player.invuln_timer <= 0 {
					remaining_dmg := abilities.absorb_with_mana_shield(state, contact_dmg)
					if remaining_dmg > 0 {
						state.player.hp = max(0, state.player.hp - remaining_dmg)
						state.player.hurt_anim_timer = structs.HURT_ANIM_DUR
					}
					state.player.invuln_timer = structs.PLAYER_IFRAME_DURATION
				}
			}
			if hit_dist_sq > 0.0001 {
				hit_dist := math.sqrt(hit_dist_sq)
				push_out := (hit_diff / hit_dist) * (contact_dist - hit_dist + 4.0)
				new_pos -= push_out
			}
		}

		if abs(vel.x) > 8.0 {
			state.enemies[i].facing_left = vel.x < 0
		} else if in_aggro_range && abs(to_player.x) > 6.0 {
			state.enemies[i].facing_left = to_player.x < 0
		}

		state.enemies[i].vel = vel
		state.enemies[i].pos = new_pos
	}
}
