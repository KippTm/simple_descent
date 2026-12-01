package states

import rl "vendor:raylib"
import "../structs"

// -----------------------------------------------------------------------------
// Preliminary Settings Menu & Window / Fullscreen Helpers
// -----------------------------------------------------------------------------

SETTINGS_OPTION_COUNT :: 2
SETTINGS_ROW_W        :: 440
SETTINGS_ROW_H        :: 54
SETTINGS_ROW_GAP      :: 18
SETTINGS_START_Y      :: 300

screen_width :: proc() -> i32 {
	if rl.IsWindowReady() {
		w := rl.GetScreenWidth()
		if w > 0 do return w
	}
	return structs.WINDOW_WIDTH
}

screen_height :: proc() -> i32 {
	if rl.IsWindowReady() {
		h := rl.GetScreenHeight()
		if h > 0 do return h
	}
	return structs.WINDOW_HEIGHT
}

ui_offset_y :: proc() -> i32 {
	return (screen_height() - structs.WINDOW_HEIGHT) / 2
}

apply_fullscreen_setting :: proc(enabled: bool) {
	if !rl.IsWindowReady() do return
	currently_fs := rl.IsWindowState({.BORDERLESS_WINDOWED_MODE}) || rl.IsWindowFullscreen()
	if enabled != currently_fs {
		rl.ToggleBorderlessWindowed()
	}
}

set_fullscreen :: proc(state: ^structs.Game_State, enabled: bool) {
	state.fullscreen = enabled
	apply_fullscreen_setting(enabled)
}

toggle_fullscreen :: proc(state: ^structs.Game_State) {
	set_fullscreen(state, !state.fullscreen)
}

open_settings :: proc(state: ^structs.Game_State, return_state: structs.State_Kind) {
	state.settings_return_state = return_state
	state.settings_selection = 0
	change_state(state, .Settings)
}

settings_row_rect :: proc(idx: int) -> rl.Rectangle {
	x := (screen_width() - SETTINGS_ROW_W) / 2
	y := ui_offset_y() + SETTINGS_START_Y + i32(idx) * (SETTINGS_ROW_H + SETTINGS_ROW_GAP)
	return rl.Rectangle{f32(x), f32(y), f32(SETTINGS_ROW_W), f32(SETTINGS_ROW_H)}
}

update_settings :: proc(state: ^structs.Game_State) {
	if rl.IsKeyPressed(.ESCAPE) {
		change_state(state, state.settings_return_state)
		return
	}

	if rl.IsKeyPressed(.W) || rl.IsKeyPressed(.UP) {
		state.settings_selection = (state.settings_selection - 1 + SETTINGS_OPTION_COUNT) % SETTINGS_OPTION_COUNT
	}
	if rl.IsKeyPressed(.S) || rl.IsKeyPressed(.DOWN) {
		state.settings_selection = (state.settings_selection + 1) % SETTINGS_OPTION_COUNT
	}

	// Row 0: Fullscreen Yes/No toggle
	if state.settings_selection == 0 && (rl.IsKeyPressed(.A) || rl.IsKeyPressed(.D) || rl.IsKeyPressed(.LEFT) || rl.IsKeyPressed(.RIGHT)) {
		toggle_fullscreen(state)
		return
	}

	if rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.SPACE) {
		switch state.settings_selection {
		case 0:
			toggle_fullscreen(state)
		case 1:
			change_state(state, state.settings_return_state)
		}
		return
	}

	// Mouse hover & click support
	mouse_pos := rl.GetMousePosition()
	for i in 0 ..< SETTINGS_OPTION_COUNT {
		rect := settings_row_rect(i)
		if rl.CheckCollisionPointRec(mouse_pos, rect) {
			state.settings_selection = i
			if rl.IsMouseButtonPressed(.LEFT) {
				if i == 0 {
					toggle_fullscreen(state)
				} else {
					change_state(state, state.settings_return_state)
				}
				return
			}
			break
		}
	}
}
