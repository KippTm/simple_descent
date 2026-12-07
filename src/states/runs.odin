package states

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"
import "../structs"

// -----------------------------------------------------------------------------
// Top-3 Best Runs Save & History Screen
// -----------------------------------------------------------------------------

RUNS_SAVE_PATH :: "runs.save"

RUNS_BACK_BTN_W :: 200
RUNS_BACK_BTN_H :: 46
RUNS_BACK_BTN_Y :: 545

run_is_better :: proc(a, b: structs.Run_Record) -> bool {
	if a.wave != b.wave {
		return a.wave > b.wave
	}
	return a.wave_completion > b.wave_completion
}

current_wave_completion :: proc(state: ^structs.Game_State) -> f32 {
	if state.wave_enemy_total <= 0 {
		return 0.0
	}
	return clamp(f32(state.wave_kills) / f32(state.wave_enemy_total) * 100.0, f32(0.0), f32(100.0))
}

// Inserts `record` into `state.top_runs` sorted best-first, retaining at most MAX_TOP_RUNS (3).
// Returns true if the run placed in the top 3.
record_run_in_memory :: proc(state: ^structs.Game_State, record: structs.Run_Record) -> bool {
	clean := structs.Run_Record {
		wave            = max(record.wave, 1),
		wave_completion = clamp(record.wave_completion, f32(0.0), f32(100.0)),
	}

	insert_idx := -1
	for i in 0 ..< state.top_run_count {
		if run_is_better(clean, state.top_runs[i]) {
			insert_idx = i
			break
		}
	}

	if insert_idx == -1 {
		if state.top_run_count < structs.MAX_TOP_RUNS {
			state.top_runs[state.top_run_count] = clean
			state.top_run_count += 1
			return true
		}
		return false
	}

	new_count := min(state.top_run_count + 1, structs.MAX_TOP_RUNS)
	for i := new_count - 1; i > insert_idx; i -= 1 {
		state.top_runs[i] = state.top_runs[i - 1]
	}
	state.top_runs[insert_idx] = clean
	state.top_run_count = new_count
	return true
}

serialize_runs :: proc(state: ^structs.Game_State, allocator := context.temp_allocator) -> string {
	b := strings.builder_make(allocator)
	for i in 0 ..< state.top_run_count {
		r := state.top_runs[i]
		fmt.sbprintf(&b, "%d %.1f\n", r.wave, r.wave_completion)
	}
	return strings.to_string(b)
}

parse_runs :: proc(state: ^structs.Game_State, content: string) {
	state.top_runs = {}
	state.top_run_count = 0

	remaining := content
	for line in strings.split_lines_iterator(&remaining) {
		trimmed := strings.trim_space(line)
		if len(trimmed) == 0 do continue

		parts := strings.fields(trimmed, context.temp_allocator)
		if len(parts) < 2 do continue

		wave, w_ok := strconv.parse_int(parts[0])
		comp, c_ok := strconv.parse_f32(parts[1])
		if !w_ok || !c_ok || wave < 1 do continue

		record_run_in_memory(state, structs.Run_Record{
			wave            = wave,
			wave_completion = comp,
		})
	}
}

save_runs_to_file :: proc(state: ^structs.Game_State, path: string = RUNS_SAVE_PATH) -> bool {
	content := serialize_runs(state, context.temp_allocator)
	err := os.write_entire_file(path, content)
	return err == nil
}

load_runs_from_file :: proc(state: ^structs.Game_State, path: string = RUNS_SAVE_PATH) -> bool {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil {
		return false
	}
	parse_runs(state, string(data))
	return true
}

// Records the player's current wave & completion % on death and persists to disk if it made top 3.
record_and_save_current_run :: proc(state: ^structs.Game_State, path: string = RUNS_SAVE_PATH) -> bool {
	rec := structs.Run_Record {
		wave            = max(state.wave, 1),
		wave_completion = current_wave_completion(state),
	}
	placed := record_run_in_memory(state, rec)
	if placed {
		save_runs_to_file(state, path)
	}
	return placed
}

runs_back_btn_rect :: proc(scale: f32 = 1.0) -> rl.Rectangle {
	x := (ui_width(scale) - RUNS_BACK_BTN_W) / 2
	return rl.Rectangle{f32(x), f32(ui_offset_y(scale) + RUNS_BACK_BTN_Y), f32(RUNS_BACK_BTN_W), f32(RUNS_BACK_BTN_H)}
}

update_runs :: proc(state: ^structs.Game_State) {
	if rl.IsKeyPressed(.ESCAPE) || rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.SPACE) {
		change_state(state, .Menu)
		return
	}

	scale := runs_ui_scale(state)
	if rl.IsMouseButtonPressed(.LEFT) && rl.CheckCollisionPointRec(ui_mouse_pos(scale), runs_back_btn_rect(scale)) {
		change_state(state, .Menu)
	}
}
