package tests

import "core:math"
import "core:math/linalg"
import "core:testing"
import "../src/abilities"
import "../src/entities"
import "../src/states"
import "../src/structs"

@(test)
test_enemy_tiers_strictly_stronger_from_base :: proc(t: ^testing.T) {
	// Verify Basic_Chaser preserves the exact original baseline stats
	base := structs.ENEMY_DEFS[.Basic_Chaser]
	testing.expect_value(t, base.tier, 1)
	testing.expect_value(t, base.base_hp, f32(40.0))
	testing.expect_value(t, base.base_damage, f32(12.0))
	testing.expect_value(t, base.radius, f32(10.0))
	testing.expect_value(t, base.xp_reward, f32(2.0))

	// Every successive tier must be strictly stronger in HP, damage, and XP
	ordered := [?]structs.Enemy_Kind{
		.Basic_Chaser,
		.Fast_Stalker,
		.Ranged_Shooter,
		.Heavy_Brute,
		.Elite_Vanguard,
		.Boss,
	}

	for i in 0 ..< len(ordered) {
		def := structs.ENEMY_DEFS[ordered[i]]
		testing.expect_value(t, def.kind, ordered[i])
		testing.expect(t, def.name != "", "Expected enemy tier to have a name")
		testing.expect_value(t, def.tier, i + 1)
		testing.expect_value(t, abilities.enemy_xp_reward(ordered[i]), def.xp_reward)

		if i > 0 {
			prev := structs.ENEMY_DEFS[ordered[i - 1]]
			testing.expect(t, def.base_hp > prev.base_hp, "Expected higher tier HP > previous tier HP")
			testing.expect(t, def.base_damage > prev.base_damage, "Expected higher tier damage > previous tier damage")
			testing.expect(t, def.xp_reward > prev.xp_reward, "Expected higher tier XP > previous tier XP")
		}
	}
}

@(test)
test_spawn_enemy_applies_tier_stats :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 1
	entities.init_player(&state.player)

	for kind in structs.Enemy_Kind {
		state.enemy_count = 0
		entities.spawn_enemy(state, {100, 0}, kind)
		testing.expect_value(t, state.enemy_count, 1)

		def := structs.ENEMY_DEFS[kind]
		e := state.enemies[0]
		testing.expect_value(t, e.kind, kind)
		testing.expect_value(t, e.hp, def.base_hp)
		testing.expect_value(t, e.max_hp, def.base_hp)
		testing.expect_value(t, e.damage, def.base_damage)
		testing.expect_value(t, e.radius, def.radius)
		testing.expect(
			t,
			e.speed >= def.base_speed - def.speed_jitter - 0.01 &&
			e.speed <= def.base_speed + def.speed_jitter + 0.01,
			"Expected spawned speed within tier speed +/- jitter range",
		)
	}
}

