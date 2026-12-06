package descent

import rl "vendor:raylib"
import "dev"
import "render"
import "states"
import "structs"

// -----------------------------------------------------------------------------
// Entry Point
// -----------------------------------------------------------------------------

main :: proc() {
	rl.SetConfigFlags({.WINDOW_RESIZABLE})
	rl.InitWindow(structs.WINDOW_WIDTH, structs.WINDOW_HEIGHT, "Project Descent")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)
	// Prevent ESC from immediately closing the window so we can use it to pause
	rl.SetExitKey(.KEY_NULL)

	// Allocate Game_State on the heap so the large fixed pools don't overflow the stack
	state := new(structs.Game_State)
	defer free(state)

	renderer := render.init_renderer()
	defer render.destroy_renderer(&renderer)

	states.init_game(state)

	for !rl.WindowShouldClose() && !state.should_quit {
		dt := min(rl.GetFrameTime(), 0.05)

		sw := f32(states.screen_width())
		sh := f32(states.screen_height())
		cam_zoom := min(sw / f32(structs.WINDOW_WIDTH), sh / f32(structs.WINDOW_HEIGHT))

		camera := rl.Camera2D {
			target = {state.player.pos.x, state.player.pos.y},
			offset = {sw * 0.5, sh * 0.5},
			zoom   = cam_zoom,
		}

		if !dev.pre_update(state) {
			states.update_state_machine(state, dt, camera)
		}
		dev.post_update(state)
		render.render_game(&renderer, state, camera, dev.render_overlay)

		// Reset temporary allocator at the end of every frame
		free_all(context.temp_allocator)
	}
}
