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

Overlay_Proc :: #type proc(state: ^structs.Game_State)

render_game :: proc(r: ^Renderer, state: ^structs.Game_State, camera: rl.Camera2D, overlay: Overlay_Proc = nil) {
	theme := active_layer_theme(state)
	set_layer_palette(r, theme.palette)

	switch state.current_state{
	case .Menu:
		render_menu_scene(r, state, theme, overlay)
	case .Runs:
		render_runs_scene(r, state, theme, overlay)
	case .Settings:
		if state.settings_return_state == .Paused {
			render_gameplay_passes(r, state, camera, theme)
			rl.BeginDrawing()
			composite_to_screen(r, theme)
			render_world_spire_prompts(state, camera, theme.palette)
			render_world_health_bars(state, camera, theme.palette)
			render_offscreen_enemy_indicators(state, camera, theme.palette)
			render_hud(r, state, theme)
			render_settings(state, theme.palette)
			if overlay != nil {
				overlay(state)
			}
			rl.EndDrawing()
		} else {
			render_settings_scene(r, state, theme, overlay)
		}
	case .Loadout_Select:
		render_loadout_scene(r, state, theme, overlay)
	case .Playing:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_spire_prompts(state, camera, theme.palette)
		render_world_health_bars(state, camera, theme.palette)
		render_offscreen_enemy_indicators(state, camera, theme.palette)
		if state.debug_hitboxes {
			render_debug_hitboxes(r, state, camera)
		}
		render_hud(r, state, theme)
		if overlay != nil {
			overlay(state)
		}
		rl.EndDrawing()
	case .Paused:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_spire_prompts(state, camera, theme.palette)
		render_world_health_bars(state, camera, theme.palette)
		render_offscreen_enemy_indicators(state, camera, theme.palette)
		render_hud(r, state, theme)
		render_pause(state, theme.palette)
		if overlay != nil {
			overlay(state)
		}
		rl.EndDrawing()
	case .Upgrade_Select:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_spire_prompts(state, camera, theme.palette)
		render_world_health_bars(state, camera, theme.palette)
		render_offscreen_enemy_indicators(state, camera, theme.palette)
		render_hud(r, state, theme)
		render_upgrade_select(r, state, theme.palette)
		if overlay != nil {
			overlay(state)
		}
		rl.EndDrawing()
	case .Spire_Select:
		render_gameplay_passes(r, state, camera, theme)
		rl.BeginDrawing()
		composite_to_screen(r, theme)
		render_world_health_bars(state, camera, theme.palette)
		render_hud(r, state, theme)
		render_spire_select(r, state, theme.palette)
		if overlay != nil {
			overlay(state)
		}
		rl.EndDrawing()
	}
}

// Execute Pass 1 (4-color world_rt) and Pass 2 (chromatic vfx_rt)
render_gameplay_passes :: proc(r: ^Renderer, state: ^structs.Game_State, camera: rl.Camera2D, theme: Layer_Theme) {
	vcam := make_virtual_camera(camera)

	// Pass 1: Layered Figure-Ground 4-Tone World with Dynamic Ground Cast Shadows
	ground_pal := role_ground_palette(theme.palette)
	prop_pal   := role_prop_palette(theme.palette)
	spire_pal  := role_spire_palette(theme.palette)
	enemy_pal  := role_enemy_palette(theme.palette)
	player_pal := role_player_palette(theme.palette)

	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(palette_color(ground_pal, 0))
	rl.BeginMode2D(vcam)
	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		set_layer_palette(r, ground_pal)
		render_ruined_ground(r, camera.target, prop_pal)
		set_layer_palette(r, prop_pal)
		render_hazards_base(state)
	rl.EndShaderMode()

	// Dynamic directional cast shadows fall strictly onto the stone floor beneath entities & tall props
	render_dynamic_shadows(r, state, camera.target)

	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		set_layer_palette(r, prop_pal)
		render_world_props(r, camera.target)

		set_layer_palette(r, spire_pal)
		render_spires_base(r, state)

		set_layer_palette(r, enemy_pal)
		render_enemies_base(r, state, theme.palette, enemy_pal)

		set_layer_palette(r, player_pal)
		render_projectiles_base(r, state)
		render_player_base(r, state)

		set_hit_flash(r, false)
		set_layer_palette(r, theme.palette)
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	// Pass 2: Chromatic Specializations, Spires, Hazards, Elite Auras & Environmental Hue-Bleed
	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.BeginMode2D(vcam)
	rl.BeginBlendMode(.ADDITIVE)
		render_hazards_vfx(r, state)
		render_spires_vfx(r, state)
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
	dst := viewport_rect(f32(states.screen_width()), f32(states.screen_height()))

	rl.ClearBackground(palette_color(theme.palette, 0))
	rl.BeginShaderMode(r.composite_shader)
		rl.SetShaderValueTexture(r.composite_shader, r.vfx_tex_loc, r.vfx_rt.texture)
		rl.DrawTexturePro(r.world_rt.texture, src, dst, {0, 0}, 0, rl.WHITE)
	rl.EndShaderMode()
}

render_menu_backdrop :: proc(r: ^Renderer, theme: Layer_Theme) {
	t := f32(rl.GetTime())
	backdrop_cam := rl.Camera2D {
		target = {t * 14.0, math.sin(t * 0.25) * 28.0},
		offset = {f32(states.screen_width()) * 0.5, f32(states.screen_height()) * 0.5},
		zoom   = 1.0,
	}
	vcam := make_virtual_camera(backdrop_cam)

	// Pass 1: Slowly drifting 4-color ruined stone courtyard
	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(palette_color(theme.palette, 0))
	rl.BeginMode2D(vcam)
	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		ground_pal := role_ground_palette(theme.palette)
		prop_pal := role_prop_palette(theme.palette)
		set_layer_palette(r, ground_pal)
		render_ruined_ground(r, backdrop_cam.target, prop_pal)
		set_layer_palette(r, prop_pal)
		render_world_props(r, backdrop_cam.target)
		set_layer_palette(r, theme.palette)
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	// Pass 2: Drifting ember/arcane light pools illuminating the menu courtyard
	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.BeginMode2D(vcam)
	rl.BeginBlendMode(.ADDITIVE)
		pulse := 0.56 + 0.14 * math.sin(t * 1.4)
		draw_radial_bleed(r, backdrop_cam.target + {-190, -40}, 280.0, {185, 76, 255, 255}, pulse)
		draw_radial_bleed(r, backdrop_cam.target + {210, 65}, 260.0, {255, 118, 28, 255}, pulse * 0.90)
	rl.EndBlendMode()
	rl.EndMode2D()
	rl.EndTextureMode()
}

render_menu_scene :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme, overlay: Overlay_Proc = nil) {
	render_menu_backdrop(r, theme)

	rl.BeginDrawing()
	composite_to_screen(r, theme)
	render_menu(state, theme.palette)
	if overlay != nil {
		overlay(state)
	}
	rl.EndDrawing()
}

render_settings_scene :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme, overlay: Overlay_Proc = nil) {
	render_menu_backdrop(r, theme)

	rl.BeginDrawing()
	composite_to_screen(r, theme)
	render_settings(state, theme.palette)
	if overlay != nil {
		overlay(state)
	}
	rl.EndDrawing()
}

render_runs_scene :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme, overlay: Overlay_Proc = nil) {
	render_menu_backdrop(r, theme)

	rl.BeginDrawing()
	composite_to_screen(r, theme)
	render_runs(state, theme.palette)
	if overlay != nil {
		overlay(state)
	}
	rl.EndDrawing()
}

render_loadout_scene :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme, overlay: Overlay_Proc = nil) {
	backdrop_cam := rl.Camera2D {
		target = {0, 0},
		offset = {f32(states.screen_width()) * 0.5, f32(states.screen_height()) * 0.5},
		zoom   = 1.0,
	}
	vcam := make_virtual_camera(backdrop_cam)

	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(palette_color(theme.palette, 0))
	rl.BeginMode2D(vcam)
	rl.BeginShaderMode(r.palette_shader)
		set_hit_flash(r, false)
		ground_pal := role_ground_palette(theme.palette)
		prop_pal := role_prop_palette(theme.palette)
		set_layer_palette(r, ground_pal)
		render_ruined_ground(r, backdrop_cam.target, prop_pal)
		set_layer_palette(r, prop_pal)
		render_world_props(r, backdrop_cam.target)
		set_layer_palette(r, theme.palette)
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.EndTextureMode()

	rl.BeginDrawing()
	composite_to_screen(r, theme)
	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), palette_color(theme.palette, 0, 155))
	render_loadout_select(r, state, theme.palette)
	if overlay != nil {
		overlay(state)
	}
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

// Deterministic environmental prop classification for cell `(tx, ty)` on the PROP_CELL grid.
PROP_CELL :: 128

Prop_Placement :: struct {
	kind:     enum u8 { None, Mid, Large },
	frame:    int,
	pos:      [2]f32,
	target_h: f32,
	flip_x:   bool,
}

eval_world_prop :: proc(tx, ty: i32) -> Prop_Placement {
	h := tile_hash(tx + 713, ty - 419)
	roll := (h >> 16) & 0xFF
	wx := f32(tx * PROP_CELL)
	wy := f32(ty * PROP_CELL)
	px := wx + 20.0 + f32((h >> 8) & 0x3F) * 1.35
	py := wy + 20.0 + f32((h >> 2) & 0x3F) * 1.35
	flip_x := ((h >> 24) & 1) == 1

	// Keep the immediate starting courtyard around (0, 0) open
	if px * px + py * py < 140.0 * 140.0 {
		return {}
	}

	// ~1.8% large landmarks (2B: dead trees, crags, ruined wall arch)
	if roll < 5 {
		frame := int((h >> 25) % 5)
		base_h: f32 = 116.0 if frame < 2 else (106.0 if frame < 4 else 98.0)
		return Prop_Placement{
			kind     = .Large,
			frame    = frame,
			pos      = {px, py},
			target_h = base_h + f32((h >> 28) & 7) * 2.5,
			flip_x   = flip_x,
		}
	}

	// ~5.5% mid-size debris/ruins (2A row 1: frames 7..13)
	if roll < 19 {
		frame := 7 + int((h >> 25) % 7)
		base_h: f32 = 44.0 if frame <= 8 else 56.0
		return Prop_Placement{
			kind     = .Mid,
			frame    = frame,
			pos      = {px, py},
			target_h = base_h + f32((h >> 28) & 7) * 1.6,
			flip_x   = flip_x,
		}
	}

	return {}
}

// Decaying ruined stone floor: tiles seamless 4-tone sheets (1A/1B) in the recessed ground palette,
// then scatters flat walk-over clutter (2A row 0) in the muted prop palette.
render_ruined_ground :: proc(r: ^Renderer, center_pos: [2]f32, clutter_pal: Layer_Palette) {
	if r.sprites.ground_a.loaded {
		GROUND_TILE :: 256
		gx0 := i32(math.floor(center_pos.x / f32(GROUND_TILE)))
		gy0 := i32(math.floor(center_pos.y / f32(GROUND_TILE)))

		for ty := gy0 - 3; ty <= gy0 + 3; ty += 1 {
			for tx := gx0 - 4; tx <= gx0 + 4; tx += 1 {
				h := tile_hash(tx, ty)
				use_b := r.sprites.ground_b.loaded && ((h & 3) == 0)
				sheet := r.sprites.ground_b if use_b else r.sprites.ground_a
				w := f32(sheet.tex.width)
				h_px := f32(sheet.tex.height)
				src := rl.Rectangle{
					0,
					0,
					-w if ((h >> 4) & 1) == 1 else w,
					-h_px if ((h >> 5) & 1) == 1 else h_px,
				}
				dst := rl.Rectangle{f32(tx * GROUND_TILE), f32(ty * GROUND_TILE), f32(GROUND_TILE), f32(GROUND_TILE)}
				rl.DrawTexturePro(sheet.tex, src, dst, {0, 0}, 0.0, rl.WHITE)
			}
		}

		// Small flat walk-over clutter (2A row 0: grass tufts, rubble, skulls — no cast shadows)
		if r.sprites.props_small_mid.loaded {
			set_layer_palette(r, clutter_pal)
			CLUTTER_CELL :: 96
			cx0 := i32(math.floor(center_pos.x / f32(CLUTTER_CELL)))
			cy0 := i32(math.floor(center_pos.y / f32(CLUTTER_CELL)))
			for ty := cy0 - 6; ty <= cy0 + 6; ty += 1 {
				for tx := cx0 - 9; tx <= cx0 + 9; tx += 1 {
					h := tile_hash(tx - 193, ty + 887)
					if ((h >> 12) & 0xFF) < 42 {
						frame := int((h >> 20) % 7) // 0..2 grass, 3..4 rubble, 5..6 bones
						px := f32(tx * CLUTTER_CELL) + 12.0 + f32((h >> 4) & 0x3F) * 1.1
						py := f32(ty * CLUTTER_CELL) + 12.0 + f32((h >> 10) & 0x3F) * 1.1
						clutter_h := f32(24 + int((h >> 24) & 7))
						flip_x := ((h >> 28) & 1) == 1
						draw_sheet_grounded(r.sprites.props_small_mid, frame, {px, py}, clutter_h, flip_x, 0.85)
					}
				}
			}
		}
		return
	}

	// Procedural fallback if ground textures are missing
	TILE :: 64
	cx := i32(math.floor(center_pos.x / f32(TILE)))
	cy := i32(math.floor(center_pos.y / f32(TILE)))

	for ty := cy - 7; ty <= cy + 7; ty += 1 {
		for tx := cx - 12; tx <= cx + 12; tx += 1 {
			h := tile_hash(tx, ty)
			wx := f32(tx * TILE)
			wy := f32(ty * TILE)

			if (h & 0xFF) < 224 {
				inset := f32(3 + int((h >> 8) & 2))
				slab_w := f32(TILE) - inset * 2.0
				slab_h := f32(TILE) - inset * 2.0
				rl.DrawRectangleRec({wx + inset, wy + inset, slab_w, slab_h}, TONE_1)

				if ((h >> 10) & 31) < 6 {
					rl.DrawRectangleRec({wx + inset, wy + inset, slab_w, 2.0}, TONE_2)
					rl.DrawRectangleRec({wx + inset, wy + inset, 2.0, slab_h * 0.6}, TONE_2)
				}

				crack_kind := (h >> 12) & 7
				if crack_kind == 0 {
					rl.DrawLineEx({wx + inset + 6, wy + inset}, {wx + inset + slab_w * 0.55, wy + inset + slab_h * 0.65}, 2.5, TONE_0)
				} else if crack_kind == 1 {
					rl.DrawLineEx({wx + inset + slab_w, wy + inset + 12}, {wx + inset + slab_w * 0.35, wy + inset + slab_h * 0.72}, 2.5, TONE_0)
				} else if crack_kind == 2 {
					rl.DrawRectangleRec({wx + inset + slab_w - 14, wy + inset + slab_h - 12, 14, 12}, TONE_0)
				}
			}

			debris_roll := (h >> 16) & 0xFF
			if debris_roll < 10 {
				ox := wx + 14.0 + f32((h >> 24) & 15)
				oy := wy + 14.0 + f32((h >> 28) & 15)
				bw := f32(16 + int((h >> 4) & 7))
				bh := f32(10 + int((h >> 7) & 7))
				rl.DrawRectangleRec({ox, oy, bw, bh}, TONE_2)
				rl.DrawRectangleRec({ox + 2, oy + 2, bw - 4, bh - 4}, TONE_1)
				rl.DrawRectangleLinesEx({ox, oy, bw, bh}, 1.5, TONE_0)
			}
		}
	}
}