@(test)
test_wave_multiplier_gently_scales_enemies :: proc(t: ^testing.T) {
	// Wave 0 and Wave 1 use exact base stats (1.0x)
	testing.expect_value(t, structs.wave_strength_multiplier(0), f32(1.0))
	testing.expect_value(t, structs.wave_strength_multiplier(1), f32(1.0))
	testing.expect_value(t, structs.wave_speed_multiplier(1), f32(1.0))

	// Wave 2 should be only a very small bit stronger (+2% HP/damage, +0.5% speed)
	m1 := structs.wave_strength_multiplier(1)
	m2 := structs.wave_strength_multiplier(2)
	m10 := structs.wave_strength_multiplier(10)
	testing.expect(t, m2 > m1 && (m2 - m1) <= 0.03, "Expected very small wave-over-wave strength increase")
	testing.expect(t, m10 > m2, "Expected wave multiplier to keep increasing with wave number")

	s1 := structs.wave_speed_multiplier(1)
	s2 := structs.wave_speed_multiplier(2)
	testing.expect(t, s2 > s1 && (s2 - s1) <= 0.01, "Expected very small wave-over-wave speed increase")
	testing.expect_value(t, structs.wave_speed_multiplier(1000), f32(structs.WAVE_SPEED_MULT_CAP))

	// Spawn enemies at Wave 1 vs Wave 2 vs Wave 10 and verify scaled HP & damage
	state := new(structs.Game_State)
	defer free(state)
	entities.init_player(&state.player)

	state.wave = 1
	entities.spawn_enemy(state, {100, 0}, .Heavy_Brute)
	w1_hp := state.enemies[0].max_hp
	w1_dmg := state.enemies[0].damage

	state.enemy_count = 0
	state.wave = 2
	entities.spawn_enemy(state, {100, 0}, .Heavy_Brute)
	w2_hp := state.enemies[0].max_hp
	w2_dmg := state.enemies[0].damage

	state.enemy_count = 0
	state.wave = 10
	entities.spawn_enemy(state, {100, 0}, .Heavy_Brute)
	w10_hp := state.enemies[0].max_hp
	w10_dmg := state.enemies[0].damage

	testing.expect(t, math.abs(w2_hp - w1_hp * m2) < 0.01, "Expected Wave 2 HP to match strength multiplier")
	testing.expect(t, math.abs(w2_dmg - w1_dmg * m2) < 0.01, "Expected Wave 2 damage to match strength multiplier")
	testing.expect(t, math.abs(w10_hp - w1_hp * m10) < 0.01, "Expected Wave 10 HP to match strength multiplier")
	testing.expect(t, math.abs(w10_dmg - w1_dmg * m10) < 0.01, "Expected Wave 10 damage to match strength multiplier")
}

@(test)
test_higher_tier_enemy_deals_more_contact_damage :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 1
	entities.init_player(&state.player)
	state.player.pos = {0, 0}

	// Heavy Brute deals 24.0 contact damage at wave 1 (vs 12.0 for Basic Chaser)
	entities.spawn_enemy(state, {5, 0}, .Heavy_Brute)
	entities.grid_rebuild(state)
	entities.update_enemies(state, 1.0 / 60.0)

	expected_hp := state.player.max_hp - structs.ENEMY_DEFS[.Heavy_Brute].base_damage
	testing.expect_value(t, state.player.hp, expected_hp)
}

@(test)
test_ranged_shooter_fires_and_damages_player :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 1
	entities.init_player(&state.player)
	state.player.pos = {0, 0}

	// Place Ranged_Shooter at its preferred range with attack timer ready to fire
	entities.spawn_enemy(state, {200, 0}, .Ranged_Shooter)
	state.enemies[0].attack_timer = 0.01

	entities.grid_rebuild(state)
	entities.update_enemies(state, 0.05)

	testing.expect_value(t, state.projectile_count, 1)
	testing.expect_value(t, state.projectiles[0].kind, structs.Projectile_Kind.Enemy_Bolt)
	testing.expect_value(t, state.projectiles[0].damage, structs.ENEMY_DEFS[.Ranged_Shooter].base_damage)

	// Step projectile until it hits the player
	dt: f32 = 1.0 / 60.0
	for _ in 0 ..< 120 {
		if state.projectile_count == 0 do break
		entities.grid_rebuild(state)
		entities.update_projectiles(state, dt)
	}

	testing.expect_value(t, state.projectile_count, 0)
	testing.expect_value(t, state.player.hp, state.player.max_hp - structs.ENEMY_DEFS[.Ranged_Shooter].base_damage)
	testing.expect(t, state.player.invuln_timer > 0, "Expected enemy bolt hit to trigger player i-frames")
}

