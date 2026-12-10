package states

import "core:math/linalg"
import rl "vendor:raylib"
import "../abilities"
import "../structs"

// -----------------------------------------------------------------------------
// Element Spire Infusion Overlay (Layer 1: Fire, Water, Earth, Wind)
// -----------------------------------------------------------------------------

SPIRE_CARD_W   :: 250
SPIRE_CARD_H   :: 148
SPIRE_CARD_GAP :: 22
SPIRE_CARD_Y   :: 300

spire_ability_card_rect :: proc(idx, count: int, scale: f32 = 1.0) -> rl.Rectangle {
	total_w := i32(count * SPIRE_CARD_W + (count - 1) * SPIRE_CARD_GAP)
	start_x := (ui_width(scale) - total_w) / 2
	x := start_x + i32(idx * (SPIRE_CARD_W + SPIRE_CARD_GAP))
	return rl.Rectangle{f32(x), f32(ui_offset_y(scale) + SPIRE_CARD_Y), f32(SPIRE_CARD_W), f32(SPIRE_CARD_H)}
}

// Find the closest unlocked, unclaimed Element Spire within interaction range of the player.
find_interactable_spire :: proc(state: ^structs.Game_State) -> int {
	best_idx := -1
	best_d2 := f32(structs.SPIRE_INTERACT_RADIUS) * f32(structs.SPIRE_INTERACT_RADIUS)

	for i in 0 ..< state.spire_count {
		spire := state.spires[i]
		if spire.claimed || !spire.guardian_defeated do continue
		d2 := linalg.length2(state.player.pos - spire.pos)
		if d2 <= best_d2 {
			best_d2 = d2
			best_idx = i
		}
	}
	return best_idx
}

open_spire_select :: proc(state: ^structs.Game_State, spire_idx: int) {
	if spire_idx < 0 || spire_idx >= state.spire_count do return
	spire := state.spires[spire_idx]
	if spire.claimed || !spire.guardian_defeated do return

	state.active_spire_idx = spire_idx
	state.spire_select_cursor = 0

	// Pre-highlight the first ability that can accept this Spire's element
	for i in 0 ..< state.player.ability_count {
		if abilities.can_accept_specialization(state.player.abilities[i].id, spire.element) {
			state.spire_select_cursor = i
			break
		}
	}
	change_state(state, .Spire_Select)
}

try_infuse_from_active_spire :: proc(state: ^structs.Game_State, slot: int) -> bool {
	s_idx := state.active_spire_idx
	if s_idx < 0 || s_idx >= state.spire_count do return false
	if slot < 0 || slot >= state.player.ability_count do return false

	spire := &state.spires[s_idx]
	if spire.claimed || !spire.guardian_defeated do return false

	if abilities.grant_specialization(&state.player.abilities[slot], spire.element, 1) {
		spire.claimed = true
		spire.deplete_timer = structs.SPIRE_DEPLETE_ANIM_DUR
		state.active_spire_idx = -1
		change_state(state, .Playing)
		return true
	}
	return false
}

update_spire_select :: proc(state: ^structs.Game_State) {
	s_idx := state.active_spire_idx
	if s_idx < 0 || s_idx >= state.spire_count || state.player.ability_count <= 0 {
		state.active_spire_idx = -1
		change_state(state, .Playing)
		return
	}

	if rl.IsKeyPressed(.ESCAPE) {
		state.active_spire_idx = -1
		change_state(state, .Playing)
		return
	}

	count := state.player.ability_count

	if rl.IsKeyPressed(.A) || rl.IsKeyPressed(.LEFT) || rl.IsKeyPressed(.W) || rl.IsKeyPressed(.UP) {
		state.spire_select_cursor = (state.spire_select_cursor - 1 + count) % count
	}
	if rl.IsKeyPressed(.D) || rl.IsKeyPressed(.RIGHT) || rl.IsKeyPressed(.S) || rl.IsKeyPressed(.DOWN) {
		state.spire_select_cursor = (state.spire_select_cursor + 1) % count
	}

	// Number keys 1..3
	if count >= 1 && (rl.IsKeyPressed(.ONE) || rl.IsKeyPressed(.KP_1)) {
		try_infuse_from_active_spire(state, 0)
		return
	}
	if count >= 2 && (rl.IsKeyPressed(.TWO) || rl.IsKeyPressed(.KP_2)) {
		try_infuse_from_active_spire(state, 1)
		return
	}
	if count >= 3 && (rl.IsKeyPressed(.THREE) || rl.IsKeyPressed(.KP_3)) {
		try_infuse_from_active_spire(state, 2)
		return
	}

	if rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.SPACE) {
		try_infuse_from_active_spire(state, state.spire_select_cursor)
		return
	}

	scale := spire_ui_scale(state)
	mouse_pos := ui_mouse_pos(scale)
	for i in 0 ..< count {
		rect := spire_ability_card_rect(i, count, scale)
		if rl.CheckCollisionPointRec(mouse_pos, rect) {
			state.spire_select_cursor = i
			if rl.IsMouseButtonPressed(.LEFT) {
				try_infuse_from_active_spire(state, i)
				return
			}
			break
		}
	}
}