// Tall & mid-size static props (2A row 1 + 2B landmarks) drawn above ground cast shadows.
render_world_props :: proc(r: ^Renderer, center_pos: [2]f32) {
	if !r.sprites.props_small_mid.loaded && !r.sprites.props_large.loaded do return

	px0 := i32(math.floor(center_pos.x / f32(PROP_CELL)))
	py0 := i32(math.floor(center_pos.y / f32(PROP_CELL)))

	for ty := py0 - 5; ty <= py0 + 5; ty += 1 {
		for tx := px0 - 7; tx <= px0 + 7; tx += 1 {
			p := eval_world_prop(tx, ty)
			switch p.kind {
			case .None:
			case .Mid:
				draw_sheet_grounded(r.sprites.props_small_mid, p.frame, p.pos, p.target_h, p.flip_x, 0.88)
			case .Large:
				draw_sheet_grounded(r.sprites.props_large, p.frame, p.pos, p.target_h, p.flip_x, 0.90)
			}
		}
	}
}

Shadow_Light :: struct {
	pos:      [2]f32,
	radius:   f32,
	strength: f32,
}

MAX_SHADOW_LIGHTS :: 28

// Draw a clean tapered shadow trapezoid (CCW winding in screen space, zero overlap seam)
draw_shadow_quad :: proc(base, tip: [2]f32, dir: [2]f32, w_base, w_tip: f32, col: rl.Color) {
	perp := [2]f32{-dir.y, dir.x}
	bl := rl.Vector2{base.x + perp.x * w_base, base.y + perp.y * w_base}
	br := rl.Vector2{base.x - perp.x * w_base, base.y - perp.y * w_base}
	tl := rl.Vector2{tip.x + perp.x * w_tip, tip.y + perp.y * w_tip}
	tr := rl.Vector2{tip.x - perp.x * w_tip, tip.y - perp.y * w_tip}

	rl.DrawTriangle(bl, tl, br, col)
	rl.DrawTriangle(tl, tr, br, col)
}

// Draw grounded contact shadow + up to 2 directional shadows cast away from the strongest nearby lights
draw_cast_shadow :: proc(
	caster_pos: [2]f32,
	caster_rad: f32,
	height_scale: f32,
	lights: []Shadow_Light,
	skip_light_idx: int = -1,
) {
	base_y := caster_pos.y + caster_rad * 0.62
	// Soft grounded ambient occlusion ellipse beneath the caster
	rl.DrawEllipse(i32(caster_pos.x), i32(base_y), caster_rad * 1.18, caster_rad * 0.56, {0, 0, 0, 145})

	best_idx := [2]int{-1, -1}
	best_w := [2]f32{0.0, 0.0}

	for li in 0 ..< len(lights) {
		if li == skip_light_idx do continue
		l := lights[li]
		diff := caster_pos - l.pos
		d2 := diff.x * diff.x + diff.y * diff.y
		if d2 < 9.0 || d2 >= l.radius * l.radius do continue
		dist := math.sqrt(d2)
		falloff := 1.0 - (dist / l.radius)
		w := falloff * falloff * l.strength
		if w > best_w[0] {
			best_w[1] = best_w[0]
			best_idx[1] = best_idx[0]
			best_w[0] = w
			best_idx[0] = li
		} else if w > best_w[1] {
			best_w[1] = w
			best_idx[1] = li
		}
	}

	for slot in 0 ..< 2 {
		li := best_idx[slot]
		if li < 0 do continue
		w := best_w[slot]
		if w < 0.04 do continue

		l := lights[li]
		diff := caster_pos - l.pos
		dist := math.sqrt(diff.x * diff.x + diff.y * diff.y)
		if dist < 0.001 do continue
		dir := diff / dist

		prox := clamp(1.0 - dist / l.radius, f32(0.0), f32(1.0))
		shadow_len := caster_rad * height_scale * (1.40 + 2.60 * prox)
		base := [2]f32{caster_pos.x, base_y}
		tip := base + dir * shadow_len
		umbra_tip := base + dir * (shadow_len * 0.50)

		alpha_outer := u8(clamp(w * 115.0, f32(34.0), f32(120.0)))
		alpha_inner := u8(clamp(w * 155.0, f32(48.0), f32(155.0)))

		draw_shadow_quad(base, tip, dir, caster_rad * 0.96, caster_rad * 0.58, {0, 0, 0, alpha_outer})
		draw_shadow_quad(base, umbra_tip, dir, caster_rad * 0.78, caster_rad * 0.44, {0, 0, 0, alpha_inner})
	}
}

render_dynamic_shadows :: proc(r: ^Renderer, state: ^structs.Game_State, camera_target: [2]f32) {
	lights: [MAX_SHADOW_LIGHTS]Shadow_Light
	light_count := 0

	add_light :: proc(lights: ^[MAX_SHADOW_LIGHTS]Shadow_Light, count: ^int, pos: [2]f32, radius, strength: f32) {
		if count^ >= MAX_SHADOW_LIGHTS do return
		lights[count^] = Shadow_Light{pos = pos, radius = radius, strength = strength}
		count^ += 1
	}

	// Light 0: Player's personal lantern (brightens dynamically when casting melee/defensive/mend skills)
	player := &state.player
	p_strength: f32 = 0.72
	if player.melee_swing_timer > 0 || player.stab_visual_timer > 0 || player.lunge_visual_timer > 0 || player.reflect_timer > 0 || (player.shield_timer > 0 && player.shield_hp > 0) {
		p_strength = 1.20
	} else if player.mend_timer > 0 {
		p_strength = 0.94
	}
	add_light(&lights, &light_count, player.pos, 290.0, p_strength)

	if player.nova_visual_timer > 0 {
		add_light(&lights, &light_count, player.nova_visual_pos, max(player.nova_visual_radius * 2.4, 220.0), 1.55)
	}

	// Active projectiles on screen act as moving point lights
	MAX_VIS_SQ :: 720.0 * 720.0
	for i in 0 ..< state.projectile_count {
		if light_count >= MAX_SHADOW_LIGHTS do break
		p := state.projectiles[i]
		d := p.pos - camera_target
		if d.x * d.x + d.y * d.y > MAX_VIS_SQ do continue
		switch p.kind {
		case .Enemy_Fireball:
			add_light(&lights, &light_count, p.pos, 280.0, 1.75)
		case .Mana_Orb:
			add_light(&lights, &light_count, p.pos, max(p.aura_radius * 2.8, 190.0), 1.25)
		case .Bolt:
			add_light(&lights, &light_count, p.pos, 195.0, 1.05)
		case .Enemy_Bolt:
			add_light(&lights, &light_count, p.pos, 180.0, 0.95)
		case .Returning_Knife:
			add_light(&lights, &light_count, p.pos, 145.0, 0.70)
		}
	}

	// Elemental hazards & fireball blasts
	for i in 0 ..< state.hazard_count {
		if light_count >= MAX_SHADOW_LIGHTS do break
		h := state.hazards[i]
		d := h.pos - camera_target
		if d.x * d.x + d.y * d.y > MAX_VIS_SQ do continue
		if h.kind == .Fire_Blast {
			add_light(&lights, &light_count, h.pos, max(h.radius * 3.2, 220.0), 1.85)
		} else {
			add_light(&lights, &light_count, h.pos, max(h.radius * 2.6, 150.0), 1.00)
		}
	}

	// Unclaimed spires & boss/guardian auras
	for i in 0 ..< state.spire_count {
		if light_count >= MAX_SHADOW_LIGHTS do break
		if state.spires[i].claimed do continue
		d := state.spires[i].pos - camera_target
		if d.x * d.x + d.y * d.y > 780.0 * 780.0 do continue
		add_light(&lights, &light_count, state.spires[i].pos, 270.0, 1.35)
	}
	for i in 0 ..< state.enemy_count {
		if light_count >= MAX_SHADOW_LIGHTS do break
		if !(state.enemies[i].is_spire_guardian || state.enemies[i].kind == .Boss) do continue
		d := state.enemies[i].pos - camera_target
		if d.x * d.x + d.y * d.y > MAX_VIS_SQ do continue
		add_light(&lights, &light_count, state.enemies[i].pos, 230.0, 1.15)
	}

	active_lights := lights[:light_count]

	// 1. Mid-size & large ruin props cast dynamic shadows matching render_world_props
	if r.sprites.props_small_mid.loaded || r.sprites.props_large.loaded {
		px0 := i32(math.floor(camera_target.x / f32(PROP_CELL)))
		py0 := i32(math.floor(camera_target.y / f32(PROP_CELL)))
		for ty := py0 - 5; ty <= py0 + 5; ty += 1 {
			for tx := px0 - 7; tx <= px0 + 7; tx += 1 {
				p := eval_world_prop(tx, ty)
				switch p.kind {
				case .None:
				case .Mid:
					draw_cast_shadow({p.pos.x, p.pos.y - 6.0}, p.target_h * 0.30, 1.45, active_lights)
				case .Large:
					draw_cast_shadow({p.pos.x, p.pos.y - 8.0}, p.target_h * 0.22, 2.35, active_lights)
				}
			}
		}
	} else {
		TILE :: 64
		cx := i32(math.floor(camera_target.x / f32(TILE)))
		cy := i32(math.floor(camera_target.y / f32(TILE)))
		for ty := cy - 7; ty <= cy + 7; ty += 1 {
			for tx := cx - 12; tx <= cx + 12; tx += 1 {
				h := tile_hash(tx, ty)
				if ((h >> 16) & 0xFF) < 10 {
					wx := f32(tx * TILE)
					wy := f32(ty * TILE)
					ox := wx + 14.0 + f32((h >> 24) & 15)
					oy := wy + 14.0 + f32((h >> 28) & 15)
					bw := f32(16 + int((h >> 4) & 7))
					bh := f32(10 + int((h >> 7) & 7))
					draw_cast_shadow({ox + bw * 0.5, oy + bh * 0.5}, max(bw, bh) * 0.48, 1.35, active_lights)
				}
			}
		}
	}

	// 2. Tall Element Spire obelisks cast sweeping long shadows
	for i in 0 ..< state.spire_count {
		spire := state.spires[i]
		d := spire.pos - camera_target
		if d.x * d.x + d.y * d.y > 780.0 * 780.0 do continue
		draw_cast_shadow(spire.pos, spire.radius * 1.15, 2.75, active_lights)
	}

	// 3. Visible enemies cast directional shadows from their sprite's ground footprint
	for i in 0 ..< state.enemy_count {
		e_pos := state.enemies[i].pos
		d := e_pos - camera_target
		if d.x * d.x + d.y * d.y > MAX_VIS_SQ do continue
		shadow_rad := state.enemies[i].radius
		h_scale: f32 = 1.45
		foot_drop: f32 = 20.0
		if state.enemies[i].is_spire_guardian {
			shadow_rad = 22.0
			h_scale = 1.95
			foot_drop = 42.0
		} else {
			switch state.enemies[i].kind {
			case .Basic_Chaser:
				shadow_rad = 14.0
				foot_drop = 22.0
			case .Fast_Stalker:
				shadow_rad = 18.0
				h_scale = 1.20
				foot_drop = 15.0
			case .Ranged_Shooter:
				shadow_rad = 15.0
				h_scale = 1.55
				foot_drop = 31.0
			case .Heavy_Brute:
				shadow_rad = 24.0
				h_scale = 1.65
				foot_drop = 31.0
			case .Elite_Vanguard:
				shadow_rad = 21.0
				h_scale = 1.75
				foot_drop = 38.0
			case .Boss:
				shadow_rad = 32.0
				h_scale = 2.00
				foot_drop = 51.0
			}
		}
		draw_cast_shadow({e_pos.x, e_pos.y + foot_drop - shadow_rad * 0.62}, shadow_rad, h_scale, active_lights)
	}

	// 4. Player casts shadow from boots away from external lights, skipping own lantern
	draw_cast_shadow({player.pos.x, player.pos.y + 24.0 - 16.0 * 0.62}, 16.0, 1.60, active_lights, 0)
}

render_spires_base :: proc(r: ^Renderer, state: ^structs.Game_State) {
	for i in 0 ..< state.spire_count {
		spire := state.spires[i]
		p := spire.pos
		rad := spire.radius

		if r.sprites.spires_anchor.loaded {
			anchor := [2]f32{p.x, p.y + rad * 0.45}
			SPIRE_SPRITE_H :: 136.0
			if spire.claimed && spire.deplete_timer > 0 && r.sprites.spires_deplete.loaded {
				prog := 1.0 - clamp(spire.deplete_timer / f32(structs.SPIRE_DEPLETE_ANIM_DUR), f32(0.0), f32(1.0))
				frame := min(int(prog * 3.0), 2)
				draw_sheet_grounded(r.sprites.spires_deplete, frame, anchor, SPIRE_SPRITE_H, false, 0.84)
			} else {
				frame := 2 if spire.claimed else (1 if spire.guardian_defeated else 0)
				draw_sheet_grounded(r.sprites.spires_anchor, frame, anchor, SPIRE_SPRITE_H, false, 0.84)
			}
			continue
		}

		// Procedural fallback when spire textures are unavailable
		rl.DrawEllipse(i32(p.x), i32(p.y + rad * 0.65), rad * 1.6, rad * 0.72, TONE_0)
		rl.DrawPoly({p.x, p.y}, 8, rad * 1.25, 22.5, TONE_1)
		rl.DrawPolyLinesEx({p.x, p.y}, 8, rad * 1.25, 22.5, 3.0, TONE_2)

		shaft_w := rad * 0.72
		shaft_h := rad * 2.35
		rl.DrawRectangleRec({p.x - shaft_w * 0.5, p.y - shaft_h, shaft_w, shaft_h}, TONE_1)
		rl.DrawRectangleRec({p.x - shaft_w * 0.5, p.y - shaft_h, shaft_w * 0.35, shaft_h}, TONE_2)
		rl.DrawRectangleLinesEx({p.x - shaft_w * 0.5, p.y - shaft_h, shaft_w, shaft_h}, 2.0, TONE_0)

		cap_tone := TONE_2 if spire.claimed else TONE_3
		rl.DrawTriangle(
			{p.x, p.y - shaft_h - rad * 0.85},
			{p.x - shaft_w * 0.55, p.y - shaft_h},
			{p.x + shaft_w * 0.55, p.y - shaft_h},
			cap_tone,
		)
	}
}