@(test)
test_ranged_shooter_collision_deals_no_damage :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 1
	entities.init_player(&state.player, {.Reflect, .Mana_Shield, .Dash})
	state.player.pos = {0, 0}

	// Place Ranged_Shooter directly overlapping the player with attack timer not ready
	entities.spawn_enemy(state, {5, 0}, .Ranged_Shooter)
	state.enemies[0].attack_timer = 5.0
	start_enemy_hp := state.enemies[0].hp

	// Activate Mana Shield and verify collision does not drain shield, deal HP damage, or trigger i-frames
	abilities.trigger_ability(state, 1, {1, 0}, {0, 0})
	start_shield := state.player.shield_hp
	testing.expect(t, start_shield > 0, "Expected Mana Shield to be active")

	entities.grid_rebuild(state)
	entities.update_enemies(state, 1.0 / 60.0)

	testing.expect_value(t, state.player.hp, state.player.max_hp)
	testing.expect_value(t, state.player.shield_hp, start_shield)
	testing.expect_value(t, state.player.invuln_timer, f32(0.0))
	testing.expect(
		t,
		linalg.distance(state.player.pos, state.enemies[0].pos) >= state.player.radius + state.enemies[0].radius,
		"Expected colliding ranged enemy to still be pushed out of player overlap",
	)

	// Move Ranged_Shooter back into contact while Reflect is active -> no melee parry damage or XP
	state.enemies[0].pos = {5, 0}
	abilities.trigger_ability(state, 0, {1, 0}, {0, 0})
	testing.expect(t, state.player.reflect_timer > 0, "Expected Reflect to be active")

	entities.grid_rebuild(state)
	entities.update_enemies(state, 1.0 / 60.0)

	testing.expect_value(t, state.player.hp, state.player.max_hp)
	testing.expect_value(t, state.player.invuln_timer, f32(0.0))
	testing.expect_value(t, state.enemies[0].hp, start_enemy_hp)
	testing.expect_value(t, state.player.abilities[0].xp, f32(0.0))
}

@(test)
test_reflect_parries_enemy_bolt :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 1
	entities.init_player(&state.player, {.Reflect, .Mana_Bolt, .Dash})
	state.player.pos = {0, 0}

	// Activate Reflect and spawn an incoming Enemy_Bolt right in front of player
	abilities.trigger_ability(state, 0, {1, 0}, {0, 0})
	entities.spawn_enemy_projectile(state, {12, 0}, {-1, 0}, 260.0, 5.0, 18.0, 2.0)

	entities.grid_rebuild(state)
	entities.update_projectiles(state, 1.0 / 60.0)

	// Player takes 0 damage, bolt becomes a player Bolt flying back right, Reflect gains XP
	testing.expect_value(t, state.player.hp, state.player.max_hp)
	testing.expect_value(t, state.projectile_count, 1)
	testing.expect_value(t, state.projectiles[0].kind, structs.Projectile_Kind.Bolt)
	testing.expect(t, state.projectiles[0].vel.x > 0, "Expected reflected bolt to reverse direction")
	testing.expect(t, state.player.abilities[0].xp > 0, "Expected Reflect to gain XP on projectile parry")
}

@(test)
test_wave_spawning_introduces_tiers_and_boss :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)
	entities.init_player(&state.player)

	has_kind :: proc(state: ^structs.Game_State, kind: structs.Enemy_Kind) -> bool {
		for i in 0 ..< state.enemy_count {
			if state.enemies[i].kind == kind do return true
		}
		return false
	}

	// Wave 1: strictly Basic_Chaser
	state.wave = 1
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect(t, state.enemy_count > 0, "Expected Wave 1 to spawn enemies")
	for i in 0 ..< state.enemy_count {
		testing.expect_value(t, state.enemies[i].kind, structs.Enemy_Kind.Basic_Chaser)
	}

	// Wave 2: introduces Fast_Stalker
	state.wave = 2
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect(t, has_kind(state, .Fast_Stalker), "Expected Wave 2 to include Fast_Stalker")

	// Wave 3: introduces Ranged_Shooter
	state.wave = 3
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect(t, has_kind(state, .Ranged_Shooter), "Expected Wave 3 to include Ranged_Shooter")

	// Wave 4: introduces Heavy_Brute
	state.wave = 4
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect(t, has_kind(state, .Heavy_Brute), "Expected Wave 4 to include Heavy_Brute")

	// Wave 5: spawns Boss
	state.wave = 5
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect(t, has_kind(state, .Boss), "Expected Wave 5 to include Boss")

	// Wave 6: introduces Elite_Vanguard
	state.wave = 6
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect(t, has_kind(state, .Elite_Vanguard), "Expected Wave 6 to include Elite_Vanguard")
}

