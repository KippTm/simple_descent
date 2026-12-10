package states

import "core:math"
import "core:math/linalg"
import "core:math/rand"
import rl "vendor:raylib"
import "../entities"
import "../structs"

// -----------------------------------------------------------------------------
// Simulation Step & Game Lifecycle
// -----------------------------------------------------------------------------

init_game :: proc(state: ^structs.Game_State) {
	state.settings = structs.default_settings()
	if rl.IsWindowReady() {
		load_runs_from_file(state)
		if load_settings_from_file(state) {
			apply_fullscreen_setting(state.settings.fullscreen)
		}
	}
	clear_loadout(state)
	reset_run(state)
	change_state(state, .Menu)
}

// Weighted selection of non-boss enemy tiers available for the given wave.
// Wave 1 is strictly the base Basic_Chaser; higher waves gradually unlock and
// mix in stronger tiers while keeping earlier tiers in the swarm.
pick_enemy_kind_for_wave :: proc(wave: int) -> structs.Enemy_Kind {
	if wave <= 1 {
		return .Basic_Chaser
	}

	w_basic: f32 = max(f32(60.0) - f32(wave - 1) * 3.0, 20.0)
	w_stalker: f32 = 25.0 + min(f32(wave - 2) * 2.0, 15.0) if wave >= structs.ENEMY_DEFS[.Fast_Stalker].min_wave else 0.0
	w_ranged: f32 = 16.0 + min(f32(wave - 3) * 2.0, 16.0) if wave >= structs.ENEMY_DEFS[.Ranged_Shooter].min_wave else 0.0
	w_brute: f32 = 12.0 + min(f32(wave - 4) * 2.0, 16.0) if wave >= structs.ENEMY_DEFS[.Heavy_Brute].min_wave else 0.0
	w_elite: f32 = 8.0 + min(f32(wave - 6) * 2.0, 18.0) if wave >= structs.ENEMY_DEFS[.Elite_Vanguard].min_wave else 0.0

	total := w_basic + w_stalker + w_ranged + w_brute + w_elite
	roll := rand.float32_range(0, total)

	if roll < w_basic do return .Basic_Chaser
	roll -= w_basic
	if roll < w_stalker do return .Fast_Stalker
	roll -= w_stalker
	if roll < w_ranged do return .Ranged_Shooter
	roll -= w_ranged
	if roll < w_brute do return .Heavy_Brute
	return .Elite_Vanguard
}

// Area-uniform random point inside the annulus [min_dist, max_dist] around player_pos
spawn_enemy_ring_pos :: proc(player_pos: [2]f32, min_dist, max_dist: f32) -> [2]f32 {
	angle := rand.float32_range(0, math.TAU)
	t := rand.float32()
	dist := math.sqrt(min_dist * min_dist + t * (max_dist * max_dist - min_dist * min_dist))
	return player_pos + [2]f32{math.cos(angle) * dist, math.sin(angle) * dist}
}

// Pick a well-spaced center for an enemy group (separated from previous group centers)
pick_group_center :: proc(
	player_pos: [2]f32,
	centers: [][2]f32,
	min_dist, max_dist, min_spacing: f32,
) -> [2]f32 {
	ATTEMPTS :: 16
	min_spacing_sq := min_spacing * min_spacing

	best_pos := spawn_enemy_ring_pos(player_pos, min_dist, max_dist)
	best_clearance_sq: f32 = -1.0

	for attempt in 0 ..< ATTEMPTS {
		cand := best_pos if attempt == 0 else spawn_enemy_ring_pos(player_pos, min_dist, max_dist)
		closest_sq: f32 = 1e30
		for c in centers {
			d2 := linalg.length2(cand - c)
			if d2 < closest_sq {
				closest_sq = d2
			}
		}
		if closest_sq >= min_spacing_sq {
			return cand
		}
		if closest_sq > best_clearance_sq {
			best_clearance_sq = closest_sq
			best_pos = cand
		}
	}
	return best_pos
}

// Pick a spawn position inside a group's cluster around group_center with local member spacing
spawn_group_member_pos :: proc(
	state: ^structs.Game_State,
	group_center: [2]f32,
	cluster_radius, min_spacing: f32,
	group_start_idx: int,
) -> [2]f32 {
	ATTEMPTS :: 16
	min_spacing_sq := min_spacing * min_spacing

	best_pos := group_center
	best_clearance_sq: f32 = -1.0

	for attempt in 0 ..< ATTEMPTS {
		cand := spawn_enemy_ring_pos(group_center, 0.0, cluster_radius)
		closest_sq: f32 = 1e30
		for i := group_start_idx; i < state.enemy_count; i += 1 {
			d2 := linalg.length2(cand - state.enemies[i].pos)
			if d2 < closest_sq {
				closest_sq = d2
			}
		}
		if closest_sq >= min_spacing_sq {
			return cand
		}
		if closest_sq > best_clearance_sq {
			best_clearance_sq = closest_sq
			best_pos = cand
		}
	}
	return best_pos
}

