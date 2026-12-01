package render

import "core:fmt"
import "core:math"
import rl "vendor:raylib"
import "../abilities"
import "../states"
import "../structs"

// -----------------------------------------------------------------------------
// Multi-Pass Rendering: 4-Color Decaying World + Chromatic Specializations
// -----------------------------------------------------------------------------

render_game :: proc(r: ^Renderer, state: ^structs.Game_State, camera: rl.Camera2D) {
	theme := active_layer_theme(state)
	set_layer_palette(r, theme.palette)

	switch state.current_state {
	case .Menu:
		render_menu_scene(r, state, theme)
	case .Loadout_Select:
		render_loadout_scene(r, state, theme)
	case .Playing:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_health_bars(state, camera, theme.palette)
		render_offscreen_enemy_indicators(state, camera, theme.palette)
		render_hud(state, theme)
		rl.EndDrawing()
	case .Paused:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_health_bars(state, camera, theme.palette)
		render_offscreen_enemy_indicators(state, camera, theme.palette)
		render_hud(state, theme)
		render_pause(state, theme.palette)
		rl.EndDrawing()
	case .Upgrade_Select:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_health_bars(state, camera, theme.palette)
		render_offscreen_enemy_indicators(state, camera, theme.palette)
		render_hud(state, theme)
		render_upgrade_select(state, theme.palette)
		rl.EndDrawing()
	}
}

// Execute Pass 1 (4-color world_rt) and Pass 2 (chromatic vfx_rt)
render_gameplay_passes :: proc(r: ^Renderer, state: ^structs.Game_State, camera: rl.Camera2D, theme: Layer_Theme) {
	vcam := make_virtual_camera(camera)
	bg_dark := palette_color(theme.palette, 0)

	// Pass 1: Strict 4-Color Base World (ruins, standard mobs, player)
	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(bg_dark)
	rl.BeginMode2D(vcam)
	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		render_ruined_ground(camera.target)
		render_enemies_base(state)
		render_projectiles_base(state)
		render_player_base(state)
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	// Pass 2: Chromatic Specializations, Elite Auras & Environmental Hue-Bleed
	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.BeginMode2D(vcam)
	rl.BeginBlendMode(.ADDITIVE)
		render_enemies_vfx(r, state)
		render_projectiles_vfx(r, state)
		render_player_vfx(r, state)
	rl.EndBlendMode()
	rl.EndMode2D()
	rl.EndTextureMode()
}

// Pass 3: Composite 4-color world_rt with chromatic hue-bleed vfx_rt to the window
composite_to_screen :: proc(r: ^Renderer, theme: Layer_Theme) {
	bleed := r.bleed_strength
	rl.SetShaderValue(r.composite_shader, r.bleed_strength_loc, &bleed, .FLOAT)

	// OpenGL render textures are vertically flipped; negative height corrects orientation
	src := rl.Rectangle{0, 0, VIRTUAL_W, -VIRTUAL_H}
	dst := rl.Rectangle{0, 0, f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())}

	rl.ClearBackground(palette_color(theme.palette, 0))
	rl.BeginShaderMode(r.composite_shader)
		rl.SetShaderValueTexture(r.composite_shader, r.vfx_tex_loc, r.vfx_rt.texture)
		rl.DrawTexturePro(r.world_rt.texture, src, dst, {0, 0}, 0, rl.WHITE)
	rl.EndShaderMode()
}

render_menu_scene :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme) {
	t := f32(rl.GetTime())
	backdrop_cam := rl.Camera2D {
		target = {t * 14.0, math.sin(t * 0.25) * 28.0},
		offset = {f32(structs.WINDOW_WIDTH) * 0.5, f32(structs.WINDOW_HEIGHT) * 0.5},
		zoom   = 1.0,
	}
	vcam := make_virtual_camera(backdrop_cam)

	// Pass 1: Slowly drifting 4-color ruined stone courtyard
	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(palette_color(theme.palette, 0))
	rl.BeginMode2D(vcam)
	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		render_ruined_ground(backdrop_cam.target)
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	// Pass 2: Subtle chromatic ember/arcane bleed pulsing over the ruins
	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.BeginMode2D(vcam)
	rl.BeginBlendMode(.ADDITIVE)
		pulse := 0.24 + 0.08 * math.sin(t * 1.4)
		draw_radial_bleed(r, backdrop_cam.target + {-190, -40}, 260.0, {185, 76, 255, 255}, pulse)
		draw_radial_bleed(r, backdrop_cam.target + {210, 65}, 240.0, {255, 118, 28, 255}, pulse * 0.85)
	rl.EndBlendMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	rl.BeginDrawing()
	composite_to_screen(r, theme)
	render_menu(state, theme.palette)
	rl.EndDrawing()
}

render_loadout_scene :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme) {
	backdrop_cam := rl.Camera2D {
		target = {0, 0},
		offset = {f32(structs.WINDOW_WIDTH) * 0.5, f32(structs.WINDOW_HEIGHT) * 0.5},
		zoom   = 1.0,
	}
	vcam := make_virtual_camera(backdrop_cam)

	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(palette_color(theme.palette, 0))
	rl.BeginMode2D(vcam)
	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		render_ruined_ground(backdrop_cam.target)
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.EndTextureMode()

	rl.BeginDrawing()
	composite_to_screen(r, theme)
	rl.DrawRectangle(0, 0, structs.WINDOW_WIDTH, structs.WINDOW_HEIGHT, palette_color(theme.palette, 0, 155))
	render_loadout_select(state, theme.palette)
	rl.EndDrawing()
}

// -----------------------------------------------------------------------------
// Pass 1 Helpers: Procedural 4-Color Decaying Ruins, Mobs & Player
// -----------------------------------------------------------------------------

tile_hash :: #force_inline proc(tx, ty: i32) -> u32 {
	h := u32(tx) * 374761393 ~ u32(ty) * 668265263
	h = (h ~ (h >> 13)) * 1274126177
	return h ~ (h >> 16)
}

// Procedural decaying flagstone courtyard and sparse stone rubble strictly in TONE_0..TONE_2.
// Kept intentionally low-contrast so standard terrain recedes behind combat silhouettes & hue-bleed.
render_ruined_ground :: proc(center_pos: [2]f32) {
	TILE :: 64
	cx := i32(math.floor(center_pos.x / f32(TILE)))
	cy := i32(math.floor(center_pos.y / f32(TILE)))

	for ty := cy - 7; ty <= cy + 7; ty += 1 {
		for tx := cx - 12; tx <= cx + 12; tx += 1 {
			h := tile_hash(tx, ty)
			wx := f32(tx * TILE)
			wy := f32(ty * TILE)

			// ~58% of tiles carry a weathered stone flagstone (leaving dark charcoal voids elsewhere)
			if (h & 0xFF) < 148 {
				inset := f32(3 + int((h >> 8) & 3))
				slab_w := f32(TILE) - inset * 2.0
				slab_h := f32(TILE) - inset * 2.0
				rl.DrawRectangleRec({wx + inset, wy + inset, slab_w, slab_h}, TONE_1)

				// Subtle chipped top-left lip on intact slabs so hue-bleed catches stone edges
				if ((h >> 10) & 3) == 0 {
					rl.DrawLineEx({wx + inset, wy + inset}, {wx + inset + slab_w * 0.55, wy + inset}, 2.0, TONE_2)
				}

				// Cracks cutting through weathered flagstones
				crack_kind := (h >> 12) & 7
				if crack_kind == 0 {
					rl.DrawLineEx({wx + inset + 6, wy + inset}, {wx + inset + slab_w * 0.55, wy + inset + slab_h * 0.65}, 2.5, TONE_0)
				} else if crack_kind == 1 {
					rl.DrawLineEx({wx + inset + slab_w, wy + inset + 12}, {wx + inset + slab_w * 0.35, wy + inset + slab_h * 0.72}, 2.5, TONE_0)
				} else if crack_kind == 2 {
					// Broken corner notch
					rl.DrawRectangleRec({wx + inset + slab_w - 14, wy + inset + slab_h - 12, 14, 12}, TONE_0)
				}
			}

			// Sparse ruined stonework & debris (~7% of tiles)
			debris_roll := (h >> 16) & 0xFF
			if debris_roll < 11 {
				// Fallen stone plinth / ruined pillar block with dark shadow & lit top edge
				ox := wx + 14.0 + f32((h >> 24) & 15)
				oy := wy + 14.0 + f32((h >> 28) & 15)
				bw := f32(14 + int((h >> 4) & 7))
				bh := f32(10 + int((h >> 7) & 7))
				rl.DrawRectangleRec({ox + 3, oy + 4, bw, bh}, TONE_0)
				rl.DrawRectangleRec({ox, oy, bw, bh}, TONE_1)
				rl.DrawRectangleRec({ox, oy, bw, 3.0}, TONE_2)
			} else if debris_roll < 28 {
				// Tiny scattered rubble pebbles for subtle movement parallax
				px := wx + 10.0 + f32((h >> 20) & 31)
				py := wy + 10.0 + f32((h >> 25) & 31)
				rl.DrawRectangleRec({px, py, 4.0, 3.0}, TONE_2)
				if (h & 1) == 0 {
					rl.DrawRectangleRec({px + 7.0, py + 4.0, 3.0, 3.0}, TONE_1)
				}
			}
		}
	}
}

