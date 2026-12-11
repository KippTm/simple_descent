package render

import rl "vendor:raylib"
import "../structs"

// -----------------------------------------------------------------------------
// Sprite Bank & Grid Sheet Helpers (art/cleaned_sheets/*/sheet_clean.png)
// -----------------------------------------------------------------------------

Sprite_Sheet :: struct {
	tex:    rl.Texture2D,
	cols:   int,
	rows:   int,
	count:  int,
	cell_w: f32,
	cell_h: f32,
	pad:    f32,
	loaded: bool,
}

Sprite_Bank :: struct {
	// Sheet 1: Seamless 256x256 4-tone ground tiles
	ground_a: Sprite_Sheet, // 1A: Cracked stone & packed ash
	ground_b: Sprite_Sheet, // 1B: Heavy fractures & potholes

	// Sheet 2: Static environmental props
	props_small_mid: Sprite_Sheet, // 2A (7x2, 14 frames): 0..6 clutter, 7..13 mid props
	props_large:     Sprite_Sheet, // 2B (5x1, 5 frames): 0..1 dead trees, 2..3 crags, 4 ruin arch

	// Sheet 3: Element Spires
	spires_anchor:  Sprite_Sheet, // 3A (3x1, 3 frames): 0=sealed, 1=unlocked, 2=ruined stump
	spires_deplete: Sprite_Sheet, // 3B (3x1, 3 frames): 0=split, 1=crumble, 2=collapse

	// Sheet 4: Capeless Protagonist & Held Weapons
	player_idle:      Sprite_Sheet, // 4A (3x1, 3 frames): 0=side, 1=down, 2=up
	player_walk_side: Sprite_Sheet, // 4B (4x1, 4 frames): walk right
	player_walk_ud:   Sprite_Sheet, // 4C (4x2, 8 frames): 0..3 down, 4..7 up
	player_combat:    Sprite_Sheet, // 4D (6x2, 12 frames): row 0 melee (S/D/U), row 1 cast (S/D/U)
	player_dash_hurt: Sprite_Sheet, // 4E (4x2, 7 frames): 0..2 dash (S/D/U), 3=hurt, 4..6=death
	player_weapons:   Sprite_Sheet, // 4F (4x3, 12 frames): row 0 sword, row 1 wand, row 2 dagger

	// Sheet 5: Enemy Bestiary & Spire Guardians
	enemy_chaser:           Sprite_Sheet, // 5A   (6x1, 6 frames): 0..3 walk, 4..5 swipe
	enemy_stalker:          Sprite_Sheet, // 5B   (6x1, 6 frames): 0..3 sprint, 4..5 pounce
	enemy_shooter:          Sprite_Sheet, // 5C-1 (6x1, 6 frames): 0..1 hover, 2..5 glide
	enemy_shooter_cast:     Sprite_Sheet, // 5C-2 (2x1, 2 frames): 0=raise staff, 1=release
	enemy_brute:            Sprite_Sheet, // 5D   (6x1, 6 frames): 0..3 march, 4..5 smash
	enemy_vanguard:         Sprite_Sheet, // 5E-1 (6x1, 6 frames): 0..1 idle, 2..5 stride
	enemy_vanguard_cleave:  Sprite_Sheet, // 5E-2 (2x1, 2 frames): 0=windup, 1=cleave
	enemy_boss:             Sprite_Sheet, // 5F-1 (6x1, 6 frames): 0..1 idle, 2..5 march
	enemy_boss_special:     Sprite_Sheet, // 5F-2 (3x2, 6 frames): 0..2 volley, 3..5 death
	enemy_guardian:         Sprite_Sheet, // 5G-1 (6x1, 6 frames): 0..1 idle, 2..5 march
	enemy_guardian_special: Sprite_Sheet, // 5G-2 (5x2, 8 frames): 0..2 cast, 3..4 dash, 5..7 death

	// Sheet 6: Physical Projectiles
	knife_spin: Sprite_Sheet, // 6 (4x1, 4 frames): spinning Returning_Knife

	// Sheets 7 & 8: HUD Icons, Badges & Portrait
	hud_icons_a:  Sprite_Sheet, // 7A (3x2, 6 frames): Sweep, Stab, Reflect, Knife_Throw, Lunge, Dash
	hud_icons_b:  Sprite_Sheet, // 7B (3x2, 6 frames): Mana_Bolt, Mana_Shield, Mana_Nova, Mana_Orb, Haste, Mend
	hud_focus:    Sprite_Sheet, // 7C (4x1, 4 frames): Damage, Range, Duration, Projectiles
	hud_badges:   Sprite_Sheet, // 7D (7x2, 12 frames): 0..6 elements, 7..11 statuses
	hud_portrait: Sprite_Sheet, // 8  (2x1, 2 frames): 0=normal, 1=low-HP battered
}