// Partition `total` wave enemies into packs where every pack has at least WAVE_GROUP_MIN_SIZE (5) enemies.
plan_wave_group_sizes :: proc(total: int) -> ([64]int, int) {
	sizes: [64]int
	if total <= 0 {
		return sizes, 0
	}
	if total < structs.WAVE_GROUP_MIN_SIZE {
		sizes[0] = total
		return sizes, 1
	}

	target_size := structs.WAVE_GROUP_MIN_SIZE + min(total / 25, 3) // 5..8 enemies per group
	num_groups := clamp(total / target_size, 1, len(sizes))
	for num_groups > 1 && (total / num_groups) < structs.WAVE_GROUP_MIN_SIZE {
		num_groups -= 1
	}

	base := total / num_groups
	rem := total % num_groups
	for g in 0 ..< num_groups {
		sizes[g] = base + (1 if g < rem else 0)
	}
	return sizes, num_groups
}

// Number of wave enemies spawned per wave (20 -> 30 -> 40 -> 52 -> 64 -> 76 -> ...)
wave_enemy_count :: proc(wave: int) -> int {
	w := max(wave, 1)
	count := 20 + (w - 1) * 10
	if w > 3 {
		count += (w - 3) * 2
	}
	return count
}

wave_spawn_max_dist :: proc(wave: int) -> f32 {
	w := max(wave, 1)
	return min(
		f32(structs.WAVE_SPAWN_BASE_MAX_DIST) + f32(w - 1) * f32(structs.WAVE_SPAWN_MAX_DIST_STEP),
		f32(structs.WAVE_SPAWN_MAX_DIST_CAP),
	)
}

// Pick which Layer 1 basic element to spawn for a new Spire (Fire, Water, Earth, Wind ONLY).
pick_layer1_spire_element :: proc(state: ^structs.Game_State) -> structs.Spec_Type {
	// Prefer elements that haven't been spawned on Layer 1 yet
	unseen: [4]structs.Spec_Type
	unseen_count := 0
	for elem in structs.LAYER_1_ELEMENTS {
		seen := false
		for i in 0 ..< state.spire_count {
			if state.spires[i].element == elem {
				seen = true
				break
			}
		}
		if !seen {
			unseen[unseen_count] = elem
			unseen_count += 1
		}
	}
	if unseen_count > 0 {
		return unseen[rand.int_max(unseen_count)]
	}

	// Next prefer elements not currently active (unclaimed)
	avail: [4]structs.Spec_Type
	avail_count := 0
	for elem in structs.LAYER_1_ELEMENTS {
		active := false
		for i in 0 ..< state.spire_count {
			if !state.spires[i].claimed && state.spires[i].element == elem {
				active = true
				break
			}
		}
		if !active {
			avail[avail_count] = elem
			avail_count += 1
		}
	}
	if avail_count > 0 {
		return avail[rand.int_max(avail_count)]
	}

	return structs.LAYER_1_ELEMENTS[rand.int_max(len(structs.LAYER_1_ELEMENTS))]
}

// Spawn a Layer 1 Basic Element Spire far out in the arena with its specialized Spire Guardian.
// Layer 1 exclusively spawns Fire, Water, Earth, and Wind spires, and never before Wave 5.
spawn_element_spire :: proc(state: ^structs.Game_State, element: structs.Spec_Type) -> int {
	if state.stage != 1 do return -1
	if !structs.is_basic_element(element) do return -1
	if state.spire_count >= structs.MAX_SPIRES do return -1

	// Choose a distant position far from the player and from existing spires
	ATTEMPTS :: 20
	min_sep_sq := f32(structs.SPIRE_MIN_SEPARATION) * f32(structs.SPIRE_MIN_SEPARATION)
	best_pos := spawn_enemy_ring_pos(state.player.pos, structs.SPIRE_SPAWN_MIN_DIST, structs.SPIRE_SPAWN_MAX_DIST)
	best_clear_sq: f32 = -1.0

	for attempt in 0 ..< ATTEMPTS {
		cand := best_pos if attempt == 0 else spawn_enemy_ring_pos(state.player.pos, structs.SPIRE_SPAWN_MIN_DIST, structs.SPIRE_SPAWN_MAX_DIST)
		closest_sq: f32 = 1e30
		for i in 0 ..< state.spire_count {
			d2 := linalg.length2(cand - state.spires[i].pos)
			if d2 < closest_sq {
				closest_sq = d2
			}
		}
		if closest_sq >= min_sep_sq {
			best_pos = cand
			break
		}
		if closest_sq > best_clear_sq {
			best_clear_sq = closest_sq
			best_pos = cand
		}
	}

	spire_idx := state.spire_count
	state.spire_count += 1
	state.spires[spire_idx] = structs.Element_Spire {
		pos               = best_pos,
		radius            = structs.SPIRE_RADIUS,
		element           = element,
		guardian_defeated = false,
		claimed           = false,
		discovered        = false,
	}

	// Spawn a specialized Spire Guardian right beside the Spire to defend it
	angle := rand.float32_range(0, math.TAU)
	guardian_pos := best_pos + [2]f32{math.cos(angle) * 44.0, math.sin(angle) * 44.0}
	entities.spawn_spire_guardian(state, guardian_pos, element, spire_idx)
	return spire_idx
}