render_enemies_base :: proc(state: ^structs.Game_State) {
	t := state.run_timer

	for i in 0 ..< state.enemy_count {
		pos := state.enemies[i].pos
		vel := state.enemies[i].vel
		rad := state.enemies[i].radius
		kind := state.enemies[i].kind
		flashing := state.enemies[i].hit_flash_timer > 0

		// Subtle squash-and-stretch stride motion when moving
		moving := (vel.x * vel.x + vel.y * vel.y) > 4.0
		bob: f32 = math.sin(t * 9.0 + f32(i) * 1.7) * 0.08 if moving else 0.0
		sx := rad * (1.0 + bob)
		sy := rad * (1.0 - bob)

		// Grounded drop shadow in darkest tone
		rl.DrawEllipse(i32(pos.x), i32(pos.y + rad * 0.78), rad * 0.95, rad * 0.42, TONE_0)

		if flashing {
			// Crisp solid bone hit-flash (TONE_3 -> u_palette[3])
			switch kind {
			case .Basic_Chaser, .Heavy_Brute:
				rl.DrawRectangleV({pos.x - sx, pos.y - sy}, {sx * 2.0, sy * 2.0}, TONE_3)
			case .Fast_Stalker:
				rl.DrawPoly({pos.x, pos.y}, 4, rad * 1.25, 0.0, TONE_3)
			case .Ranged_Shooter:
				rl.DrawPoly({pos.x, pos.y}, 6, rad * 1.12, 0.0, TONE_3)
			case .Elite_Vanguard, .Boss:
				rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.10, 22.5, TONE_3)
			}
			continue
		}

		// Standard 4-color Souls-like silhouettes (distinct shapes & value hierarchy)
		switch kind {
		case .Basic_Chaser:
			// Hunched hollow grunt: low-contrast ash-slate body, dark outline, muted shoulder mark
			rect := rl.Rectangle{pos.x - sx, pos.y - sy, sx * 2.0, sy * 2.0}
			rl.DrawRectangleRec(rect, TONE_1)
			rl.DrawRectangleLinesEx(rect, 2.5, TONE_0)
			rl.DrawRectangleRec({pos.x - sx * 0.55, pos.y - sy * 0.65, sx * 1.1, sy * 0.45}, TONE_2)

		case .Fast_Stalker:
			// Lean predator diamond: dark slate body with bone-edged fangs
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 1.25, 0.0, TONE_1)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 4, rad * 1.25, 0.0, 2.5, TONE_2)
			rl.DrawCircleV({pos.x, pos.y - rad * 0.15}, rad * 0.25, TONE_3)

		case .Ranged_Shooter:
			// Hooded hexagonal cultist: muted cowl with dark hollow center (chromatic spark in Pass 2)
			rl.DrawPoly({pos.x, pos.y}, 6, rad * 1.14, 0.0, TONE_1)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 6, rad * 1.14, 0.0, 2.5, TONE_2)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.44, TONE_0)

		case .Heavy_Brute:
			// Broad iron-plated juggernaut: thick stone armor rim & dark iron core
			rect := rl.Rectangle{pos.x - sx, pos.y - sy, sx * 2.0, sy * 2.0}
			rl.DrawRectangleRec(rect, TONE_1)
			rl.DrawRectangleLinesEx(rect, 4.0, TONE_2)
			rl.DrawRectangleRec({pos.x - sx * 0.45, pos.y - sy * 0.45, sx * 0.9, sy * 0.9}, TONE_0)
			rl.DrawRectangleRec({pos.x - sx * 0.35, pos.y - sy * 0.65, sx * 0.7, 3.0}, TONE_3)

		case .Elite_Vanguard:
			// Armored octagonal champion: high-contrast stone/bone plating framing its chromatic core
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.12, 22.5, TONE_1)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 8, rad * 1.12, 22.5, 3.0, TONE_3)
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 0.52, 0.0, TONE_0)

		case .Boss:
			// Towering monolith boss: heavy layered plating + bone crown spikes around chromatic heart
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.16, 22.5, TONE_0)
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.04, 22.5, TONE_1)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 8, rad * 1.04, 22.5, 3.5, TONE_2)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 4, rad * 0.82, 45.0, 3.0, TONE_3)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.44, TONE_0)
		}
	}
}

render_projectiles_base :: proc(state: ^structs.Game_State) {
	for i in 0 ..< state.projectile_count {
		pos := state.projectiles[i].pos
		vel := state.projectiles[i].vel
		switch state.projectiles[i].kind {
		case .Returning_Knife:
			angle := math.atan2(vel.y, vel.x)
			dir := [2]f32{math.cos(angle), math.sin(angle)}
			tail := pos - dir * 9.0
			tip := pos + dir * 9.0
			rl.DrawLineEx({tail.x, tail.y}, {tip.x, tip.y}, 4.0, TONE_2)
			rl.DrawCircleV({tip.x, tip.y}, 3.0, TONE_3)
		case .Bolt, .Mana_Orb, .Enemy_Bolt:
			// Purely chromatic energy projectiles are rendered primarily in Pass 2 (vfx_rt)
			rl.DrawCircleV({pos.x, pos.y}, state.projectiles[i].radius * 0.75, TONE_3)
		}
	}
}

render_player_base :: proc(state: ^structs.Game_State) {
	player := &state.player
	p_pos := player.pos
	p_rad := player.radius

	// Crisp 4-color steel/bone geometry for unspecialized physical strikes
	if player.melee_swing_timer > 0 {
		progress := 1.0 - (player.melee_swing_timer / structs.MELEE_SWING_VISUAL_DUR)
		center_deg := math.atan2(player.melee_swing_dir.y, player.melee_swing_dir.x) * (180.0 / math.PI)
		half_deg := player.melee_swing_half_angle * (180.0 / math.PI)
		start_deg := center_deg - half_deg
		end_deg := center_deg + half_deg
		swing_range := player.melee_swing_range

		rl.DrawCircleSectorLines({p_pos.x, p_pos.y}, swing_range, start_deg, end_deg, 16, TONE_2)

		blade_deg := start_deg + (end_deg - start_deg) * progress
		blade_rad := blade_deg * (math.PI / 180.0)
		tip := [2]f32{
			p_pos.x + math.cos(blade_rad) * swing_range,
			p_pos.y + math.sin(blade_rad) * swing_range,
		}
		hilt := [2]f32{
			p_pos.x + math.cos(blade_rad) * (p_rad + 2.0),
			p_pos.y + math.sin(blade_rad) * (p_rad + 2.0),
		}
		rl.DrawLineEx({hilt.x, hilt.y}, {tip.x, tip.y}, 5.0, TONE_3)
	}

	if player.stab_visual_timer > 0 {
		start := p_pos + player.stab_dir * (p_rad + 2.0)
		tip := p_pos + player.stab_dir * player.stab_range
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 4.5, TONE_2)
		rl.DrawCircleV({tip.x, tip.y}, 4.0, TONE_3)
	}

	if player.lunge_timer > 0 {
		start := p_pos + player.lunge_dir * (p_rad + 2.0)
		tip := p_pos + player.lunge_dir * player.lunge_range
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 6.0, TONE_2)
		rl.DrawCircleV({tip.x, tip.y}, 5.5, TONE_3)
	}

	// Ground shadow
	rl.DrawEllipse(i32(p_pos.x), i32(p_pos.y + p_rad * 0.78), p_rad * 1.05, p_rad * 0.45, TONE_0)

	// Cloaked wanderer silhouette using highest bone contrast so player stays readable in 4-color hordes
	if player.invuln_timer > 0 && int(player.invuln_timer * 20.0) % 2 == 0 {
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad + 1.5, TONE_3)
	} else {
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad + 1.5, TONE_0)
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad, TONE_2)
		rl.DrawCircleV({p_pos.x, p_pos.y - p_rad * 0.12}, p_rad * 0.62, TONE_3)
	}
}

