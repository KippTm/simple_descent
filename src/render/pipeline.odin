package render

import "core:math"
import "core:strings"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"
import "../structs"

// -----------------------------------------------------------------------------
// Multi-Pass 4-Color + Chromatic Bleed Rendering Pipeline (docs/art.md)
// -----------------------------------------------------------------------------

VIRTUAL_W :: 1280
VIRTUAL_H :: 720

GLOW_TEX_SIZE :: 64

// Grayscale tones fed into palette_swap.fs during Pass 1 (mapped to u_palette[0..3])
TONE_0 :: rl.Color{0, 0, 0, 255}     // Darkest (void, deep shadow, cracks)
TONE_1 :: rl.Color{85, 85, 85, 255}  // Dark-mid (ruined floor, standard mob fill)
TONE_2 :: rl.Color{170, 170, 170, 255} // Light-mid (stone trim, armor plates, cloak)
TONE_3 :: rl.Color{255, 255, 255, 255} // Highlight (bone, steel glint, hit flash)

Layer_Palette :: [4][4]f32

Layer_Theme :: struct {
	name:    cstring,
	palette: Layer_Palette,
}

// Souls-like 4-color base palettes for vertical layer progression
PALETTE_ASH_RUINS :: Layer_Palette{
	{0.07, 0.07, 0.09, 1.0}, // Deep charcoal
	{0.20, 0.24, 0.30, 1.0}, // Ash slate
	{0.42, 0.36, 0.33, 1.0}, // Dead wood / stone
	{0.85, 0.77, 0.66, 1.0}, // Bone highlight
}

PALETTE_SUNKEN_CRYPT :: Layer_Palette{
	{0.05, 0.08, 0.08, 1.0}, // Abyssal mire
	{0.15, 0.24, 0.22, 1.0}, // Damp crypt slate
	{0.34, 0.40, 0.33, 1.0}, // Weathered moss-stone
	{0.78, 0.82, 0.70, 1.0}, // Pale lichen bone
}

PALETTE_IRON_OSSUARY :: Layer_Palette{
	{0.08, 0.06, 0.06, 1.0}, // Soot iron
	{0.25, 0.19, 0.18, 1.0}, // Oxidized plate
	{0.47, 0.34, 0.28, 1.0}, // Rust-ash clay
	{0.87, 0.78, 0.68, 1.0}, // Bleached marrow
}

PALETTE_BLEACHED_ABYSS :: Layer_Palette{
	{0.06, 0.06, 0.10, 1.0}, // Cold void
	{0.19, 0.19, 0.28, 1.0}, // Shadowed shale
	{0.39, 0.37, 0.46, 1.0}, // Ashen monolith
	{0.84, 0.82, 0.88, 1.0}, // Chalk highlight
}

LAYER_THEMES := [4]Layer_Theme {
	{name = "ASH RUINS",      palette = PALETTE_ASH_RUINS},
	{name = "SUNKEN CRYPT",   palette = PALETTE_SUNKEN_CRYPT},
	{name = "IRON OSSUARY",   palette = PALETTE_IRON_OSSUARY},
	{name = "BLEACHED ABYSS", palette = PALETTE_BLEACHED_ABYSS},
}

// Embedded shader sources used as fallback if the executable runs outside the repo root
PALETTE_SWAP_FS_EMBEDDED :: #load("../../assets/shaders/palette_swap.fs", string)
COMPOSITE_FS_EMBEDDED    :: #load("../../assets/shaders/composite.fs", string)

Renderer :: struct {
	world_rt:           rl.RenderTexture2D,
	vfx_rt:             rl.RenderTexture2D,
	glow_tex:           rl.Texture2D,

	palette_shader:     rl.Shader,
	palette_loc:        i32,
	hit_flash_loc:      i32,

	composite_shader:   rl.Shader,
	vfx_tex_loc:        i32,
	bleed_strength_loc: i32,

	current_palette:    Layer_Palette,
	bleed_strength:     f32,

	sprites:            Sprite_Bank,
}