@(test)
test_enemy_only_moves_toward_player_within_aggro_range :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 1
	entities.init_player(&state.player)
	state.player.pos = {0, 0}

	chaser_def := structs.ENEMY_DEFS[.Basic_Chaser]
	ranged_def := structs.ENEMY_DEFS[.Ranged_Shooter]
	testing.expect(t, chaser_def.aggro_range > 0, "Expected Basic_Chaser to have positive aggro_range")
	testing.expect(t, ranged_def.aggro_range >= ranged_def.attack_range, "Expected Ranged_Shooter aggro_range >= attack_range")

	far_pos := [2]f32{chaser_def.aggro_range + 160.0, 0}
	near_pos := [2]f32{chaser_def.aggro_range - 120.0, 0}
	far_ranged_pos := [2]f32{0, ranged_def.aggro_range + 160.0}

	entities.spawn_enemy(state, far_pos, .Basic_Chaser)
	entities.spawn_enemy(state, near_pos, .Basic_Chaser)
	entities.spawn_enemy(state, far_ranged_pos, .Ranged_Shooter)
	state.enemies[2].attack_timer = 0.01

	dt: f32 = 1.0 / 60.0
	for _ in 0 ..< 30 {
		entities.grid_rebuild(state)
		entities.update_enemies(state, dt)
	}

	// Out-of-range chaser stays put
	testing.expect_value(t, state.enemies[0].pos, far_pos)
	testing.expect_value(t, state.enemies[0].vel, [2]f32{0, 0})

	// In-range chaser moves closer to player
	testing.expect(t, state.enemies[1].pos.x < near_pos.x - 10.0, "Expected in-range chaser to approach player")

	// Out-of-range ranged shooter neither moves nor fires
	testing.expect_value(t, state.enemies[2].pos, far_ranged_pos)
	testing.expect_value(t, state.projectile_count, 0)

	// Move player within aggro_range of the far chaser -> now it starts chasing
	state.player.pos = {chaser_def.aggro_range + 60.0, 0}
	for _ in 0 ..< 15 {
		entities.grid_rebuild(state)
		entities.update_enemies(state, dt)
	}
	testing.expect(t, state.enemies[0].pos.x < far_pos.x - 5.0, "Expected chaser to pursue once player enters aggro range")
}

@(test)
test_wave_gap_delays_next_wave_spawn :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player)
	state.wave = 1
	state.enemy_count = 0
	state.spawn_timer = 0

	// Halfway through the inter-wave gap: still wave 1 with no enemies
	spawned := states.update_wave_progression(state, structs.WAVE_GAP_DURATION * 0.5)
	testing.expect_value(t, spawned, false)
	testing.expect_value(t, state.wave, 1)
	testing.expect_value(t, state.enemy_count, 0)
	testing.expect(t, state.spawn_timer > 0, "Expected wave gap timer to accumulate while cleared")

	// Just before the gap finishes: still waiting
	spawned = states.update_wave_progression(state, structs.WAVE_GAP_DURATION * 0.45)
	testing.expect_value(t, spawned, false)
	testing.expect_value(t, state.wave, 1)
	testing.expect_value(t, state.enemy_count, 0)

	// Completing the gap spawns Wave 2 and resets timer
	spawned = states.update_wave_progression(state, structs.WAVE_GAP_DURATION * 0.1)
	testing.expect_value(t, spawned, true)
	testing.expect_value(t, state.wave, 2)
	testing.expect_value(t, state.enemy_count, states.wave_enemy_count(2))
	testing.expect_value(t, state.spawn_timer, f32(0.0))

	// While enemies remain alive, progression does not advance and keeps timer reset
	state.spawn_timer = 1.5
	spawned = states.update_wave_progression(state, 1.0)
	testing.expect_value(t, spawned, false)
	testing.expect_value(t, state.wave, 2)
	testing.expect_value(t, state.spawn_timer, f32(0.0))
}