// -----------------------------------------------------------------------------
// Pass 2 Helpers: Chromatic Specializations, Elite Auras & Ground Hue-Bleed
// -----------------------------------------------------------------------------

// Saturated chromatic rule-breaker hues for specializations
spec_chromatic_color :: proc(spec: structs.Spec_Type) -> rl.Color {
	switch spec {
	case .None:
		return {220, 206, 185, 255}
	case .Blood:
		return {245, 38, 72, 255}  // Violent blood crimson
	case .Ice:
		return {58, 224, 255, 255} // Glacial frost cyan
	case .Fire:
		return {255, 118, 24, 255} // Ember orange
	case .Storm:
		return {188, 76, 255, 255} // Arcane storm violet
	}
	return {220, 206, 185, 255}
}

// Resolve an ability's chromatic color, whether it breaks the 4-color constraint, and its bleed intensity
ability_vfx_style :: proc(player: ^structs.Player, slot: int) -> (color: rl.Color, chromatic: bool, power: f32) {
	if slot < 0 || slot >= player.ability_count {
		return {165, 96, 255, 255}, true, 1.0
	}
	ability := player.abilities[slot]
	def := abilities.ABILITY_DEFS[ability.id]
	lvl_boost := min(1.0 + f32(max(ability.level - 1, 0)) * 0.14, 1.85)

	// Any specialized ability always breaks the 4-color world with saturated elemental color
	if ability.spec_type != .None {
		return spec_chromatic_color(ability.spec_type), true, lvl_boost * (1.0 + 0.18 * f32(ability.spec_tier))
	}

	// Magical abilities bring arcane violet/cyan into the dying world
	if def.category == .Magical {
		switch ability.id {
		case .Mana_Bolt:
			return {164, 88, 255, 255}, true, lvl_boost
		case .Mana_Orb:
			return {82, 188, 255, 255}, true, lvl_boost
		case .Mana_Nova:
			return {182, 82, 255, 255}, true, lvl_boost
		case .Mana_Shield:
			return {68, 208, 255, 255}, true, lvl_boost
		case .None, .Sweep, .Stab, .Reflect, .Knife_Throw, .Lunge, .Dash, .Haste, .Mend:
		}
	}

	// Utility buffs break subtly into vital green / gold
	if ability.id == .Mend {
		return {62, 232, 138, 255}, true, lvl_boost
	}
	if ability.id == .Haste {
		return {255, 198, 68, 255}, true, lvl_boost
	}

	// Unspecialized physical abilities start stark (4-color steel) and bleed ember/amber once upgraded (Lv 3+)
	if ability.level >= 3 {
		return {245, 168, 72, 255}, true, lvl_boost * 0.72
	}
	return {230, 215, 190, 255}, false, 0.35
}

// Chromatic colors for special/elite enemies and threats
ELITE_CHROMATIC_COLOR  :: rl.Color{255, 178, 36, 255}  // Radiant royal amber-gold
BOSS_CHROMATIC_COLOR   :: rl.Color{245, 36, 118, 255}  // Violent crimson-magenta
RANGED_CHROMATIC_COLOR :: rl.Color{178, 68, 255, 255}  // Arcane violet

render_enemies_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	t := state.run_timer

	for i in 0 ..< state.enemy_count {
		pos := state.enemies[i].pos
		rad := state.enemies[i].radius
		kind := state.enemies[i].kind
		flags := state.enemies[i].status_flags

		// Elite, Boss, and Ranged cultist cores break the 4-color palette & bleed into surrounding terrain
		switch kind {
		case .Ranged_Shooter:
			windup: f32 = 1.0 if state.enemies[i].attack_timer < 0.45 else 0.55
			draw_radial_bleed(r, pos, rad * (2.6 + windup), RANGED_CHROMATIC_COLOR, 0.32 * windup)
			rl.DrawCircleV({pos.x, pos.y}, rad * (0.34 + 0.10 * windup), RANGED_CHROMATIC_COLOR)

		case .Elite_Vanguard:
			pulse := 0.85 + 0.15 * math.sin(t * 5.0 + f32(i))
			draw_radial_bleed(r, pos, rad * 4.6 * pulse, ELITE_CHROMATIC_COLOR, 0.62)
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 0.52, 0.0, ELITE_CHROMATIC_COLOR)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 8, rad * 1.18, 22.5, 2.0, {255, 210, 95, 190})

		case .Boss:
			pulse := 0.88 + 0.12 * math.sin(t * 4.2)
			draw_radial_bleed(r, pos, rad * 5.4 * pulse, BOSS_CHROMATIC_COLOR, 0.82)
			rl.DrawCircleLinesV({pos.x, pos.y}, rad * (1.28 + 0.08 * pulse), {255, 72, 148, 210})
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.44, BOSS_CHROMATIC_COLOR)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.22, {255, 210, 230, 235})

		case .Basic_Chaser, .Fast_Stalker, .Heavy_Brute:
			// Standard enemies stay strictly 4-color unless stained by player status effects
		}

		// Status effect chromatic bleed on afflicted enemies
		if .Burn in flags {
			flicker := 0.85 + 0.15 * math.sin(t * 16.0 + f32(i) * 3.1)
			c := spec_chromatic_color(.Fire)
			draw_radial_bleed(r, pos, rad * 3.1 * flicker, c, 0.55)
			rl.DrawCircleLinesV({pos.x, pos.y}, rad + 2.5, {c.r, c.g, c.b, 210})
		}
		if .Slow in flags {
			c := spec_chromatic_color(.Ice)
			draw_radial_bleed(r, pos, rad * 2.7, c, 0.48)
			rl.DrawCircleLinesV({pos.x, pos.y}, rad + 2.0, {c.r, c.g, c.b, 200})
		}
	}
}

render_projectiles_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	for i in 0 ..< state.projectile_count {
		proj := state.projectiles[i]
		pos := proj.pos
		rad := proj.radius
		vel := proj.vel

		switch proj.kind {
		case .Bolt:
			col, _, power := ability_vfx_style(&state.player, proj.ability_slot)
			draw_radial_bleed(r, pos, rad * 8.5 * min(power, 1.4), col, 0.52)
			// Short glowing comet tail behind bolt
			speed_sq := vel.x * vel.x + vel.y * vel.y
			if speed_sq > 1.0 {
				dir := vel / math.sqrt(speed_sq)
				tail := pos - dir * 18.0
				rl.DrawLineEx({tail.x, tail.y}, {pos.x, pos.y}, rad * 1.5, {col.r, col.g, col.b, 180})
			}
			rl.DrawCircleV({pos.x, pos.y}, rad * 1.15, col)

		case .Returning_Knife:
			col, chromatic, power := ability_vfx_style(&state.player, proj.ability_slot)
			if chromatic {
				draw_radial_bleed(r, pos, 36.0 * min(power, 1.5), col, 0.50)
				angle := math.atan2(vel.y, vel.x)
				dir := [2]f32{math.cos(angle), math.sin(angle)}
				tail := pos - dir * 13.0
				tip := pos + dir * 10.0
				rl.DrawLineEx({tail.x, tail.y}, {tip.x, tip.y}, 4.5, col)
			} else {
				draw_radial_bleed(r, pos, 18.0, col, 0.22)
			}

		case .Mana_Orb:
			col, _, power := ability_vfx_style(&state.player, proj.ability_slot)
			aura := proj.aura_radius
			pulse := 0.85 + 0.15 * math.sin(state.run_timer * 10.0 + f32(i))
			// Environmental hue-bleed across the entire orb aura radius
			draw_radial_bleed(r, pos, aura * 1.25 * pulse, col, 0.58 * min(power, 1.4))
			rl.DrawCircleLinesV({pos.x, pos.y}, aura, {col.r, col.g, col.b, 165})
			rl.DrawCircleV({pos.x, pos.y}, rad * 1.2, col)

		case .Enemy_Bolt:
			draw_radial_bleed(r, pos, rad * 7.5, BOSS_CHROMATIC_COLOR, 0.62)
			rl.DrawCircleV({pos.x, pos.y}, rad * 1.25, BOSS_CHROMATIC_COLOR)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.55, {255, 220, 235, 255})
		}
	}
}

