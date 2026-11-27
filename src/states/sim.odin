package states

import "core:math"
import "core:math/rand"
import rl "vendor:raylib"
import "../entities"
import "../structs"

// -----------------------------------------------------------------------------
// Simulation Step & Game Lifecycle
// -----------------------------------------------------------------------------

init_game :: proc(state: ^structs.Game_State) {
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

spawn_enemy_ring_pos :: proc(player_pos: [2]f32, min_dist, max_dist: f32) -> [2]f32 {
	angle := rand.float32_range(0, math.TAU)
	dist := rand.float32_range(min_dist, max_dist)
	return player_pos + [2]f32{math.cos(angle) * dist, math.sin(angle) * dist}
}

spawn_wave :: proc(state: ^structs.Game_State) {
	// Keep the first couple of waves small (4 -> 6 -> 8 -> ...) so the player
	// can focus on individual enemies, ramping gradually with later waves.
	count := 4 + (state.wave - 1) * 2
	if state.wave > 3 {
		count += (state.wave - 3) * 2
	}

	remaining := count

	// Spawn a Boss every 5th wave (scaling count gently on deep runs)
	if state.wave >= structs.ENEMY_DEFS[.Boss].min_wave && state.wave % 5 == 0 {
		boss_count := 1 + (state.wave - 5) / 10
		for _ in 0 ..< boss_count {
			entities.spawn_enemy(state, spawn_enemy_ring_pos(state.player.pos, 320, 480), .Boss)
			remaining = max(remaining - 1, 0)
		}
	}

	// Guarantee at least one enemy of a newly unlocked tier on its debut wave
	for kind in structs.Enemy_Kind {
		if kind == .Basic_Chaser || kind == .Boss do continue
		if structs.ENEMY_DEFS[kind].min_wave == state.wave && remaining > 0 {
			entities.spawn_enemy(state, spawn_enemy_ring_pos(state.player.pos, 260, 480), kind)
			remaining -= 1
		}
	}

	for _ in 0 ..< remaining {
		kind := pick_enemy_kind_for_wave(state.wave)
		entities.spawn_enemy(state, spawn_enemy_ring_pos(state.player.pos, 240, 480), kind)
	}
}

reset_run :: proc(state: ^structs.Game_State) {
	state.run_timer = 0
	state.stage = 1
	state.wave = 1
	state.kill_count = 0
	state.kill_quota = 40
	state.spawn_timer = 0
	state.enemy_count = 0
	state.projectile_count = 0

	entities.init_player(&state.player, state.selected_loadout)

	spawn_wave(state)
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
			entities.spawn_enemy(state, spawn_enemy_ring_pos(state.player.pos, 400, 750), kind)
		}
	}

	// 1. Rebuild Spatial Hash Grid in O(N)
	entities.grid_rebuild(state)

	// 2. Update Player Movement & Melee Auto-Attack
	entities.update_player(state, dt, camera)

	// 3. Update Projectiles & Query Spatial Grid for Hits
	entities.update_projectiles(state, dt)

	// 4. Update Enemies (Chaser AI + Spatial Grid Local Separation + Contact Damage)
	entities.update_enemies(state, dt)

	// Check player death -> return to Main Menu (or reset)
	if state.player.hp <= 0 {
		change_state(state, .Menu)
		return
	}

	// Check if any ability hit a milestone level (3, 6, 9, ...) to pick its upgrade focus
	if check_pending_upgrade_focus(state) {
		return
	}

	// 5. Wave Progression: when wave is cleared, spawn the next wave after a brief breather
	if state.enemy_count == 0 {
		state.spawn_timer += dt
		if state.spawn_timer >= 1.0 {
			state.spawn_timer = 0
			state.wave += 1
			spawn_wave(state)
		}
	}
}
