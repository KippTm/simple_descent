package tests

import "core:testing"
import "../src/states"
import "../src/structs"

@(test)
test_settings_menu_and_fullscreen_toggle :: proc(t: ^testing.T) {
	state := new(structs.Game_State)
	defer free(state)

	states.init_game(state)
	testing.expect_value(t, state.current_state, structs.State_Kind.Menu)
	testing.expect_value(t, state.fullscreen, false)

	// Opening settings from Main Menu stores Menu as return state
	states.open_settings(state, .Menu)
	testing.expect_value(t, state.current_state, structs.State_Kind.Settings)
	testing.expect_value(t, state.settings_return_state, structs.State_Kind.Menu)
	testing.expect_value(t, state.settings_selection, 0)

	// Toggle fullscreen on and off (headless-safe when no raylib window is open)
	states.toggle_fullscreen(state)
	testing.expect_value(t, state.fullscreen, true)

	states.set_fullscreen(state, false)
	testing.expect_value(t, state.fullscreen, false)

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
