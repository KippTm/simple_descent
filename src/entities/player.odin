package entities

import "core:math/linalg"
import rl "vendor:raylib"
import "../abilities"
import "../structs"

// -----------------------------------------------------------------------------
// Player Initialization & Controls
// -----------------------------------------------------------------------------

init_player :: proc(
	player: ^structs.Player,
	loadout: [structs.STARTING_ABILITY_COUNT]structs.Ability_Id = abilities.DEFAULT_LOADOUT,
) {
	player^ = structs.Player {
		pos                    = {0, 0},
		aim_dir                = {1, 0},
		facing_dir             = .Right,
		active_weapon          = .Sword,
		hp                     = 100,
		max_hp                 = 100,
		hp_regen               = structs.PLAYER_HP_REGEN,
		mana                   = structs.PLAYER_BASE_MAX_MANA,
		max_mana               = structs.PLAYER_BASE_MAX_MANA,
		mana_regen             = structs.PLAYER_MANA_REGEN,
		speed                  = 220,
		radius                 = 10,
		melee_swing_dir        = {1, 0},
		melee_swing_range      = structs.MELEE_RANGE,
		melee_swing_half_angle = structs.MELEE_HALF_ANGLE,
		stab_dir               = {1, 0},
		dash_dir               = {1, 0},
		dash_speed             = structs.DASH_SPEED,
		dash_slot              = -1,
		haste_mult             = 1.0,
		haste_slot             = -1,
		ability_count          = structs.STARTING_ABILITY_COUNT,
	}

	for i in 0 ..< structs.STARTING_ABILITY_COUNT {
		id := loadout[i]
		if id == .None {
			id = abilities.DEFAULT_LOADOUT[i]
		}
		player.abilities[i] = abilities.make_ability(id)
	}

	// Pick initial held weapon from the first combat skill in the loadout
	for i in 0 ..< player.ability_count {
		switch player.abilities[i].id {
		case .Sweep, .Stab, .Lunge, .Reflect:
			player.active_weapon = .Sword
			return
		case .Mana_Bolt, .Mana_Shield, .Mana_Nova, .Mana_Orb, .Mend:
			player.active_weapon = .Wand
			return
		case .Knife_Throw:
			player.active_weapon = .Dagger
			return
		case .Dash, .Haste, .None:
		}
	}
}

regenerate_player_hp :: proc(player: ^structs.Player, dt: f32) {
	if dt <= 0 || player.hp <= 0 || player.hp >= player.max_hp do return
	player.hp = min(player.max_hp, player.hp + player.hp_regen * dt)
}

regenerate_player_mana :: proc(player: ^structs.Player, dt: f32) {
	if dt <= 0 || player.mana >= player.max_mana do return
	player.mana = min(player.max_mana, player.mana + player.mana_regen * dt)
}