render_player_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	player := &state.player
	p_pos := player.pos
	p_rad := player.radius

	// Sweep arc trail & ground hue-bleed
	if player.melee_swing_timer > 0 {
		col, chromatic, power := ability_vfx_style(player, player.melee_swing_slot)
		progress := 1.0 - (player.melee_swing_timer / structs.MELEE_SWING_VISUAL_DUR)
		fade := clamp(1.0 - progress * 0.65, f32(0.0), f32(1.0))
		center_deg := math.atan2(player.melee_swing_dir.y, player.melee_swing_dir.x) * (180.0 / math.PI)
		half_deg := player.melee_swing_half_angle * (180.0 / math.PI)
		start_deg := center_deg - half_deg
		end_deg := center_deg + half_deg
		swing_range := player.melee_swing_range

		bleed_center := p_pos + player.melee_swing_dir * (swing_range * 0.55)
		if chromatic {
			draw_radial_bleed(r, bleed_center, swing_range * 1.35, col, 0.65 * fade * min(power, 1.4))
			rl.DrawCircleSector({p_pos.x, p_pos.y}, swing_range, start_deg, end_deg, 16, {col.r, col.g, col.b, u8(125.0 * fade)})
			rl.DrawCircleSectorLines({p_pos.x, p_pos.y}, swing_range, start_deg, end_deg, 16, {col.r, col.g, col.b, u8(230.0 * fade)})
		} else {
			draw_radial_bleed(r, bleed_center, swing_range * 0.85, col, 0.22 * fade)
		}
	}

	// Stab deep thrust glow & tip bleed
	if player.stab_visual_timer > 0 {
		col, chromatic, power := ability_vfx_style(player, player.stab_slot)
		fade := clamp(player.stab_visual_timer / structs.STAB_VISUAL_DUR, f32(0.0), f32(1.0))
		start := p_pos + player.stab_dir * (p_rad + 2.0)
		tip := p_pos + player.stab_dir * player.stab_range
		mid := p_pos + player.stab_dir * (player.stab_range * 0.6)
		if chromatic {
			draw_radial_bleed(r, mid, player.stab_range * 0.75, col, 0.55 * fade * min(power, 1.4))
			draw_radial_bleed(r, tip, 48.0, col, 0.70 * fade)
			rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 7.0, {col.r, col.g, col.b, u8(190.0 * fade)})
		} else {
			draw_radial_bleed(r, tip, 30.0, col, 0.26 * fade)
		}
	}

	// Lunge kinetic burst
	if player.lunge_timer > 0 {
		col, chromatic, power := ability_vfx_style(player, player.lunge_slot)
		start := p_pos + player.lunge_dir * (p_rad + 2.0)
		tip := p_pos + player.lunge_dir * player.lunge_range
		if chromatic {
			draw_radial_bleed(r, tip, 64.0, col, 0.65 * min(power, 1.4))
			rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 10.0, {col.r, col.g, col.b, 195})
		} else {
			draw_radial_bleed(r, tip, 34.0, col, 0.26)
		}
	}

	// Mana Nova dramatic 360-degree chromatic shockwave + terrain stain
	if player.nova_visual_timer > 0 {
		col, _, power := ability_vfx_style(player, player.nova_slot)
		progress := 1.0 - (player.nova_visual_timer / structs.NOVA_VISUAL_DUR)
		fade := clamp(1.0 - progress, f32(0.0), f32(1.0))
		cur_rad := player.nova_visual_radius * (0.25 + 0.75 * progress)

		draw_radial_bleed(r, player.nova_visual_pos, cur_rad * 1.45, col, 0.90 * fade * min(power, 1.3))
		rl.DrawCircleV({player.nova_visual_pos.x, player.nova_visual_pos.y}, cur_rad, {col.r, col.g, col.b, u8(65.0 * fade)})
		rl.DrawCircleLinesV({player.nova_visual_pos.x, player.nova_visual_pos.y}, cur_rad, {col.r, col.g, col.b, u8(240.0 * fade)})
		rl.DrawCircleLinesV({player.nova_visual_pos.x, player.nova_visual_pos.y}, max(cur_rad - 4.0, 1.0), {255, 240, 255, u8(210.0 * fade)})
	}

	// Mana Shield translucent arcane dome + ambient hue-bleed
	if player.shield_timer > 0 && player.shield_hp > 0 {
		col, _, _ := ability_vfx_style(player, player.shield_slot)
		draw_radial_bleed(r, p_pos, p_rad * 4.8, col, 0.44)
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad + 9.0, {col.r, col.g, col.b, 75})
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 9.0, {col.r, col.g, col.b, 235})
	}

	// Reflect luminous parry window
	if player.reflect_timer > 0 {
		col, chromatic, _ := ability_vfx_style(player, player.reflect_slot)
		ring_col := col if chromatic else rl.Color{245, 232, 185, 255}
		draw_radial_bleed(r, p_pos, p_rad * 4.5, ring_col, 0.55)
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 12.0, {ring_col.r, ring_col.g, ring_col.b, 245})
	}

	// Mend vital emerald aura bleeding onto ground
	if player.mend_timer > 0 {
		c := rl.Color{62, 232, 138, 255}
		pulse := 0.85 + 0.15 * math.sin(state.run_timer * 7.0)
		draw_radial_bleed(r, p_pos, p_rad * 4.2 * pulse, c, 0.36)
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 7.0, {c.r, c.g, c.b, 175})
	}

	// Haste amber-gold speed aura
	if player.haste_timer > 0 {
		c := rl.Color{255, 198, 68, 255}
		draw_radial_bleed(r, p_pos, p_rad * 3.8, c, 0.34)
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 5.0, {c.r, c.g, c.b, 185})
	}

	// Dash phantom wake
	if player.dash_timer > 0 {
		wake := p_pos - player.dash_dir * 20.0
		draw_radial_bleed(r, wake, 34.0, {220, 212, 196, 255}, 0.42)
	}
}

// -----------------------------------------------------------------------------
// Pass 4: Crisp Full-Resolution 4-Color Chrome HUD + Chromatic Accents
// -----------------------------------------------------------------------------