@(test)
test_wave_spawns_more_enemies_spread_out :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player)
	state.player.pos = {0, 0}

	// Verify larger and strictly increasing wave counts & min group size >= 5
	c1 := states.wave_enemy_count(1)
	c2 := states.wave_enemy_count(2)
	c3 := states.wave_enemy_count(3)
	c5 := states.wave_enemy_count(5)
	testing.expect(t, c1 >= 20, "Expected Wave 1 to have at least 20 enemies")
	testing.expect(t, c2 > c1 && c3 > c2 && c5 > c3, "Expected enemy count to scale up per wave")

	for wave in 1 ..= 10 {
		total := states.wave_enemy_count(wave)
		sizes, g_count := states.plan_wave_group_sizes(total)
		testing.expect(t, g_count >= 1, "Expected at least 1 enemy group")
		sum := 0
		for g in 0 ..< g_count {
			testing.expect(t, sizes[g] >= structs.WAVE_GROUP_MIN_SIZE, "Expected every enemy group to have at least 5 enemies")
			sum += sizes[g]
		}
		testing.expect_value(t, sum, total)
	}

	// Spawn Wave 2 on Layer 1 and verify radial bounds and wide spread between enemies
	state.stage = 1
	state.wave = 2
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect_value(t, state.enemy_count, c2)

	max_allowed := states.wave_spawn_max_dist(2)
	max_seen_dist: f32 = 0

	for i in 0 ..< state.enemy_count {
		d := linalg.distance(state.player.pos, state.enemies[i].pos)
		testing.expect(t, d >= f32(structs.WAVE_SPAWN_MIN_DIST) - 0.01, "Expected enemy outside minimum spawn radius")
		testing.expect(t, d <= max_allowed + 0.01, "Expected enemy inside maximum spawn radius")
		if d > max_seen_dist do max_seen_dist = d
	}

	testing.expect(t, max_seen_dist > 800.0, "Expected wave enemy groups to spread far across the arena")
}