// Transparent gutter added around every cell of multi-frame sheets so GPU mipmaps
// never bleed across adjacent sprite frames when downscaling with trilinear filtering.
SHEET_CELL_PAD :: 8

load_sprite_sheet :: proc(path: cstring, cols, rows, count: int) -> Sprite_Sheet {
	c := max(cols, 1)
	r := max(rows, 1)
	n := max(count, 1)
	if !rl.IsWindowReady() || !rl.FileExists(path) {
		return Sprite_Sheet{cols = c, rows = r, count = n}
	}

	img := rl.LoadImage(path)
	if img.data == nil || img.width <= 0 || img.height <= 0 {
		return Sprite_Sheet{cols = c, rows = r, count = n}
	}
	defer rl.UnloadImage(img)

	cell_w := img.width / i32(c)
	cell_h := img.height / i32(r)
	tex: rl.Texture2D
	pad_px: i32 = 0

	if (c > 1 || r > 1) && (img.format == .UNCOMPRESSED_R8G8B8A8 || img.format == .UNCOMPRESSED_R8G8B8) {
		pad_px = SHEET_CELL_PAD
		stride_w := cell_w + pad_px * 2
		stride_h := cell_h + pad_px * 2
		dst_w := stride_w * i32(c)
		dst_h := stride_h * i32(r)
		padded := rl.GenImageColor(dst_w, dst_h, {0, 0, 0, 0})
		defer rl.UnloadImage(padded)

		dst_pixels := ([^][4]u8)(padded.data)
		src_w := img.width

		for row in 0 ..< r {
			for col in 0 ..< c {
				src_x0 := i32(col) * cell_w
				src_y0 := i32(row) * cell_h
				dst_x0 := i32(col) * stride_w + pad_px
				dst_y0 := i32(row) * stride_h + pad_px

				if img.format == .UNCOMPRESSED_R8G8B8A8 {
					src_pixels := ([^][4]u8)(img.data)
					for y in 0 ..< cell_h {
						s_row := (src_y0 + y) * src_w + src_x0
						d_row := (dst_y0 + y) * dst_w + dst_x0
						for x in 0 ..< cell_w {
							dst_pixels[d_row + x] = src_pixels[s_row + x]
						}
					}
				} else {
					src_pixels := ([^][3]u8)(img.data)
					for y in 0 ..< cell_h {
						s_row := (src_y0 + y) * src_w + src_x0
						d_row := (dst_y0 + y) * dst_w + dst_x0
						for x in 0 ..< cell_w {
							rgb := src_pixels[s_row + x]
							dst_pixels[d_row + x] = {rgb[0], rgb[1], rgb[2], 255}
						}
					}
				}
			}
		}
		tex = rl.LoadTextureFromImage(padded)
	} else {
		tex = rl.LoadTextureFromImage(img)
	}

	if tex.id == 0 {
		return Sprite_Sheet{cols = c, rows = r, count = n}
	}

	// Generate mipmaps + trilinear filtering so high-detail 100-270px sheets downscale smoothly
	// without Nyquist aliasing/grain; palette_swap.fs snaps each pixel back to the 4 layer colors.
	rl.GenTextureMipmaps(&tex)
	rl.SetTextureFilter(tex, .TRILINEAR)
	rl.SetTextureWrap(tex, .CLAMP)

	return Sprite_Sheet{
		tex    = tex,
		cols   = c,
		rows   = r,
		count  = n,
		cell_w = f32(cell_w),
		cell_h = f32(cell_h),
		pad    = f32(pad_px),
		loaded = true,
	}
}

unload_sprite_sheet :: proc(sheet: ^Sprite_Sheet) {
	if sheet.loaded && sheet.tex.id != 0 {
		rl.UnloadTexture(sheet.tex)
	}
	sheet^ = {}
}