render_world_health_bars :: proc(state: ^structs.Game_State, camera: rl.Camera2D, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 225)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	w := f32(structs.WINDOW_WIDTH)
	h := f32(structs.WINDOW_HEIGHT)

	// Enemy health bars (shown when damaged, or always for Elite/Boss so crowds stay uncluttered)
	for i in 0 ..< state.enemy_count {
		hp := state.enemies[i].hp
		max_hp := state.enemies[i].max_hp
		kind := state.enemies[i].kind
		is_major := kind == .Elite_Vanguard || kind == .Boss
		if !is_major && hp >= max_hp - 0.01 {
			continue
		}

		pos := state.enemies[i].pos
		rad := state.enemies[i].radius
		sp := rl.GetWorldToScreen2D({pos.x, pos.y - rad - (14.0 if kind == .Boss else 10.0)}, camera)
		if sp.x < -40 || sp.x > w + 40 || sp.y < -20 || sp.y > h + 20 {
			continue
		}

		bar_w: f32 = max(f32(26.0), rad * 2.4)
		bar_h: f32 = 6.0 if kind == .Boss else 4.0
		bar_x := sp.x - bar_w * 0.5
		bar_y := sp.y - bar_h * 0.5
		hp_ratio := clamp(hp / max(max_hp, 1.0), 0.0, 1.0)

		fill := BOSS_CHROMATIC_COLOR if kind == .Boss else (ELITE_CHROMATIC_COLOR if kind == .Elite_Vanguard else c3)
		rl.DrawRectangleRec({bar_x - 1, bar_y - 1, bar_w + 2, bar_h + 2}, c0)
		rl.DrawRectangleRec({bar_x, bar_y, bar_w, bar_h}, c1)
		rl.DrawRectangleRec({bar_x, bar_y, bar_w * hp_ratio, bar_h}, fill)
	}

	// Crisp world-space HP bar above player
	p_sp := rl.GetWorldToScreen2D({state.player.pos.x, state.player.pos.y - state.player.radius - 13.0}, camera)
	p_bar_w: f32 = 36.0
	p_bar_h: f32 = 5.0
	p_bar_x := p_sp.x - p_bar_w * 0.5
	p_bar_y := p_sp.y - p_bar_h * 0.5
	p_ratio := clamp(state.player.hp / max(state.player.max_hp, 1.0), 0.0, 1.0)

	rl.DrawRectangleRec({p_bar_x - 1, p_bar_y - 1, p_bar_w + 2, p_bar_h + 2}, c0)
	rl.DrawRectangleRec({p_bar_x, p_bar_y, p_bar_w, p_bar_h}, c1)
	rl.DrawRectangleRec({p_bar_x, p_bar_y, p_bar_w * p_ratio, p_bar_h}, c3)
	rl.DrawRectangleLinesEx({p_bar_x - 1, p_bar_y - 1, p_bar_w + 2, p_bar_h + 2}, 1.0, c2)
}

render_hud :: proc(state: ^structs.Game_State, theme: Layer_Theme) {
	p := theme.palette
	c0 := palette_color(p, 0, 225)
	c1 := palette_color(p, 1, 255)
	c2 := palette_color(p, 2, 255)
	c3 := palette_color(p, 3, 255)

	// Top-Left 4-color chrome stats strip
	wave_mult := structs.wave_strength_multiplier(state.wave)
	stats_text := fmt.ctprintf(
		"%s  |  Wave %d (x%.2f)  |  Enemies: %d  |  Kills: %d / %d  |  FPS: %d",
		theme.name,
		state.wave,
		wave_mult,
		state.enemy_count,
		state.kill_count,
		state.kill_quota,
		rl.GetFPS(),
	)
	stats_w := rl.MeasureText(stats_text, 18)
	rl.DrawRectangle(12, 10, stats_w + 20, 30, c0)
	rl.DrawRectangleLines(12, 10, stats_w + 20, 30, c2)
	rl.DrawText(stats_text, 22, 16, 18, c3)

	// Prominent HUD Player Health Bar (4-color chrome)
	hp_bar_x: i32 = 16
	hp_bar_y: i32 = 50
	hp_bar_w: i32 = 228
	hp_bar_h: i32 = 20
	hp_ratio := clamp(state.player.hp / max(state.player.max_hp, 1.0), 0.0, 1.0)

	rl.DrawRectangle(hp_bar_x - 2, hp_bar_y - 2, hp_bar_w + 4, hp_bar_h + 4, c0)
	rl.DrawRectangle(hp_bar_x, hp_bar_y, hp_bar_w, hp_bar_h, c1)
	rl.DrawRectangle(hp_bar_x, hp_bar_y, i32(f32(hp_bar_w) * hp_ratio), hp_bar_h, c2)
	rl.DrawRectangle(hp_bar_x, hp_bar_y, i32(f32(hp_bar_w) * hp_ratio), 3, c3)
	rl.DrawRectangleLines(hp_bar_x - 2, hp_bar_y - 2, hp_bar_w + 4, hp_bar_h + 4, c2)

	hp_text := fmt.ctprintf("HP: %.0f / %.0f", state.player.hp, state.player.max_hp)
	hp_text_w := rl.MeasureText(hp_text, 14)
	rl.DrawText(hp_text, hp_bar_x + (hp_bar_w - hp_text_w) / 2, hp_bar_y + 3, 14, c3)

	// Mana Shield bar breaks the 4-color HUD when active (chromatic magical ward)
	if state.player.shield_timer > 0 && state.player.shield_hp > 0 {
		sh_col, _, _ := ability_vfx_style(&state.player, state.player.shield_slot)
		sh_y := hp_bar_y + hp_bar_h + 6
		sh_ratio := clamp(state.player.shield_hp / max(state.player.shield_max_hp, 1.0), 0.0, 1.0)
		rl.DrawRectangle(hp_bar_x - 1, sh_y - 1, hp_bar_w + 2, 10, c0)
		rl.DrawRectangle(hp_bar_x, sh_y, i32(f32(hp_bar_w) * sh_ratio), 8, sh_col)
	}

	// Inter-wave gap countdown banner when the current wave has been cleared
	if state.enemy_count == 0 {
		render_wave_gap_banner(state, p)
	}

	// Bottom Skill Bar Menu (4-color chrome, specialized & magical skills break into chromatic hues)
	render_skill_bar(&state.player, p)
}

render_wave_gap_banner :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 232)
	c1 := palette_color(palette, 1, 255)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	remaining := max(f32(structs.WAVE_GAP_DURATION) - state.spawn_timer, f32(0.0))
	progress := clamp(state.spawn_timer / f32(structs.WAVE_GAP_DURATION), f32(0.0), f32(1.0))

	box_w: i32 = 340
	box_h: i32 = 66
	box_x := (structs.WINDOW_WIDTH - box_w) / 2
	box_y: i32 = 68

	rl.DrawRectangle(box_x, box_y, box_w, box_h, c0)
	rl.DrawRectangleLines(box_x, box_y, box_w, box_h, c2)

	draw_centered_text(fmt.ctprintf("WAVE %d CLEARED", state.wave), box_y + 10, 22, c3)
	draw_centered_text(
		fmt.ctprintf("Next Wave (%d) in %.1fs", state.wave + 1, remaining),
		box_y + 36,
		16,
		c2,
	)

	// Countdown progress bar along the bottom edge of the banner
	bar_x := box_x + 8
	bar_y := box_y + box_h - 8
	bar_w := box_w - 16
	rl.DrawRectangle(bar_x, bar_y, bar_w, 4, c1)
	rl.DrawRectangle(bar_x, bar_y, i32(f32(bar_w) * progress), 4, c3)
}