maybe_spawn_wave_spire :: proc(state: ^structs.Game_State) {
	if state.stage != 1 do return
	if state.wave < structs.SPIRE_MIN_WAVE do return
	if state.spire_count >= structs.MAX_SPIRES do return

	// Spawn a new basic element spire on Wave 5, 7, 9, 11, ... (up to 4 active unclaimed spires)
	if (state.wave - structs.SPIRE_MIN_WAVE) % 2 != 0 do return

	unclaimed := 0
	for i in 0 ..< state.spire_count {
		if !state.spires[i].claimed {
			unclaimed += 1
		}
	}
	if unclaimed >= len(structs.LAYER_1_ELEMENTS) do return

	elem := pick_layer1_spire_element(state)
	spawn_element_spire(state, elem)
}

spawn_wave :: proc(state: ^structs.Game_State) {
	total := wave_enemy_count(state.wave)
	group_sizes, group_count := plan_wave_group_sizes(total)

	cluster_rad := f32(structs.WAVE_GROUP_CLUSTER_RADIUS)
	min_dist := f32(structs.WAVE_SPAWN_MIN_DIST)
	max_dist := wave_spawn_max_dist(state.wave)
	member_spacing := f32(structs.WAVE_SPAWN_MIN_SPACING)

	// Build deterministic queue of guaranteed debut / boss enemies to lead packs
	special_queue: [16]structs.Enemy_Kind
	special_count := 0

	// Spawn a Boss every 5th wave (scaling count gently on deep runs)
	if state.wave >= structs.ENEMY_DEFS[.Boss].min_wave && state.wave % 5 == 0 {
		boss_count := 1 + (state.wave - 5) / 10
		for _ in 0 ..< boss_count {
			if special_count < len(special_queue) {
				special_queue[special_count] = .Boss
				special_count += 1
			}
		}
	}

	// Guarantee at least one enemy of a newly unlocked tier on its debut wave
	for kind in structs.Enemy_Kind {
		if kind == .Basic_Chaser || kind == .Boss do continue
		if structs.ENEMY_DEFS[kind].min_wave == state.wave && special_count < len(special_queue) {
			special_queue[special_count] = kind
			special_count += 1
		}
	}

	group_centers: [64][2]f32
	special_cursor := 0

	for g in 0 ..< group_count {
		g_size := group_sizes[g]
		has_boss := special_cursor < special_count && special_queue[special_cursor] == .Boss
		c_min := (f32(structs.WAVE_SPAWN_BOSS_MIN_DIST) if has_boss else min_dist) + cluster_rad
		c_max := max(c_min + 120.0, max_dist - cluster_rad)

		center := pick_group_center(
			state.player.pos,
			group_centers[:g],
			c_min,
			c_max,
			structs.WAVE_GROUP_MIN_SPACING,
		)
		group_centers[g] = center

		group_start_idx := state.enemy_count
		for m in 0 ..< g_size {
			kind: structs.Enemy_Kind
			if special_cursor < special_count {
				kind = special_queue[special_cursor]
				special_cursor += 1
			} else {
				kind = pick_enemy_kind_for_wave(state.wave)
			}

			// First member of a boss pack anchors right at the center; others cluster around it
			pos := center if (m == 0 && kind == .Boss) else spawn_group_member_pos(state, center, cluster_rad, member_spacing, group_start_idx)
			entities.spawn_enemy(state, pos, kind)
		}
	}

	wave_total := wave_enemies_remaining(state)
	state.wave_timer = 0
	state.wave_kills = 0
	state.wave_enemy_total = wave_total
	state.kill_quota = wave_total

	// From Wave 5 onward on Layer 1, spawn searchable Basic Element Spires (Fire, Water, Earth, Wind)
	maybe_spawn_wave_spire(state)
}

