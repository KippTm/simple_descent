package tests

import "core:math"
import "core:os"
import "core:testing"
import "../src/states"
import "../src/structs"

@(test)
test_settings_menu_and_fullscreen_toggle :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	states.init_game(state)
	testing.expect_value(t, state.current_state, structs.State_Kind.Menu)
	testing.expect_value(t, state.settings.fullscreen, false)
	testing.expect_value(t, state.settings.ui_scale_percent, structs.UI_SCALE_DEFAULT)

	// Opening settings from Main Menu stores Menu as return state
	states.open_settings(state, .Menu)
	testing.expect_value(t, state.current_state, structs.State_Kind.Settings)
	testing.expect_value(t, state.settings_return_state, structs.State_Kind.Menu)
	testing.expect_value(t, state.settings_selection, 0)

	// Toggle fullscreen on and off (headless-safe when no raylib window is open)
	states.toggle_fullscreen(state)
	testing.expect_value(t, state.settings.fullscreen, true)

	states.set_fullscreen(state, false)
	testing.expect_value(t, state.settings.fullscreen, false)

	// Opening settings from Paused preserves Paused as return state
	states.change_state(state, .Paused)
	states.open_settings(state, .Paused)
	testing.expect_value(t, state.current_state, structs.State_Kind.Settings)
	testing.expect_value(t, state.settings_return_state, structs.State_Kind.Paused)

	// Screen helpers fall back cleanly to default 1280x720 when headless
	testing.expect_value(t, states.screen_width(), i32(structs.WINDOW_WIDTH))
	testing.expect_value(t, states.screen_height(), i32(structs.WINDOW_HEIGHT))
	testing.expect_value(t, states.ui_offset_y(), i32(0))
}

@(test)
test_ui_scale_clamping_and_stepping :: proc(t: ^testing.T) {
	// Sanitization clamps to [50, 150] and snaps to 10% increments
	testing.expect_value(t, states.sanitize_ui_scale(10), 50)
	testing.expect_value(t, states.sanitize_ui_scale(50), 50)
	testing.expect_value(t, states.sanitize_ui_scale(104), 100)
	testing.expect_value(t, states.sanitize_ui_scale(105), 110)
	testing.expect_value(t, states.sanitize_ui_scale(150), 150)
	testing.expect_value(t, states.sanitize_ui_scale(220), 150)

	state := new(structs.Game_State)
	defer free(state)

	// Zero-initialized state defaults safely to 100%
	testing.expect_value(t, states.ui_scale_percent(state), 100)
	testing.expect(t, math.abs(states.ui_scale(state) - 1.0) < 0.0001, "Expected 1.0 scale")

	states.init_game(state)
	states.step_ui_scale(state, 1)
	testing.expect_value(t, state.settings.ui_scale_percent, 110)

	// Stepping past upper bound clamps at 150%
	states.step_ui_scale(state, 10)
	testing.expect_value(t, state.settings.ui_scale_percent, 150)
	testing.expect(t, math.abs(states.ui_scale(state) - 1.5) < 0.0001, "Expected 1.5 scale")

	// Stepping past lower bound clamps at 50%
	states.step_ui_scale(state, -20)
	testing.expect_value(t, state.settings.ui_scale_percent, 50)
	testing.expect(t, math.abs(states.ui_scale(state) - 0.5) < 0.0001, "Expected 0.5 scale")

	// Cycling wraps from 150% back to 50% (used by ENTER / row click)
	states.set_ui_scale(state, 140)
	states.cycle_ui_scale(state)
	testing.expect_value(t, state.settings.ui_scale_percent, 150)
	states.cycle_ui_scale(state)
	testing.expect_value(t, state.settings.ui_scale_percent, 50)
}

@(test)
test_settings_save_and_load_roundtrip :: proc(t: ^testing.T) {
	tmp_path := "/tmp/project_descent_test_settings.save"
	defer os.remove(tmp_path)

	saved := structs.Settings{
		fullscreen       = true,
		ui_scale_percent = 130,
	}
	testing.expect_value(t, states.save_settings_to_file(saved, tmp_path), true)

	reader := new(structs.Game_State)
	defer free(reader)
	states.init_game(reader)

	testing.expect_value(t, states.load_settings_from_file(reader, tmp_path), true)
	testing.expect_value(t, reader.settings.fullscreen, true)
	testing.expect_value(t, reader.settings.ui_scale_percent, 130)

	// Malformed/unknown lines fall back cleanly and out-of-range values sanitize
	parsed := states.parse_settings("# comment\nunknown=42\nfullscreen=1\nui_scale=137\nbadline\n")
	testing.expect_value(t, parsed.fullscreen, true)
	testing.expect_value(t, parsed.ui_scale_percent, 140)
}

@(test)
test_ui_logical_dimensions_and_fit_scale :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)
	states.init_game(state)

	// Headless default screen is 1280x720
	testing.expect_value(t, states.ui_width(1.0), i32(1280))
	testing.expect_value(t, states.ui_height(1.0), i32(720))
	testing.expect_value(t, states.ui_width(0.5), i32(2560))
	testing.expect_value(t, states.ui_height(0.5), i32(1440))

	// At 150% on 1280x720, Settings & HUD scale freely to 1.5 while Loadout clamps to fit 1180x700
	states.set_ui_scale(state, 150)
	testing.expect(t, math.abs(states.hud_ui_scale(state) - 1.5) < 0.001, "HUD should allow full 150%")
	testing.expect(t, math.abs(states.settings_ui_scale(state) - 1.5) < 0.001, "Settings should allow full 150%")
	testing.expect(t, states.loadout_ui_scale(state) < 1.1, "Loadout should clamp on 720p so columns do not clip")
	testing.expect(t, states.loadout_ui_scale(state) > 1.0, "Loadout should still allow slight upscale on 720p")
}