// Draw edge-of-screen directional arrows pointing toward off-screen enemies (closest 8 + any Boss).
// Standard mobs use muted 4-color pointers; Elites & Bosses break into saturated chromatic arrows.
render_offscreen_enemy_indicators :: proc(state: ^structs.Game_State, camera: rl.Camera2D, palette: Layer_Palette) {
	if state.enemy_count == 0 do return

	Indicator_Entry :: struct {
		idx:     int,
		dist_sq: f32,
	}

	MAX_NEAREST :: 8
	nearest: [MAX_NEAREST]Indicator_Entry
	nearest_count := 0

	w := f32(structs.WINDOW_WIDTH)
	h := f32(structs.WINDOW_HEIGHT)

	draw_indicator :: proc(state: ^structs.Game_State, idx: int, sp: rl.Vector2, w, h: f32, palette: Layer_Palette) {
		center := [2]f32{w * 0.5, h * 0.5}
		delta := [2]f32{sp.x - center.x, sp.y - center.y}
		dist_sq := delta.x * delta.x + delta.y * delta.y
		if dist_sq < 0.001 do return

		dist := math.sqrt(dist_sq)
		dir := delta / dist
		perp := [2]f32{-dir.y, dir.x}

		margin: f32 = 24.0
		half_x := w * 0.5 - margin
		half_y := h * 0.5 - margin

		tx := half_x / max(math.abs(dir.x), 0.0001)
		ty := half_y / max(math.abs(dir.y), 0.0001)
		edge_pos := center + dir * min(tx, ty)

		kind := state.enemies[idx].kind
		is_boss := kind == .Boss
		is_elite := kind == .Elite_Vanguard

		color := palette_color(palette, 3, 210)
		if is_boss {
			color = BOSS_CHROMATIC_COLOR
		} else if is_elite {
			color = ELITE_CHROMATIC_COLOR
		} else if kind == .Ranged_Shooter {
			color = RANGED_CHROMATIC_COLOR
		} else {
			color = palette_color(palette, 2, 225)
		}

		tip_len: f32 = 12.0 if is_boss else (10.0 if is_elite else 8.0)
		half_w: f32 = 7.5 if is_boss else (6.0 if is_elite else 5.0)

		tip := edge_pos + dir * tip_len
		base := edge_pos - dir * (tip_len * 0.5)
		left := base - perp * half_w
		right := base + perp * half_w

		rl.DrawTriangle({tip.x, tip.y}, {left.x, left.y}, {right.x, right.y}, color)
		if is_boss || is_elite {
			rl.DrawTriangleLines({tip.x, tip.y}, {left.x, left.y}, {right.x, right.y}, palette_color(palette, 3))
		}
	}

	for i in 0 ..< state.enemy_count {
		pos := state.enemies[i].pos
		rad := state.enemies[i].radius
		sp := rl.GetWorldToScreen2D({pos.x, pos.y}, camera)
		if sp.x >= -rad && sp.x <= w + rad && sp.y >= -rad && sp.y <= h + rad {
			continue
		}

		if state.enemies[i].kind == .Boss {
			draw_indicator(state, i, sp, w, h, palette)
			continue
		}

		diff := pos - state.player.pos
		d2 := diff.x * diff.x + diff.y * diff.y

		if nearest_count < MAX_NEAREST {
			nearest[nearest_count] = {idx = i, dist_sq = d2}
			nearest_count += 1
		} else {
			worst := 0
			for j in 1 ..< MAX_NEAREST {
				if nearest[j].dist_sq > nearest[worst].dist_sq {
					worst = j
				}
			}
			if d2 < nearest[worst].dist_sq {
				nearest[worst] = {idx = i, dist_sq = d2}
			}
		}
	}

	for i in 0 ..< nearest_count {
		idx := nearest[i].idx
		pos := state.enemies[idx].pos
		sp := rl.GetWorldToScreen2D({pos.x, pos.y}, camera)
		draw_indicator(state, idx, sp, w, h, palette)
	}
}

category_label :: proc(cat: structs.Ability_Category) -> cstring {
	switch cat {
	case .None:
		return ""
	case .Physical:
		return "PHYSICAL"
	case .Magical:
		return "MAGICAL"
	case .Utility:
		return "UTILITY"
	}
	return ""
}

// 4-color UI chrome color per category (Magical subtly breaks into arcane violet on menus)
category_ui_accent :: proc(cat: structs.Ability_Category, palette: Layer_Palette) -> rl.Color {
	switch cat {
	case .None:
		return palette_color(palette, 2)
	case .Physical:
		return palette_color(palette, 3) // Stark bone/steel
	case .Magical:
		return {172, 96, 255, 255}       // Chromatic arcane violet
	case .Utility:
		return palette_color(palette, 2) // Weathered stone
	}
	return palette_color(palette, 2)
}

draw_ability_icon :: proc(id: structs.Ability_Id, cx, cy: i32, accent, bone: rl.Color) {
	switch id {
	case .None:
	case .Sweep:
		// Diagonal Broadsword icon
		rl.DrawLineEx({f32(cx - 10), f32(cy + 10)}, {f32(cx + 11), f32(cy - 11)}, 4.0, bone)
		rl.DrawLineEx({f32(cx - 11), f32(cy + 3)}, {f32(cx - 3), f32(cy + 11)}, 3.0, accent)
		rl.DrawCircle(cx - 12, cy + 12, 2.5, accent)
	case .Stab:
		// Sharp forward spear / lance thrust
		rl.DrawLineEx({f32(cx - 13), f32(cy + 4)}, {f32(cx + 10), f32(cy - 4)}, 3.0, bone)
		rl.DrawTriangle(
			{f32(cx + 14), f32(cy - 5)},
			{f32(cx + 4), f32(cy - 8)},
			{f32(cx + 6), f32(cy + 1)},
			accent,
		)
	case .Reflect:
		// Reflective parry arc & bounce arrow
		rl.DrawCircleLines(cx, cy, 11.0, accent)
		rl.DrawLineEx({f32(cx - 7), f32(cy + 5)}, {f32(cx), f32(cy - 2)}, 2.5, bone)
		rl.DrawLineEx({f32(cx), f32(cy - 2)}, {f32(cx + 8), f32(cy - 8)}, 2.5, accent)
		rl.DrawCircle(cx + 8, cy - 8, 2.5, accent)
	case .Knife_Throw:
		// Returning curved dagger + arc trail
		rl.DrawLineEx({f32(cx - 10), f32(cy + 6)}, {f32(cx + 9), f32(cy - 7)}, 3.0, bone)
		rl.DrawCircleLines(cx, cy + 2, 11.0, {accent.r, accent.g, accent.b, 140})
		rl.DrawCircle(cx + 9, cy - 7, 2.5, accent)
	case .Lunge:
		// Short burst arrow with impact spark
		rl.DrawLineEx({f32(cx - 12), f32(cy)}, {f32(cx + 6), f32(cy)}, 3.5, bone)
		rl.DrawTriangle(
			{f32(cx + 13), f32(cy)},
			{f32(cx + 3), f32(cy - 7)},
			{f32(cx + 3), f32(cy + 7)},
			accent,
		)
	case .Mana_Bolt:
		// Magic bolt / orb with trail
		rl.DrawLineEx({f32(cx - 11), f32(cy + 8)}, {f32(cx + 4), f32(cy - 4)}, 3.0, accent)
		rl.DrawCircle(cx + 6, cy - 6, 6.0, accent)
		rl.DrawCircle(cx + 6, cy - 6, 3.0, bone)
	case .Mana_Shield:
		// Translucent barrier dome
		rl.DrawCircle(cx, cy, 11.0, {accent.r, accent.g, accent.b, 85})
		rl.DrawCircleLines(cx, cy, 11.0, accent)
		rl.DrawCircleLines(cx, cy, 7.0, bone)
	case .Mana_Nova:
		// Expanding concentric blast rings
		rl.DrawCircleLines(cx, cy, 12.0, accent)
		rl.DrawCircleLines(cx, cy, 7.0, bone)
		rl.DrawCircle(cx, cy, 3.0, accent)
	case .Mana_Orb:
		// Three floating orbs in a triad
		rl.DrawCircle(cx, cy - 8, 4.0, accent)
		rl.DrawCircle(cx - 8, cy + 6, 4.0, accent)
		rl.DrawCircle(cx + 8, cy + 6, 4.0, accent)
		rl.DrawCircle(cx, cy - 8, 1.8, bone)
		rl.DrawCircle(cx - 8, cy + 6, 1.8, bone)
		rl.DrawCircle(cx + 8, cy + 6, 1.8, bone)
	case .Dash:
		// Dash triangle + speed trails
		rl.DrawTriangle(
			{f32(cx + 11), f32(cy)},
			{f32(cx - 3), f32(cy - 9)},
			{f32(cx - 3), f32(cy + 9)},
			accent,
		)
		rl.DrawLineEx({f32(cx - 12), f32(cy - 5)}, {f32(cx - 5), f32(cy - 5)}, 2.5, bone)
		rl.DrawLineEx({f32(cx - 14), f32(cy)}, {f32(cx - 5), f32(cy)}, 2.5, bone)
		rl.DrawLineEx({f32(cx - 12), f32(cy + 5)}, {f32(cx - 5), f32(cy + 5)}, 2.5, bone)
	case .Haste:
		// Double forward speed chevrons
		rl.DrawLineEx({f32(cx - 9), f32(cy - 9)}, {f32(cx - 1), f32(cy)}, 3.0, bone)
		rl.DrawLineEx({f32(cx - 1), f32(cy)}, {f32(cx - 9), f32(cy + 9)}, 3.0, bone)
		rl.DrawLineEx({f32(cx + 1), f32(cy - 9)}, {f32(cx + 9), f32(cy)}, 3.0, accent)
		rl.DrawLineEx({f32(cx + 9), f32(cy)}, {f32(cx + 1), f32(cy + 9)}, 3.0, accent)
	case .Mend:
		// Healing cross
		rl.DrawRectangle(cx - 3, cy - 10, 6, 20, accent)
		rl.DrawRectangle(cx - 10, cy - 3, 20, 6, accent)
		rl.DrawRectangle(cx - 1, cy - 7, 2, 14, bone)
		rl.DrawRectangle(cx - 7, cy - 1, 14, 2, bone)
	}
}