render_enemies_base :: proc(r: ^Renderer, state: ^structs.Game_State, base_palette, enemy_pal: Layer_Palette) {
	t := state.run_timer
	cur_flash := false
	using_guardian_pal := false
	last_guardian_spec := structs.Spec_Type.None

	for i in 0 ..< state.enemy_count {
		pos := state.enemies[i].pos
		vel := state.enemies[i].vel
		rad := state.enemies[i].radius
		kind := state.enemies[i].kind
		flashing := state.enemies[i].hit_flash_timer > 0
		is_guardian := state.enemies[i].is_spire_guardian
		flip_x := state.enemies[i].facing_left
		atk_t := state.enemies[i].attack_anim_timer

		moving := (vel.x * vel.x + vel.y * vel.y) > 9.0
		bob: f32 = math.sin(t * 9.0 + f32(i) * 1.7) * 0.04 if moving else 0.0

		// Select sprite sheet, frame, torso-centered Option A height & anchor_y for this enemy tier / guardian
		sheet: Sprite_Sheet
		frame := 0
		target_h: f32 = 56.0
		anchor_y: f32 = 0.55
		foot_rx: f32 = 15.0
		foot_ry: f32 = 6.0

		if is_guardian && r.sprites.enemy_guardian.loaded {
			target_h = 96.0
			anchor_y = 0.52
			foot_rx, foot_ry = 22.0, 8.0
			if state.enemies[i].dash_timer > 0 && r.sprites.enemy_guardian_special.loaded {
				sheet = r.sprites.enemy_guardian_special
				frame = 3 + (int(t * 10.0) % 2)
			} else if (atk_t > 0 || state.enemies[i].special_timer < 0.30) && r.sprites.enemy_guardian_special.loaded {
				sheet = r.sprites.enemy_guardian_special
				if atk_t > 0 {
					frame = 1 if atk_t > 0.22 else 2
				} else {
					frame = 0
				}
			} else {
				sheet = r.sprites.enemy_guardian
				frame = (2 + (int(t * 7.0 + f32(i)) % 4)) if moving else (int(t * 3.0 + f32(i)) % 2)
			}
		} else {
			switch kind {
			case .Basic_Chaser:
				sheet = r.sprites.enemy_chaser
				target_h = 56.0
				anchor_y = 0.55
				foot_rx, foot_ry = 14.0, 5.5
				if atk_t > 0 {
					frame = 4 if atk_t > 0.17 else 5
				} else {
					frame = (int(t * 8.5 + f32(i) * 1.3) % 4) if moving else 0
				}

			case .Fast_Stalker:
				sheet = r.sprites.enemy_stalker
				target_h = 44.0
				anchor_y = 0.60
				foot_rx, foot_ry = 22.0, 7.0
				if atk_t > 0 {
					frame = 4 if atk_t > 0.17 else 5
				} else {
					frame = (int(t * 12.0 + f32(i) * 1.7) % 4) if moving else 0
				}

			case .Ranged_Shooter:
				anchor_y = 0.52
				foot_rx, foot_ry = 15.0, 6.0
				if (atk_t > 0 || state.enemies[i].attack_timer < 0.35) && r.sprites.enemy_shooter_cast.loaded {
					sheet = r.sprites.enemy_shooter_cast
					target_h = 80.0
					frame = 1 if atk_t > 0 else 0
				} else {
					sheet = r.sprites.enemy_shooter
					target_h = 70.0
					frame = (2 + (int(t * 7.5 + f32(i)) % 4)) if moving else (int(t * 3.0 + f32(i)) % 2)
				}

			case .Heavy_Brute:
				sheet = r.sprites.enemy_brute
				target_h = 86.0
				anchor_y = 0.60
				foot_rx, foot_ry = 25.0, 9.0
				if atk_t > 0 {
					frame = 4 if atk_t > 0.17 else 5
				} else {
					frame = (int(t * 6.5 + f32(i)) % 4) if moving else 0
				}

			case .Elite_Vanguard:
				anchor_y = 0.52
				foot_rx, foot_ry = 21.0, 8.0
				if atk_t > 0 && r.sprites.enemy_vanguard_cleave.loaded {
					sheet = r.sprites.enemy_vanguard_cleave
					target_h = 92.0
					frame = 0 if atk_t > 0.17 else 1
				} else {
					sheet = r.sprites.enemy_vanguard
					target_h = 86.0
					frame = (2 + (int(t * 8.0 + f32(i)) % 4)) if moving else (int(t * 3.0 + f32(i)) % 2)
				}

			case .Boss:
				anchor_y = 0.56
				foot_rx, foot_ry = 34.0, 11.5
				if (atk_t > 0 || state.enemies[i].attack_timer < 0.40) && r.sprites.enemy_boss_special.loaded {
					sheet = r.sprites.enemy_boss_special
					target_h = 124.0
					if atk_t > 0 {
						frame = 1 if atk_t > 0.18 else 2
					} else {
						frame = 0
					}
				} else {
					sheet = r.sprites.enemy_boss
					target_h = 124.0
					frame = (2 + (int(t * 6.0 + f32(i)) % 4)) if moving else (int(t * 2.5 + f32(i)) % 2)
				}
			}
		}

		// Grounded contact shadow sits right beneath boots/paws while torso aligns directly onto hitbox `pos`
		if cur_flash {
			set_hit_flash(r, false)
			cur_flash = false
		}
		foot_y := pos.y + target_h * (1.0 - anchor_y) - 2.0
		rl.DrawEllipse(i32(pos.x), i32(foot_y), foot_rx, foot_ry, TONE_0)

		// Swap between hostile rust-umber enemy palette and element-whispered sentinel stone for Guardians
		if is_guardian {
			g_spec := state.enemies[i].spec_type
			if !using_guardian_pal || last_guardian_spec != g_spec {
				set_layer_palette(r, role_guardian_palette(base_palette, spec_chromatic_color(g_spec)))
				using_guardian_pal = true
				last_guardian_spec = g_spec
			}
		} else if using_guardian_pal {
			set_layer_palette(r, enemy_pal)
			using_guardian_pal = false
		}

		if flashing != cur_flash {
			set_hit_flash(r, flashing)
			cur_flash = flashing
		}

		if draw_sheet_grounded(sheet, frame, pos, target_h, flip_x, anchor_y, 1.0 + bob, 1.0 - bob) {
			continue
		}

		// Procedural fallback when enemy textures are unavailable
		if cur_flash {
			set_hit_flash(r, false)
			cur_flash = false
		}
		sx := rad * (1.0 + bob * 2.0)
		sy := rad * (1.0 - bob * 2.0)
		if flashing {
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

		switch kind {
		case .Basic_Chaser:
			outer := rl.Rectangle{pos.x - sx - 2.5, pos.y - sy - 2.5, (sx + 2.5) * 2.0, (sy + 2.5) * 2.0}
			rect := rl.Rectangle{pos.x - sx, pos.y - sy, sx * 2.0, sy * 2.0}
			rl.DrawRectangleRec(outer, TONE_0)
			rl.DrawRectangleRec(rect, TONE_2)
			rl.DrawRectangleRec({pos.x - sx * 0.65, pos.y - sy * 0.15, sx * 1.3, sy * 0.55}, TONE_1)
			rl.DrawRectangleRec({pos.x - sx * 0.68, pos.y - sy * 0.72, sx * 1.36, sy * 0.42}, TONE_3)
			rl.DrawCircleV({pos.x - sx * 0.30, pos.y - sy * 0.48}, 1.8, TONE_0)
			rl.DrawCircleV({pos.x + sx * 0.30, pos.y - sy * 0.48}, 1.8, TONE_0)
		case .Fast_Stalker:
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 1.48, 0.0, TONE_0)
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 1.26, 0.0, TONE_2)
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 0.68, 0.0, TONE_3)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.24, TONE_0)
		case .Ranged_Shooter:
			rl.DrawPoly({pos.x, pos.y}, 6, rad * 1.34, 0.0, TONE_0)
			rl.DrawPoly({pos.x, pos.y}, 6, rad * 1.15, 0.0, TONE_2)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 6, rad * 1.15, 0.0, 2.5, TONE_3)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.48, TONE_0)
		case .Heavy_Brute:
			outer := rl.Rectangle{pos.x - sx - 3.0, pos.y - sy - 3.0, (sx + 3.0) * 2.0, (sy + 3.0) * 2.0}
			rect := rl.Rectangle{pos.x - sx, pos.y - sy, sx * 2.0, sy * 2.0}
			rl.DrawRectangleRec(outer, TONE_0)
			rl.DrawRectangleRec(rect, TONE_2)
			rl.DrawRectangleLinesEx(rect, 3.5, TONE_3)
			rl.DrawRectangleRec({pos.x - sx * 0.48, pos.y - sy * 0.42, sx * 0.96, sy * 0.88}, TONE_0)
			rl.DrawRectangleRec({pos.x - sx * 0.42, pos.y - sy * 0.72, sx * 0.84, 3.5}, TONE_3)
		case .Elite_Vanguard:
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.28, 22.5, TONE_0)
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.12, 22.5, TONE_2)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 8, rad * 1.12, 22.5, 3.5, TONE_3)
			rl.DrawPoly({pos.x, pos.y}, 4, rad * 0.56, 0.0, TONE_0)
		case .Boss:
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.28, 22.5, TONE_0)
			rl.DrawPoly({pos.x, pos.y}, 8, rad * 1.08, 22.5, TONE_2)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 8, rad * 1.08, 22.5, 3.5, TONE_3)
			rl.DrawPolyLinesEx({pos.x, pos.y}, 4, rad * 0.84, 45.0, 3.5, TONE_3)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.46, TONE_0)
		}
	}

	if cur_flash {
		set_hit_flash(r, false)
	}
}

render_projectiles_base :: proc(r: ^Renderer, state: ^structs.Game_State) {
	t := state.run_timer
	for i in 0 ..< state.projectile_count {
		pos := state.projectiles[i].pos
		vel := state.projectiles[i].vel
		rad := state.projectiles[i].radius
		switch state.projectiles[i].kind {
		case .Returning_Knife:
			rl.DrawEllipse(i32(pos.x), i32(pos.y + 8.0), 7.5, 3.0, TONE_0)
			if r.sprites.knife_spin.loaded {
				spin_frame := int(t * 20.0 + f32(i) * 1.3) % 4
				draw_sheet_centered(r.sprites.knife_spin, spin_frame, pos, 26.0)
			} else {
				angle := math.atan2(vel.y, vel.x)
				dir := [2]f32{math.cos(angle), math.sin(angle)}
				tail := pos - dir * 9.0
				tip := pos + dir * 9.0
				rl.DrawLineEx({tail.x, tail.y}, {tip.x, tip.y}, 4.5, TONE_0)
				rl.DrawLineEx({tail.x, tail.y}, {tip.x, tip.y}, 3.0, TONE_2)
				rl.DrawCircleV({tip.x, tip.y}, 3.0, TONE_3)
			}
		case .Bolt:
			// Lively ground shadow + streaking shadow wake beneath flying bolt
			bob := math.sin(t * 24.0 + f32(i) * 2.1) * 1.4
			sh_pulse := 1.0 + math.sin(t * 24.0 + f32(i) * 2.1) * 0.14
			shadow_y := pos.y + 9.0 + bob * 0.4
			speed_sq := vel.x * vel.x + vel.y * vel.y
			if speed_sq > 1.0 {
				dir := vel / math.sqrt(speed_sq)
				tail := pos - dir * (13.0 + bob)
				rl.DrawLineEx({tail.x, shadow_y}, {pos.x, shadow_y}, rad * 0.95, TONE_0)
				rl.DrawLineEx({tail.x, tail.y}, {pos.x, pos.y}, rad * 1.15, TONE_2)
			}
			rl.DrawEllipse(i32(pos.x), i32(shadow_y), (rad + 3.2) * sh_pulse, (rad * 0.62 + 1.2) * sh_pulse, TONE_0)
			rl.DrawCircleV({pos.x, pos.y}, rad + 1.5, TONE_0)
			rl.DrawCircleV({pos.x, pos.y}, rad, TONE_3)
		case .Mana_Orb:
			aura := state.projectiles[i].aura_radius
			bob := math.sin(t * 9.0 + f32(i) * 1.7) * 1.5
			rl.DrawEllipse(i32(pos.x), i32(pos.y + 10.0), rad * 1.15, rad * 0.50, TONE_0)
			rl.DrawCircleLinesV({pos.x, pos.y}, aura, TONE_2)
			rl.DrawCircleV({pos.x, pos.y + bob * 0.5}, rad + 1.5, TONE_0)
			rl.DrawCircleV({pos.x, pos.y + bob * 0.5}, rad, TONE_2)
			rl.DrawCircleV({pos.x, pos.y + bob * 0.5}, rad * 0.55, TONE_3)
		case .Enemy_Bolt:
			// Lively ground shadow + dark wake beneath hostile bolts (radiate chromatically in Pass 2)
			bob := math.sin(t * 22.0 + f32(i) * 2.7) * 1.6
			sh_pulse := 1.0 + math.sin(t * 22.0 + f32(i) * 2.7) * 0.16
			shadow_y := pos.y + 9.5 + bob * 0.45
			speed_sq := vel.x * vel.x + vel.y * vel.y
			if speed_sq > 1.0 {
				dir := vel / math.sqrt(speed_sq)
				tail := pos - dir * (14.0 + bob)
				rl.DrawLineEx({tail.x, shadow_y}, {pos.x, shadow_y}, rad * 1.0, TONE_0)
				rl.DrawLineEx({tail.x, tail.y}, {pos.x, pos.y}, rad * 1.1, TONE_0)
			}
			rl.DrawEllipse(i32(pos.x), i32(shadow_y), (rad + 3.6) * sh_pulse, (rad * 0.65 + 1.4) * sh_pulse, TONE_0)
			rl.DrawCircleV({pos.x, pos.y}, rad + 1.2, TONE_0)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.85, TONE_3)

		case .Enemy_Fireball:
			// Chunky blazing fireball silhouette with heavy ground shadow and trailing smoke wake
			bob := math.sin(t * 18.0 + f32(i) * 2.3) * 1.8
			shadow_y := pos.y + 11.5 + bob * 0.4
			speed_sq := vel.x * vel.x + vel.y * vel.y
			if speed_sq > 1.0 {
				dir := vel / math.sqrt(speed_sq)
				tail := pos - dir * (22.0 + bob)
				rl.DrawLineEx({tail.x, shadow_y}, {pos.x, shadow_y}, rad * 1.15, TONE_0)
				rl.DrawLineEx({tail.x, tail.y}, {pos.x, pos.y}, rad * 1.25, TONE_0)
			}
			rl.DrawEllipse(i32(pos.x), i32(shadow_y), rad * 1.25, rad * 0.58, TONE_0)
			rl.DrawCircleV({pos.x, pos.y}, rad + 2.2, TONE_0)
			rl.DrawCircleV({pos.x, pos.y}, rad * 0.92, TONE_3)
		}
	}
}

PLAYER_SPRITE_H      :: 60.0
PLAYER_ANCHOR_Y      :: 0.56

// Exact normalized hilt/grip `(u, v)` measured inside each 67x67 bottom-aligned cell of `4F/sheet_clean.png`
WEAPON_HILTS := [12][2]f32 {
	// Row 0: Arming Sword (0=diag, 1=vert, 2=horiz-right, 3=raised)
	{0.28, 0.84}, {0.485, 0.82}, {0.18, 0.82}, {0.40, 0.82},
	// Row 1: Arcane Wand (4=diag, 5=vert, 6=horiz-right, 7=raised)
	{0.28, 0.85}, {0.493, 0.81}, {0.21, 0.88}, {0.40, 0.82},
	// Row 2: Throwing Dagger (8=diag, 9=vert, 10=horiz-right, 11=raised)
	{0.31, 0.88}, {0.493, 0.85}, {0.25, 0.873}, {0.42, 0.85},
}

Player_Pose :: struct {
	sheet:    Sprite_Sheet,
	frame:    int,
	target_h: f32,
	scale_y:  f32,
	flip_x:   bool,
	hand_pos: [2]f32, // Exact world-space grip position of the knight's weapon hand
}