load_fragment_shader :: proc(disk_path: cstring, embedded_src: string, required_uniform: cstring) -> rl.Shader {
	if rl.FileExists(disk_path) {
		shader := rl.LoadShader(nil, disk_path)
		if shader.id != 0 && rl.GetShaderLocation(shader, required_uniform) >= 0 {
			return shader
		}
		if shader.id != 0 {
			rl.UnloadShader(shader)
		}
	}
	c_src := strings.clone_to_cstring(embedded_src, context.temp_allocator)
	return rl.LoadShaderFromMemory(nil, c_src)
}

generate_radial_glow_texture :: proc() -> rl.Texture2D {
	img := rl.GenImageColor(GLOW_TEX_SIZE, GLOW_TEX_SIZE, {0, 0, 0, 0})
	defer rl.UnloadImage(img)

	// Write un-premultiplied {255, 255, 255, a} pixels directly so BLEND_ADDITIVE
	// (GL_SRC_ALPHA, GL_ONE) does NOT square the falloff into (1 - dist)^4.
	pixels := ([^][4]u8)(img.data)
	half := f32(GLOW_TEX_SIZE) * 0.5
	for y in 0 ..< GLOW_TEX_SIZE {
		for x in 0 ..< GLOW_TEX_SIZE {
			dx := (f32(x) + 0.5 - half) / half
			dy := (f32(y) + 0.5 - half) / half
			dist := math.sqrt(dx * dx + dy * dy)
			if dist < 1.0 {
				// Smooth broad light falloff (strong mid-range illumination, exact 0 at rim)
				t := 1.0 - dist
				falloff := math.pow(t, f32(1.65))
				a := u8(clamp(falloff * 255.0, f32(0.0), f32(255.0)))
				pixels[y * GLOW_TEX_SIZE + x] = {255, 255, 255, a}
			}
		}
	}

	tex := rl.LoadTextureFromImage(img)
	rl.SetTextureFilter(tex, .BILINEAR)
	return tex
}

init_renderer :: proc() -> Renderer {
	r: Renderer
	r.world_rt = rl.LoadRenderTexture(VIRTUAL_W, VIRTUAL_H)
	r.vfx_rt = rl.LoadRenderTexture(VIRTUAL_W, VIRTUAL_H)

	rl.SetTextureFilter(r.world_rt.texture, .BILINEAR)
	rl.SetTextureFilter(r.vfx_rt.texture, .BILINEAR)

	r.glow_tex = generate_radial_glow_texture()

	r.palette_shader = load_fragment_shader("assets/shaders/palette_swap.fs", PALETTE_SWAP_FS_EMBEDDED, "u_palette")
	r.palette_loc = rl.GetShaderLocation(r.palette_shader, "u_palette")
	r.hit_flash_loc = rl.GetShaderLocation(r.palette_shader, "u_hit_flash")

	r.composite_shader = load_fragment_shader("assets/shaders/composite.fs", COMPOSITE_FS_EMBEDDED, "u_vfx_tex")
	r.vfx_tex_loc = rl.GetShaderLocation(r.composite_shader, "u_vfx_tex")
	r.bleed_strength_loc = rl.GetShaderLocation(r.composite_shader, "u_bleed_strength")

	r.bleed_strength = 0.78
	r.sprites = init_sprite_bank()
	set_layer_palette(&r, PALETTE_ASH_RUINS)
	set_hit_flash(&r, false)
	return r
}

destroy_renderer :: proc(r: ^Renderer) {
	destroy_sprite_bank(&r.sprites)
	rl.UnloadRenderTexture(r.world_rt)
	rl.UnloadRenderTexture(r.vfx_rt)
	rl.UnloadTexture(r.glow_tex)
	rl.UnloadShader(r.palette_shader)
	rl.UnloadShader(r.composite_shader)
}

set_layer_palette :: proc(r: ^Renderer, palette: Layer_Palette) {
	if rl.IsWindowReady() {
		rlgl.DrawRenderBatchActive()
	}
	r.current_palette = palette
	p := palette
	rl.SetShaderValueV(r.palette_shader, r.palette_loc, raw_data(p[:]), .VEC4, 4)
}

set_hit_flash :: proc(r: ^Renderer, enabled: bool) {
	if rl.IsWindowReady() {
		rlgl.DrawRenderBatchActive()
	}
	val: f32 = 1.0 if enabled else 0.0
	rl.SetShaderValue(r.palette_shader, r.hit_flash_loc, &val, .FLOAT)
}

