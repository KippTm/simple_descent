package states

import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"
import "../structs"

// -----------------------------------------------------------------------------
// Settings Menu, Persistence & Window / UI Scale Helpers
// -----------------------------------------------------------------------------

SETTINGS_SAVE_PATH    :: "settings.save"
SETTINGS_OPTION_COUNT :: 3
SETTINGS_ROW_W        :: 440
SETTINGS_ROW_H        :: 54
SETTINGS_ROW_GAP      :: 18
SETTINGS_START_Y      :: 280
SETTINGS_BTN_W        :: 36
SETTINGS_BTN_PAD_Y    :: 8

sanitize_ui_scale :: proc(percent: int) -> int {
	if percent <= structs.UI_SCALE_MIN do return structs.UI_SCALE_MIN
	if percent >= structs.UI_SCALE_MAX do return structs.UI_SCALE_MAX
	offset := percent - structs.UI_SCALE_MIN
	snapped := structs.UI_SCALE_MIN + ((offset + structs.UI_SCALE_STEP / 2) / structs.UI_SCALE_STEP) * structs.UI_SCALE_STEP
	return clamp(snapped, structs.UI_SCALE_MIN, structs.UI_SCALE_MAX)
}

ui_scale_percent :: proc(state: ^structs.Game_State) -> int {
	if state == nil || state.settings.ui_scale_percent == 0 {
		return structs.UI_SCALE_DEFAULT
	}
	return sanitize_ui_scale(state.settings.ui_scale_percent)
}

ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return f32(ui_scale_percent(state)) / 100.0
}

// Clamps user UI scale only if a screen's minimum layout dimensions would overflow the window.
fit_ui_scale :: proc(state: ^structs.Game_State, min_w, min_h: f32) -> f32 {
	desired := ui_scale(state)
	max_fit := min(f32(screen_width()) / max(min_w, f32(1.0)), f32(screen_height()) / max(min_h, f32(1.0)))
	return max(min(desired, max_fit), f32(0.25))
}

hud_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return ui_scale(state)
}

menu_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return fit_ui_scale(state, 760, 460)
}

settings_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return fit_ui_scale(state, 760, 460)
}

runs_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return fit_ui_scale(state, 560, 620)
}

loadout_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return fit_ui_scale(state, 1180, 700)
}

upgrade_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return fit_ui_scale(state, 940, 520)
}

spire_ui_scale :: proc(state: ^structs.Game_State) -> f32 {
	return fit_ui_scale(state, 840, 520)
}

ui_camera :: proc(scale: f32) -> rl.Camera2D {
	return rl.Camera2D{
		zoom = max(scale, f32(0.01)),
	}
}

ui_width :: proc(scale: f32 = 1.0) -> i32 {
	s := max(scale, f32(0.01))
	return i32(math.round(f32(screen_width()) / s))
}

ui_height :: proc(scale: f32 = 1.0) -> i32 {
	s := max(scale, f32(0.01))
	return i32(math.round(f32(screen_height()) / s))
}

ui_mouse_pos :: proc(scale: f32) -> rl.Vector2 {
	s := max(scale, f32(0.01))
	m := rl.GetMousePosition()
	return {m.x / s, m.y / s}
}

serialize_settings :: proc(settings: structs.Settings, allocator := context.temp_allocator) -> string {
	b := strings.builder_make(allocator)
	fmt.sbprintf(&b, "fullscreen=%s\n", "true" if settings.fullscreen else "false")
	pct := settings.ui_scale_percent if settings.ui_scale_percent != 0 else structs.UI_SCALE_DEFAULT
	fmt.sbprintf(&b, "ui_scale=%d\n", sanitize_ui_scale(pct))
	return strings.to_string(b)
}

parse_settings :: proc(content: string) -> structs.Settings {
	s := structs.default_settings()

	remaining := content
	for line in strings.split_lines_iterator(&remaining) {
		trimmed := strings.trim_space(line)
		if len(trimmed) == 0 || trimmed[0] == '#' do continue

		eq_idx := strings.index_byte(trimmed, '=')
		if eq_idx <= 0 do continue

		key := strings.trim_space(trimmed[:eq_idx])
		val := strings.trim_space(trimmed[eq_idx + 1:])

		switch key {
		case "fullscreen":
			if val == "true" || val == "1" {
				s.fullscreen = true
			} else if val == "false" || val == "0" {
				s.fullscreen = false
			}
		case "ui_scale":
			if parsed, ok := strconv.parse_int(val); ok {
				s.ui_scale_percent = sanitize_ui_scale(parsed)
			}
		}
	}
	return s
}

save_settings_to_file :: proc(settings: structs.Settings, path: string = SETTINGS_SAVE_PATH) -> bool {
	content := serialize_settings(settings, context.temp_allocator)
	err := os.write_entire_file(path, content)
	return err == nil
}

load_settings_from_file :: proc(state: ^structs.Game_State, path: string = SETTINGS_SAVE_PATH) -> bool {
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil {
		return false
	}
	state.settings = parse_settings(string(data))
	return true
}

persist_settings :: proc(state: ^structs.Game_State) {
	if rl.IsWindowReady() {
		save_settings_to_file(state.settings)
	}
}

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

ui_offset_y :: proc(scale: f32 = 1.0) -> i32 {
	return (ui_height(scale) - structs.WINDOW_HEIGHT) / 2
}