// Compute the player's current animation frame AND exact hand world position for weapon hilt anchoring.
compute_player_pose :: proc(r: ^Renderer, player: ^structs.Player, t: f32) -> Player_Pose {
	p_pos := player.pos
	flip_x := player.facing_dir == .Left
	side_sign: f32 = -1.0 if flip_x else 1.0
	dir_idx := 0
	switch player.facing_dir {
	case .Right, .Left: dir_idx = 0
	case .Down:         dir_idx = 1
	case .Up:           dir_idx = 2
	}

	pose := Player_Pose{
		sheet    = r.sprites.player_idle,
		frame    = dir_idx,
		target_h = PLAYER_SPRITE_H,
		scale_y  = 1.0,
		flip_x   = flip_x,
	}

	hand_off: [2]f32
	vel_sq := player.vel.x * player.vel.x + player.vel.y * player.vel.y

	if player.dash_timer > 0 && r.sprites.player_dash_hurt.loaded {
		pose.sheet = r.sprites.player_dash_hurt
		pose.frame = dir_idx
		pose.target_h = PLAYER_SPRITE_H * 0.94
		switch dir_idx {
		case 0: hand_off = {side_sign * 15.5, -7.0}
		case 1: hand_off = {10.5, -4.0}
		case 2: hand_off = {12.5, -7.0}
		}
	} else if player.hurt_anim_timer > 0 && r.sprites.player_dash_hurt.loaded {
		pose.sheet = r.sprites.player_dash_hurt
		pose.frame = 3
		hand_off = {-side_sign * 9.5, -3.5}
	} else if (player.melee_anim_timer > 0 || player.lunge_timer > 0) && r.sprites.player_combat.loaded {
		pose.sheet = r.sprites.player_combat
		phase := 0 if player.melee_anim_timer > f32(structs.ATTACK_ANIM_DUR) * 0.65 else 1
		pose.frame = dir_idx * 2 + phase
		switch dir_idx {
		case 0: hand_off = {side_sign * (13.5 if phase == 0 else 21.5), -5.5 if phase == 0 else -10.5}
		case 1: hand_off = {11.0 if phase == 0 else 14.5, -4.5 if phase == 0 else -7.5}
		case 2: hand_off = {12.0 if phase == 0 else 19.0, -5.5 if phase == 0 else -13.0}
		}
	} else if player.cast_anim_timer > 0 && r.sprites.player_combat.loaded {
		pose.sheet = r.sprites.player_combat
		phase := 0 if player.cast_anim_timer > f32(structs.CAST_ANIM_DUR) * 0.65 else 1
		pose.frame = 6 + dir_idx * 2 + phase
		switch dir_idx {
		case 0: hand_off = {side_sign * (13.5 if phase == 0 else 21.5), -5.5 if phase == 0 else -10.5}
		case 1: hand_off = {11.0 if phase == 0 else 14.5, -4.5 if phase == 0 else -7.5}
		case 2: hand_off = {12.0 if phase == 0 else 19.0, -5.5 if phase == 0 else -13.0}
		}
	} else if vel_sq > 25.0 {
		walk_step := int(t * 10.0) % 4
		side_swing := [4]f32{1.5, 0.0, -1.5, 0.0}
		ud_bob     := [4]f32{-0.8, 0.5, -0.8, 0.5}
		if dir_idx == 0 && r.sprites.player_walk_side.loaded {
			pose.sheet = r.sprites.player_walk_side
			pose.frame = walk_step
			hand_off = {side_sign * (11.5 + side_swing[walk_step]), -3.5}
		} else if dir_idx == 1 && r.sprites.player_walk_ud.loaded {
			pose.sheet = r.sprites.player_walk_ud
			pose.frame = walk_step
			hand_off = {11.5, -4.5 + ud_bob[walk_step]}
		} else if dir_idx == 2 && r.sprites.player_walk_ud.loaded {
			pose.sheet = r.sprites.player_walk_ud
			pose.frame = 4 + walk_step
			hand_off = {11.5, -4.0 + ud_bob[walk_step]}
		}
	} else {
		pose.scale_y = 1.0 + math.sin(t * 3.5) * 0.02
		switch dir_idx {
		case 0: hand_off = {side_sign * 12.0, -2.5}
		case 1: hand_off = {11.5, -1.0}
		case 2: hand_off = {11.5, -1.5}
		}
	}

	pose.hand_pos = p_pos + hand_off
	return pose
}

draw_player_weapon_overlay :: proc(r: ^Renderer, player: ^structs.Player, hand_pos: [2]f32) {
	if !r.sprites.player_weapons.loaded do return

	row := 0
	target_size: f32 = 34.0
	switch player.active_weapon {
	case .Sword:
		row = 0
		target_size = 34.0
	case .Wand:
		row = 1
		target_size = 30.0
	case .Dagger:
		row = 2
		target_size = 21.0
	}

	raised := player.reflect_timer > 0 || player.nova_visual_timer > 0 || player.mend_timer > 0
	acting := player.melee_anim_timer > 0 || player.cast_anim_timer > 0 || player.lunge_timer > 0

	col := 0
	rot_deg: f32 = 0.0
	flip_x := player.facing_dir == .Left

	if acting {
		col = 2 // Horizontal blade pointing right, pivoted around its exact hilt toward aim_dir
		flip_x = false
		aim := player.aim_dir
		if aim.x * aim.x + aim.y * aim.y < 0.001 {
			aim = {1, 0}
		}
		rot_deg = math.atan2(aim.y, aim.x) * (180.0 / math.PI)
	} else if raised {
		col = 3
	} else {
		// Diagonal ready carry (Col 0) reads naturally in the knight's clenched fist across all directions
		col = 0
	}

	frame_idx := row * 4 + col
	hilt := WEAPON_HILTS[frame_idx]
	draw_sheet_pivoted(r.sprites.player_weapons, frame_idx, hand_pos, target_size, hilt.x, hilt.y, rot_deg, flip_x)
}

render_player_base :: proc(r: ^Renderer, state: ^structs.Game_State) {
	player := &state.player
	p_pos := player.pos
	p_rad := player.radius
	t := state.run_timer

	// Crisp 4-color steel/bone geometry for base abilities (stays snappy during the strike window
	// while specialized elemental VFX linger smoothly in the air in Pass 2)
	if player.melee_swing_timer > 0 {
		total_p := 1.0 - (player.melee_swing_timer / structs.MELEE_SWING_VISUAL_DUR)
		if total_p <= 0.42 {
			strike_p := clamp(total_p / 0.42, f32(0.0), f32(1.0))
			center_deg := math.atan2(player.melee_swing_dir.y, player.melee_swing_dir.x) * (180.0 / math.PI)
			half_deg := player.melee_swing_half_angle * (180.0 / math.PI)
			start_deg := center_deg - half_deg
			end_deg := center_deg + half_deg
			swing_range := player.melee_swing_range

			rl.DrawCircleSectorLines({p_pos.x, p_pos.y}, swing_range, start_deg, end_deg, 16, TONE_2)

			blade_deg := start_deg + (end_deg - start_deg) * strike_p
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
	}

	if player.stab_visual_timer > 0 {
		total_p := 1.0 - (player.stab_visual_timer / structs.STAB_VISUAL_DUR)
		if total_p <= 0.38 {
			start := p_pos + player.stab_dir * (p_rad + 2.0)
			tip := p_pos + player.stab_dir * player.stab_range
			rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 4.5, TONE_2)
			rl.DrawCircleV({tip.x, tip.y}, 4.0, TONE_3)
		}
	}

	if player.lunge_timer > 0 {
		start := p_pos + player.lunge_dir * (p_rad + 2.0)
		tip := p_pos + player.lunge_dir * player.lunge_range
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 6.0, TONE_2)
		rl.DrawCircleV({tip.x, tip.y}, 5.5, TONE_3)
	}

	if player.nova_visual_timer > 0 {
		progress := 1.0 - (player.nova_visual_timer / structs.NOVA_VISUAL_DUR)
		cur_rad := player.nova_visual_radius * (0.25 + 0.75 * progress)
		rl.DrawCircleLinesV({player.nova_visual_pos.x, player.nova_visual_pos.y}, cur_rad, TONE_3)
		rl.DrawCircleLinesV({player.nova_visual_pos.x, player.nova_visual_pos.y}, max(cur_rad - 3.5, 1.0), TONE_2)
	}

	if player.dash_timer > 0 {
		wake := p_pos - player.dash_dir * 16.0
		rl.DrawCircleLinesV({wake.x, wake.y}, p_rad * 0.85, TONE_2)
	}

	if player.haste_timer > 0 {
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 5.0, TONE_2)
	}

	if player.shield_timer > 0 && player.shield_hp > 0 {
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 9.0, TONE_3)
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 7.5, TONE_2)
	}

	if player.reflect_timer > 0 {
		rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 12.0, TONE_3)
	}

	// Capeless protagonist sprite (4A-4E) centered on hitbox `p_pos` + hilt-pivoted weapon overlay (4F)
	flashing := player.invuln_timer > 0 && int(player.invuln_timer * 20.0) % 2 == 0
	if r.sprites.player_idle.loaded {
		pose := compute_player_pose(r, player, t)
		foot_y := p_pos.y + pose.target_h * (1.0 - PLAYER_ANCHOR_Y) - 2.0
		rl.DrawEllipse(i32(p_pos.x), i32(foot_y), 17.0, 6.5, TONE_0)

		if flashing do set_hit_flash(r, true)
		if player.facing_dir == .Up {
			draw_player_weapon_overlay(r, player, pose.hand_pos)
		}
		draw_sheet_grounded(pose.sheet, pose.frame, p_pos, pose.target_h, pose.flip_x, PLAYER_ANCHOR_Y, 1.0, pose.scale_y)
		if player.facing_dir != .Up {
			draw_player_weapon_overlay(r, player, pose.hand_pos)
		}
		if flashing do set_hit_flash(r, false)
		return
	}

	// Procedural fallback when player textures are unavailable
	rl.DrawEllipse(i32(p_pos.x), i32(p_pos.y + p_rad * 0.78), p_rad * 1.15, p_rad * 0.48, TONE_0)
	if flashing {
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad + 2.5, TONE_3)
	} else {
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad + 2.8, TONE_0)
		rl.DrawCircleV({p_pos.x, p_pos.y}, p_rad + 0.5, TONE_3)
		rl.DrawCircleV({p_pos.x, p_pos.y + p_rad * 0.14}, p_rad * 0.58, TONE_2)
		rl.DrawCircleV({p_pos.x, p_pos.y - p_rad * 0.16}, p_rad * 0.52, TONE_3)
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
	case .Fire:
		return {255, 102, 24, 255}  // Blazing ember orange
	case .Water:
		return {42, 168, 255, 255}  // Deep vivid aqua-azure
	case .Earth:
		return {172, 102, 48, 255}  // Deep earthy umber-sienna brown
	case .Wind:
		return {162, 248, 232, 255} // Luminous gale cyan-mint
	case .Blood:
		return {245, 38, 72, 255}   // Layer 2+: Violent blood crimson
	case .Ice:
		return {72, 228, 255, 255}  // Layer 2+: Glacial frost cyan
	case .Storm:
		return {188, 76, 255, 255}  // Layer 2+: Arcane storm violet
	}
	return {220, 206, 185, 255}
}

spec_name :: proc(spec: structs.Spec_Type) -> cstring {
	switch spec {
	case .None:
		return "None"
	case .Fire:
		return "FIRE"
	case .Water:
		return "WATER"
	case .Earth:
		return "EARTH"
	case .Wind:
		return "WIND"
	case .Blood:
		return "BLOOD"
	case .Ice:
		return "ICE"
	case .Storm:
		return "STORM"
	}
	return ""
}

spec_summary :: proc(spec: structs.Spec_Type) -> cstring {
	switch spec {
	case .Fire:
		return "Attacks & Reflect ignite with Burn DoT. Dash & Haste leave blazing fire trails."
	case .Water:
		return "Attacks & Reflect soak, slow & splash foes. Dash & Haste leave slowing tidal wakes."
	case .Earth:
		return "Attacks & Reflect crush & stagger. Dash slams; Mana Shield fortifies barrier HP."
	case .Wind:
		return "Attacks & Reflect gust foes back & trim CD. Dash & Haste surge with razor gusts."
	case .Blood, .Ice, .Storm, .None:
		return ""
	}
	return ""
}

ability_spec_preview :: proc(id: structs.Ability_Id, spec: structs.Spec_Type) -> cstring {
	if !abilities.can_accept_specialization(id, spec) {
		return "No Layer 1 specialization"
	}
	switch id {
	case .Dash:
		switch spec {
		case .Fire:  return "Leaves blazing fire trail"
		case .Water: return "Leaves slowing tidal pools"
		case .Earth: return "Seismic takeoff & land slams"
		case .Wind:  return "+Speed, gusts & swiftness"
		case .None, .Blood, .Ice, .Storm:
		}
	case .Haste:
		switch spec {
		case .Fire:  return "Blazing footprints on move"
		case .Water: return "Slowing wake while moving"
		case .Earth: return "Periodic seismic shockwaves"
		case .Wind:  return "Extra speed & gale pulses"
		case .None, .Blood, .Ice, .Storm:
		}
	case .Mana_Shield:
		switch spec {
		case .Fire:  return "Retaliates with flame patch"
		case .Water: return "Retaliates with slowing pool"
		case .Earth: return "+Shield HP & quake retaliate"
		case .Wind:  return "Retaliates with repelling gust"
		case .None, .Blood, .Ice, .Storm:
		}
	case .Reflect:
		switch spec {
		case .Fire:  return "Parry scorch & burning bolts"
		case .Water: return "Parry tidal ripple & splash"
		case .Earth: return "Parry quake & crushing bolts"
		case .Wind:  return "Parry gust, fast bolts & -CD"
		case .None, .Blood, .Ice, .Storm:
		}
	case .Sweep, .Stab, .Knife_Throw, .Lunge, .Mana_Bolt, .Mana_Nova, .Mana_Orb:
		switch spec {
		case .Fire:  return "Hits ignite with Burn DoT"
		case .Water: return "Hits slow & splash nearby"
		case .Earth: return "Hits add Crush & knockback"
		case .Wind:  return "Hits gust back & trim CD"
		case .None, .Blood, .Ice, .Storm:
		}
	case .Mend, .None:
	}
	return ""
}

lerp_color :: proc(a, b: rl.Color, t: f32) -> rl.Color {
	k := clamp(t, f32(0.0), f32(1.0))
	return rl.Color{
		u8(clamp(f32(a.r) + (f32(b.r) - f32(a.r)) * k, f32(0.0), f32(255.0))),
		u8(clamp(f32(a.g) + (f32(b.g) - f32(a.g)) * k, f32(0.0), f32(255.0))),
		u8(clamp(f32(a.b) + (f32(b.b) - f32(a.b)) * k, f32(0.0), f32(255.0))),
		u8(clamp(f32(a.a) + (f32(b.a) - f32(a.a)) * k, f32(0.0), f32(255.0))),
	}
}

// Subtle innate tint whispered into an unspecialized ability's silver sheen as it levels up
ability_latent_color :: proc(id: structs.Ability_Id) -> rl.Color {
	switch id {
	case .Sweep, .Stab, .Knife_Throw, .Lunge:
		return {208, 224, 242, 255} // Cool tempered steel-blue silver
	case .Reflect:
		return {238, 226, 194, 255} // Pale burnished silver-gold
	case .Mana_Bolt, .Mana_Nova:
		return {184, 146, 255, 255} // Soft arcane lavender
	case .Mana_Orb, .Mana_Shield:
		return {132, 210, 255, 255} // Soft mist cyan
	case .Dash:
		return {198, 232, 244, 255} // Pale slipstream silver
	case .Haste:
		return {244, 212, 134, 255} // Soft pale gold
	case .Mend:
		return {128, 228, 178, 255} // Soft vital sage
	case .None:
		return {210, 214, 220, 255}
	}
	return {210, 214, 220, 255}
}

ability_spec_type :: #force_inline proc(player: ^structs.Player, slot: int) -> structs.Spec_Type {
	if slot < 0 || slot >= player.ability_count do return .None
	return player.abilities[slot].spec_type
}

// Resolve an ability's VFX color, whether it has a chromatic specialization, and its glow/bleed power.
// Unspecialized abilities stay muted at Lv.1 (except Mend, which carries a soft restorative green glow
// from the start); as other abilities level up unspecialized, they polish toward silver with a latent tint.
ability_vfx_style :: proc(player: ^structs.Player, slot: int) -> (color: rl.Color, specialized: bool, power: f32) {
	if slot < 0 || slot >= player.ability_count {
		return {200, 204, 212, 255}, false, 0.0
	}
	ability := player.abilities[slot]
	lvl_boost := min(1.0 + f32(max(ability.level - 1, 0)) * 0.14, 1.85)

	// Only specialized abilities break the 4-color world with saturated elemental color & heavy ground hue-bleed
	if ability.spec_type != .None {
		return spec_chromatic_color(ability.spec_type), true, lvl_boost * (1.0 + 0.18 * f32(ability.spec_tier))
	}

	// Mend always radiates a soft living emerald-sage glow from Lv.1
	if ability.id == .Mend {
		lvl_t := clamp(f32(max(ability.level - 1, 0)) / 8.0, f32(0.0), f32(1.0))
		col := lerp_color(MEND_PALETTE.mid, MEND_PALETTE.bright, 0.25 * lvl_t)
		return col, false, 0.30 + 0.22 * lvl_t
	}

	// Unspecialized Lv.1 stays strictly muted in Pass 1 with no Pass 2 glow sticking out
	if ability.level <= 1 {
		return {196, 200, 206, 255}, false, 0.0
	}

	// As an unspecialized ability levels up (Lv.2+), polish toward bright silver with a gentle hint of its color
	lvl_t := clamp(f32(ability.level - 1) / 8.0, f32(0.0), f32(1.0))
	silver := lerp_color({208, 212, 220, 255}, {240, 244, 252, 255}, lvl_t)
	tinted := lerp_color(silver, ability_latent_color(ability.id), 0.14 + 0.24 * lvl_t)
	glow := 0.12 + 0.30 * lvl_t
	return tinted, false, glow
}