init_sprite_bank :: proc() -> Sprite_Bank {
	b: Sprite_Bank
	if !rl.IsWindowReady() {
		return b
	}

	b.ground_a = load_sprite_sheet("art/cleaned_sheets/1A/sheet_clean.png", 1, 1, 1)
	b.ground_b = load_sprite_sheet("art/cleaned_sheets/1B/sheet_clean.png", 1, 1, 1)
	if b.ground_a.loaded do rl.SetTextureWrap(b.ground_a.tex, .REPEAT)
	if b.ground_b.loaded do rl.SetTextureWrap(b.ground_b.tex, .REPEAT)

	b.props_small_mid = load_sprite_sheet("art/cleaned_sheets/2A/sheet_clean.png", 7, 2, 14)
	b.props_large     = load_sprite_sheet("art/cleaned_sheets/2B/sheet_clean.png", 5, 1, 5)

	b.spires_anchor  = load_sprite_sheet("art/cleaned_sheets/3A/sheet_clean.png", 3, 1, 3)
	b.spires_deplete = load_sprite_sheet("art/cleaned_sheets/3B/sheet_clean.png", 3, 1, 3)

	b.player_idle      = load_sprite_sheet("art/cleaned_sheets/4A/sheet_clean.png", 3, 1, 3)
	b.player_walk_side = load_sprite_sheet("art/cleaned_sheets/4B/sheet_clean.png", 4, 1, 4)
	b.player_walk_ud   = load_sprite_sheet("art/cleaned_sheets/4C/sheet_clean.png", 4, 2, 8)
	b.player_combat    = load_sprite_sheet("art/cleaned_sheets/4D/sheet_clean.png", 6, 2, 12)
	b.player_dash_hurt = load_sprite_sheet("art/cleaned_sheets/4E/sheet_clean.png", 4, 2, 7)
	b.player_weapons   = load_sprite_sheet("art/cleaned_sheets/4F/sheet_clean.png", 4, 3, 12)

	b.enemy_chaser           = load_sprite_sheet("art/cleaned_sheets/5A/sheet_clean.png", 6, 1, 6)
	b.enemy_stalker          = load_sprite_sheet("art/cleaned_sheets/5B/sheet_clean.png", 6, 1, 6)
	b.enemy_shooter          = load_sprite_sheet("art/cleaned_sheets/5C-1/sheet_clean.png", 6, 1, 6)
	b.enemy_shooter_cast     = load_sprite_sheet("art/cleaned_sheets/5C-2/sheet_clean.png", 2, 1, 2)
	b.enemy_brute            = load_sprite_sheet("art/cleaned_sheets/5D/sheet_clean.png", 6, 1, 6)
	b.enemy_vanguard         = load_sprite_sheet("art/cleaned_sheets/5E-1/sheet_clean.png", 6, 1, 6)
	b.enemy_vanguard_cleave  = load_sprite_sheet("art/cleaned_sheets/5E-2/sheet_clean.png", 2, 1, 2)
	b.enemy_boss             = load_sprite_sheet("art/cleaned_sheets/5F-1/sheet_clean.png", 6, 1, 6)
	b.enemy_boss_special     = load_sprite_sheet("art/cleaned_sheets/5F-2/sheet_clean.png", 3, 2, 6)
	b.enemy_guardian         = load_sprite_sheet("art/cleaned_sheets/5G-1/sheet_clean.png", 6, 1, 6)
	b.enemy_guardian_special = load_sprite_sheet("art/cleaned_sheets/5G-2/sheet_clean.png", 5, 2, 8)

	b.knife_spin = load_sprite_sheet("art/cleaned_sheets/6/sheet_clean.png", 4, 1, 4)

	b.hud_icons_a  = load_sprite_sheet("art/cleaned_sheets/7A/sheet_clean.png", 3, 2, 6)
	b.hud_icons_b  = load_sprite_sheet("art/cleaned_sheets/7B/sheet_clean.png", 3, 2, 6)
	b.hud_focus    = load_sprite_sheet("art/cleaned_sheets/7C/sheet_clean.png", 4, 1, 4)
	b.hud_badges   = load_sprite_sheet("art/cleaned_sheets/7D/sheet_clean.png", 7, 2, 12)
	b.hud_portrait = load_sprite_sheet("art/cleaned_sheets/8/sheet_clean.png", 2, 1, 2)

	return b
}