@(test)
test_element_spires_layer1_wave5_and_guardian_unlock :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player, {.Reflect, .Dash, .Mend})
	state.player.pos = {0, 0}
	state.stage = 1

	// Waves 1..4 must NEVER spawn element spires
	for w in 1 ..< structs.SPIRE_MIN_WAVE {
		state.wave = w
		state.enemy_count = 0
		states.spawn_wave(state)
		testing.expect_value(t, state.spire_count, 0)
	}

	// Wave 5 on Layer 1 spawns a Basic Element Spire (Fire/Water/Earth/Wind ONLY) far out with a strong Guardian
	state.wave = structs.SPIRE_MIN_WAVE
	state.enemy_count = 0
	states.spawn_wave(state)
	testing.expect_value(t, state.spire_count, 1)

	spire := state.spires[0]
	testing.expect(t, structs.is_basic_element(spire.element), "Expected Layer 1 Spire to be Fire, Water, Earth, or Wind")
	testing.expect_value(t, spire.guardian_defeated, false)
	testing.expect_value(t, spire.claimed, false)
	testing.expect(
		t,
		linalg.distance(state.player.pos, spire.pos) >= f32(structs.SPIRE_SPAWN_MIN_DIST) - 0.01,
		"Expected Spire to spawn far away so player must search for it",
	)

	// Locate the Spire Guardian and verify specialization & high HP
	guardian_idx := -1
	for i in 0 ..< state.enemy_count {
		if state.enemies[i].is_spire_guardian && state.enemies[i].spire_idx == 0 {
			guardian_idx = i
			break
		}
	}
	testing.expect(t, guardian_idx >= 0, "Expected Spire to spawn a defending Guardian")
	guardian := state.enemies[guardian_idx]
	testing.expect_value(t, guardian.spec_type, spire.element)
	testing.expect(
		t,
		guardian.max_hp > structs.ENEMY_DEFS[.Elite_Vanguard].base_hp * 2.0,
		"Expected Spire Guardian to be significantly harder to kill than normal mobs",
	)

	// Spire cannot be infused before defeating its Guardian
	state.player.pos = spire.pos
	testing.expect_value(t, states.find_interactable_spire(state), -1)

	// Defeat the Guardian -> Spire unlocks and can infuse eligible abilities (Reflect, Dash), rejecting Mend
	state.enemies[guardian_idx].hp = 0
	entities.grid_rebuild(state)
	entities.update_enemies(state, 1.0 / 60.0)
	testing.expect_value(t, state.spires[0].guardian_defeated, true)
	testing.expect_value(t, states.find_interactable_spire(state), 0)

	states.open_spire_select(state, 0)
	testing.expect_value(t, state.current_state, structs.State_Kind.Spire_Select)

	// Slot 2 is Mend -> cannot take basic elements on Layer 1
	testing.expect_value(t, states.try_infuse_from_active_spire(state, 2), false)
	testing.expect_value(t, state.spires[0].claimed, false)

	// Slot 0 is Reflect -> accepts Layer 1 basic element and claims the Spire
	testing.expect_value(t, states.try_infuse_from_active_spire(state, 0), true)
	testing.expect_value(t, state.spires[0].claimed, true)
	testing.expect_value(t, state.player.abilities[0].spec_type, spire.element)
	testing.expect_value(t, state.player.abilities[0].spec_tier, 1)
	testing.expect_value(t, state.current_state, structs.State_Kind.Playing)

	// Layer 2 (stage = 2) must NOT spawn Layer 1 basic element spires
	state.stage = 2
	prev_spires := state.spire_count
	state.wave = 7
	states.maybe_spawn_wave_spire(state)
	testing.expect_value(t, state.spire_count, prev_spires)
}

@(test)
test_wave_clear_restores_full_hp_once_per_wave :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player)
	state.wave = 1
	state.last_healed_wave = 0
	state.enemy_count = 0
	state.player.hp = 35.0
	state.player.mana = 12.0
	start_max_mana := state.player.max_mana

	// First tick with 0 wave enemies restores full HP, increases max_mana, and refills mana
	states.update_wave_progression(state, 1.0)
	testing.expect_value(t, state.player.hp, state.player.max_hp)
	testing.expect_value(t, state.player.max_mana, start_max_mana + f32(structs.WAVE_CLEAR_MANA_GAIN))
	testing.expect_value(t, state.player.mana, state.player.max_mana)

	// Subsequent ticks during the same inter-wave gap must NOT re-heal or increase max_mana again
	state.player.hp = 60.0
	state.player.mana = 20.0
	states.update_wave_progression(state, 1.0)
	testing.expect_value(t, state.player.hp, f32(60.0))
	testing.expect_value(t, state.player.max_mana, start_max_mana + f32(structs.WAVE_CLEAR_MANA_GAIN))
	testing.expect_value(t, state.player.mana, f32(20.0))

	states.update_wave_progression(state, structs.WAVE_GAP_DURATION) // spawns Wave 2
	testing.expect_value(t, state.wave, 2)
	state.enemy_count = 0
	state.player.hp = 12.0
	states.update_wave_progression(state, 0.5)
	testing.expect_value(t, state.player.hp, state.player.max_hp)
}