render_skill_bar :: proc(player: ^structs.Player, palette: Layer_Palette) {
	count := player.ability_count
	if count <= 0 do return

	c0 := palette_color(palette, 0, 232)
	c1 := palette_color(palette, 1, 255)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	slot_size: i32 = 64
	slot_gap: i32 = 14
	total_w := i32(count) * slot_size + i32(count - 1) * slot_gap
	start_x := (structs.WINDOW_WIDTH - total_w) / 2
	bar_y: i32 = structs.WINDOW_HEIGHT - slot_size - 22

	// 4-color chrome backing panel behind all skill slots
	panel_pad: i32 = 10
	rl.DrawRectangle(
		start_x - panel_pad,
		bar_y - panel_pad,
		total_w + panel_pad * 2,
		slot_size + panel_pad * 2,
		c0,
	)
	rl.DrawRectangleLines(
		start_x - panel_pad,
		bar_y - panel_pad,
		total_w + panel_pad * 2,
		slot_size + panel_pad * 2,
		c2,
	)

	for i in 0 ..< count {
		ability := player.abilities[i]
		sx := start_x + i32(i) * (slot_size + slot_gap)
		sy := bar_y

		// Unspecialized physical/utility slots stay strictly 4-color; specialized or magical slots break into chromatic color
		vfx_col, is_chromatic, _ := ability_vfx_style(player, i)
		accent := vfx_col if is_chromatic else c2
		border_col := vfx_col if (ability.spec_type != .None || is_chromatic) else c2

		// Slot background
		rl.DrawRectangle(sx, sy, slot_size, slot_size, c1)

		// Draw distinct ability vector icon in slot center
		draw_ability_icon(ability.id, sx + slot_size / 2, sy + slot_size / 2 - 4, accent, c3)

		// XP progress bar at bottom of the slot
		xp_req := abilities.xp_for_next_level(ability.level)
		xp_ratio := clamp(ability.xp / max(xp_req, 1.0), 0.0, 1.0)
		xp_h: i32 = 5
		rl.DrawRectangle(sx + 2, sy + slot_size - xp_h - 2, slot_size - 4, xp_h, c0)
		rl.DrawRectangle(
			sx + 2,
			sy + slot_size - xp_h - 2,
			i32(f32(slot_size - 4) * xp_ratio),
			xp_h,
			accent,
		)

		// Muted charcoal cooldown veil drawn ON TOP of the ability icon
		if ability.cooldown_time > 0 && ability.cooldown > 0 {
			cd_ratio := clamp(ability.cooldown / ability.cooldown_time, 0.0, 1.0)
			cd_h := i32(f32(slot_size) * cd_ratio)
			overlay_y := sy + (slot_size - cd_h)
			rl.DrawRectangle(sx, overlay_y, slot_size, cd_h, palette_color(palette, 0, 175))
			rl.DrawLine(sx, overlay_y, sx + slot_size, overlay_y, c3)
		}

		// Slot border
		rl.DrawRectangleLines(sx, sy, slot_size, slot_size, border_col)

		// Level badge at bottom-right
		lvl_str := fmt.ctprintf("Lv.%d", ability.level)
		lvl_w := rl.MeasureText(lvl_str, 12)
		rl.DrawRectangle(sx + slot_size - lvl_w - 6, sy + slot_size - 21, lvl_w + 4, 13, c0)
		rl.DrawText(lvl_str, sx + slot_size - lvl_w - 4, sy + slot_size - 20, 12, c3)

		// Slot key number at top-left, current upgrade focus tag at top-right
		key_str := fmt.ctprintf("%d", i + 1)
		rl.DrawText(key_str, sx + 4, sy + 3, 12, c3)

		focus_short := upgrade_focus_short(ability.upgrade_focus)
		fw := rl.MeasureText(focus_short, 10)
		rl.DrawText(focus_short, sx + slot_size - fw - 4, sy + 4, 10, accent)
	}
}

upgrade_focus_short :: proc(f: structs.Upgrade_Focus) -> cstring {
	switch f {
	case .Damage:
		return "DMG"
	case .Range:
		return "RNG"
	case .Duration:
		return "DUR"
	case .Projectiles:
		return "PRJ"
	}
	return ""
}

upgrade_focus_name :: proc(f: structs.Upgrade_Focus) -> cstring {
	switch f {
	case .Damage:
		return "Damage / Power"
	case .Range:
		return "Range / Speed"
	case .Duration:
		return "Duration"
	case .Projectiles:
		return "Projectiles"
	}
	return ""
}

upgrade_focus_desc :: proc(id: structs.Ability_Id, f: structs.Upgrade_Focus) -> cstring {
	switch f {
	case .Damage:
		if id == .Mana_Shield do return "+15% shield absorb HP"
		if id == .Reflect do return "+15% reflected damage"
		if id == .Mend do return "+15% heal per second"
		return "+15% ability damage"
	case .Range:
		if id == .Dash do return "+10% dash speed & reach"
		if id == .Lunge do return "+12% lunge distance & reach"
		if id == .Haste do return "+8% movement speed"
		if id == .Mana_Bolt do return "+15% range & +8% speed"
		if id == .Knife_Throw do return "+15% throw distance"
		if id == .Mana_Nova do return "+14% blast radius & force"
		if id == .Mana_Orb do return "+15% orb damage radius"
		return "+12% attack reach"
	case .Duration:
		if id == .Reflect do return "+0.04s parry window"
		if id == .Mana_Shield do return "+0.45s shield duration"
		if id == .Dash do return "+0.03s invulnerability"
		if id == .Haste do return "+0.50s haste duration"
		if id == .Mend do return "+0.75s heal duration"
		return "Longer effect duration"
	case .Projectiles:
		if id == .Mana_Orb do return "+1 extra mana orb"
		if id == .Knife_Throw do return "+1 extra returning knife"
		return "+1 extra projectile"
	}
	return ""
}

render_upgrade_select :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 215)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	// Dark charcoal veil over paused combat
	rl.DrawRectangle(0, 0, structs.WINDOW_WIDTH, structs.WINDOW_HEIGHT, c0)

	slot := state.upgrade_select_slot
	if slot < 0 || slot >= state.player.ability_count do return

	ability := state.player.abilities[slot]
	def := abilities.ABILITY_DEFS[ability.id]
	vfx_col, is_chromatic, _ := ability_vfx_style(&state.player, slot)
	accent := vfx_col if is_chromatic else c3

	draw_centered_text(
		fmt.ctprintf("%s REACHED LEVEL %d!", def.name, ability.level),
		160,
		36,
		accent,
	)
	draw_centered_text(
		"Choose what future level-ups will improve:",
		212,
		20,
		c2,
	)

	options, count := states.get_ability_focus_options(ability.id)
	for i in 0 ..< count {
		f := options[i]
		rect := states.upgrade_option_rect(i, count)
		is_cursor := state.upgrade_select_cursor == i
		is_current := ability.upgrade_focus == f

		bg := c1 if is_cursor else palette_color(palette, 0, 240)
		border := c3 if is_cursor else (accent if is_current else c2)
		rl.DrawRectangleRec(rect, bg)
		rl.DrawRectangleLinesEx(rect, 3.0 if is_cursor else 1.5, border)

		rx := i32(rect.x)
		ry := i32(rect.y)
		rl.DrawText(fmt.ctprintf("[%d] %s", i + 1, upgrade_focus_name(f)), rx + 14, ry + 16, 18, c3)
		rl.DrawText(upgrade_focus_desc(ability.id, f), rx + 14, ry + 54, 14, c2)
		rl.DrawText(fmt.ctprintf("Current Ranks: %d", ability.focus_ranks[f]), rx + 14, ry + 94, 13, accent)
	}

	draw_centered_text(
		"A/D or Arrows = Select | 1-4 / ENTER / Click = Confirm",
		structs.WINDOW_HEIGHT - 56,
		18,
		c2,
	)
}