// -----------------------------------------------------------------------------
// Figure-Ground Role Sub-Palettes (Option B: Value Hierarchy + Temperature Split)
// -----------------------------------------------------------------------------
// Derives coordinated 4-tone palettes from each layer's base theme so the floor
// recedes into cool dark ash, props sit cleanly in the mid-ground, enemies read
// as gritty warm rust-umber/bone, and the protagonist pops in crisp silver-steel.

mix_tone :: #force_inline proc(a, b: [4]f32, t: f32) -> [4]f32 {
	k := clamp(t, f32(0.0), f32(1.0))
	return {
		clamp(a[0] + (b[0] - a[0]) * k, f32(0.0), f32(1.0)),
		clamp(a[1] + (b[1] - a[1]) * k, f32(0.0), f32(1.0)),
		clamp(a[2] + (b[2] - a[2]) * k, f32(0.0), f32(1.0)),
		1.0,
	}
}

scale_tone :: #force_inline proc(c: [4]f32, tint: [3]f32) -> [4]f32 {
	return {
		clamp(c[0] * tint[0], f32(0.0), f32(1.0)),
		clamp(c[1] * tint[1], f32(0.0), f32(1.0)),
		clamp(c[2] * tint[2], f32(0.0), f32(1.0)),
		1.0,
	}
}

// Recessed cool dark ash/stone floor: low luminance & low contrast so actors never wash into tiles
role_ground_palette :: proc(base: Layer_Palette) -> Layer_Palette {
	return Layer_Palette{
		scale_tone(base[0], {0.50, 0.55, 0.65}),
		scale_tone(base[1], {0.50, 0.56, 0.66}),
		scale_tone(base[2], {0.46, 0.50, 0.58}),
		scale_tone(base[3], {0.32, 0.35, 0.40}),
	}
}

// Muted neutral-cool mid-ground props (trees, walls, boulders, rubble): lifted above floor, below actors
role_prop_palette :: proc(base: Layer_Palette) -> Layer_Palette {
	return Layer_Palette{
		scale_tone(base[0], {0.42, 0.44, 0.50}),
		scale_tone(base[1], {0.72, 0.76, 0.84}),
		scale_tone(base[2], {0.74, 0.75, 0.80}),
		scale_tone(base[3], {0.58, 0.58, 0.60}),
	}
}

// Monumental carved stone obelisk palette for Element Spires
role_spire_palette :: proc(base: Layer_Palette) -> Layer_Palette {
	return Layer_Palette{
		{0.025, 0.025, 0.035, 1.0},
		scale_tone(base[1], {0.92, 0.94, 1.00}),
		scale_tone(base[2], {1.08, 1.08, 1.12}),
		scale_tone(base[3], {0.92, 0.92, 0.95}),
	}
}

// Hostile weathered rust-umber & stark pale-bone enemy palette (warm gritty contrast vs cool floor & steel hero)
role_enemy_palette :: proc(base: Layer_Palette) -> Layer_Palette {
	return Layer_Palette{
		{0.02, 0.015, 0.02, 1.0}, // Pitch ink silhouette outline
		mix_tone(base[1], {0.36, 0.21, 0.19, 1.0}, 0.58),
		mix_tone(base[2], {0.64, 0.45, 0.36, 1.0}, 0.58),
		mix_tone(base[3], {0.95, 0.86, 0.72, 1.0}, 0.60),
	}
}

// Monolithic Spire Sentinel palette: stark runic stone subtly whispered with its spire's element hue
role_guardian_palette :: proc(base: Layer_Palette, spec_col: rl.Color) -> Layer_Palette {
	sr := f32(spec_col.r) / 255.0
	sg := f32(spec_col.g) / 255.0
	sb := f32(spec_col.b) / 255.0
	return Layer_Palette{
		{0.02, 0.02, 0.025, 1.0},
		mix_tone(base[1], {sr * 0.42, sg * 0.42, sb * 0.42, 1.0}, 0.28),
		mix_tone(base[2], {0.55 + sr * 0.28, 0.55 + sg * 0.28, 0.55 + sb * 0.28, 1.0}, 0.45),
		mix_tone(base[3], {0.72 + sr * 0.28, 0.72 + sg * 0.28, 0.72 + sb * 0.28, 1.0}, 0.45),
	}
}