// Chromatic colors for special/elite enemies and threats
ELITE_CHROMATIC_COLOR  :: rl.Color{255, 178, 36, 255}  // Radiant royal amber-gold
BOSS_CHROMATIC_COLOR   :: rl.Color{245, 36, 118, 255}  // Violent crimson-magenta
RANGED_CHROMATIC_COLOR :: rl.Color{178, 68, 255, 255}  // Arcane violet

render_hazards_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	t := state.run_timer
	for i in 0 ..< state.hazard_count {
		h := state.hazards[i]
		life_ratio := clamp(h.lifetime / max(h.max_lifetime, 0.01), f32(0.0), f32(1.0))
		fade := clamp(life_ratio * 1.4, f32(0.0), f32(1.0))
		progress := 1.0 - life_ratio
		seed := vfx_pos_seed(h.pos)

		switch h.kind {
		case .Fire_Trail:
			draw_fire_patch_vfx(r, h.pos, h.radius, t, fade, seed)

		case .Fire_Blast:
			draw_fire_blast_vfx(r, h.pos, h.radius, progress, fade, t, seed)

		case .Water_Pool:
			draw_water_pool_vfx(r, h.pos, h.radius, t, fade, seed)
			if progress < 0.35 {
				splash_fade := fade * (1.0 - progress / 0.35)
				draw_water_droplets(h.pos, h.radius * 0.85, 4, t, splash_fade, seed + 193, spec_palette(.Water))
			}

		case .Earth_Quake:
			draw_earth_quake_vfx(r, h.pos, h.radius, progress, fade, seed)

		case .Wind_Gust:
			draw_wind_gust_vfx(r, h.pos, h.radius, progress, fade, t, seed)
		}

		// Clear hostile rim for Spire Guardian hazards
		if h.is_hostile {
			draw_tapered_arc(h.pos, h.radius, t * 2.2, t * 2.2 + 2.6, 12, 2.0, {255, 72, 128, 255}, 0.80 * fade)
			draw_tapered_arc(h.pos, h.radius, t * 2.2 + math.PI, t * 2.2 + math.PI + 2.6, 12, 2.0, {255, 72, 128, 255}, 0.80 * fade)
		}
	}
}

render_spires_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	t := state.run_timer
	for i in 0 ..< state.spire_count {
		spire := state.spires[i]
		p := spire.pos
		rad := spire.radius

		if spire.claimed {
			pal := spec_palette(spire.element)
			draw_radial_bleed(r, p, rad * 2.3, pal.deep, 0.16)
			continue
		}

		render_spire_element_vfx(r, p, rad, spire.element, spire.guardian_defeated, t, vfx_pos_seed(p))
	}
}

render_enemies_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	t := state.run_timer

	for i in 0 ..< state.enemy_count {
		pos := state.enemies[i].pos
		rad := state.enemies[i].radius
		kind := state.enemies[i].kind
		flags := state.enemies[i].status_flags
		e_seed := u32(i) * 97 + 17

		// Specialized Spire Guardians radiate lifelike elemental auras
		if state.enemies[i].is_spire_guardian && state.enemies[i].spec_type != .None {
			render_guardian_element_vfx(
				r,
				pos,
				rad,
				state.enemies[i].spec_type,
				state.enemies[i].dash_timer > 0,
				state.enemies[i].dash_dir,
				t,
				e_seed,
			)
		} else {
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
		}

		// Lifelike elemental status effect VFX on afflicted enemies
		if .Burn in flags {
			render_status_burn_vfx(r, pos, rad, t, e_seed + 11)
		}
		if .Slow in flags {
			render_status_slow_vfx(r, pos, rad, t, e_seed + 23)
		}
		if .Crush in flags {
			render_status_crush_vfx(r, pos, rad, t, e_seed + 37)
		}
	}
}

render_projectiles_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	t := state.run_timer
	for i in 0 ..< state.projectile_count {
		proj := state.projectiles[i]
		pos := proj.pos
		rad := proj.radius
		vel := proj.vel
		p_seed := u32(i) * 131 + 29

		switch proj.kind {
		case .Bolt:
			col, specialized, power := ability_vfx_style(&state.player, proj.ability_slot)
			if specialized {
				spec := ability_spec_type(&state.player, proj.ability_slot)
				render_spec_bolt_vfx(r, pos, vel, rad, spec, power, t, p_seed)
			} else {
				flicker := 0.88 + 0.08 * math.sin(t * 22.0 + f32(i) * 3.1) + 0.04 * math.sin(t * 37.0 + f32(i) * 1.7)
				speed_sq := vel.x * vel.x + vel.y * vel.y
				has_dir := speed_sq > 1.0
				dir := (vel / math.sqrt(speed_sq)) if has_dir else [2]f32{1, 0}
				// Moving silver candlelight brightening nearby stone as the bolt flies
				mild := max(power, 0.24)
				draw_radial_bleed(r, pos, rad * (15.5 + 4.0 * mild) * flicker, col, 0.48 * (0.85 + 0.55 * mild))
				draw_radial_bleed(r, pos, rad * (6.5 + 2.0 * mild) * flicker, col, 0.34)
				if has_dir {
					tail := pos - dir * (12.0 + 3.0 * flicker)
					rl.DrawLineEx({tail.x, tail.y}, {pos.x, pos.y}, rad * 1.05, {col.r, col.g, col.b, u8(clamp(145.0 * mild, 34.0, 145.0))})
				}
				rl.DrawCircleV({pos.x, pos.y}, rad * 0.95, {col.r, col.g, col.b, u8(clamp(160.0 * mild, 42.0, 150.0))})
			}

		case .Returning_Knife:
			col, specialized, power := ability_vfx_style(&state.player, proj.ability_slot)
			if specialized {
				spec := ability_spec_type(&state.player, proj.ability_slot)
				render_spec_knife_vfx(r, pos, vel, spec, power, t, p_seed)
			} else {
				mild := max(power, 0.18)
				draw_radial_bleed(r, pos, 26.0 + 14.0 * mild, col, 0.28 * (0.75 + 0.85 * mild))
			}

		case .Mana_Orb:
			col, specialized, power := ability_vfx_style(&state.player, proj.ability_slot)
			aura := proj.aura_radius
			if specialized {
				spec := ability_spec_type(&state.player, proj.ability_slot)
				render_spec_orb_vfx(r, pos, rad, aura, spec, power, t, p_seed)
			} else {
				pulse := 0.88 + 0.08 * math.sin(t * 10.0 + f32(i)) + 0.04 * math.sin(t * 19.0 + f32(i) * 2.3)
				mild := max(power, 0.24)
				draw_radial_bleed(r, pos, aura * 1.35 * pulse, col, 0.34 * (0.78 + 0.75 * mild))
				draw_radial_bleed(r, pos, rad * 4.5 * pulse, col, 0.26 * mild)
				rl.DrawCircleLinesV({pos.x, pos.y}, aura, {col.r, col.g, col.b, u8(clamp(135.0 * mild, 32.0, 115.0))})
			}

		case .Enemy_Bolt:
			if proj.spec_type != .None {
				render_spec_bolt_vfx(r, pos, vel, rad, proj.spec_type, 1.15, t, p_seed)
			} else {
				col := BOSS_CHROMATIC_COLOR
				flicker := 0.86 + 0.09 * math.sin(t * 24.0 + f32(i) * 3.7) + 0.05 * math.sin(t * 39.0 + f32(i) * 1.3)
				draw_radial_bleed(r, pos, rad * 16.5 * flicker, col, 0.50)
				draw_radial_bleed(r, pos, rad * 7.5 * flicker, col, 0.56)
				speed_sq := vel.x * vel.x + vel.y * vel.y
				if speed_sq > 1.0 {
					dir := vel / math.sqrt(speed_sq)
					tail := pos - dir * (16.0 + 5.0 * flicker)
					spark := pos - dir * (9.0 + 5.0 * math.sin(t * 32.0 + f32(i) * 1.9))
					rl.DrawLineEx({tail.x, tail.y}, {pos.x, pos.y}, rad * 1.55, {col.r, col.g, col.b, 195})
					rl.DrawCircleV({spark.x, spark.y}, rad * 0.52, {255, 230, 235, 185})
				}
				rl.DrawCircleV({pos.x, pos.y}, rad * (1.20 + 0.12 * flicker), col)
				rl.DrawCircleV({pos.x, pos.y}, rad * 0.58, {255, 235, 240, 255})
			}

		case .Enemy_Fireball:
			render_spec_bolt_vfx(r, pos, vel, rad * 1.18, .Fire, 1.35, t, p_seed)
		}
	}
}

render_player_vfx :: proc(r: ^Renderer, state: ^structs.Game_State) {
	player := &state.player
	p_pos := player.pos
	p_rad := player.radius
	t := state.run_timer

	// Warm personal lantern light illuminating the dark ruins + tight cool-silver sheen over the knight
	lantern_flicker := 0.94 + 0.04 * math.sin(t * 7.5) + 0.02 * math.sin(t * 17.3)
	draw_radial_bleed(r, p_pos, 235.0 * lantern_flicker, {236, 218, 190, 255}, 0.40)
	draw_radial_bleed(r, {p_pos.x, p_pos.y - 4.0}, 62.0 * lantern_flicker, {224, 236, 255, 255}, 0.28)

	// Sweep arc trail & flash (snappy blade strike + lingering elemental slash suspended in the air)
	if player.melee_swing_timer > 0 {
		col, specialized, power := ability_vfx_style(player, player.melee_swing_slot)
		total_p := 1.0 - (player.melee_swing_timer / structs.MELEE_SWING_VISUAL_DUR)

		if specialized {
			strike_p := clamp(total_p / 0.36, f32(0.0), f32(1.0))
			linger_p := clamp((total_p - 0.36) / 0.64, f32(0.0), f32(1.0))
			fade := 1.0 - linger_p * linger_p
			spec := ability_spec_type(player, player.melee_swing_slot)
			render_spec_sweep_vfx(r, player.melee_swing_pos, player.melee_swing_dir, player.melee_swing_range, player.melee_swing_half_angle, strike_p, linger_p, fade, spec, power, t)
		} else if total_p <= 0.45 {
			strike_p := clamp(total_p / 0.45, f32(0.0), f32(1.0))
			fade := clamp(1.0 - strike_p * 0.70, f32(0.0), f32(1.0))
			center_deg := math.atan2(player.melee_swing_dir.y, player.melee_swing_dir.x) * (180.0 / math.PI)
			half_deg := player.melee_swing_half_angle * (180.0 / math.PI)
			start_deg := center_deg - half_deg
			end_deg := center_deg + half_deg
			swing_range := player.melee_swing_range

			blade_deg := start_deg + (end_deg - start_deg) * strike_p
			blade_rad := blade_deg * (math.PI / 180.0)
			blade_tip := [2]f32{
				p_pos.x + math.cos(blade_rad) * swing_range,
				p_pos.y + math.sin(blade_rad) * swing_range,
			}
			bleed_center := p_pos + player.melee_swing_dir * (swing_range * 0.55)
			mild := max(power, 0.28)
			draw_radial_bleed(r, bleed_center, swing_range * 1.55, col, 0.54 * fade * (0.85 + 0.55 * mild))
			draw_radial_bleed(r, blade_tip, 56.0 + 18.0 * mild, col, 0.58 * fade * (0.85 + 0.55 * mild))
			rl.DrawCircleSectorLines({p_pos.x, p_pos.y}, swing_range, start_deg, end_deg, 16, {col.r, col.g, col.b, u8(clamp(160.0 * fade * mild, 40.0, 130.0))})
		}
	}

	// Stab deep thrust glow & tip light (snappy lance + lingering elemental wake in the air)
	if player.stab_visual_timer > 0 {
		col, specialized, power := ability_vfx_style(player, player.stab_slot)
		total_p := 1.0 - (player.stab_visual_timer / structs.STAB_VISUAL_DUR)
		if specialized {
			linger_p := clamp((total_p - 0.28) / 0.72, f32(0.0), f32(1.0))
			fade := 1.0 - linger_p * linger_p
			spec := ability_spec_type(player, player.stab_slot)
			render_spec_thrust_vfx(r, player.stab_origin, player.stab_dir, p_rad + 2.0, player.stab_range, abilities.STAB_HALF_WIDTH, linger_p, fade, spec, power, t)
		} else if total_p <= 0.42 {
			fade := clamp(1.0 - (total_p / 0.42), f32(0.0), f32(1.0))
			start := p_pos + player.stab_dir * (p_rad + 2.0)
			tip := p_pos + player.stab_dir * player.stab_range
			mid := p_pos + player.stab_dir * (player.stab_range * 0.6)
			mild := max(power, 0.28)
			draw_radial_bleed(r, mid, player.stab_range * 1.05, col, 0.48 * fade * (0.85 + 0.55 * mild))
			draw_radial_bleed(r, tip, 58.0 + 16.0 * mild, col, 0.56 * fade * (0.85 + 0.55 * mild))
			rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 4.5, {col.r, col.g, col.b, u8(clamp(160.0 * fade * mild, 40.0, 125.0))})
		}
	}

	// Lunge kinetic burst (tracks body during active lunge, then lingers & dissipates at impact point)
	if player.lunge_visual_timer > 0 {
		col, specialized, power := ability_vfx_style(player, player.lunge_slot)
		total_p := 1.0 - (player.lunge_visual_timer / structs.LUNGE_VISUAL_DUR)
		if specialized {
			linger_p := clamp((total_p - 0.28) / 0.72, f32(0.0), f32(1.0))
			fade := 1.0 - linger_p * linger_p
			spec := ability_spec_type(player, player.lunge_slot)
			render_spec_thrust_vfx(r, player.lunge_visual_pos, player.lunge_dir, p_rad + 2.0, player.lunge_range, abilities.LUNGE_HITBOX_WIDTH, linger_p, fade, spec, power, t)
		} else if player.lunge_timer > 0 {
			start := p_pos + player.lunge_dir * (p_rad + 2.0)
			tip := p_pos + player.lunge_dir * player.lunge_range
			mild := max(power, 0.28)
			draw_radial_bleed(r, tip, 66.0 + 18.0 * mild, col, 0.54 * (0.85 + 0.55 * mild))
			rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, 6.0, {col.r, col.g, col.b, u8(clamp(160.0 * mild, 40.0, 125.0))})
		}
	}

	// Mana Nova 360-degree shockwave
	if player.nova_visual_timer > 0 {
		col, specialized, power := ability_vfx_style(player, player.nova_slot)
		progress := 1.0 - (player.nova_visual_timer / structs.NOVA_VISUAL_DUR)
		fade := clamp(1.0 - progress, f32(0.0), f32(1.0))

		if specialized {
			spec := ability_spec_type(player, player.nova_slot)
			render_spec_nova_vfx(r, player.nova_visual_pos, player.nova_visual_radius, progress, fade, spec, power, t)
		} else {
			cur_rad := player.nova_visual_radius * (0.25 + 0.75 * progress)
			mild := max(power, 0.26)
			draw_radial_bleed(r, player.nova_visual_pos, cur_rad * 1.60, col, 0.64 * fade * (0.85 + 0.60 * mild))
			rl.DrawCircleLinesV({player.nova_visual_pos.x, player.nova_visual_pos.y}, cur_rad, {col.r, col.g, col.b, u8(clamp(180.0 * fade * mild, 36.0, 135.0))})
		}
	}

	// Mana Shield dome
	if player.shield_timer > 0 && player.shield_hp > 0 {
		col, specialized, power := ability_vfx_style(player, player.shield_slot)
		if specialized {
			spec := ability_spec_type(player, player.shield_slot)
			render_spec_player_aura_vfx(r, p_pos, p_rad + 9.5, spec, t, 1.0, 601)
		} else {
			flicker := 0.92 + 0.08 * math.sin(t * 14.0)
			mild := max(power, 0.24)
			draw_radial_bleed(r, p_pos, p_rad * 4.4 * flicker, col, 0.30 * (0.78 + 0.75 * mild))
			rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 9.0, {col.r, col.g, col.b, u8(clamp(170.0 * mild, 36.0, 135.0))})
		}
	}

	// Reflect parry window
	if player.reflect_timer > 0 {
		col, specialized, power := ability_vfx_style(player, player.reflect_slot)
		if specialized {
			spec := ability_spec_type(player, player.reflect_slot)
			render_spec_player_aura_vfx(r, p_pos, p_rad + 12.5, spec, t, 1.15, 709)
		} else {
			mild := max(power, 0.26)
			draw_radial_bleed(r, p_pos, p_rad * 4.2, col, 0.34 * (0.78 + 0.75 * mild))
			rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 12.0, {col.r, col.g, col.b, u8(clamp(175.0 * mild, 36.0, 135.0))})
		}
	}

	// Mend aura (soft restorative living green glow + rising healing motes from Lv.1+)
	if player.mend_timer > 0 {
		mend_slot := -1
		for s in 0 ..< player.ability_count {
			if player.abilities[s].id == .Mend {
				mend_slot = s
				break
			}
		}
		render_mend_vfx(r, state, mend_slot)
	}

	// Haste aura
	if player.haste_timer > 0 {
		col, specialized, power := ability_vfx_style(player, player.haste_slot)
		if specialized {
			spec := ability_spec_type(player, player.haste_slot)
			render_spec_player_aura_vfx(r, p_pos, p_rad + 6.0, spec, t, 0.85, 811)
		} else {
			mild := max(power, 0.20)
			draw_radial_bleed(r, p_pos, p_rad * 3.5, col, 0.26 * (0.75 + 0.75 * mild))
			rl.DrawCircleLinesV({p_pos.x, p_pos.y}, p_rad + 5.0, {col.r, col.g, col.b, u8(clamp(150.0 * mild, 28.0, 120.0))})
		}
	}

	// Dash phantom wake
	if player.dash_timer > 0 {
		wake := p_pos - player.dash_dir * 20.0
		col, specialized, power := ability_vfx_style(player, player.dash_slot)
		if specialized {
			spec := ability_spec_type(player, player.dash_slot)
			pal := spec_palette(spec)
			deg := math.atan2(player.dash_dir.y, player.dash_dir.x) * (180.0 / math.PI)
			draw_radial_bleed(r, wake, 42.0, pal.deep, 0.36)
			draw_soft_plume(r, wake, 44.0, 18.0, deg, pal.mid, 0.50)
			switch spec {
			case .Fire:
				draw_fire_tongue(r, wake, 20.0, 11.0, t, 0.95, 907, pal)
				draw_fire_embers(r, wake, 10.0, 16.0, 3, t, 0.90, 919, pal)
			case .Water:
				draw_water_droplets(wake, 16.0, 5, t, 0.90, 929, pal)
			case .Earth:
				ang := math.atan2(-player.dash_dir.y, -player.dash_dir.x)
				draw_faceted_shard(wake, ang - 0.35, 13.0, 5.0, color_alpha(pal.core, 0.90), color_alpha(pal.mid, 0.88))
				draw_faceted_shard(wake, ang + 0.35, 11.5, 4.4, color_alpha(pal.bright, 0.88), color_alpha(pal.deep, 0.84))
			case .Wind:
				perp := [2]f32{-player.dash_dir.y, player.dash_dir.x}
				for s in -1 ..= 1 {
					off := perp * (f32(s) * 5.8)
					a := p_pos - player.dash_dir * 34.0 + off
					b := p_pos - player.dash_dir * 4.0 + off
					rl.DrawLineEx({a.x, a.y}, {b.x, b.y}, 2.8 if s == 0 else 2.0, color_alpha(pal.core, 0.86))
				}
			case .Storm, .Ice, .Blood, .None:
				draw_soft_plume(r, wake, 32.0, 10.0, deg, pal.bright, 0.55)
			}
		} else {
			mild := max(power, 0.20)
			draw_radial_bleed(r, wake, 34.0, col, 0.28 * (0.75 + 0.75 * mild))
		}
	}
}