destroy_sprite_bank :: proc(b: ^Sprite_Bank) {
	unload_sprite_sheet(&b.ground_a)
	unload_sprite_sheet(&b.ground_b)
	unload_sprite_sheet(&b.props_small_mid)
	unload_sprite_sheet(&b.props_large)
	unload_sprite_sheet(&b.spires_anchor)
	unload_sprite_sheet(&b.spires_deplete)
	unload_sprite_sheet(&b.player_idle)
	unload_sprite_sheet(&b.player_walk_side)
	unload_sprite_sheet(&b.player_walk_ud)
	unload_sprite_sheet(&b.player_combat)
	unload_sprite_sheet(&b.player_dash_hurt)
	unload_sprite_sheet(&b.player_weapons)
	unload_sprite_sheet(&b.enemy_chaser)
	unload_sprite_sheet(&b.enemy_stalker)
	unload_sprite_sheet(&b.enemy_shooter)
	unload_sprite_sheet(&b.enemy_shooter_cast)
	unload_sprite_sheet(&b.enemy_brute)
	unload_sprite_sheet(&b.enemy_vanguard)
	unload_sprite_sheet(&b.enemy_vanguard_cleave)
	unload_sprite_sheet(&b.enemy_boss)
	unload_sprite_sheet(&b.enemy_boss_special)
	unload_sprite_sheet(&b.enemy_guardian)
	unload_sprite_sheet(&b.enemy_guardian_special)
	unload_sprite_sheet(&b.knife_spin)
	unload_sprite_sheet(&b.hud_icons_a)
	unload_sprite_sheet(&b.hud_icons_b)
	unload_sprite_sheet(&b.hud_focus)
	unload_sprite_sheet(&b.hud_badges)
	unload_sprite_sheet(&b.hud_portrait)
}

sheet_frame_rect :: #force_inline proc(sheet: Sprite_Sheet, frame: int, flip_x: bool = false) -> (rl.Rectangle, f32, f32) {
	idx := clamp(frame, 0, max(sheet.count - 1, 0))
	col := idx % sheet.cols
	row := idx / sheet.cols
	stride_w := sheet.cell_w + sheet.pad * 2.0
	stride_h := sheet.cell_h + sheet.pad * 2.0
	src := rl.Rectangle{
		f32(col) * stride_w + sheet.pad,
		f32(row) * stride_h + sheet.pad,
		-sheet.cell_w if flip_x else sheet.cell_w,
		sheet.cell_h,
	}
	return src, sheet.cell_w, sheet.cell_h
}

// Draw a sprite frame normalized to `target_h` world units, anchored at bottom-center `(0.5, anchor_y)`.
draw_sheet_grounded :: proc(
	sheet: Sprite_Sheet,
	frame: int,
	anchor_pos: [2]f32,
	target_h: f32,
	flip_x: bool = false,
	anchor_y: f32 = 0.90,
	scale_x: f32 = 1.0,
	scale_y: f32 = 1.0,
	tint: rl.Color = rl.WHITE,
) -> bool {
	if !sheet.loaded do return false
	src, cell_w, cell_h := sheet_frame_rect(sheet, frame, flip_x)
	if cell_h <= 0 do return false

	draw_h := target_h * scale_y
	draw_w := target_h * (cell_w / cell_h) * scale_x
	dst := rl.Rectangle{anchor_pos.x, anchor_pos.y, draw_w, draw_h}
	origin := rl.Vector2{draw_w * 0.5, draw_h * anchor_y}
	rl.DrawTexturePro(sheet.tex, src, dst, origin, 0.0, tint)
	return true
}

// Draw a sprite frame centered at `center_pos` with optional rotation (degrees), normalized by max dimension.
draw_sheet_centered :: proc(
	sheet: Sprite_Sheet,
	frame: int,
	center_pos: [2]f32,
	target_size: f32,
	rotation_deg: f32 = 0.0,
	flip_x: bool = false,
	tint: rl.Color = rl.WHITE,
) -> bool {
	if !sheet.loaded do return false
	src, cell_w, cell_h := sheet_frame_rect(sheet, frame, flip_x)
	max_dim := max(cell_w, cell_h)
	if max_dim <= 0 do return false

	scale := target_size / max_dim
	draw_w := cell_w * scale
	draw_h := cell_h * scale
	dst := rl.Rectangle{center_pos.x, center_pos.y, draw_w, draw_h}
	origin := rl.Vector2{draw_w * 0.5, draw_h * 0.5}
	rl.DrawTexturePro(sheet.tex, src, dst, origin, rotation_deg, tint)
	return true
}