draw_centered_text :: proc(text: cstring, y: i32, font_size: i32, color: rl.Color) {
	w := rl.MeasureText(text, font_size)
	rl.DrawText(text, (structs.WINDOW_WIDTH - w) / 2, y, font_size, color)
}

render_menu :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 140)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	rl.DrawRectangle(0, 0, structs.WINDOW_WIDTH, structs.WINDOW_HEIGHT, c0)

	draw_centered_text("PROJECT DESCENT", 180, 56, c3)
	draw_centered_text("Action Roguelike Prototype", 250, 22, c2)

	options := [2]cstring{"START RUN", "QUIT"}
	for i in 0 ..< len(options) {
		selected := state.menu_selection == i
		label := fmt.ctprintf("> %s <", options[i]) if selected else options[i]
		color := c3 if selected else c2
		draw_centered_text(label, 360 + i32(i) * 48, 28, color)
	}

	draw_centered_text(
		"W/S or Arrow Keys = Select | ENTER / SPACE = Confirm",
		structs.WINDOW_HEIGHT - 48,
		18,
		c2,
	)
}

render_loadout_select :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 240)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	draw_centered_text("CHOOSE YOUR STARTING 3 ABILITIES", 22, 32, c3)
	draw_centered_text(
		fmt.ctprintf("Selected: %d / %d  (All abilities start unspecialized)", state.selected_loadout_count, structs.STARTING_ABILITY_COUNT),
		58,
		16,
		c2,
	)

	// Top 3 Loadout Preview Slots
	slot_w: i32 = 240
	slot_h: i32 = 64
	slot_gap: i32 = 24
	slots_total_w := i32(structs.STARTING_ABILITY_COUNT) * slot_w + i32(structs.STARTING_ABILITY_COUNT - 1) * slot_gap
	slots_start_x := (structs.WINDOW_WIDTH - slots_total_w) / 2
	slots_y: i32 = 90

	for i in 0 ..< structs.STARTING_ABILITY_COUNT {
		sx := slots_start_x + i32(i) * (slot_w + slot_gap)
		id := state.selected_loadout[i] if i < state.selected_loadout_count else .None

		rl.DrawRectangle(sx, slots_y, slot_w, slot_h, c0)
		if id != .None {
			def := abilities.ABILITY_DEFS[id]
			accent := category_ui_accent(def.category, palette)
			rl.DrawRectangleLines(sx, slots_y, slot_w, slot_h, accent)
			draw_ability_icon(id, sx + 30, slots_y + slot_h / 2, accent, c3)
			rl.DrawText(fmt.ctprintf("[%d] %s", i + 1, def.name), sx + 58, slots_y + 12, 18, c3)
			rl.DrawText(category_label(def.category), sx + 58, slots_y + 36, 12, accent)
		} else {
			rl.DrawRectangleLines(sx, slots_y, slot_w, slot_h, c1)
			rl.DrawText(fmt.ctprintf("[%d] Empty Slot", i + 1), sx + 20, slots_y + 23, 17, c2)
		}
	}

	// 3 Separate Category Columns: Physical | Magical | Utility
	for col in 0 ..< states.LOADOUT_COLS {
		cat := states.LOADOUT_COL_CATEGORIES[col]
		cat_col := category_ui_accent(cat, palette)
		header := states.loadout_col_header_rect(col)
		hx := i32(header.x)
		hy := i32(header.y)
		hw := i32(header.width)
		hh := i32(header.height)

		// Column Header Bar
		rl.DrawRectangle(hx, hy, hw, hh, c0)
		rl.DrawLineEx({header.x, header.y + header.height}, {header.x + header.width, header.y + header.height}, 2.0, cat_col)
		label := category_label(cat)
		lw := rl.MeasureText(label, 18)
		rl.DrawText(label, hx + (hw - lw) / 2, hy + 6, 18, cat_col)

		// Skills listed vertically below this column's header
		items, count := states.loadout_col_items(col)
		for row in 0 ..< count {
			idx := items[row]
			id := abilities.SELECTABLE_ABILITIES[idx]
			def := abilities.ABILITY_DEFS[id]
			rect := states.loadout_card_rect_for_col_row(col, row)
			is_cursor := state.loadout_cursor == idx

			selected_slot := -1
			for s in 0 ..< state.selected_loadout_count {
				if state.selected_loadout[s] == id {
					selected_slot = s
					break
				}
			}

			bg := c1 if selected_slot >= 0 else c0
			rl.DrawRectangleRec(rect, bg)

			border := c3 if is_cursor else (cat_col if selected_slot >= 0 else c1)
			border_thick: f32 = 2.5 if is_cursor else (2.0 if selected_slot >= 0 else 1.0)
			rl.DrawRectangleLinesEx(rect, border_thick, border)

			rx := i32(rect.x)
			ry := i32(rect.y)
			draw_ability_icon(id, rx + 26, ry + i32(rect.height) / 2, cat_col, c3)

			rl.DrawText(def.name, rx + 52, ry + 8, 17, c3)
			rl.DrawText(fmt.ctprintf("CD %.2fs", def.cooldown_time), rx + 52, ry + 27, 11, cat_col)
			rl.DrawText(def.short_desc, rx + 52, ry + 42, 11, c2)

			if selected_slot >= 0 {
				badge := fmt.ctprintf("SLOT %d", selected_slot + 1)
				bw := rl.MeasureText(badge, 11)
				bx := rx + i32(rect.width) - bw - 12
				by := ry + 8
				rl.DrawRectangle(bx - 4, by - 2, bw + 8, 15, cat_col)
				rl.DrawText(badge, bx, by, 11, c0)
			}
		}
	}

	// Start Run Button
	ready := state.selected_loadout_count == structs.STARTING_ABILITY_COUNT
	btn := states.loadout_start_btn_rect()
	btn_bg := c2 if ready else c0
	btn_border := c3 if ready else c1
	btn_text_col := c0 if ready else c2

	rl.DrawRectangleRec(btn, btn_bg)
	rl.DrawRectangleLinesEx(btn, 2.0, btn_border)
	btn_label: cstring = "START RUN" if ready else "PICK 3 ABILITIES"
	btn_tw := rl.MeasureText(btn_label, 22)
	rl.DrawText(
		btn_label,
		i32(btn.x) + (i32(btn.width) - btn_tw) / 2,
		i32(btn.y) + 12,
		22,
		btn_text_col,
	)

	draw_centered_text(
		"WASD / Arrows = Move | SPACE / Click = Toggle | BACKSPACE = Remove | ENTER = Start | ESC = Back",
		structs.WINDOW_HEIGHT - 36,
		16,
		c2,
	)
}

render_pause :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 200)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	// Dark charcoal veil over paused world
	rl.DrawRectangle(0, 0, structs.WINDOW_WIDTH, structs.WINDOW_HEIGHT, c0)

	draw_centered_text("PAUSED", 200, 48, c3)

	options := [3]cstring{"RESUME", "RESTART RUN", "MAIN MENU"}
	for i in 0 ..< len(options) {
		selected := state.pause_selection == i
		label := fmt.ctprintf("> %s <", options[i]) if selected else options[i]
		color := c3 if selected else c2
		draw_centered_text(label, 310 + i32(i) * 44, 26, color)
	}

	draw_centered_text(
		"W/S or Arrow Keys = Select | ENTER / SPACE = Confirm | ESC / P = Resume",
		structs.WINDOW_HEIGHT - 48,
		18,
		c2,
	)
}