// Hero burnished cold-steel / gleaming ivory-silver palette: brightest, cleanest Pass 1 contrast
role_player_palette :: proc(base: Layer_Palette) -> Layer_Palette {
	return Layer_Palette{
		{0.02, 0.02, 0.03, 1.0}, // Crisp dark ink outline
		mix_tone(base[1], {0.24, 0.29, 0.38, 1.0}, 0.72), // Deep steel-slate gambeson
		mix_tone(base[2], {0.64, 0.70, 0.78, 1.0}, 0.76), // Bright burnished steel pauldrons & helm
		mix_tone(base[3], {0.98, 0.97, 0.93, 1.0}, 0.82), // Gleaming ivory-steel specular rim & blade
	}
}

active_layer_theme :: proc(state: ^structs.Game_State) -> Layer_Theme {
	// Shift atmosphere every stage or every 5 waves (after each Boss wave)
	layer_idx := max(state.stage - 1, 0) + max(state.wave - 1, 0) / 5
	return LAYER_THEMES[layer_idx % len(LAYER_THEMES)]
}

palette_color :: proc(p: Layer_Palette, idx: int, alpha: u8 = 255) -> rl.Color {
	c := p[clamp(idx, 0, 3)]
	return rl.Color{
		u8(clamp(c[0] * 255.0, f32(0.0), f32(255.0))),
		u8(clamp(c[1] * 255.0, f32(0.0), f32(255.0))),
		u8(clamp(c[2] * 255.0, f32(0.0), f32(255.0))),
		alpha,
	}
}

// Convert the gameplay camera into the low-res virtual canvas camera while keeping the visible
// 1280x720 world area fixed across windowed and fullscreen resolutions so mouse aiming stays 1:1.
make_virtual_camera :: proc(camera: rl.Camera2D) -> rl.Camera2D {
	scale := f32(VIRTUAL_W) / f32(structs.WINDOW_WIDTH)
	return rl.Camera2D {
		target   = camera.target,
		offset   = {f32(VIRTUAL_W) * 0.5, f32(VIRTUAL_H) * 0.5},
		rotation = camera.rotation,
		zoom     = scale,
	}
}

// Aspect-preserving destination rectangle matching main.odin's camera zoom.
viewport_rect :: proc(sw, sh: f32) -> rl.Rectangle {
	zoom := min(sw / f32(structs.WINDOW_WIDTH), sh / f32(structs.WINDOW_HEIGHT))
	vw := f32(structs.WINDOW_WIDTH) * zoom
	vh := f32(structs.WINDOW_HEIGHT) * zoom
	return rl.Rectangle{(sw - vw) * 0.5, (sh - vh) * 0.5, vw, vh}
}

// Draw a soft radial chromatic hue-bleed sprite into vfx_rt (under BLEND_ADDITIVE)
draw_radial_bleed :: proc(r: ^Renderer, pos: [2]f32, radius: f32, color: rl.Color, intensity: f32) {
	if radius <= 0 || intensity <= 0 do return
	a := u8(clamp(intensity * 255.0, f32(0.0), f32(255.0)))
	tint := rl.Color{color.r, color.g, color.b, a}
	src := rl.Rectangle{0, 0, f32(r.glow_tex.width), f32(r.glow_tex.height)}
	dst := rl.Rectangle{pos.x - radius, pos.y - radius, radius * 2.0, radius * 2.0}
	rl.DrawTexturePro(r.glow_tex, src, dst, {0, 0}, 0, tint)
}

// Draw a rotated, elongated soft glow plume into vfx_rt (great for flame tongues, water caustics & wind streaks)
draw_soft_plume :: proc(
	r: ^Renderer,
	center: [2]f32,
	length, width: f32,
	angle_deg: f32,
	color: rl.Color,
	intensity: f32,
) {
	if length <= 0 || width <= 0 || intensity <= 0 do return
	a := u8(clamp(intensity * 255.0, f32(0.0), f32(255.0)))
	tint := rl.Color{color.r, color.g, color.b, a}
	src := rl.Rectangle{0, 0, f32(r.glow_tex.width), f32(r.glow_tex.height)}
	dst := rl.Rectangle{center.x, center.y, length, width}
	origin := rl.Vector2{length * 0.5, width * 0.5}
	rl.DrawTexturePro(r.glow_tex, src, dst, origin, angle_deg, tint)
}