// Count remaining normal wave enemies (excluding undefeated Spire Guardians so spires persist across waves)
wave_enemies_remaining :: proc(state: ^structs.Game_State) -> int {
	count := 0
	for i in 0 ..< state.enemy_count {
		if !state.enemies[i].is_spire_guardian {
			count += 1
		}
	}
	return count
}

// Advance inter-wave gap timer once all wave enemies are cleared and spawn the next wave when ready.
// Fully restores HP and refills/increases mana once per cleared wave. Returns true on the tick a new wave is spawned.
update_wave_progression :: proc(state: ^structs.Game_State, dt: f32) -> bool {
	if wave_enemies_remaining(state) > 0 {
		state.wave_timer += dt
		state.spawn_timer = 0
		return false
	}

	if state.last_healed_wave < state.wave {
		state.last_healed_wave = state.wave
		if state.player.hp > 0 {
			state.player.hp = state.player.max_hp
			state.player.max_mana += f32(structs.WAVE_CLEAR_MANA_GAIN)
			state.player.mana = state.player.max_mana
		}
	}

	state.spawn_timer += dt
	if state.spawn_timer >= structs.WAVE_GAP_DURATION {
		state.spawn_timer = 0
		state.wave += 1
		spawn_wave(state)
		return true
	}
	return false
}

reset_run :: proc(state: ^structs.Game_State) {
	state.run_timer = 0
	state.stage = 1
	state.wave = 1
	state.wave_timer = 0
	state.last_healed_wave = 0
	state.wave_kills = 0
	state.wave_enemy_total = 0
	state.kill_count = 0
	state.kill_quota = 0
	state.spawn_timer = 0
	state.enemy_count = 0
	state.projectile_count = 0
	state.hazard_count = 0
	state.spire_count = 0
	state.active_spire_idx = -1
	state.spire_select_cursor = 0

	entities.init_player(&state.player, state.selected_loadout)

	spawn_wave(state)
	entities.grid_rebuild(state)
}

update_playing :: proc(state: ^structs.Game_State, dt: f32, camera: rl.Camera2D) {
	if rl.IsKeyPressed(.ESCAPE) || rl.IsKeyPressed(.P) {
		change_state(state, .Paused)
		return
	}

	state.run_timer += dt

	// Debug key: hold SPACE to stress-test spawning 100 enemies per frame
	if rl.IsKeyDown(.SPACE) {
		for _ in 0 ..< 100 {
			kind := pick_enemy_kind_for_wave(state.wave)
			prev_count := state.enemy_count
			entities.spawn_enemy(state, spawn_enemy_ring_pos(state.player.pos, 400, 750), kind)
			if state.enemy_count > prev_count {
				state.wave_enemy_total += 1
			}
		}
	}

	// 1. Rebuild Spatial Hash Grid in O(N)
	entities.grid_rebuild(state)

	// 2. Update Player Movement & Abilities
	entities.update_player(state, dt, camera)

	// 3. Update Projectiles & Ground Hazards (Elemental Trails, Pools, Quakes, Gusts)
	entities.update_projectiles(state, dt)
	entities.update_hazards(state, dt)

	// 4. Update Enemies (Aggro AI, Spire Guardian Specials, Separation & Contact Damage)
	entities.update_enemies(state, dt)

	// Mark nearby spires as discovered and tick depletion collapse animations
	for i in 0 ..< state.spire_count {
		if !state.spires[i].discovered && linalg.length2(state.player.pos - state.spires[i].pos) <= 640.0 * 640.0 {
			state.spires[i].discovered = true
		}
		if state.spires[i].deplete_timer > 0 {
			state.spires[i].deplete_timer = max(0, state.spires[i].deplete_timer - dt)
		}
	}

	// Check player death -> record top-3 run and return to Main Menu
	if state.player.hp <= 0 {
		record_and_save_current_run(state)
		change_state(state, .Menu)
		return
	}

	// Check if any ability hit a milestone level (3, 6, 9, ...) to pick its upgrade focus
	if check_pending_upgrade_focus(state) {
		return
	}

	// Interact with an unlocked, unclaimed Element Spire via [E]
	if rl.IsKeyPressed(.E) {
		spire_idx := find_interactable_spire(state)
		if spire_idx >= 0 {
			open_spire_select(state, spire_idx)
			return
		}
	}

	// 5. Wave Progression: after clearing wave enemies, pause for WAVE_GAP_DURATION before spawning the next
	update_wave_progression(state, dt)
}