@(test)
test_passive_hp_regen_and_wave_timer :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player)
	testing.expect(t, state.player.hp_regen > 0 && state.player.hp_regen <= 2.0, "Expected slow passive HP regen rate")

	// Passive HP regen slowly ticks HP up and clamps cleanly at max_hp
	state.player.hp = 50.0
	entities.regenerate_player_hp(&state.player, 5.0)
	testing.expect(
		t,
		math.abs(state.player.hp - (50.0 + state.player.hp_regen * 5.0)) < 0.01,
		"Expected passive HP regen over 5s",
	)
	entities.regenerate_player_hp(&state.player, 500.0)
	testing.expect_value(t, state.player.hp, state.player.max_hp)

	// Dead player (0 HP) must NOT regenerate back to life
	state.player.hp = 0.0
	entities.regenerate_player_hp(&state.player, 10.0)
	testing.expect_value(t, state.player.hp, f32(0.0))

	// Wave timer increments during active wave, pauses during gap, and resets on next wave spawn
	states.reset_run(state)
	testing.expect_value(t, state.wave_timer, f32(0.0))
	testing.expect(t, state.enemy_count > 0, "Expected Wave 1 enemies")

	states.update_wave_progression(state, 1.25)
	states.update_wave_progression(state, 0.75)
	testing.expect(t, math.abs(state.wave_timer - 2.0) < 0.01, "Expected wave timer to track active wave time")

	// Clear wave -> timer pauses during inter-wave gap
	state.enemy_count = 0
	states.update_wave_progression(state, 1.5)
	testing.expect(t, math.abs(state.wave_timer - 2.0) < 0.01, "Expected wave timer to pause once wave is cleared")

	// Next wave spawns -> wave timer resets to 0
	spawned := states.update_wave_progression(state, structs.WAVE_GAP_DURATION)
	testing.expect_value(t, spawned, true)
	testing.expect_value(t, state.wave, 2)
	testing.expect_value(t, state.wave_timer, f32(0.0))
}

@(test)
test_fire_spire_guardian_exploding_fireball_and_flame_dash :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	state.wave = 5
	entities.init_player(&state.player, {.Reflect, .Mana_Bolt, .Dash})
	state.player.pos = {0, 0}

	idx := entities.spawn_spire_guardian(state, {220, 0}, .Fire, 0)
	testing.expect_value(t, idx, 0)

	// Ability 1: Exploding Fireball fires when special_timer reaches 0
	state.enemies[0].special_timer = 0.01
	state.enemies[0].utility_timer = 10.0
	entities.grid_rebuild(state)
	entities.update_enemies(state, 0.05)

	testing.expect_value(t, state.projectile_count, 1)
	testing.expect_value(t, state.projectiles[0].kind, structs.Projectile_Kind.Enemy_Fireball)
	testing.expect_value(t, state.projectiles[0].spec_type, structs.Spec_Type.Fire)
	testing.expect(t, state.projectiles[0].blast_radius > 40.0, "Expected fireball to have substantial blast radius")

	// Step fireball until it reaches and detonates near player -> damages player & spawns Fire_Blast + Fire_Trail
	dt: f32 = 1.0 / 60.0
	for _ in 0 ..< 120 {
		if state.projectile_count == 0 do break
		entities.grid_rebuild(state)
		entities.update_projectiles(state, dt)
	}
	testing.expect_value(t, state.projectile_count, 0)
	testing.expect(t, state.player.hp < state.player.max_hp, "Expected exploding fireball to damage player")
	has_blast := false
	has_trail := false
	for h in 0 ..< state.hazard_count {
		if state.hazards[h].kind == .Fire_Blast && state.hazards[h].is_hostile do has_blast = true
		if state.hazards[h].kind == .Fire_Trail && state.hazards[h].is_hostile do has_trail = true
	}
	testing.expect(t, has_blast, "Expected fireball detonation to spawn Fire_Blast VFX hazard")
	testing.expect(t, has_trail, "Expected fireball detonation to leave burning Fire_Trail zone")

	// Ability 2 (Utility): Flame Dash activates when utility_timer reaches 0 and leaves fire trails
	state.hazard_count = 0
	state.enemies[0].pos = {220, 0}
	state.enemies[0].special_timer = 10.0
	state.enemies[0].utility_timer = 0.01
	entities.grid_rebuild(state)
	entities.update_enemies(state, 0.05)

	testing.expect(t, state.enemies[0].dash_timer > 0, "Expected Fire Guardian to trigger Flame Dash utility")
	dash_speed := linalg.length(state.enemies[0].vel)
	testing.expect(t, dash_speed > state.enemies[0].speed * 2.0, "Expected Flame Dash to burst faster than normal speed")
	testing.expect(t, state.hazard_count > 0, "Expected Flame Dash to leave hostile Fire_Trail patches")
	testing.expect_value(t, state.hazards[0].kind, structs.Hazard_Kind.Fire_Trail)
	testing.expect_value(t, state.hazards[0].is_hostile, true)
}