// -----------------------------------------------------------------------------
// Pass 4: Crisp Full-Resolution 4-Color Chrome HUD + Chromatic Accents
// -----------------------------------------------------------------------------

render_world_spire_prompts :: proc(state: ^structs.Game_State, camera: rl.Camera2D, palette: Layer_Palette) {
	scale := states.hud_ui_scale(state)
	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	c0 := palette_color(palette, 0, 220)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	w := f32(states.screen_width()) / scale
	h := f32(states.screen_height()) / scale

	for i in 0 ..< state.spire_count {
		spire := state.spires[i]
		sp_raw := rl.GetWorldToScreen2D({spire.pos.x, spire.pos.y - 120.0}, camera)
		sp := rl.Vector2{sp_raw.x / scale, sp_raw.y / scale}
		if sp.x < -120 || sp.x > w + 120 || sp.y < -60 || sp.y > h + 60 {
			continue
		}

		col := spec_chromatic_color(spire.element)
		elem_label := spec_name(spire.element)

		diff := state.player.pos - spire.pos
		in_range := (diff.x * diff.x + diff.y * diff.y) <= f32(structs.SPIRE_INTERACT_RADIUS) * f32(structs.SPIRE_INTERACT_RADIUS)

		label: cstring
		text_col := col
		if spire.claimed {
			label = fmt.ctprintf("%s SPIRE (DEPLETED)", elem_label)
			text_col = c2
		} else if !spire.guardian_defeated {
			label = fmt.ctprintf("%s SPIRE — GUARDED", elem_label)
		} else if in_range {
			label = fmt.ctprintf("[E] INFUSE %s SPIRE", elem_label)
			text_col = c3
		} else {
			label = fmt.ctprintf("%s SPIRE — UNLOCKED", elem_label)
		}

		tw := rl.MeasureText(label, 14)
		bx := i32(sp.x) - tw / 2 - 8
		by := i32(sp.y) - 10
		rl.DrawRectangle(bx, by, tw + 16, 22, c0)
		rl.DrawRectangleLines(bx, by, tw + 16, 22, c2 if spire.claimed else col)
		rl.DrawText(label, bx + 8, by + 4, 14, text_col)
	}
}