// Draw a sprite frame with an explicit normalized pivot point `(pivot_u, pivot_v)` inside the cell
// placed directly at `pivot_pos` (e.g. a weapon's hilt anchored onto the character's hand).
draw_sheet_pivoted :: proc(
	sheet: Sprite_Sheet,
	frame: int,
	pivot_pos: [2]f32,
	target_size: f32,
	pivot_u, pivot_v: f32,
	rotation_deg: f32 = 0.0,
	flip_x: bool = false,
	tint: rl.Color = rl.WHITE,
) -> bool {
	if !sheet.loaded do return false
	src, cell_w, cell_h := sheet_frame_rect(sheet, frame, flip_x)
	max_dim := max(cell_w, cell_h)
	if max_dim <= 0 do return false

	scale := target_size / max_dim
	draw_w := cell_w * scale
	draw_h := cell_h * scale
	u := (1.0 - pivot_u) if flip_x else pivot_u
	dst := rl.Rectangle{pivot_pos.x, pivot_pos.y, draw_w, draw_h}
	origin := rl.Vector2{draw_w * u, draw_h * pivot_v}
	rl.DrawTexturePro(sheet.tex, src, dst, origin, rotation_deg, tint)
	return true
}

// Draw a sprite frame fitted inside a centered UI box `(cx, cy, max_w, max_h)` preserving aspect ratio.
draw_sheet_fit_box :: proc(
	sheet: Sprite_Sheet,
	frame: int,
	cx, cy, max_w, max_h: f32,
	tint: rl.Color = rl.WHITE,
) -> bool {
	if !sheet.loaded do return false
	src, cell_w, cell_h := sheet_frame_rect(sheet, frame, false)
	if cell_w <= 0 || cell_h <= 0 do return false

	scale := min(max_w / cell_w, max_h / cell_h)
	draw_w := cell_w * scale
	draw_h := cell_h * scale
	dst := rl.Rectangle{cx, cy, draw_w, draw_h}
	origin := rl.Vector2{draw_w * 0.5, draw_h * 0.5}
	rl.DrawTexturePro(sheet.tex, src, dst, origin, 0.0, tint)
	return true
}

// Map Ability_Id -> (sheet pointer, frame index) in 7A / 7B.
ability_icon_sheet_frame :: proc(b: ^Sprite_Bank, id: structs.Ability_Id) -> (Sprite_Sheet, int, bool) {
	switch id {
	case .Sweep:       return b.hud_icons_a, 0, b.hud_icons_a.loaded
	case .Stab:        return b.hud_icons_a, 1, b.hud_icons_a.loaded
	case .Reflect:     return b.hud_icons_a, 2, b.hud_icons_a.loaded
	case .Knife_Throw: return b.hud_icons_a, 3, b.hud_icons_a.loaded
	case .Lunge:       return b.hud_icons_a, 4, b.hud_icons_a.loaded
	case .Dash:        return b.hud_icons_a, 5, b.hud_icons_a.loaded
	case .Mana_Bolt:   return b.hud_icons_b, 0, b.hud_icons_b.loaded
	case .Mana_Shield: return b.hud_icons_b, 1, b.hud_icons_b.loaded
	case .Mana_Nova:   return b.hud_icons_b, 2, b.hud_icons_b.loaded
	case .Mana_Orb:    return b.hud_icons_b, 3, b.hud_icons_b.loaded
	case .Haste:       return b.hud_icons_b, 4, b.hud_icons_b.loaded
	case .Mend:        return b.hud_icons_b, 5, b.hud_icons_b.loaded
	case .None:
	}
	return {}, 0, false
}

// Map Upgrade_Focus -> frame index in 7C (0=Damage, 1=Range, 2=Duration, 3=Projectiles).
focus_badge_frame :: proc(f: structs.Upgrade_Focus) -> int {
	switch f {
	case .Damage:      return 0
	case .Range:       return 1
	case .Duration:    return 2
	case .Projectiles: return 3
	}
	return 0
}

// Map Spec_Type -> frame index in 7D Row 0 (0=Fire..6=Storm).
element_badge_frame :: proc(spec: structs.Spec_Type) -> (int, bool) {
	switch spec {
	case .Fire:  return 0, true
	case .Water: return 1, true
	case .Earth: return 2, true
	case .Wind:  return 3, true
	case .Blood: return 4, true
	case .Ice:   return 5, true
	case .Storm: return 6, true
	case .None:
	}
	return 0, false
}

// Map Status_Effect -> frame index in 7D Row 1 (7=Burn..11=Shock).
status_badge_frame :: proc(eff: structs.Status_Effect) -> int {
	switch eff {
	case .Burn:  return 7
	case .Slow:  return 8
	case .Crush: return 9
	case .Bleed: return 10
	case .Shock: return 11
	}
	return 7
}