@(test)
test_aggro_range_increases_per_wave_and_xp_is_toned_down :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player, {.Sweep, .Mana_Bolt, .Dash})
	state.player.pos = {0, 0}

	// Verify aggro multiplier grows across waves and caps cleanly
	testing.expect_value(t, structs.wave_aggro_multiplier(1), f32(1.0))
	testing.expect(t, structs.wave_aggro_multiplier(5) > structs.wave_aggro_multiplier(1), "Expected higher aggro range on later waves")

	// Enemy at base_aggro + 50px is outside Wave 1 range, but inside Wave 5 range (+24%)
	chaser_def := structs.ENEMY_DEFS[.Basic_Chaser]
	test_pos := [2]f32{chaser_def.aggro_range + 50.0, 0}

	state.wave = 1
	entities.spawn_enemy(state, test_pos, .Basic_Chaser)
	entities.grid_rebuild(state)
	entities.update_enemies(state, 1.0 / 60.0)
	testing.expect_value(t, state.enemies[0].pos, test_pos)

	state.wave = 5
	for _ in 0 ..< 15 {
		entities.grid_rebuild(state)
		entities.update_enemies(state, 1.0 / 60.0)
	}
	testing.expect(t, state.enemies[0].pos.x < test_pos.x - 5.0, "Expected enemy to detect and pursue player at longer range on Wave 5")

	// Verify toned-down XP per kill and horde wave XP dampening
	testing.expect(t, structs.ENEMY_DEFS[.Basic_Chaser].xp_reward <= 2.5, "Expected toned-down Basic_Chaser XP")
	testing.expect(t, structs.wave_xp_multiplier(6) < structs.wave_xp_multiplier(1), "Expected wave XP dampening on denser later waves")
}

@(test)
test_wave_kills_track_current_wave_enemy_total :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	states.reset_run(state)
	expected_w1 := states.wave_enemy_count(1)
	testing.expect_value(t, state.wave_kills, 0)
	testing.expect_value(t, state.wave_enemy_total, expected_w1)
	testing.expect_value(t, states.wave_enemies_remaining(state), expected_w1)

	// Kill 3 wave enemies -> wave_kills becomes 3 / expected_w1
	for i in 0 ..< 3 {
		state.enemies[i].hp = 0
	}
	entities.grid_rebuild(state)
	entities.update_enemies(state, 1.0 / 60.0)
	testing.expect_value(t, state.wave_kills, 3)
	testing.expect_value(t, state.wave_enemy_total, expected_w1)
	testing.expect_value(t, states.wave_enemies_remaining(state), expected_w1 - 3)

	// Spawning Wave 2 resets wave_kills to 0 and updates wave_enemy_total to Wave 2 count
	state.wave = 2
	state.enemy_count = 0
	states.spawn_wave(state)
	expected_w2 := states.wave_enemy_count(2)
	testing.expect_value(t, state.wave_kills, 0)
	testing.expect_value(t, state.wave_enemy_total, expected_w2)
}