render_world_health_bars :: proc(state: ^structs.Game_State, camera: rl.Camera2D, palette: Layer_Palette) {
	scale := states.hud_ui_scale(state)
	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	c0 := palette_color(palette, 0, 225)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	w := f32(states.screen_width()) / scale
	h := f32(states.screen_height()) / scale

	// Enemy health bars (shown when damaged, or always for Elite/Boss/Guardian so crowds stay uncluttered)
	for i in 0 ..< state.enemy_count {
		hp := state.enemies[i].hp
		max_hp := state.enemies[i].max_hp
		kind := state.enemies[i].kind
		is_guardian := state.enemies[i].is_spire_guardian
		is_major := kind == .Elite_Vanguard || kind == .Boss || is_guardian
		if !is_major && hp >= max_hp - 0.01 {
			continue
		}

		pos := state.enemies[i].pos
		rad := state.enemies[i].radius
		bar_lift: f32 = rad + 10.0
		if is_guardian {
			bar_lift = 58.0
		} else {
			switch kind {
			case .Basic_Chaser:   bar_lift = 38.0
			case .Fast_Stalker:   bar_lift = 33.0
			case .Ranged_Shooter: bar_lift = 44.0
			case .Heavy_Brute:    bar_lift = 58.0
			case .Elite_Vanguard: bar_lift = 52.0
			case .Boss:           bar_lift = 78.0
			}
		}
		sp_raw := rl.GetWorldToScreen2D({pos.x, pos.y - bar_lift}, camera)
		sp := rl.Vector2{sp_raw.x / scale, sp_raw.y / scale}
		if sp.x < -50 || sp.x > w + 50 || sp.y < -30 || sp.y > h + 30 {
			continue
		}

		bar_w: f32 = max(f32(26.0), rad * (2.9 if is_guardian else 2.4))
		bar_h: f32 = 6.0 if (kind == .Boss || is_guardian) else 4.0
		bar_x := sp.x - bar_w * 0.5
		bar_y := sp.y - bar_h * 0.5
		hp_ratio := clamp(hp / max(max_hp, 1.0), 0.0, 1.0)

		fill := c3
		if is_guardian && state.enemies[i].spec_type != .None {
			fill = spec_chromatic_color(state.enemies[i].spec_type)
		} else if kind == .Boss {
			fill = BOSS_CHROMATIC_COLOR
		} else if kind == .Elite_Vanguard {
			fill = ELITE_CHROMATIC_COLOR
		}

		rl.DrawRectangleRec({bar_x - 1, bar_y - 1, bar_w + 2, bar_h + 2}, c0)
		rl.DrawRectangleRec({bar_x, bar_y, bar_w, bar_h}, c1)
		rl.DrawRectangleRec({bar_x, bar_y, bar_w * hp_ratio, bar_h}, fill)

		if is_guardian && state.enemies[i].spec_type != .None {
			tag := fmt.ctprintf("%s GUARDIAN", spec_name(state.enemies[i].spec_type))
			tw := rl.MeasureText(tag, 12)
			rl.DrawText(tag, i32(sp.x) - tw / 2, i32(bar_y) - 15, 12, fill)
		}
	}

	// Crisp world-space HP bar above player's head
	p_sp_raw := rl.GetWorldToScreen2D({state.player.pos.x, state.player.pos.y - 42.0}, camera)
	p_sp := rl.Vector2{p_sp_raw.x / scale, p_sp_raw.y / scale}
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

// Dev-mode world-space hitbox & weapon-hand anchor visualizer (toggled via `/hitboxes`)
render_debug_hitboxes :: proc(r: ^Renderer, state: ^structs.Game_State, camera: rl.Camera2D) {
	rl.BeginMode2D(camera)
	defer rl.EndMode2D()

	// Spires (cyan interaction + radius rings)
	for i in 0 ..< state.spire_count {
		s := state.spires[i]
		rl.DrawCircleLinesV({s.pos.x, s.pos.y}, s.radius, {80, 220, 255, 220})
		rl.DrawCircleLinesV({s.pos.x, s.pos.y}, f32(structs.SPIRE_INTERACT_RADIUS), {80, 220, 255, 90})
	}

	// Enemies (red collision circles)
	for i in 0 ..< state.enemy_count {
		e_pos := state.enemies[i].pos
		e_rad := state.enemies[i].radius
		col := rl.Color{255, 185, 60, 220} if state.enemies[i].is_spire_guardian else rl.Color{255, 70, 70, 210}
		rl.DrawCircleLinesV({e_pos.x, e_pos.y}, e_rad, col)
		rl.DrawCircleV({e_pos.x, e_pos.y}, 2.0, col)
	}

	// Projectiles (yellow circles)
	for i in 0 ..< state.projectile_count {
		p := state.projectiles[i]
		rl.DrawCircleLinesV({p.pos.x, p.pos.y}, p.radius, {255, 240, 80, 210})
	}

	// Player hitbox (green) + weapon hand anchor dot (magenta)
	p := &state.player
	rl.DrawCircleLinesV({p.pos.x, p.pos.y}, p.radius, {70, 255, 110, 240})
	rl.DrawCircleV({p.pos.x, p.pos.y}, 2.0, {70, 255, 110, 240})
	if r.sprites.player_idle.loaded {
		pose := compute_player_pose(r, p, state.run_timer)
		rl.DrawCircleV({pose.hand_pos.x, pose.hand_pos.y}, 3.0, {255, 60, 220, 255})
	}
}

render_hud :: proc(r: ^Renderer, state: ^structs.Game_State, theme: Layer_Theme) {
	scale := states.hud_ui_scale(state)
	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	p := theme.palette
	c0 := palette_color(p, 0, 225)
	c1 := palette_color(p, 1, 255)
	c2 := palette_color(p, 2, 255)
	c3 := palette_color(p, 3, 255)

	wave_left := states.wave_enemies_remaining(state)

	// Top-Left 4-color chrome stats strip
	wave_mult := structs.wave_strength_multiplier(state.wave)
	wave_secs := int(max(state.wave_timer, f32(0.0)))
	wave_min := wave_secs / 60
	wave_sec := wave_secs % 60
	stats_text := fmt.ctprintf(
		"%s  |  Wave %d (x%.2f)  |  Time: %02d:%02d  |  Enemies: %d  |  Kills: %d / %d  |  FPS: %d",
		theme.name,
		state.wave,
		wave_mult,
		wave_min,
		wave_sec,
		wave_left,
		state.wave_kills,
		state.wave_enemy_total,
		rl.GetFPS(),
	)
	stats_w := rl.MeasureText(stats_text, 18)
	rl.DrawRectangle(12, 10, stats_w + 20, 30, c0)
	rl.DrawRectangleLines(12, 10, stats_w + 20, 30, c2)
	rl.DrawText(stats_text, 22, 16, 18, c3)

	// Protagonist pixel portrait (Sheet 8: normal vs battered <30% HP) framed beside HP/MP bars
	hp_ratio := clamp(state.player.hp / max(state.player.max_hp, 1.0), 0.0, 1.0)
	hp_bar_x: i32 = 16
	hp_bar_y: i32 = 50
	hp_bar_w: i32 = 228
	hp_bar_h: i32 = 20

	if r.sprites.hud_portrait.loaded {
		port_x: i32 = 14
		port_y: i32 = 48
		port_s: i32 = 48
		rl.DrawRectangle(port_x, port_y, port_s, port_s, c0)
		rl.BeginShaderMode(r.palette_shader)
			set_hit_flash(r, false)
			set_layer_palette(r, role_player_palette(theme.palette))
			port_frame := 1 if hp_ratio <= 0.30 else 0
			draw_sheet_fit_box(
				r.sprites.hud_portrait,
				port_frame,
				f32(port_x) + f32(port_s) * 0.5,
				f32(port_y) + f32(port_s) * 0.5,
				f32(port_s - 4),
				f32(port_s - 4),
				rl.WHITE,
			)
			set_layer_palette(r, theme.palette)
		rl.EndShaderMode()
		rl.DrawRectangleLines(port_x, port_y, port_s, port_s, c3 if hp_ratio <= 0.30 else c2)
		hp_bar_x = port_x + port_s + 10
	}

	rl.DrawRectangle(hp_bar_x - 2, hp_bar_y - 2, hp_bar_w + 4, hp_bar_h + 4, c0)
	rl.DrawRectangle(hp_bar_x, hp_bar_y, hp_bar_w, hp_bar_h, c1)
	rl.DrawRectangle(hp_bar_x, hp_bar_y, i32(f32(hp_bar_w) * hp_ratio), hp_bar_h, c2)
	rl.DrawRectangle(hp_bar_x, hp_bar_y, i32(f32(hp_bar_w) * hp_ratio), 3, c3)
	rl.DrawRectangleLines(hp_bar_x - 2, hp_bar_y - 2, hp_bar_w + 4, hp_bar_h + 4, c2)

	hp_text := fmt.ctprintf("HP: %.0f / %.0f", state.player.hp, state.player.max_hp)
	hp_text_w := rl.MeasureText(hp_text, 14)
	rl.DrawText(hp_text, hp_bar_x + (hp_bar_w - hp_text_w) / 2, hp_bar_y + 3, 14, c3)

	next_y := hp_bar_y + hp_bar_h + 7

	// Player Mana Bar (cool muted slate-azure fill matching the 4-color HUD)
	mp_bar_h: i32 = 16
	mp_ratio := clamp(state.player.mana / max(state.player.max_mana, 1.0), 0.0, 1.0)
	mp_fill := lerp_color(c2, {116, 186, 232, 255}, 0.45)
	mp_edge := lerp_color(c3, {168, 222, 255, 255}, 0.40)

	rl.DrawRectangle(hp_bar_x - 2, next_y - 2, hp_bar_w + 4, mp_bar_h + 4, c0)
	rl.DrawRectangle(hp_bar_x, next_y, hp_bar_w, mp_bar_h, c1)
	rl.DrawRectangle(hp_bar_x, next_y, i32(f32(hp_bar_w) * mp_ratio), mp_bar_h, mp_fill)
	rl.DrawRectangle(hp_bar_x, next_y, i32(f32(hp_bar_w) * mp_ratio), 2, mp_edge)
	rl.DrawRectangleLines(hp_bar_x - 2, next_y - 2, hp_bar_w + 4, mp_bar_h + 4, c2)

	mp_text := fmt.ctprintf("MP: %.0f / %.0f", state.player.mana, state.player.max_mana)
	mp_text_w := rl.MeasureText(mp_text, 12)
	rl.DrawText(mp_text, hp_bar_x + (hp_bar_w - mp_text_w) / 2, next_y + 2, 12, c3)

	next_y += mp_bar_h + 8

	// Mana Shield bar (4-color chrome at Lv.1, silver sheen as it levels up, chromatic when specialized)
	if state.player.shield_timer > 0 && state.player.shield_hp > 0 {
		sh_col, sh_spec, sh_glow := ability_vfx_style(&state.player, state.player.shield_slot)
		bar_col := sh_col if sh_spec else lerp_color(c3, sh_col, clamp(sh_glow * 2.0, 0.0, 0.85))
		sh_ratio := clamp(state.player.shield_hp / max(state.player.shield_max_hp, 1.0), 0.0, 1.0)
		rl.DrawRectangle(hp_bar_x - 1, next_y - 1, hp_bar_w + 2, 10, c0)
		rl.DrawRectangle(hp_bar_x, next_y, i32(f32(hp_bar_w) * sh_ratio), 8, bar_col)
		next_y += 16
	}

	// Active player status debuff badge (7D row 1)
	if state.player.slowed_timer > 0 && r.sprites.hud_badges.loaded {
		bx := hp_bar_x
		by := next_y
		rl.DrawRectangle(bx, by, 20, 20, c0)
		draw_sheet_fit_box(r.sprites.hud_badges, status_badge_frame(.Slow), f32(bx + 10), f32(by + 10), 16, 16, spec_chromatic_color(.Water))
		rl.DrawRectangleLines(bx, by, 20, 20, spec_chromatic_color(.Water))
		next_y += 24
	}

	// Ensure Spire whisper clears the portrait box
	if r.sprites.hud_portrait.loaded && next_y < 102 {
		next_y = 102
	}

	// Subtle exploration cue when unclaimed Layer 1 Element Spires exist (no directional pointer)
	unclaimed_spires := 0
	unlocked_spires := 0
	for i in 0 ..< state.spire_count {
		if !state.spires[i].claimed {
			unclaimed_spires += 1
			if state.spires[i].guardian_defeated {
				unlocked_spires += 1
			}
		}
	}
	if unclaimed_spires > 0 {
		whisper: cstring
		if unlocked_spires > 0 {
			whisper = fmt.ctprintf("Unlocked Spire awaits infusion (%d active)", unclaimed_spires)
		} else {
			whisper = fmt.ctprintf("Elemental Spire resonates in the ruins (%d)", unclaimed_spires)
		}
		ww := rl.MeasureText(whisper, 14)
		rl.DrawRectangle(14, next_y, ww + 14, 22, c0)
		rl.DrawRectangleLines(14, next_y, ww + 14, 22, c2)
		rl.DrawText(whisper, 21, next_y + 4, 14, c3 if unlocked_spires > 0 else c2)
	}

	// Inter-wave gap countdown banner when the current wave's enemies have been cleared
	if wave_left == 0 {
		render_wave_gap_banner(state, p, scale)
	}

	// Bottom Skill Bar Menu (4-color chrome, specialized & magical skills break into chromatic hues)
	render_skill_bar(r, &state.player, p, scale)
}

render_wave_gap_banner :: proc(state: ^structs.Game_State, palette: Layer_Palette, scale: f32) {
	ui_w := states.ui_width(scale)
	c0 := palette_color(palette, 0, 232)
	c1 := palette_color(palette, 1, 255)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	remaining := max(f32(structs.WAVE_GAP_DURATION) - state.spawn_timer, f32(0.0))
	progress := clamp(state.spawn_timer / f32(structs.WAVE_GAP_DURATION), f32(0.0), f32(1.0))

	wave_secs := int(max(state.wave_timer, f32(0.0)))
	title := fmt.ctprintf(
		"WAVE %d CLEARED (%02d:%02d)  |  HP Full | MP Full +%.0f",
		state.wave,
		wave_secs / 60,
		wave_secs % 60,
		f32(structs.WAVE_CLEAR_MANA_GAIN),
	)
	subtitle := fmt.ctprintf("Next Wave (%d) in %.1fs", state.wave + 1, remaining)

	box_w := max(i32(430), max(rl.MeasureText(title, 18), rl.MeasureText(subtitle, 16)) + 44)
	box_h: i32 = 66
	box_x := (ui_w - box_w) / 2
	box_y: i32 = 68

	rl.DrawRectangle(box_x, box_y, box_w, box_h, c0)
	rl.DrawRectangleLines(box_x, box_y, box_w, box_h, c2)

	draw_centered_text(title, box_y + 10, 18, c3, ui_w)
	draw_centered_text(subtitle, box_y + 36, 16, c2, ui_w)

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

	scale := states.hud_ui_scale(state)
	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	Indicator_Entry :: struct {
		idx:     int,
		dist_sq: f32,
	}

	MAX_NEAREST :: 8
	nearest: [MAX_NEAREST]Indicator_Entry
	nearest_count := 0

	raw_w := f32(states.screen_width())
	raw_h := f32(states.screen_height())
	ui_w := raw_w / scale
	ui_h := raw_h / scale

	draw_indicator :: proc(state: ^structs.Game_State, idx: int, sp_ui: rl.Vector2, w, h: f32, palette: Layer_Palette) {
		center := [2]f32{w * 0.5, h * 0.5}
		delta := [2]f32{sp_ui.x - center.x, sp_ui.y - center.y}
		dist_sq := delta.x * delta.x + delta.y * delta.y
		if dist_sq < 0.001 do return

		dist := math.sqrt(dist_sq)
		dir := delta / dist
		perp := [2]f32{-dir.y, dir.x}

		margin := min(f32(30.0), min(w, h) * 0.15)
		half_x := w * 0.5 - margin
		half_y := h * 0.5 - margin

		tx := half_x / max(math.abs(dir.x), 0.0001)
		ty := half_y / max(math.abs(dir.y), 0.0001)
		edge_pos := center + dir * min(tx, ty)

		kind := state.enemies[idx].kind
		is_boss := kind == .Boss
		is_guardian := state.enemies[idx].is_spire_guardian
		is_elite := kind == .Elite_Vanguard

		color := palette_color(palette, 3, 210)
		if is_guardian && state.enemies[idx].spec_type != .None {
			color = spec_chromatic_color(state.enemies[idx].spec_type)
		} else if is_boss {
			color = BOSS_CHROMATIC_COLOR
		} else if is_elite {
			color = ELITE_CHROMATIC_COLOR
		} else if kind == .Ranged_Shooter {
			color = RANGED_CHROMATIC_COLOR
		} else {
			color = palette_color(palette, 3, 230)
		}

		tip_len: f32 = 18.0 if (is_boss || is_guardian) else (15.0 if is_elite else 12.5)
		half_w: f32 = 11.0 if (is_boss || is_guardian) else (9.0 if is_elite else 7.5)

		tip := edge_pos + dir * tip_len
		base := edge_pos - dir * (tip_len * 0.5)
		left := base - perp * half_w
		right := base + perp * half_w

		rl.DrawTriangle({tip.x, tip.y}, {left.x, left.y}, {right.x, right.y}, color)
		outline_col := palette_color(palette, 3) if (is_boss || is_elite || is_guardian) else palette_color(palette, 0, 235)
		rl.DrawTriangleLines({tip.x, tip.y}, {left.x, left.y}, {right.x, right.y}, outline_col)
	}

	for i in 0 ..< state.enemy_count {
		// Hide undiscovered Spire Guardians from edge arrows so the player must search for Spires
		if state.enemies[i].is_spire_guardian {
			s_idx := state.enemies[i].spire_idx
			if s_idx >= 0 && s_idx < state.spire_count && !state.spires[s_idx].discovered {
				continue
			}
		}

		pos := state.enemies[i].pos
		rad := state.enemies[i].radius
		sp := rl.GetWorldToScreen2D({pos.x, pos.y}, camera)
		if sp.x >= -rad && sp.x <= raw_w + rad && sp.y >= -rad && sp.y <= raw_h + rad {
			continue
		}

		if state.enemies[i].kind == .Boss || state.enemies[i].is_spire_guardian {
			draw_indicator(state, i, {sp.x / scale, sp.y / scale}, ui_w, ui_h, palette)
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
		draw_indicator(state, idx, {sp.x / scale, sp.y / scale}, ui_w, ui_h, palette)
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

// 4-color UI chrome color per category (all unspecialized abilities remain grounded in the 4-color world)
category_ui_accent :: proc(cat: structs.Ability_Category, palette: Layer_Palette) -> rl.Color {
	switch cat {
	case .None:
		return palette_color(palette, 2)
	case .Physical:
		return palette_color(palette, 3) // Stark bone/steel
	case .Magical:
		return lerp_color(palette_color(palette, 2), palette_color(palette, 3), 0.55) // Pale silver-stone
	case .Utility:
		return palette_color(palette, 2) // Weathered stone
	}
	return palette_color(palette, 2)
}

draw_ability_icon :: proc(r: ^Renderer, id: structs.Ability_Id, cx, cy: i32, accent, bone: rl.Color, box_size: f32 = 34.0) {
	if sheet, frame, ok := ability_icon_sheet_frame(&r.sprites, id); ok {
		icon_tint := lerp_color(bone, accent, 0.55)
		draw_sheet_fit_box(sheet, frame, f32(cx), f32(cy), box_size, box_size, icon_tint)
		return
	}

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

render_skill_bar :: proc(r: ^Renderer, player: ^structs.Player, palette: Layer_Palette, scale: f32) {
	count := player.ability_count
	if count <= 0 do return

	c0 := palette_color(palette, 0, 232)
	c1 := palette_color(palette, 1, 255)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	slot_size: i32 = 64
	slot_gap: i32 = 14
	total_w := i32(count) * slot_size + i32(count - 1) * slot_gap
	start_x := (states.ui_width(scale) - total_w) / 2
	bar_y: i32 = states.ui_height(scale) - slot_size - 22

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

		// Unspecialized Lv.1 stays strictly 4-color chrome; leveling adds a subtle silver-tinted sheen;
		// only specialized abilities break into full chromatic elemental color.
		vfx_col, is_specialized, glow := ability_vfx_style(player, i)
		silver_mix := clamp(glow * 2.2, f32(0.0), f32(0.85))
		accent := vfx_col if is_specialized else lerp_color(c2, vfx_col, silver_mix)
		border_col := vfx_col if is_specialized else lerp_color(c2, vfx_col, silver_mix)

		// Slot background
		rl.DrawRectangle(sx, sy, slot_size, slot_size, c1)

		// Draw ability pixel icon in slot center (7A / 7B with vector fallback)
		draw_ability_icon(r, ability.id, sx + slot_size / 2, sy + slot_size / 2 - 4, accent, c3, 38.0)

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

		// Dim slot slightly if the player lacks mana to cast this ability
		mana_cost := abilities.ABILITY_DEFS[ability.id].mana_cost
		lacks_mana := mana_cost > 0 && player.mana < mana_cost
		if lacks_mana {
			rl.DrawRectangle(sx, sy, slot_size, slot_size, palette_color(palette, 0, 115))
		}

		// Slot border
		rl.DrawRectangleLines(sx, sy, slot_size, slot_size, c1 if lacks_mana else border_col)

		// Mana cost badge at bottom-left for mana-using skills
		if mana_cost > 0 {
			mp_str := fmt.ctprintf("%.0fM", mana_cost)
			mp_w := rl.MeasureText(mp_str, 11)
			mp_col := lerp_color(c3, {148, 212, 255, 255}, 0.50) if !lacks_mana else c2
			rl.DrawRectangle(sx + 2, sy + slot_size - 21, mp_w + 4, 13, c0)
			rl.DrawText(mp_str, sx + 4, sy + slot_size - 20, 11, mp_col)
		}

		// Level badge at bottom-right
		lvl_str := fmt.ctprintf("Lv.%d", ability.level)
		lvl_w := rl.MeasureText(lvl_str, 12)
		rl.DrawRectangle(sx + slot_size - lvl_w - 6, sy + slot_size - 21, lvl_w + 4, 13, c0)
		rl.DrawText(lvl_str, sx + slot_size - lvl_w - 4, sy + slot_size - 20, 12, c3)

		// Slot key number at top-left, element badge (if specialized), and upgrade focus badge at top-right
		key_str := fmt.ctprintf("%d", i + 1)
		rl.DrawText(key_str, sx + 4, sy + 3, 12, c3)

		if ability.spec_type != .None {
			if elem_frame, ok := element_badge_frame(ability.spec_type); ok && r.sprites.hud_badges.loaded {
				draw_sheet_fit_box(
					r.sprites.hud_badges,
					elem_frame,
					f32(sx + 24),
					f32(sy + 10),
					14.0,
					14.0,
					spec_chromatic_color(ability.spec_type),
				)
			}
		}

		if r.sprites.hud_focus.loaded {
			draw_sheet_fit_box(
				r.sprites.hud_focus,
				focus_badge_frame(ability.upgrade_focus),
				f32(sx + slot_size - 10),
				f32(sy + 10),
				14.0,
				14.0,
				accent,
			)
		} else {
			focus_short := upgrade_focus_short(ability.upgrade_focus)
			fw := rl.MeasureText(focus_short, 10)
			rl.DrawText(focus_short, sx + slot_size - fw - 4, sy + 4, 10, accent)
		}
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

render_upgrade_select :: proc(r: ^Renderer, state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 215)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	// Dark charcoal veil over paused combat (raw window pixels so edges never show seams)
	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), c0)

	scale := states.upgrade_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	slot := state.upgrade_select_slot
	if slot < 0 || slot >= state.player.ability_count do return

	ability := state.player.abilities[slot]
	def := abilities.ABILITY_DEFS[ability.id]
	vfx_col, is_specialized, glow := ability_vfx_style(&state.player, slot)
	accent := vfx_col if is_specialized else lerp_color(c3, vfx_col, clamp(glow * 1.6, 0.0, 0.75))

	draw_centered_text(
		fmt.ctprintf("%s REACHED LEVEL %d!", def.name, ability.level),
		y_off + 160,
		36,
		accent,
		ui_w,
	)
	draw_centered_text(
		"Choose what future level-ups will improve:",
		y_off + 212,
		20,
		c2,
		ui_w,
	)

	options, count := states.get_ability_focus_options(ability.id)
	for i in 0 ..< count {
		f := options[i]
		rect := states.upgrade_option_rect(i, count, scale)
		is_cursor := state.upgrade_select_cursor == i
		is_current := ability.upgrade_focus == f

		bg := c1 if is_cursor else palette_color(palette, 0, 240)
		border := c3 if is_cursor else (accent if is_current else c2)
		rl.DrawRectangleRec(rect, bg)
		rl.DrawRectangleLinesEx(rect, 3.0 if is_cursor else 1.5, border)

		rx := i32(rect.x)
		ry := i32(rect.y)
		if r.sprites.hud_focus.loaded {
			draw_sheet_fit_box(
				r.sprites.hud_focus,
				focus_badge_frame(f),
				rect.x + rect.width - 24.0,
				rect.y + 24.0,
				24.0,
				24.0,
				c3 if is_cursor else accent,
			)
		}
		rl.DrawText(fmt.ctprintf("[%d] %s", i + 1, upgrade_focus_name(f)), rx + 14, ry + 16, 18, c3)
		rl.DrawText(upgrade_focus_desc(ability.id, f), rx + 14, ry + 54, 14, c2)
		rl.DrawText(fmt.ctprintf("Current Ranks: %d", ability.focus_ranks[f]), rx + 14, ry + 94, 13, accent)
	}

	draw_centered_text(
		"A/D or Arrows = Select | 1-4 / ENTER / Click = Confirm",
		ui_h - 56,
		18,
		c2,
		ui_w,
	)
}

draw_centered_text :: proc(text: cstring, y: i32, font_size: i32, color: rl.Color, container_w: i32) {
	w := rl.MeasureText(text, font_size)
	rl.DrawText(text, (container_w - w) / 2, y, font_size, color)
}

render_menu :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 140)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), c0)

	scale := states.menu_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	draw_centered_text("PROJECT DESCENT", y_off + 180, 56, c3, ui_w)
	draw_centered_text("Action Roguelike Prototype", y_off + 250, 22, c2, ui_w)

	options := [4]cstring{"START RUN", "BEST RUNS", "SETTINGS", "QUIT"}
	for i in 0 ..< len(options) {
		selected := state.menu_selection == i
		label := fmt.ctprintf("> %s <", options[i]) if selected else options[i]
		color := c3 if selected else c2
		draw_centered_text(label, y_off + 324 + i32(i) * 46, 28, color, ui_w)
	}

	draw_centered_text(
		"W/S or Arrow Keys = Select | ENTER / SPACE = Confirm | F11 = Fullscreen",
		ui_h - 48,
		18,
		c2,
		ui_w,
	)
}