update_player :: proc(state: ^structs.Game_State, dt: f32, camera: rl.Camera2D) {
	regenerate_player_hp(&state.player, dt)
	regenerate_player_mana(&state.player, dt)

	if state.player.invuln_timer > 0 {
		state.player.invuln_timer = max(0, state.player.invuln_timer - dt)
	}
	if state.player.cast_anim_timer > 0 {
		state.player.cast_anim_timer = max(0, state.player.cast_anim_timer - dt)
	}
	if state.player.melee_anim_timer > 0 {
		state.player.melee_anim_timer = max(0, state.player.melee_anim_timer - dt)
	}
	if state.player.hurt_anim_timer > 0 {
		state.player.hurt_anim_timer = max(0, state.player.hurt_anim_timer - dt)
	}
	if state.player.melee_swing_timer > 0 {
		state.player.melee_swing_timer = max(0, state.player.melee_swing_timer - dt)
	}
	if state.player.stab_visual_timer > 0 {
		state.player.stab_visual_timer = max(0, state.player.stab_visual_timer - dt)
	}
	if state.player.reflect_timer > 0 {
		state.player.reflect_timer = max(0, state.player.reflect_timer - dt)
	}
	if state.player.lunge_timer > 0 {
		state.player.lunge_timer = max(0, state.player.lunge_timer - dt)
	}
	if state.player.lunge_visual_timer > 0 {
		state.player.lunge_visual_timer = max(0, state.player.lunge_visual_timer - dt)
	}
	if state.player.nova_visual_timer > 0 {
		state.player.nova_visual_timer = max(0, state.player.nova_visual_timer - dt)
	}
	if state.player.shield_timer > 0 {
		state.player.shield_timer = max(0, state.player.shield_timer - dt)
		if state.player.shield_timer <= 0 {
			state.player.shield_hp = 0
		}
	}
	dash_just_ended := false
	if state.player.dash_timer > 0 {
		state.player.dash_timer = max(0, state.player.dash_timer - dt)
		if state.player.dash_timer <= 0 {
			dash_just_ended = true
		}
	}
	if state.player.slowed_timer > 0 {
		state.player.slowed_timer = max(0, state.player.slowed_timer - dt)
	}
	if state.player.haste_timer > 0 {
		state.player.haste_timer = max(0, state.player.haste_timer - dt)
		if state.player.haste_timer <= 0 {
			state.player.haste_mult = 1.0
			state.player.haste_slot = -1
		}
	}
	if state.player.mend_timer > 0 {
		heal_dt := min(dt, state.player.mend_timer)
		state.player.hp = min(state.player.max_hp, state.player.hp + state.player.mend_hps * heal_dt)
		state.player.mend_timer = max(0, state.player.mend_timer - dt)
	}

	// Tick ability cooldowns
	for i in 0 ..< state.player.ability_count {
		if state.player.abilities[i].cooldown > 0 {
			state.player.abilities[i].cooldown = max(0, state.player.abilities[i].cooldown - dt)
		}
	}

	// 1. Player Movement (WASD / Arrow Keys, Haste boost, Lunge, or Dash burst if active)
	move_input: [2]f32
	if rl.IsKeyDown(.W) || rl.IsKeyDown(.UP)    do move_input.y -= 1
	if rl.IsKeyDown(.S) || rl.IsKeyDown(.DOWN)  do move_input.y += 1
	if rl.IsKeyDown(.A) || rl.IsKeyDown(.LEFT)  do move_input.x -= 1
	if rl.IsKeyDown(.D) || rl.IsKeyDown(.RIGHT) do move_input.x += 1

	if linalg.length2(move_input) > 0 {
		move_input = linalg.normalize(move_input)
	}

	if state.player.dash_timer > 0 {
		state.player.vel = state.player.dash_dir * state.player.dash_speed
	} else if state.player.lunge_timer > 0 {
		state.player.vel = state.player.lunge_dir * state.player.lunge_speed
	} else {
		speed_mult: f32 = state.player.haste_mult if state.player.haste_timer > 0 else 1.0
		if state.player.slowed_timer > 0 {
			speed_mult *= 0.60
		}
		state.player.vel = move_input * (state.player.speed * speed_mult)
	}
	state.player.pos += state.player.vel * dt

	// Update facing direction from active movement when not mid-action
	if linalg.length2(state.player.vel) > 25.0 && state.player.melee_anim_timer <= 0 && state.player.cast_anim_timer <= 0 {
		vx := state.player.vel.x
		vy := state.player.vel.y
		if abs(vx) >= abs(vy) * 0.85 {
			state.player.facing_dir = .Right if vx >= 0 else .Left
		} else {
			state.player.facing_dir = .Down if vy >= 0 else .Up
		}
	}

	abilities.update_player_elemental_buffs(state, dt, dash_just_ended)

	if state.player.lunge_timer > 0 {
		state.player.lunge_visual_pos = state.player.pos
		abilities.update_lunge_hitbox(state, dt)
	}

	// 2. Mouse / Trackpad Aiming ONLY
	mouse_world := rl.GetScreenToWorld2D(rl.GetMousePosition(), camera)
	to_mouse := [2]f32{mouse_world.x, mouse_world.y} - state.player.pos
	aim_dir := [2]f32{1, 0}
	if linalg.length2(to_mouse) > 0.001 {
		aim_dir = linalg.normalize(to_mouse)
	}
	state.player.aim_dir = aim_dir

	// 3. Manual Ability Activation via Keys "1", "2", "3"
	if rl.IsKeyPressed(.ONE) || rl.IsKeyPressed(.KP_1) {
		abilities.trigger_ability(state, 0, aim_dir, move_input)
	}
	if rl.IsKeyPressed(.TWO) || rl.IsKeyPressed(.KP_2) {
		abilities.trigger_ability(state, 1, aim_dir, move_input)
	}
	if rl.IsKeyPressed(.THREE) || rl.IsKeyPressed(.KP_3) {
		abilities.trigger_ability(state, 2, aim_dir, move_input)
	}
}