apply_fullscreen_setting :: proc(enabled: bool) {
	if !rl.IsWindowReady() do return
	currently_fs := rl.IsWindowState({.BORDERLESS_WINDOWED_MODE}) || rl.IsWindowFullscreen()
	if enabled != currently_fs {
		rl.ToggleBorderlessWindowed()
	}
}

set_fullscreen :: proc(state: ^structs.Game_State, enabled: bool) {
	state.settings.fullscreen = enabled
	apply_fullscreen_setting(enabled)
	persist_settings(state)
}

toggle_fullscreen :: proc(state: ^structs.Game_State) {
	set_fullscreen(state, !state.settings.fullscreen)
}

set_ui_scale :: proc(state: ^structs.Game_State, percent: int) {
	state.settings.ui_scale_percent = sanitize_ui_scale(percent)
	persist_settings(state)
}

step_ui_scale :: proc(state: ^structs.Game_State, delta_steps: int) {
	cur := ui_scale_percent(state)
	set_ui_scale(state, cur + delta_steps * structs.UI_SCALE_STEP)
}

cycle_ui_scale :: proc(state: ^structs.Game_State) {
	cur := ui_scale_percent(state)
	next := cur + structs.UI_SCALE_STEP
	if next > structs.UI_SCALE_MAX {
		next = structs.UI_SCALE_MIN
	}
	set_ui_scale(state, next)
}

open_settings :: proc(state: ^structs.Game_State, return_state: structs.State_Kind) {
	state.settings_return_state = return_state
	state.settings_selection = 0
	change_state(state, .Settings)
}

settings_row_rect :: proc(idx: int, scale: f32 = 1.0) -> rl.Rectangle {
	x := (ui_width(scale) - SETTINGS_ROW_W) / 2
	y := ui_offset_y(scale) + SETTINGS_START_Y + i32(idx) * (SETTINGS_ROW_H + SETTINGS_ROW_GAP)
	return rl.Rectangle{f32(x), f32(y), f32(SETTINGS_ROW_W), f32(SETTINGS_ROW_H)}
}

settings_scale_dec_rect :: proc(scale: f32 = 1.0) -> rl.Rectangle {
	row := settings_row_rect(1, scale)
	return rl.Rectangle{
		row.x + row.width - 156,
		row.y + SETTINGS_BTN_PAD_Y,
		SETTINGS_BTN_W,
		row.height - SETTINGS_BTN_PAD_Y * 2,
	}
}

settings_scale_inc_rect :: proc(scale: f32 = 1.0) -> rl.Rectangle {
	row := settings_row_rect(1, scale)
	return rl.Rectangle{
		row.x + row.width - 52,
		row.y + SETTINGS_BTN_PAD_Y,
		SETTINGS_BTN_W,
		row.height - SETTINGS_BTN_PAD_Y * 2,
	}
}

activate_settings_row :: proc(state: ^structs.Game_State, row_idx: int) {
	switch row_idx {
	case 0:
		toggle_fullscreen(state)
	case 1:
		cycle_ui_scale(state)
	case 2:
		change_state(state, state.settings_return_state)
	}
}

update_settings :: proc(state: ^structs.Game_State) {
	if rl.IsKeyPressed(.ESCAPE) {
		change_state(state, state.settings_return_state)
		return
	}

	shift_held := rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT)
	if rl.IsKeyPressed(.W) || rl.IsKeyPressed(.UP) || (rl.IsKeyPressed(.TAB) && shift_held) {
		state.settings_selection = (state.settings_selection - 1 + SETTINGS_OPTION_COUNT) % SETTINGS_OPTION_COUNT
	}
	if rl.IsKeyPressed(.S) || rl.IsKeyPressed(.DOWN) || (rl.IsKeyPressed(.TAB) && !shift_held) {
		state.settings_selection = (state.settings_selection + 1) % SETTINGS_OPTION_COUNT
	}

	// Row 0: Fullscreen Yes/No toggle
	if state.settings_selection == 0 && (rl.IsKeyPressed(.A) || rl.IsKeyPressed(.D) || rl.IsKeyPressed(.LEFT) || rl.IsKeyPressed(.RIGHT)) {
		toggle_fullscreen(state)
		return
	}

	// Row 1: UI Scale 50%..150% in 10% increments
	if state.settings_selection == 1 {
		if rl.IsKeyPressed(.A) || rl.IsKeyPressed(.LEFT) {
			step_ui_scale(state, -1)
			return
		}
		if rl.IsKeyPressed(.D) || rl.IsKeyPressed(.RIGHT) {
			step_ui_scale(state, 1)
			return
		}
	}

	if rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.SPACE) {
		activate_settings_row(state, state.settings_selection)
		return
	}

	// Mouse hover & click support (in logical UI coordinates)
	scale := settings_ui_scale(state)
	mouse_pos := ui_mouse_pos(scale)
	for i in 0 ..< SETTINGS_OPTION_COUNT {
		rect := settings_row_rect(i, scale)
		if rl.CheckCollisionPointRec(mouse_pos, rect) {
			state.settings_selection = i
			if rl.IsMouseButtonPressed(.LEFT) {
				if i == 1 {
					if rl.CheckCollisionPointRec(mouse_pos, settings_scale_dec_rect(scale)) {
						step_ui_scale(state, -1)
					} else if rl.CheckCollisionPointRec(mouse_pos, settings_scale_inc_rect(scale)) {
						step_ui_scale(state, 1)
					} else {
						activate_settings_row(state, i)
					}
				} else {
					activate_settings_row(state, i)
				}
				return
			}
			break
		}
	}
}
