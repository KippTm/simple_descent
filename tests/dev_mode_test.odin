package tests

import "core:testing"
import "../src/dev"
import "../src/entities"
import "../src/states"
import "../src/structs"

@(test)
test_dev_mode_disabled_is_noop :: proc(t: ^testing.T) {
	if dev.DEV_MODE do return

	state := new(structs.Game_State)
	defer free(state)

	states.reset_run(state)
	testing.expect_value(t, dev.execute_command(state, "/wave_add 4"), false)
	testing.expect_value(t, state.wave, 1)
	testing.expect_value(t, dev.execute_command(state, "/invuln on"), false)
	testing.expect_value(t, dev.is_invuln_enabled(), false)
	testing.expect_value(t, dev.execute_command(state, "/ability_add 3 dmg sweep"), false)
	testing.expect_value(t, state.player.abilities[0].level, 1)
}

@(test)
test_dev_wave_commands :: proc(t: ^testing.T) {
	if !dev.DEV_MODE do return

	dev.reset_state()
	defer dev.reset_state()

	state := new(structs.Game_State)
	defer free(state)

	states.reset_run(state)
	testing.expect_value(t, state.wave, 1)

	// Increase wave with /wave_add
	testing.expect_value(t, dev.execute_command(state, "/wave_add 4"), true)
	testing.expect_value(t, state.wave, 5)
	testing.expect(t, state.enemy_count > 0, "Expected wave 5 enemies to spawn")
	testing.expect(t, state.spire_count > 0, "Expected wave 5 spire to spawn")

	// Decrease wave with /wave_sub (and clamp at 1)
	testing.expect_value(t, dev.execute_command(state, "/wave_sub 2"), true)
	testing.expect_value(t, state.wave, 3)

	testing.expect_value(t, dev.execute_command(state, "/wave_sub 99"), true)
	testing.expect_value(t, state.wave, 1)

	// Absolute and relative /wave syntax
	testing.expect_value(t, dev.execute_command(state, "/wave 7"), true)
	testing.expect_value(t, state.wave, 7)

	testing.expect_value(t, dev.execute_command(state, "/wave +3"), true)
	testing.expect_value(t, state.wave, 10)

	testing.expect_value(t, dev.execute_command(state, "/wave -4"), true)
	testing.expect_value(t, state.wave, 6)

	// Invalid wave value rejected
	testing.expect_value(t, dev.execute_command(state, "/wave_set 0"), false)
	testing.expect_value(t, state.wave, 6)
}

@(test)
test_dev_ability_level_commands :: proc(t: ^testing.T) {
	if !dev.DEV_MODE do return

	dev.reset_state()
	defer dev.reset_state()

	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player, {.Sweep, .Mana_Bolt, .Dash})

	// Add levels to single-word ability with explicit focus
	testing.expect_value(t, dev.execute_command(state, "/ability_add 3 dmg sweep"), true)
	testing.expect_value(t, state.player.abilities[0].level, 4)
	testing.expect_value(t, state.player.abilities[0].focus_ranks[.Damage], 3)

	// Add levels to multi-word ability (both underscore and space forms)
	testing.expect_value(t, dev.execute_command(state, "/ability_add 2 proj mana_bolt"), true)
	testing.expect_value(t, state.player.abilities[1].level, 3)
	testing.expect_value(t, state.player.abilities[1].focus_ranks[.Projectiles], 2)

	testing.expect_value(t, dev.execute_command(state, "/ability_add 1 range mana bolt"), true)
	testing.expect_value(t, state.player.abilities[1].level, 4)
	testing.expect_value(t, state.player.abilities[1].focus_ranks[.Range], 1)

	// Disallowed focus is rejected (Sweep does not allow Projectiles)
	testing.expect_value(t, dev.execute_command(state, "/ability_add 2 proj sweep"), false)
	testing.expect_value(t, state.player.abilities[0].level, 4)

	// Subtract levels via /ability_sub and negative /ability_add
	testing.expect_value(t, dev.execute_command(state, "/ability_sub 2 dmg sweep"), true)
	testing.expect_value(t, state.player.abilities[0].level, 2)
	testing.expect_value(t, state.player.abilities[0].focus_ranks[.Damage], 1)

	testing.expect_value(t, dev.execute_command(state, "/ability_add -5 dmg sweep"), true)
	testing.expect_value(t, state.player.abilities[0].level, 1)
	testing.expect_value(t, state.player.abilities[0].focus_ranks[.Damage], 0)

	// Slot index shorthand works too
	testing.expect_value(t, dev.execute_command(state, "/ability_add 2 dur 3"), true)
	testing.expect_value(t, state.player.abilities[2].level, 3)
	testing.expect_value(t, state.player.abilities[2].focus_ranks[.Duration], 2)
}

@(test)
test_dev_ability_spec_commands :: proc(t: ^testing.T) {
	if !dev.DEV_MODE do return

	dev.reset_state()
	defer dev.reset_state()

	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player, {.Sweep, .Mana_Bolt, .Dash})

	// Add specialization (defaults to Tier 1, does not sacrifice ability level)
	testing.expect_value(t, dev.execute_command(state, "/ability_spec fire sweep"), true)
	testing.expect_value(t, state.player.abilities[0].spec_type, structs.Spec_Type.Fire)
	testing.expect_value(t, state.player.abilities[0].spec_tier, 1)
	testing.expect_value(t, state.player.abilities[0].level, 1)

	// Re-applying same spec without explicit tier increments tier
	testing.expect_value(t, dev.execute_command(state, "/ability_spec fire sweep"), true)
	testing.expect_value(t, state.player.abilities[0].spec_tier, 2)

	// Explicit tier with multi-word ability name
	testing.expect_value(t, dev.execute_command(state, "/spec_add water 4 mana bolt"), true)
	testing.expect_value(t, state.player.abilities[1].spec_type, structs.Spec_Type.Water)
	testing.expect_value(t, state.player.abilities[1].spec_tier, 4)

	// Slot index without explicit tier must resolve as slot, not tier
	testing.expect_value(t, dev.execute_command(state, "/ability_spec wind 3"), true)
	testing.expect_value(t, state.player.abilities[2].spec_type, structs.Spec_Type.Wind)
	testing.expect_value(t, state.player.abilities[2].spec_tier, 1)

	// Clearing specialization with 'none'
	testing.expect_value(t, dev.execute_command(state, "/ability_spec none sweep"), true)
	testing.expect_value(t, state.player.abilities[0].spec_type, structs.Spec_Type.None)
	testing.expect_value(t, state.player.abilities[0].spec_tier, 0)
}

@(test)
test_dev_invuln_toggle :: proc(t: ^testing.T) {
	if !dev.DEV_MODE do return

	dev.reset_state()
	defer dev.reset_state()

	state := new(structs.Game_State)
	defer free(state)

	entities.init_player(&state.player)
	testing.expect_value(t, dev.is_invuln_enabled(), false)

	testing.expect_value(t, dev.execute_command(state, "/invuln"), true)
	testing.expect_value(t, dev.is_invuln_enabled(), true)

	testing.expect_value(t, dev.execute_command(state, "/invuln off"), true)
	testing.expect_value(t, dev.is_invuln_enabled(), false)

	testing.expect_value(t, dev.execute_command(state, "/god on"), true)
	testing.expect_value(t, dev.is_invuln_enabled(), true)
}