render_runs :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 205)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), c0)

	scale := states.runs_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	draw_centered_text("BEST RUNS", y_off + 120, 48, c3, ui_w)
	draw_centered_text("Top 3 Deepest Efforts", y_off + 176, 18, c2, ui_w)

	row_w: i32 = 480
	row_h: i32 = 82
	row_gap: i32 = 16
	row_x := (ui_w - row_w) / 2
	start_y := y_off + 225

	for i in 0 ..< structs.MAX_TOP_RUNS {
		ry := start_y + i32(i) * (row_h + row_gap)
		has_run := i < state.top_run_count

		rl.DrawRectangle(row_x, ry, row_w, row_h, c1 if has_run else palette_color(palette, 0, 240))
		rl.DrawRectangleLines(row_x, ry, row_w, row_h, c3 if (has_run && i == 0) else c2)

		rank_str := fmt.ctprintf("#%d", i + 1)
		rl.DrawText(rank_str, row_x + 20, ry + 26, 28, c3 if has_run else c2)

		if has_run {
			rec := state.top_runs[i]
			wave_str := fmt.ctprintf("WAVE %d", rec.wave)
			pct_str := fmt.ctprintf("%.0f%% Complete", rec.wave_completion)
			rl.DrawText(wave_str, row_x + 86, ry + 16, 24, c3)
			pct_w := rl.MeasureText(pct_str, 18)
			rl.DrawText(pct_str, row_x + row_w - pct_w - 22, ry + 20, 18, c2)

			// Completion progress bar for the wave that ended the run
			bar_x := row_x + 86
			bar_y := ry + 52
			bar_w := row_w - 108
			bar_h: i32 = 10
			ratio := clamp(rec.wave_completion / 100.0, f32(0.0), f32(1.0))
			rl.DrawRectangle(bar_x, bar_y, bar_w, bar_h, c0)
			rl.DrawRectangle(bar_x, bar_y, i32(f32(bar_w) * ratio), bar_h, c3 if i == 0 else c2)
			rl.DrawRectangleLines(bar_x, bar_y, bar_w, bar_h, c2)
		} else {
			rl.DrawText("--- No run recorded yet ---", row_x + 86, ry + 30, 18, c2)
		}
	}

	back_rect := states.runs_back_btn_rect(scale)
	rl.DrawRectangleRec(back_rect, c1)
	rl.DrawRectangleLinesEx(back_rect, 2.0, c3)
	back_label: cstring = "> BACK <"
	bw := rl.MeasureText(back_label, 22)
	rl.DrawText(
		back_label,
		i32(back_rect.x) + (i32(back_rect.width) - bw) / 2,
		i32(back_rect.y) + 12,
		22,
		c3,
	)

	draw_centered_text(
		"ENTER / SPACE / ESC / Click = Back to Menu",
		ui_h - 48,
		18,
		c2,
		ui_w,
	)
}

render_settings :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 205)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), c0)

	scale := states.settings_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	draw_centered_text("SETTINGS", y_off + 190, 48, c3, ui_w)

	// Row 0: Fullscreen Yes/No
	fs_rect := states.settings_row_rect(0, scale)
	fs_sel := state.settings_selection == 0
	rl.DrawRectangleRec(fs_rect, c1 if fs_sel else palette_color(palette, 0, 240))
	rl.DrawRectangleLinesEx(fs_rect, 2.5 if fs_sel else 1.5, c3 if fs_sel else c2)

	fs_rx := i32(fs_rect.x)
	fs_ry := i32(fs_rect.y)
	rl.DrawText("FULLSCREEN", fs_rx + 22, fs_ry + 15, 24, c3 if fs_sel else c2)

	val_str: cstring = "< YES >" if state.settings.fullscreen else "< NO >"
	val_w := rl.MeasureText(val_str, 24)
	rl.DrawText(val_str, fs_rx + i32(fs_rect.width) - val_w - 22, fs_ry + 15, 24, c3 if (fs_sel || state.settings.fullscreen) else c2)

	// Row 1: UI Scale (50% - 150%, 10% increments)
	scale_rect := states.settings_row_rect(1, scale)
	scale_sel := state.settings_selection == 1
	rl.DrawRectangleRec(scale_rect, c1 if scale_sel else palette_color(palette, 0, 240))
	rl.DrawRectangleLinesEx(scale_rect, 2.5 if scale_sel else 1.5, c3 if scale_sel else c2)

	scale_rx := i32(scale_rect.x)
	scale_ry := i32(scale_rect.y)
	rl.DrawText("UI SCALE", scale_rx + 22, scale_ry + 15, 24, c3 if scale_sel else c2)

	scale_pct := states.ui_scale_percent(state)
	dec_rect := states.settings_scale_dec_rect(scale)
	inc_rect := states.settings_scale_inc_rect(scale)
	can_dec := scale_pct > structs.UI_SCALE_MIN
	can_inc := scale_pct < structs.UI_SCALE_MAX

	rl.DrawRectangleRec(dec_rect, palette_color(palette, 0, 220))
	rl.DrawRectangleLinesEx(dec_rect, 1.5, (c3 if scale_sel else c2) if can_dec else c1)
	dec_w := rl.MeasureText("<", 24)
	rl.DrawText("<", i32(dec_rect.x) + (i32(dec_rect.width) - dec_w) / 2, i32(dec_rect.y) + 7, 24, (c3 if scale_sel else c2) if can_dec else c1)

	rl.DrawRectangleRec(inc_rect, palette_color(palette, 0, 220))
	rl.DrawRectangleLinesEx(inc_rect, 1.5, (c3 if scale_sel else c2) if can_inc else c1)
	inc_w := rl.MeasureText(">", 24)
	rl.DrawText(">", i32(inc_rect.x) + (i32(inc_rect.width) - inc_w) / 2, i32(inc_rect.y) + 7, 24, (c3 if scale_sel else c2) if can_inc else c1)

	pct_str := fmt.ctprintf("%d%%", scale_pct)
	pct_w := rl.MeasureText(pct_str, 24)
	mid_left := dec_rect.x + dec_rect.width
	mid_w := inc_rect.x - mid_left
	rl.DrawText(pct_str, i32(mid_left) + (i32(mid_w) - pct_w) / 2, scale_ry + 15, 24, c3 if scale_sel else c2)

	// Row 2: Back
	back_rect := states.settings_row_rect(2, scale)
	back_sel := state.settings_selection == 2
	rl.DrawRectangleRec(back_rect, c1 if back_sel else palette_color(palette, 0, 240))
	rl.DrawRectangleLinesEx(back_rect, 2.5 if back_sel else 1.5, c3 if back_sel else c2)

	back_label: cstring = "> BACK <" if back_sel else "BACK"
	back_w := rl.MeasureText(back_label, 24)
	rl.DrawText(
		back_label,
		i32(back_rect.x) + (i32(back_rect.width) - back_w) / 2,
		i32(back_rect.y) + 15,
		24,
		c3 if back_sel else c2,
	)

	draw_centered_text(
		"TAB / W/S = Select | A/D = Adjust | ENTER / Click = Activate | ESC = Back",
		ui_h - 48,
		18,
		c2,
		ui_w,
	)
}

render_loadout_select :: proc(r: ^Renderer, state: ^structs.Game_State, palette: Layer_Palette) {
	scale := states.loadout_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	c0 := palette_color(palette, 0, 240)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	draw_centered_text("CHOOSE YOUR STARTING 3 ABILITIES", y_off + 22, 32, c3, ui_w)
	draw_centered_text(
		fmt.ctprintf("Selected: %d / %d  (All abilities start unspecialized)", state.selected_loadout_count, structs.STARTING_ABILITY_COUNT),
		y_off + 58,
		16,
		c2,
		ui_w,
	)

	// Top 3 Loadout Preview Slots
	slot_w: i32 = 240
	slot_h: i32 = 64
	slot_gap: i32 = 24
	slots_total_w := i32(structs.STARTING_ABILITY_COUNT) * slot_w + i32(structs.STARTING_ABILITY_COUNT - 1) * slot_gap
	slots_start_x := (ui_w - slots_total_w) / 2
	slots_y: i32 = y_off + 90

	for i in 0 ..< structs.STARTING_ABILITY_COUNT {
		sx := slots_start_x + i32(i) * (slot_w + slot_gap)
		id := state.selected_loadout[i] if i < state.selected_loadout_count else .None

		rl.DrawRectangle(sx, slots_y, slot_w, slot_h, c0)
		if id != .None {
			def := abilities.ABILITY_DEFS[id]
			accent := category_ui_accent(def.category, palette)
			rl.DrawRectangleLines(sx, slots_y, slot_w, slot_h, accent)
			draw_ability_icon(r, id, sx + 30, slots_y + slot_h / 2, accent, c3, 38.0)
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
		header := states.loadout_col_header_rect(col, scale)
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
			rect := states.loadout_card_rect_for_col_row(col, row, scale)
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
			draw_ability_icon(r, id, rx + 26, ry + i32(rect.height) / 2, cat_col, c3, 34.0)

			rl.DrawText(def.name, rx + 52, ry + 8, 17, c3)
			cost_line := fmt.ctprintf("CD %.2fs  |  %.0f MP", def.cooldown_time, def.mana_cost) if def.mana_cost > 0 else fmt.ctprintf("CD %.2fs", def.cooldown_time)
			rl.DrawText(cost_line, rx + 52, ry + 27, 11, cat_col)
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
	btn := states.loadout_start_btn_rect(scale)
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
		ui_h - 36,
		16,
		c2,
		ui_w,
	)
}

render_pause :: proc(state: ^structs.Game_State, palette: Layer_Palette) {
	c0 := palette_color(palette, 0, 200)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	// Dark charcoal veil over paused world
	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), c0)

	scale := states.menu_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	draw_centered_text("PAUSED", y_off + 190, 48, c3, ui_w)

	options := [4]cstring{"RESUME", "SETTINGS", "RESTART RUN", "MAIN MENU"}
	for i in 0 ..< len(options) {
		selected := state.pause_selection == i
		label := fmt.ctprintf("> %s <", options[i]) if selected else options[i]
		color := c3 if selected else c2
		draw_centered_text(label, y_off + 296 + i32(i) * 44, 26, color, ui_w)
	}

	draw_centered_text(
		"W/S or Arrow Keys = Select | ENTER / SPACE = Confirm | ESC / P = Resume",
		ui_h - 48,
		18,
		c2,
		ui_w,
	)
}

render_spire_select :: proc(r: ^Renderer, state: ^structs.Game_State, palette: Layer_Palette) {
	s_idx := state.active_spire_idx
	if s_idx < 0 || s_idx >= state.spire_count do return

	spire := state.spires[s_idx]
	elem := spire.element
	elem_col := spec_chromatic_color(elem)
	elem_label := spec_name(elem)

	c0 := palette_color(palette, 0, 220)
	c1 := palette_color(palette, 1, 245)
	c2 := palette_color(palette, 2, 255)
	c3 := palette_color(palette, 3, 255)

	rl.DrawRectangle(0, 0, states.screen_width(), states.screen_height(), c0)

	scale := states.spire_ui_scale(state)
	ui_w := states.ui_width(scale)
	ui_h := states.ui_height(scale)
	y_off := states.ui_offset_y(scale)

	rl.BeginMode2D(states.ui_camera(scale))
	defer rl.EndMode2D()

	spire_title := fmt.ctprintf("%s ELEMENT SPIRE", elem_label)
	draw_centered_text(spire_title, y_off + 140, 40, elem_col, ui_w)
	if elem_frame, ok := element_badge_frame(elem); ok && r.sprites.hud_badges.loaded {
		title_w := rl.MeasureText(spire_title, 40)
		badge_x := f32((ui_w - title_w) / 2 - 26)
		draw_sheet_fit_box(r.sprites.hud_badges, elem_frame, badge_x, f32(y_off + 158), 32.0, 32.0, elem_col)
	}
	draw_centered_text(spec_summary(elem), y_off + 192, 18, c3, ui_w)
	draw_centered_text("Choose an eligible ability to infuse:", y_off + 232, 18, c2, ui_w)

	count := state.player.ability_count
	for i in 0 ..< count {
		ab := state.player.abilities[i]
		def := abilities.ABILITY_DEFS[ab.id]
		rect := states.spire_ability_card_rect(i, count, scale)
		is_cursor := state.spire_select_cursor == i
		eligible := abilities.can_accept_specialization(ab.id, elem)
		can_afford := eligible && (ab.spec_type == .None || ab.level > 1)

		bg := c1 if (is_cursor && can_afford) else palette_color(palette, 0, 240)
		border := elem_col if (is_cursor && can_afford) else (c2 if can_afford else c1)
		rl.DrawRectangleRec(rect, bg)
		rl.DrawRectangleLinesEx(rect, 3.0 if is_cursor else 1.5, border)

		rx := i32(rect.x)
		ry := i32(rect.y)

		icon_accent := elem_col if can_afford else c1
		draw_ability_icon(r, ab.id, rx + 28, ry + 32, icon_accent, c3 if eligible else c2, 36.0)

		if ab.spec_type != .None {
			if cur_ef, ok := element_badge_frame(ab.spec_type); ok && r.sprites.hud_badges.loaded {
				draw_sheet_fit_box(
					r.sprites.hud_badges,
					cur_ef,
					rect.x + rect.width - 18.0,
					rect.y + 20.0,
					18.0,
					18.0,
					spec_chromatic_color(ab.spec_type),
				)
			}
		}

		rl.DrawText(fmt.ctprintf("[%d] %s", i + 1, def.name), rx + 54, ry + 14, 18, c3 if eligible else c2)
		cur_spec_str := fmt.ctprintf("Lv.%d | %s", ab.level, spec_name(ab.spec_type)) if ab.spec_type != .None else fmt.ctprintf("Lv.%d | Unspecialized", ab.level)
		rl.DrawText(cur_spec_str, rx + 54, ry + 38, 13, spec_chromatic_color(ab.spec_type) if ab.spec_type != .None else c2)

		preview_line := ability_spec_preview(ab.id, elem)
		rl.DrawText(preview_line, rx + 14, ry + 68, 12, c3 if eligible else c2)

		status_line: cstring
		status_col := elem_col
		if !eligible {
			status_line = "Cannot take basic elements"
			status_col = c2
		} else if ab.spec_type == .None {
			status_line = fmt.ctprintf("FREE -> Infuse %s (Tier 1)", elem_label)
		} else if ab.level <= 1 {
			status_line = "Requires Lv. 2+ to pay 1 level"
			status_col = c2
		} else if ab.spec_type == elem {
			status_line = fmt.ctprintf("Cost: 1 Level -> Tier %d", ab.spec_tier + 1)
		} else {
			status_line = fmt.ctprintf("Cost: 1 Level -> Overwrite %s", elem_label)
		}
		rl.DrawText(status_line, rx + 14, ry + 104, 14, status_col)
	}

	draw_centered_text(
		"A/D or Arrows = Select | 1-3 / ENTER / Click = Infuse | ESC = Leave Spire",
		ui_h - 56,
		18,
		c2,
		ui_w,
	)
}
