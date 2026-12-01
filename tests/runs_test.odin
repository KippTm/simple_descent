package tests

import "core:math"
import "core:os"
import "core:testing"
import "../src/states"
import "../src/structs"

@(test)
test_top_3_runs_ranking_and_completion_pct :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	// Verify wave completion percentage calculation
	state.wave = 3
	state.wave_kills = 15
	state.wave_enemy_total = 30
	testing.expect(t, math.abs(states.current_wave_completion(state) - 50.0) < 0.01, "Expected 50% completion")

	state.wave_enemy_total = 0
	testing.expect_value(t, states.current_wave_completion(state), f32(0.0))

	// Insert 4 runs in mixed order -> keep only top 3 sorted by wave desc, then completion % desc
	testing.expect_value(t, states.record_run_in_memory(state, {wave = 2, wave_completion = 80.0}), true)
	testing.expect_value(t, states.record_run_in_memory(state, {wave = 4, wave_completion = 25.0}), true)
	testing.expect_value(t, states.record_run_in_memory(state, {wave = 4, wave_completion = 65.0}), true)
	// Worse than #3 (Wave 2 at 80%) -> rejected
	testing.expect_value(t, states.record_run_in_memory(state, {wave = 2, wave_completion = 30.0}), false)
	// Better than #3 -> bumps Wave 2 (80%) out
	testing.expect_value(t, states.record_run_in_memory(state, {wave = 3, wave_completion = 10.0}), true)

	testing.expect_value(t, state.top_run_count, 3)
	testing.expect_value(t, state.top_runs[0].wave, 4)
	testing.expect(t, math.abs(state.top_runs[0].wave_completion - 65.0) < 0.01, "Expected #1 to be Wave 4 65%")
	testing.expect_value(t, state.top_runs[1].wave, 4)
	testing.expect(t, math.abs(state.top_runs[1].wave_completion - 25.0) < 0.01, "Expected #2 to be Wave 4 25%")
	testing.expect_value(t, state.top_runs[2].wave, 3)
	testing.expect(t, math.abs(state.top_runs[2].wave_completion - 10.0) < 0.01, "Expected #3 to be Wave 3 10%")
}

@(test)
test_runs_save_and_load_roundtrip :: proc(t: ^testing.T) {
	tmp_path := "/tmp/project_descent_test_runs.save"
	defer os.remove(tmp_path)

	writer := new(structs.Game_State)
	defer free(writer)

	writer.wave = 5
	writer.wave_kills = 32
	writer.wave_enemy_total = 64
	testing.expect_value(t, states.record_and_save_current_run(writer, tmp_path), true)

	writer.wave = 2
	writer.wave_kills = 9
	writer.wave_enemy_total = 30
	testing.expect_value(t, states.record_and_save_current_run(writer, tmp_path), true)

	reader := new(structs.Game_State)
	defer free(reader)

	testing.expect_value(t, states.load_runs_from_file(reader, tmp_path), true)
	testing.expect_value(t, reader.top_run_count, 2)
	testing.expect_value(t, reader.top_runs[0].wave, 5)
	testing.expect(t, math.abs(reader.top_runs[0].wave_completion - 50.0) < 0.1, "Expected saved Wave 5 50%")
	testing.expect_value(t, reader.top_runs[1].wave, 2)
	testing.expect(t, math.abs(reader.top_runs[1].wave_completion - 30.0) < 0.1, "Expected saved Wave 2 30%")
}
