package render

import "core:math"
import rl "vendor:raylib"
import "../structs"

// -----------------------------------------------------------------------------
// Procedural Lifelike Elemental VFX & Restorative Mend Glow
// -----------------------------------------------------------------------------
// Zero-allocation procedural primitives tuned for the 480x270 dual-pass pipeline
// (where world coordinates scale by vcam.zoom = 0.375 onto world_rt / vfx_rt):
//   - Pass 1 (world_rt, 4-color palette): physical grounding (irregular scorch,
//     wet-stone darkening, jagged stone fractures & 2-tone upheaved rock shards).
//   - Pass 2 (vfx_rt, BLEND_ADDITIVE): multi-temperature volumetric plumes,
//     S-curving buoyant flame tongues, damped elliptical water ripples & caustics,
//     faceted mineral crystals, tapered aerodynamic wind ribbons & lightning arcs.

Spec_Palette :: struct {
	deep:   rl.Color, // Outer saturated halo / cool edge (keeps additive layering rich)
	mid:    rl.Color, // Primary elemental hue
	bright: rl.Color, // Secondary luminous highlight (gold flame, aqua crest, citrine vein)
	core:   rl.Color, // Tiny crisp specular / incandescent focal point
}

// Soft living emerald-sage palette for Mend (active from Lv.1+)
MEND_PALETTE :: Spec_Palette {
	deep   = {38, 162, 98, 255},
	mid    = {86, 224, 146, 255},
	bright = {166, 248, 198, 255},
	core   = {232, 255, 240, 255},
}

spec_palette :: proc(spec: structs.Spec_Type) -> Spec_Palette {
	switch spec {
	case .Fire:
		return {
			deep   = {195, 30, 6, 255},
			mid    = {255, 102, 18, 255},
			bright = {255, 204, 72, 255},
			core   = {255, 246, 206, 255},
		}
	case .Water:
		return {
			deep   = {12, 82, 198, 255},
			mid    = {36, 166, 255, 255},
			bright = {134, 226, 255, 255},
			core   = {228, 250, 255, 255},
		}
	case .Earth:
		return {
			deep   = {98, 48, 20, 255},
			mid    = {158, 88, 40, 255},
			bright = {206, 142, 84, 255},
			core   = {238, 206, 162, 255},
		}
	case .Wind:
		return {
			deep   = {60, 182, 178, 255},
			mid    = {142, 238, 224, 255},
			bright = {208, 252, 246, 255},
			core   = {245, 255, 253, 255},
		}
	case .Blood:
		return {
			deep   = {148, 10, 28, 255},
			mid    = {235, 32, 62, 255},
			bright = {255, 96, 122, 255},
			core   = {255, 206, 216, 255},
		}
	case .Ice:
		return {
			deep   = {26, 118, 212, 255},
			mid    = {72, 214, 255, 255},
			bright = {178, 242, 255, 255},
			core   = {242, 252, 255, 255},
		}
	case .Storm:
		return {
			deep   = {96, 32, 196, 255},
			mid    = {184, 72, 255, 255},
			bright = {224, 152, 255, 255},
			core   = {250, 238, 255, 255},
		}
	case .None:
	}
	return {
		deep   = {150, 156, 166, 255},
		mid    = {210, 214, 222, 255},
		bright = {236, 240, 248, 255},
		core   = {255, 255, 255, 255},
	}
}

// -----------------------------------------------------------------------------
// Fast Deterministic Hashing & Geometry Utilities (Zero-Allocation)
// -----------------------------------------------------------------------------

vfx_hash :: #force_inline proc(x: u32) -> u32 {
	h := x ~ 0x9e3779b9
	h = (h ~ (h >> 16)) * 0x85ebca6b
	h = (h ~ (h >> 13)) * 0xc2b2ae35
	return h ~ (h >> 16)
}

vfx_rand01 :: #force_inline proc(seed: u32) -> f32 {
	return f32(vfx_hash(seed) & 0x00FFFFFF) / f32(0x01000000)
}

vfx_rand_signed :: #force_inline proc(seed: u32) -> f32 {
	return vfx_rand01(seed) * 2.0 - 1.0
}

// Spatial seed stays stable across #soa swap-and-pop removals
vfx_pos_seed :: #force_inline proc(pos: [2]f32) -> u32 {
	qx := u32(i32(math.round(pos.x * 0.5)))
	qy := u32(i32(math.round(pos.y * 0.5)))
	return vfx_hash(qx * 374761393 ~ qy * 668265263)
}

vfx_frac :: #force_inline proc(x: f32) -> f32 {
	return x - math.floor(x)
}

color_alpha :: #force_inline proc(c: rl.Color, a: f32) -> rl.Color {
	return {c.r, c.g, c.b, u8(clamp(a * 255.0, f32(0.0), f32(255.0)))}
}

// Smoothly tapered curved ribbon (thickness & alpha taper as sin(u * PI) from tip to tip).
// Floor thickness of 1.8 world units ensures continuous visibility at 480x270 (0.375x zoom).
draw_tapered_arc :: proc(
	center: [2]f32,
	radius: f32,
	start_rad, end_rad: f32,
	segments: int,
	max_thick: f32,
	col: rl.Color,
	alpha: f32,
) {
	if segments <= 0 || radius <= 0.5 || alpha <= 0.005 do return
	span := end_rad - start_rad
	inv_s := 1.0 / f32(segments)

	prev := [2]f32{
		center.x + math.cos(start_rad) * radius,
		center.y + math.sin(start_rad) * radius,
	}
	for s in 1 ..= segments {
		u := f32(s) * inv_s
		ang := start_rad + span * u
		cur := [2]f32{
			center.x + math.cos(ang) * radius,
			center.y + math.sin(ang) * radius,
		}
		u_mid := (f32(s) - 0.5) * inv_s
		env := math.sin(u_mid * math.PI)
		thick := max(max_thick * env, f32(1.8))
		rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, thick, color_alpha(col, alpha * env))
		prev = cur
	}
}

// Tapered spiral ribbon whose radius smoothly shifts from r_start to r_end
draw_tapered_spiral :: proc(
	center: [2]f32,
	r_start, r_end: f32,
	start_rad, end_rad: f32,
	segments: int,
	max_thick: f32,
	col: rl.Color,
	alpha: f32,
) {
	if segments <= 0 || alpha <= 0.005 do return
	span := end_rad - start_rad
	inv_s := 1.0 / f32(segments)

	prev := [2]f32{
		center.x + math.cos(start_rad) * r_start,
		center.y + math.sin(start_rad) * r_start,
	}
	for s in 1 ..= segments {
		u := f32(s) * inv_s
		ang := start_rad + span * u
		rad := r_start + (r_end - r_start) * u
		cur := [2]f32{
			center.x + math.cos(ang) * rad,
			center.y + math.sin(ang) * rad,
		}
		u_mid := (f32(s) - 0.5) * inv_s
		env := math.sin(u_mid * math.PI)
		thick := max(max_thick * env, f32(1.8))
		rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, thick, color_alpha(col, alpha * env))
		prev = cur
	}
}

// Smooth elliptical ripple ring drawn with controllable world-space thickness (never drops out at 0.375x zoom)
draw_elliptical_ripple :: proc(
	center: [2]f32,
	rx, ry: f32,
	segments: int,
	thick: f32,
	col: rl.Color,
	alpha: f32,
) {
	if segments < 4 || rx <= 1.0 || ry <= 1.0 || alpha <= 0.005 do return
	c := color_alpha(col, alpha)
	inv_s := math.TAU / f32(segments)
	prev := [2]f32{center.x + rx, center.y}
	for s in 1 ..= segments {
		ang := f32(s) * inv_s
		cur := [2]f32{center.x + math.cos(ang) * rx, center.y + math.sin(ang) * ry}
		rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, thick, c)
		prev = cur
	}
}

// Jagged electrical arc between two points (for Storm specialization)
draw_lightning_bolt :: proc(
	a, b: [2]f32,
	seed: u32,
	segments: int,
	jitter: f32,
	glow_col, core_col: rl.Color,
	fade: f32,
) {
	if segments <= 1 || fade <= 0.01 do return
	diff := b - a
	len_sq := diff.x * diff.x + diff.y * diff.y
	if len_sq < 1.0 do return
	inv_len := 1.0 / math.sqrt(len_sq)
	perp := [2]f32{-diff.y * inv_len, diff.x * inv_len}

	inv_s := 1.0 / f32(segments)
	prev := a
	for s in 1 ..= segments {
		u := f32(s) * inv_s
		cur := a + diff * u
		if s < segments {
			env := math.sin(u * math.PI)
			off := vfx_rand_signed(seed + u32(s) * 97) * jitter * env
			cur += perp * off
		}
		rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, 4.8, color_alpha(glow_col, 0.52 * fade))
		rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, 2.2, color_alpha(core_col, 0.94 * fade))
		prev = cur
	}
}

// Shared kinked earth fracture ray (used by BOTH Pass 1 dark cracks and Pass 2 mineral veins)
earth_fissure_points :: proc(
	origin: [2]f32,
	radius: f32,
	seed: u32,
	ray_idx, ray_count: int,
) -> [4][2]f32 {
	base_ang := (f32(ray_idx) / f32(max(ray_count, 1))) * math.TAU + vfx_rand_signed(seed + u32(ray_idx) * 31) * 0.34
	dir := [2]f32{math.cos(base_ang), math.sin(base_ang)}
	perp := [2]f32{-dir.y, dir.x}

	len_mult := 0.74 + 0.24 * vfx_rand01(seed + u32(ray_idx) * 53 + 7)
	r := radius * len_mult
	kink1 := vfx_rand_signed(seed + u32(ray_idx) * 71 + 11) * radius * 0.16
	kink2 := vfx_rand_signed(seed + u32(ray_idx) * 89 + 17) * radius * 0.18

	pts: [4][2]f32
	pts[0] = origin + dir * (r * 0.10)
	pts[1] = origin + dir * (r * 0.40) + perp * kink1
	pts[2] = origin + dir * (r * 0.72) + perp * kink2
	pts[3] = origin + dir * r + perp * (kink2 * 0.45)
	return pts
}

// Draw a 2-tone 3D-faceted angular stone/crystal shard (strictly CCW screen winding for Raylib)
draw_faceted_shard :: proc(center: [2]f32, angle_rad, length, half_w: f32, lit_col, dark_col: rl.Color) {
	dir := [2]f32{math.cos(angle_rad), math.sin(angle_rad)}
	perp := [2]f32{-dir.y, dir.x}
	tip := center + dir * (length * 0.62)
	tail := center - dir * (length * 0.38)
	bulge := center - dir * (length * 0.08)
	side_a := bulge - perp * half_w
	side_b := bulge + perp * half_w

	// Both triangles are front-facing CCW in screen space (+X right, +Y down)
	rl.DrawTriangle({tip.x, tip.y}, {side_a.x, side_a.y}, {tail.x, tail.y}, lit_col)
	rl.DrawTriangle({tip.x, tip.y}, {tail.x, tail.y}, {side_b.x, side_b.y}, dark_col)
}

// -----------------------------------------------------------------------------
// Restorative Mend VFX (Soft Green Glow from Lv.1+)
// -----------------------------------------------------------------------------

render_mend_vfx :: proc(r: ^Renderer, state: ^structs.Game_State, slot: int) {
	player := &state.player
	p_pos := player.pos
	p_rad := player.radius
	t := state.run_timer

	lvl := 1
	if slot >= 0 && slot < player.ability_count {
		lvl = max(player.abilities[slot].level, 1)
	}
	lvl_boost := min(1.0 + f32(lvl - 1) * 0.08, 1.45)

	// Gentle organic breathing cadence
	breath := 0.88 + 0.12 * math.sin(t * 4.2)
	shimmer := 0.90 + 0.10 * math.sin(t * 7.6 + 1.1)

	// Soft living emerald light pool warming the stone beneath the player
	draw_radial_bleed(r, p_pos, p_rad * 5.0 * breath * lvl_boost, MEND_PALETTE.deep, 0.36)
	draw_radial_bleed(r, p_pos, p_rad * 2.8 * shimmer * lvl_boost, MEND_PALETTE.mid, 0.30)

	// Dual gentle harmonic healing arcs lazily orbiting the player
	ring_r := (p_rad + 7.5) * (0.94 + 0.06 * breath)
	rot := t * 1.35
	draw_tapered_arc(p_pos, ring_r, rot, rot + 2.45, 10, 3.0, MEND_PALETTE.mid, 0.65)
	draw_tapered_arc(p_pos, ring_r, rot + math.PI, rot + math.PI + 2.45, 10, 3.0, MEND_PALETTE.bright, 0.56)
	draw_tapered_arc(p_pos, ring_r * 0.72, -rot * 1.3, -rot * 1.3 + 2.2, 8, 2.0, MEND_PALETTE.bright, 0.42)

	// Continuous rising herbal healing motes drifting upward around the player
	MOTE_COUNT :: 6
	for k in 0 ..< MOTE_COUNT {
		phase := f32(k) / f32(MOTE_COUNT)
		age := vfx_frac(t * 0.58 + phase)
		env := math.sin(age * math.PI)
		ang := f32(k) * 1.18 + t * 0.95
		orbit_r := p_rad * (0.65 + 0.55 * (1.0 - age * 0.45))
		mx := p_pos.x + math.cos(ang) * orbit_r + math.sin(age * math.TAU + f32(k)) * 2.6
		my := p_pos.y + p_rad * 0.55 - age * (p_rad * 2.4 + 14.0)

		draw_radial_bleed(r, {mx, my}, 7.8 * env, MEND_PALETTE.mid, 0.32 * env)
		rl.DrawCircleV({mx, my}, 1.2 + 1.4 * env, color_alpha(MEND_PALETTE.core, 0.88 * env))
	}
}

// -----------------------------------------------------------------------------
// Fire Primitives (S-Curving Multi-Temperature Tongues & Rising Cooling Embers)
// -----------------------------------------------------------------------------

draw_fire_tongue :: proc(
	r: ^Renderer,
	base: [2]f32,
	height, width: f32,
	t: f32,
	fade: f32,
	seed: u32,
	pal: Spec_Palette,
) {
	if height <= 1.0 || fade <= 0.01 do return
	p1 := vfx_rand01(seed + 13) * math.TAU
	p2 := vfx_rand01(seed + 29) * math.TAU

	flicker := 0.80 + 0.14 * math.sin(t * 14.5 + p1) + 0.08 * math.sin(t * 27.0 + p2)
	sway := math.sin(t * 9.5 + p1) * 0.26 + math.sin(t * 21.0 + p2) * 0.11
	curl := math.cos(t * 12.0 + p2) * 0.22
	h := height * flicker
	w := width * (0.88 + 0.12 * flicker)

	// Buoyant S-curve: base stays rooted, mid leans with draft, tip curls organically
	mid_ang := -math.PI * 0.5 + sway
	tip_ang := -math.PI * 0.5 + sway * 1.2 + curl
	mid_dir := [2]f32{math.cos(mid_ang), math.sin(mid_ang)}
	tip_dir := [2]f32{math.cos(tip_ang), math.sin(tip_ang)}

	mid_deg := mid_ang * (180.0 / math.PI)
	tip_deg := tip_ang * (180.0 / math.PI)

	// 1. Deep crimson outer heat sheath + curling flame tip
	draw_soft_plume(r, base + mid_dir * (h * 0.38), h * 1.15, w * 1.42, mid_deg, pal.deep, 0.34 * fade)
	draw_soft_plume(r, base + mid_dir * (h * 0.56) + tip_dir * (h * 0.26), h * 0.72, w * 0.78, tip_deg, pal.deep, 0.30 * fade)
	// 2. Ember-orange primary flame tongue
	draw_soft_plume(r, base + mid_dir * (h * 0.34), h * 0.92, w * 0.96, mid_deg, pal.mid, 0.48 * fade)
	// 3. Golden-yellow hot inner flame
	draw_soft_plume(r, base + mid_dir * (h * 0.20), h * 0.56, w * 0.58, mid_deg * 0.85, pal.bright, 0.54 * fade)
	// 4. Crisp incandescent root
	rl.DrawCircleV({base.x, base.y - h * 0.08}, max(w * 0.20, 1.8), color_alpha(pal.core, 0.76 * fade))
}

draw_fire_embers :: proc(
	r: ^Renderer,
	center: [2]f32,
	spread_r, rise_h: f32,
	count: int,
	t, fade: f32,
	seed: u32,
	pal: Spec_Palette,
) {
	if fade <= 0.01 do return
	for k in 0 ..< count {
		ks := seed + u32(k) * 131 + 19
		speed := 0.55 + 0.55 * vfx_rand01(ks)
		age := vfx_frac(t * speed + vfx_rand01(ks + 3))
		env := math.sin(age * math.PI)

		ang := vfx_rand01(ks + 7) * math.TAU
		rad := math.sqrt(vfx_rand01(ks + 11)) * spread_r
		drift_x := vfx_rand_signed(ks + 17) * 11.0 * age + math.sin(age * 9.0 + f32(k)) * 3.4
		pos := [2]f32{
			center.x + math.cos(ang) * rad + drift_x,
			center.y + math.sin(ang) * rad * 0.72 - age * rise_h,
		}

		// Cool color temperature along ember life: cream-white -> gold -> orange -> crimson
		col := lerp_color(pal.core, pal.mid, clamp(age * 1.4, f32(0.0), f32(1.0)))
		if age > 0.65 {
			col = lerp_color(pal.mid, pal.deep, (age - 0.65) / 0.35)
		}
		draw_radial_bleed(r, pos, (5.2 - 2.2 * age), pal.mid, 0.28 * env * fade)
		rl.DrawCircleV({pos.x, pos.y}, max(2.2 * (1.0 - age * 0.45), 1.3), color_alpha(col, 0.92 * env * fade))
	}
}

draw_fire_patch_vfx :: proc(r: ^Renderer, pos: [2]f32, radius, t, fade: f32, seed: u32) {
	pal := spec_palette(.Fire)
	flicker := 0.90 + 0.10 * math.sin(t * 16.0 + vfx_rand01(seed) * math.TAU)

	// Warm crimson-orange ground bleed lighting up surrounding flagstones
	draw_radial_bleed(r, pos, radius * 2.25 * flicker, pal.deep, 0.36 * fade)
	draw_radial_bleed(r, pos, radius * 1.40 * flicker, pal.mid, 0.32 * fade)

	// Staggered organic cluster of S-curving licking flame tongues
	tongues := clamp(int(radius / 8.5), 3, 6)
	for k in 0 ..< tongues {
		ks := seed + u32(k) * 73 + 5
		ang := (f32(k) / f32(tongues)) * math.TAU + vfx_rand_signed(ks) * 0.45
		dist := radius * (0.12 + 0.44 * vfx_rand01(ks + 3))
		base := pos + [2]f32{math.cos(ang) * dist, math.sin(ang) * dist * 0.65}
		th := radius * (0.82 + 0.44 * vfx_rand01(ks + 9))
		tw := radius * (0.44 + 0.22 * vfx_rand01(ks + 13))
		draw_fire_tongue(r, base, th, tw, t, fade, ks, pal)
	}

	draw_fire_embers(r, pos, radius * 0.80, radius * 1.65 + 18.0, clamp(int(radius / 7.0), 3, 7), t, fade, seed + 503, pal)
}

draw_fire_blast_vfx :: proc(r: ^Renderer, pos: [2]f32, radius, progress, fade, t: f32, seed: u32) {
	pal := spec_palette(.Fire)
	cur_rad := radius * (0.28 + 0.72 * math.sqrt(clamp(progress, f32(0.0), f32(1.0))))
	heat_fade := clamp(1.0 - progress * 0.75, f32(0.0), f32(1.0))

	// Deep crimson-orange expanding light bloom
	draw_radial_bleed(r, pos, cur_rad * 2.1, pal.deep, 0.52 * fade)
	draw_radial_bleed(r, pos, cur_rad * 1.3, pal.mid, 0.48 * fade)

	// Turbulent curling flame billows around the blast perimeter
	BILLOWS :: 7
	for k in 0 ..< BILLOWS {
		ks := seed + u32(k) * 59 + 11
		ang := (f32(k) / f32(BILLOWS)) * math.TAU + vfx_rand_signed(ks) * 0.25 + progress * 0.45
		dir := [2]f32{math.cos(ang), math.sin(ang)}
		p := pos + dir * (cur_rad * (0.58 + 0.24 * vfx_rand01(ks + 3)))
		deg := ang * (180.0 / math.PI)
		draw_soft_plume(r, p, cur_rad * 0.72, cur_rad * 0.52, deg, pal.mid, 0.36 * fade)
		draw_soft_plume(r, p - dir * (cur_rad * 0.12), cur_rad * 0.42, cur_rad * 0.30, deg, pal.bright, 0.40 * heat_fade * fade)
	}

	// Superheated shockwave rim + hot center core
	draw_tapered_arc(pos, cur_rad, progress * 2.0, progress * 2.0 + math.TAU * 0.92, 18, 4.4, pal.bright, 0.74 * fade)
	draw_radial_bleed(r, pos, cur_rad * 0.58, pal.core, 0.48 * heat_fade * fade)

	// Radial flung sparks
	for k in 0 ..< 8 {
		ks := seed + u32(k) * 101 + 23
		ang := vfx_rand01(ks) * math.TAU
		dir := [2]f32{math.cos(ang), math.sin(ang)}
		dist := cur_rad * (0.55 + 0.65 * progress) * (0.75 + 0.45 * vfx_rand01(ks + 5))
		sp := pos + dir * dist
		tail := sp - dir * (7.0 + 6.0 * (1.0 - progress))
		rl.DrawLineEx({tail.x, tail.y}, {sp.x, sp.y}, 2.4, color_alpha(pal.bright, 0.85 * fade))
		rl.DrawCircleV({sp.x, sp.y}, 2.0, color_alpha(pal.core, 0.92 * fade))
	}
	_ = t
}

// -----------------------------------------------------------------------------
// Water Primitives (Organic Liquid Contour, Damped Ripples, Caustics & Spray)
// -----------------------------------------------------------------------------

draw_water_pool_vfx :: proc(r: ^Renderer, pos: [2]f32, radius, t, fade: f32, seed: u32) {
	pal := spec_palette(.Water)
	p0 := vfx_rand01(seed) * math.TAU

	// Soft oceanic hue-bleed soaking the flagstones
	draw_radial_bleed(r, pos, radius * 1.75, pal.deep, 0.36 * fade)
	draw_radial_bleed(r, pos, radius * 1.05, pal.mid, 0.24 * fade)

	// Organic undulating liquid body (lobed soft plumes instead of a rigid circle)
	LOBES :: 5
	for k in 0 ..< LOBES {
		ks := seed + u32(k) * 43 + 7
		ang := (f32(k) / f32(LOBES)) * math.TAU + vfx_rand_signed(ks) * 0.35 + math.sin(t * 2.2 + f32(k)) * 0.08
		dist := radius * (0.28 + 0.20 * vfx_rand01(ks + 5))
		lobe_pos := pos + [2]f32{math.cos(ang) * dist, math.sin(ang) * dist * 0.84}
		wobble := 0.92 + 0.08 * math.sin(t * 3.8 + f32(k) * 1.7 + p0)
		draw_soft_plume(r, lobe_pos, radius * 0.95 * wobble, radius * 0.72 * wobble, ang * (180.0 / math.PI), pal.mid, 0.20 * fade)
	}

	// 3 staggered damped expanding elliptical ripples (peaks cleanly at hazard radius)
	for k in 0 ..< 3 {
		phase := vfx_frac(t * 0.62 + f32(k) / 3.0 + vfx_rand01(seed + 19))
		env := math.sin(phase * math.PI)
		rr := radius * (0.20 + 0.78 * phase)
		draw_elliptical_ripple(pos, rr, rr * 0.84, 16, 2.8, pal.bright, 0.60 * env * fade)
	}

	// Drifting shimmering caustic arcs & surface specular glints
	for k in 0 ..< 3 {
		ang := p0 + f32(k) * 2.09 + t * (0.65 if k % 2 == 0 else -0.52)
		cr := radius * (0.40 + 0.24 * f32(k))
		draw_tapered_arc(pos, cr, ang, ang + 1.25, 8, 3.4, pal.bright, 0.58 * fade)
		glint_ang := ang + 0.62
		gx := pos.x + math.cos(glint_ang) * cr
		gy := pos.y + math.sin(glint_ang) * cr
		sparkle := 0.45 + 0.55 * math.sin(t * 8.5 + f32(k) * 2.4 + p0)
		rl.DrawCircleV({gx, gy}, 2.3, color_alpha(pal.core, 0.85 * sparkle * fade))
	}
}

draw_water_droplets :: proc(
	center: [2]f32,
	spread_r: f32,
	count: int,
	t, fade: f32,
	seed: u32,
	pal: Spec_Palette,
) {
	if fade <= 0.01 do return
	for k in 0 ..< count {
		ks := seed + u32(k) * 83 + 13
		age := vfx_frac(t * (0.85 + 0.45 * vfx_rand01(ks)) + vfx_rand01(ks + 5))
		env := math.sin(age * math.PI)
		ang := vfx_rand01(ks + 11) * math.TAU
		dist := spread_r * (0.35 + 0.75 * age)
		arc_y := -math.sin(age * math.PI) * (8.5 + 7.0 * vfx_rand01(ks + 17))
		p := center + [2]f32{math.cos(ang) * dist, math.sin(ang) * dist * 0.8 + arc_y}
		rl.DrawCircleV({p.x, p.y}, 2.2 * env + 1.0, color_alpha(pal.bright, 0.82 * env * fade))
		rl.DrawCircleV({p.x - 0.6, p.y - 0.6}, 1.2, color_alpha(pal.core, 0.92 * env * fade))
	}
}

// -----------------------------------------------------------------------------
// Earth Primitives (Pass 1 Dark Fractures/Shards + Pass 2 Mineral Veins/Dust)
// -----------------------------------------------------------------------------

draw_earth_quake_base :: proc(pos: [2]f32, radius, progress, fade: f32, seed: u32) {
	crack_reach := radius * clamp(0.42 + 0.58 * math.sqrt(clamp(progress * 2.4, f32(0.0), f32(1.0))), f32(0.0), f32(1.0))
	RAYS :: 6
	crack_dark := rl.Color{0, 0, 0, u8(clamp(fade * 235.0, f32(0.0), f32(255.0)))}
	stone_dark := rl.Color{85, 85, 85, u8(clamp(fade * 225.0, f32(0.0), f32(255.0)))}
	stone_lit := rl.Color{255, 255, 255, u8(clamp(fade * 215.0, f32(0.0), f32(255.0)))}

	// Central fractured crater pit
	rl.DrawEllipse(i32(pos.x), i32(pos.y), radius * 0.28, radius * 0.20, crack_dark)

	for k in 0 ..< RAYS {
		pts := earth_fissure_points(pos, crack_reach, seed, k, RAYS)
		rl.DrawLineEx({pts[0].x, pts[0].y}, {pts[1].x, pts[1].y}, 5.4, crack_dark)
		rl.DrawLineEx({pts[1].x, pts[1].y}, {pts[2].x, pts[2].y}, 4.2, crack_dark)
		rl.DrawLineEx({pts[2].x, pts[2].y}, {pts[3].x, pts[3].y}, 2.8, crack_dark)

		// Upheaved 2-tone faceted stone slabs pitched outward beside crack joints
		ks := seed + u32(k) * 47 + 9
		shard_ang := math.atan2(pts[2].y - pts[0].y, pts[2].x - pts[0].x) + vfx_rand_signed(ks) * 0.45
		pop := math.sin(clamp(progress * 1.4, f32(0.0), f32(1.0)) * math.PI) * 6.5
		shard_pos := pts[1] + [2]f32{0, -pop}
		// Ground contact shadow beneath upheaved rock slab
		rl.DrawEllipse(i32(pts[1].x), i32(pts[1].y + 2.5), 8.2, 4.2, crack_dark)
		draw_faceted_shard(shard_pos, shard_ang, 17.5, 7.2, crack_dark, crack_dark)
		draw_faceted_shard(shard_pos, shard_ang, 13.5, 5.2, stone_lit, stone_dark)
	}
}

draw_earth_quake_vfx :: proc(r: ^Renderer, pos: [2]f32, radius, progress, fade: f32, seed: u32) {
	pal := spec_palette(.Earth)
	crack_reach := radius * clamp(0.42 + 0.58 * math.sqrt(clamp(progress * 2.4, f32(0.0), f32(1.0))), f32(0.0), f32(1.0))
	shock_r := radius * (0.32 + 0.68 * math.sqrt(clamp(progress, f32(0.0), f32(1.0))))
	RAYS :: 6

	// Grounded earthy mineral light pouring out of the fractured floor
	draw_radial_bleed(r, pos, shock_r * 1.65, pal.deep, 0.44 * fade)
	draw_radial_bleed(r, pos, crack_reach * 0.82, pal.mid, 0.36 * fade)

	// Glowing mineral veins aligned right inside Pass 1's dark cracks
	for k in 0 ..< RAYS {
		pts := earth_fissure_points(pos, crack_reach, seed, k, RAYS)
		mid_p := (pts[0] + pts[2]) * 0.5
		ang_deg := math.atan2(pts[2].y - pts[0].y, pts[2].x - pts[0].x) * (180.0 / math.PI)
		draw_soft_plume(r, mid_p, crack_reach * 0.88, 16.5, ang_deg, pal.mid, 0.30 * fade)

		rl.DrawLineEx({pts[0].x, pts[0].y}, {pts[1].x, pts[1].y}, 3.8, color_alpha(pal.bright, 0.88 * fade))
		rl.DrawLineEx({pts[1].x, pts[1].y}, {pts[2].x, pts[2].y}, 2.8, color_alpha(pal.mid, 0.84 * fade))
		rl.DrawLineEx({pts[2].x, pts[2].y}, {pts[3].x, pts[3].y}, 2.0, color_alpha(pal.mid, 0.70 * fade))
		rl.DrawLineEx({pts[0].x, pts[0].y}, {pts[1].x, pts[1].y}, 1.8, color_alpha(pal.core, 0.84 * fade))
	}

	// Expanding broken shockwave fragments + flying faceted mineral rock chips
	for k in 0 ..< 8 {
		ks := seed + u32(k) * 67 + 29
		ang := (f32(k) / 8.0) * math.TAU + vfx_rand_signed(ks) * 0.18
		draw_tapered_arc(pos, shock_r, ang, ang + 0.54, 5, 3.8, pal.bright, 0.66 * fade)

		grit_dist := shock_r * (0.62 + 0.44 * vfx_rand01(ks + 7))
		lift := math.sin(clamp(progress * 1.25, f32(0.0), f32(1.0)) * math.PI) * (12.5 + 9.0 * vfx_rand01(ks + 11))
		gp := pos + [2]f32{math.cos(ang) * grit_dist, math.sin(ang) * grit_dist * 0.82 - lift}
		draw_faceted_shard(gp, ang + progress * 4.0, 9.8, 4.2, color_alpha(pal.core, 0.88 * fade), color_alpha(pal.mid, 0.86 * fade))
	}
}

// -----------------------------------------------------------------------------
// Wind Primitives (Aerodynamic Tapered Ribbons, Spirals & Streaking Motes)
// -----------------------------------------------------------------------------

draw_wind_gust_vfx :: proc(r: ^Renderer, pos: [2]f32, radius, progress, fade, t: f32, seed: u32) {
	pal := spec_palette(.Wind)
	cur_rad := radius * (0.35 + 0.65 * math.sqrt(clamp(progress, f32(0.0), f32(1.0))))
	p0 := vfx_rand01(seed) * math.TAU

	// Airy, light-touch hue-bleed (wind should feel swift & translucent, never heavy/opaque)
	draw_radial_bleed(r, pos, cur_rad * 1.45, pal.deep, 0.30 * fade)

	// 4 swirling tapered slipstream spirals expanding cleanly to the exact hitbox edge
	for k in 0 ..< 4 {
		base_ang := p0 + f32(k) * (math.TAU * 0.25) + t * 5.8 + progress * 2.2
		r0 := cur_rad * (0.34 + 0.10 * f32(k % 2))
		r1 := cur_rad * (0.90 + 0.08 * f32((k + 1) % 2))
		draw_tapered_spiral(pos, r0, r1, base_ang, base_ang + 1.95, 10, 4.8, pal.mid, 0.74 * fade)
		draw_tapered_spiral(pos, r0 + 2.0, r1 - 1.5, base_ang + 0.16, base_ang + 1.62, 8, 2.4, pal.core, 0.68 * fade)
	}

	// Fast tangent-streaking air motes whipped inside the rim
	for k in 0 ..< 6 {
		ks := seed + u32(k) * 79 + 3
		ang := vfx_rand01(ks) * math.TAU + t * 7.5
		rr := cur_rad * (0.48 + 0.46 * vfx_rand01(ks + 5))
		p := pos + [2]f32{math.cos(ang) * rr, math.sin(ang) * rr}
		tang := [2]f32{-math.sin(ang), math.cos(ang)}
		rl.DrawLineEx(
			{p.x - tang.x * 9.0, p.y - tang.y * 9.0},
			{p.x + tang.x * 9.0, p.y + tang.y * 9.0},
			2.4,
			color_alpha(pal.bright, 0.82 * fade),
		)
	}
}

// -----------------------------------------------------------------------------
// Pass 1: Physical Grounding for Ground Hazards (Strict 4-Color Palette)
// -----------------------------------------------------------------------------

render_hazards_base :: proc(state: ^structs.Game_State) {
	for i in 0 ..< state.hazard_count {
		h := state.hazards[i]
		life_ratio := clamp(h.lifetime / max(h.max_lifetime, 0.01), f32(0.0), f32(1.0))
		fade := clamp(life_ratio * 1.4, f32(0.0), f32(1.0))
		progress := 1.0 - life_ratio
		seed := vfx_pos_seed(h.pos)

		switch h.kind {
		case .Fire_Trail:
			// Organic multi-lobe charred soot patch grounding the flames on the stone floor
			scorch_a := u8(clamp(fade * 150.0, f32(0.0), f32(255.0)))
			rl.DrawEllipse(i32(h.pos.x), i32(h.pos.y + 1.5), h.radius * 0.78, h.radius * 0.56, {0, 0, 0, scorch_a})
			for k in 0 ..< 3 {
				ks := seed + u32(k) * 31
				ang := (f32(k) / 3.0) * math.TAU + vfx_rand_signed(ks) * 0.5
				off := [2]f32{math.cos(ang) * h.radius * 0.34, math.sin(ang) * h.radius * 0.24}
				rl.DrawEllipse(i32(h.pos.x + off.x), i32(h.pos.y + off.y + 1.5), h.radius * 0.50, h.radius * 0.36, {0, 0, 0, scorch_a})
			}
		case .Fire_Blast:
			cur_rad := h.radius * (0.28 + 0.72 * math.sqrt(clamp(progress, f32(0.0), f32(1.0))))
			scorch_a := u8(clamp(fade * 175.0, f32(0.0), f32(255.0)))
			rl.DrawEllipse(i32(h.pos.x), i32(h.pos.y + 2.0), cur_rad * 0.85, cur_rad * 0.66, {0, 0, 0, scorch_a})
		case .Water_Pool:
			// Irregular darkened wet-flagstone silhouette beneath shimmering water ripples
			wet_a := u8(clamp(fade * 118.0, f32(0.0), f32(255.0)))
			rl.DrawEllipse(i32(h.pos.x), i32(h.pos.y), h.radius * 0.86, h.radius * 0.74, {0, 0, 0, wet_a})
			for k in 0 ..< 4 {
				ks := seed + u32(k) * 43 + 7
				ang := (f32(k) / 4.0) * math.TAU + vfx_rand_signed(ks) * 0.35
				off := [2]f32{math.cos(ang) * h.radius * 0.32, math.sin(ang) * h.radius * 0.26}
				rl.DrawEllipse(i32(h.pos.x + off.x), i32(h.pos.y + off.y), h.radius * 0.56, h.radius * 0.46, {0, 0, 0, wet_a})
			}
		case .Earth_Quake:
			// Dark jagged stone fissures + upheaved 2-tone angular rock slabs
			draw_earth_quake_base(h.pos, h.radius, progress, fade, seed)
		case .Wind_Gust:
			// Subtle kicked-up 4-color stone dust streaks
			cur_rad := h.radius * (0.38 + 0.66 * math.sqrt(clamp(progress, f32(0.0), f32(1.0))))
			dust_col := rl.Color{170, 170, 170, 255}
			for k in 0 ..< 4 {
				ang := vfx_rand01(seed + u32(k) * 37) * math.TAU + state.run_timer * 5.2
				draw_tapered_arc(h.pos, cur_rad * (0.55 + 0.14 * f32(k)), ang, ang + 0.95, 5, 2.2, dust_col, fade * 0.42)
			}
		}
	}
}

// -----------------------------------------------------------------------------
// Element Spire & Spire Guardian Lifelike VFX
// -----------------------------------------------------------------------------

render_spire_element_vfx :: proc(
	r: ^Renderer,
	pos: [2]f32,
	rad: f32,
	elem: structs.Spec_Type,
	unlocked: bool,
	t: f32,
	seed: u32,
) {
	pal := spec_palette(elem)
	pulse := 0.86 + 0.14 * math.sin(t * 3.8 + vfx_rand01(seed) * math.TAU)
	scale: f32 = 1.18 if unlocked else 0.88

	// Grounded elemental hue-bleed radiating from the obelisk
	draw_radial_bleed(r, pos, rad * (6.2 if unlocked else 4.8) * pulse, pal.deep, 0.48 if unlocked else 0.34)
	draw_radial_bleed(r, {pos.x, pos.y - rad * 1.9}, rad * 3.4 * pulse, pal.mid, 0.52 if unlocked else 0.36)

	// Carved rune channel glowing up the obelisk shaft
	rl.DrawLineEx({pos.x, pos.y - rad * 2.5}, {pos.x, pos.y - rad * 0.25}, 4.2 if unlocked else 3.0, color_alpha(pal.bright, 0.86))
	rl.DrawLineEx({pos.x, pos.y - rad * 2.4}, {pos.x, pos.y - rad * 0.35}, 2.0, color_alpha(pal.core, 0.84))

	switch elem {
	case .Fire:
		// Living brazier flames dancing around the base & capstone + rising sparks
		for k in 0 ..< 4 {
			ang := f32(k) * (math.TAU * 0.25) + 0.4
			base := pos + [2]f32{math.cos(ang) * rad * 1.05, math.sin(ang) * rad * 0.48}
			draw_fire_tongue(r, base, rad * 1.40 * scale, rad * 0.58, t, 0.92, seed + u32(k) * 41, pal)
		}
		draw_fire_tongue(r, {pos.x, pos.y - rad * 2.35}, rad * 1.50 * scale, rad * 0.64, t, 1.0, seed + 211, pal)
		draw_fire_embers(r, {pos.x, pos.y - rad * 0.8}, rad * 1.6, rad * 3.5, 7, t, 0.95, seed + 307, pal)

	case .Water:
		// Concentric rippling water rings around the pedestal + orbiting droplets
		for k in 0 ..< 3 {
			phase := vfx_frac(t * 0.55 + f32(k) / 3.0)
			env := math.sin(phase * math.PI)
			rr := rad * (0.9 + 2.4 * phase) * scale
			draw_elliptical_ripple(pos, rr, rr * 0.58, 18, 2.6, pal.bright, 0.68 * env)
		}
		for k in 0 ..< 4 {
			ang := t * 1.6 + f32(k) * (math.TAU * 0.25)
			h_off := rad * (0.6 + 1.6 * (0.5 + 0.5 * math.sin(t * 2.1 + f32(k) * 1.5)))
			dp := [2]f32{pos.x + math.cos(ang) * rad * 1.35, pos.y - h_off + math.sin(ang) * rad * 0.35}
			draw_radial_bleed(r, dp, 9.0, pal.mid, 0.36)
			rl.DrawCircleV({dp.x, dp.y}, 3.0, color_alpha(pal.bright, 0.90))
			rl.DrawCircleV({dp.x - 0.8, dp.y - 0.8}, 1.4, color_alpha(pal.core, 0.95))
		}

	case .Earth:
		// Radiating mineral floor fissures + levitating orbiting 2-tone crystal shards
		for k in 0 ..< 5 {
			pts := earth_fissure_points(pos, rad * 2.5 * scale, seed, k, 5)
			rl.DrawLineEx({pts[0].x, pts[0].y}, {pts[1].x, pts[1].y}, 3.2, color_alpha(pal.bright, 0.80 * pulse))
			rl.DrawLineEx({pts[1].x, pts[1].y}, {pts[2].x, pts[2].y}, 2.2, color_alpha(pal.mid, 0.70 * pulse))
		}
		for k in 0 ..< 4 {
			ang := t * 1.05 + f32(k) * (math.TAU * 0.25)
			bob := math.sin(t * 3.0 + f32(k) * 1.8) * 5.0
			sp := [2]f32{pos.x + math.cos(ang) * rad * 1.45, pos.y - rad * 1.35 + bob + math.sin(ang) * rad * 0.32}
			tilt := -math.PI * 0.5 + math.sin(t * 2.0 + f32(k)) * 0.25
			draw_radial_bleed(r, sp, 10.0, pal.mid, 0.32)
			draw_faceted_shard(sp, tilt, 14.0, 5.2, color_alpha(pal.core, 0.92), color_alpha(pal.mid, 0.88))
		}

	case .Wind:
		// Spiraling aerodynamic ribbons sweeping upward around the obelisk
		for k in 0 ..< 4 {
			phase := vfx_frac(t * 0.68 + f32(k) * 0.25)
			env := math.sin(phase * math.PI)
			cy := pos.y - phase * rad * 3.0
			ring_r := rad * (1.85 - 0.65 * phase) * scale
			ang := t * 4.5 + f32(k) * 1.6 + phase * 3.8
			draw_tapered_arc({pos.x, cy}, ring_r, ang, ang + 2.2, 10, 3.4, pal.bright, 0.76 * env)
			draw_tapered_arc({pos.x, cy}, ring_r * 0.88, ang + 0.2, ang + 1.8, 8, 2.0, pal.core, 0.65 * env)
		}

	case .Blood, .Ice, .Storm, .None:
		draw_tapered_arc(pos, rad * 1.8, t * 2.0, t * 2.0 + 3.5, 12, 3.2, pal.bright, 0.80)
	}

	if unlocked {
		// Beckoning interaction boundary + radiant capstone beacon
		draw_tapered_arc(pos, structs.SPIRE_INTERACT_RADIUS * (0.90 + 0.04 * pulse), t * 0.9, t * 0.9 + 2.6, 14, 3.0, pal.bright, 0.70)
		draw_tapered_arc(pos, structs.SPIRE_INTERACT_RADIUS * (0.90 + 0.04 * pulse), t * 0.9 + math.PI, t * 0.9 + math.PI + 2.6, 14, 3.0, pal.bright, 0.70)
		rl.DrawCircleV({pos.x, pos.y - rad * 2.55}, 5.4 * pulse, color_alpha(pal.core, 0.95))
	}
}

render_guardian_element_vfx :: proc(
	r: ^Renderer,
	pos: [2]f32,
	rad: f32,
	elem: structs.Spec_Type,
	dashing: bool,
	dash_dir: [2]f32,
	t: f32,
	seed: u32,
) {
	pal := spec_palette(elem)
	pulse := 0.88 + 0.12 * math.sin(t * 5.2 + vfx_rand01(seed) * math.TAU)

	if dashing {
		tail := pos - dash_dir * (rad * 2.4)
		deg := math.atan2(dash_dir.y, dash_dir.x) * (180.0 / math.PI)
		draw_radial_bleed(r, pos, rad * 6.0 * pulse, pal.deep, 0.52)
		draw_soft_plume(r, (pos + tail) * 0.5, rad * 3.4, rad * 1.8, deg, pal.mid, 0.56)
		draw_soft_plume(r, (pos + tail) * 0.5, rad * 2.2, rad * 0.9, deg, pal.bright, 0.52)
	} else {
		draw_radial_bleed(r, pos, rad * 4.8 * pulse, pal.deep, 0.46)
		draw_radial_bleed(r, pos, rad * 2.6 * pulse, pal.mid, 0.34)
	}

	switch elem {
	case .Fire:
		for k in 0 ..< 3 {
			ang := f32(k) * (math.TAU / 3.0) + t * 2.2
			base := pos + [2]f32{math.cos(ang) * rad * 0.72, math.sin(ang) * rad * 0.52}
			draw_fire_tongue(r, base, rad * 1.38, rad * 0.64, t, 0.90, seed + u32(k) * 37, pal)
		}
		draw_fire_embers(r, pos, rad * 1.1, rad * 2.3, 4, t, 0.85, seed + 173, pal)
	case .Water:
		draw_tapered_arc(pos, rad * 1.38, t * 2.8, t * 2.8 + 2.4, 10, 3.6, pal.bright, 0.78)
		draw_tapered_arc(pos, rad * 1.38, t * 2.8 + math.PI, t * 2.8 + math.PI + 2.4, 10, 3.6, pal.mid, 0.72)
		draw_water_droplets(pos, rad * 1.5, 4, t, 0.85, seed + 91, pal)
	case .Earth:
		for k in 0 ..< 4 {
			ang := t * 1.6 + f32(k) * (math.TAU * 0.25)
			sp := pos + [2]f32{math.cos(ang) * rad * 1.35, math.sin(ang) * rad * 1.15}
			draw_faceted_shard(sp, ang + 0.5, 12.5, 4.8, color_alpha(pal.core, 0.90), color_alpha(pal.mid, 0.86))
		}
	case .Wind:
		for k in 0 ..< 3 {
			ang := t * 5.5 + f32(k) * (math.TAU / 3.0)
			draw_tapered_spiral(pos, rad * 0.95, rad * 1.65, ang, ang + 1.85, 8, 3.2, pal.bright, 0.78)
		}
	case .Blood, .Ice, .Storm, .None:
		draw_tapered_arc(pos, rad * 1.3, t * 3.0, t * 3.0 + 3.2, 10, 3.2, pal.bright, 0.80)
	}

	// Elemental heart core inside the guardian's chest
	rl.DrawCircleV({pos.x, pos.y}, rad * 0.40 * pulse, color_alpha(pal.mid, 0.92))
	rl.DrawCircleV({pos.x, pos.y}, rad * 0.20, color_alpha(pal.core, 0.95))
}

// -----------------------------------------------------------------------------
// Enemy Status Effect Lifelike VFX (Burn, Slow, Crush)
// -----------------------------------------------------------------------------

render_status_burn_vfx :: proc(r: ^Renderer, pos: [2]f32, rad, t: f32, seed: u32) {
	pal := spec_palette(.Fire)
	draw_radial_bleed(r, pos, rad * 2.8, pal.deep, 0.34)
	// Two dancing S-curve flame tongues rising off the burning enemy + rising sparks
	for k in 0 ..< 2 {
		ks := seed + u32(k) * 53 + 7
		off_x := (f32(k) - 0.5) * rad * 0.95
		base := pos + [2]f32{off_x, rad * 0.20}
		draw_fire_tongue(r, base, rad * 1.30 + 6.0, rad * 0.65 + 3.0, t, 0.88, ks, pal)
	}
	draw_fire_embers(r, pos, rad * 0.75, rad * 1.9 + 11.0, 2, t, 0.85, seed + 149, pal)
}

render_status_slow_vfx :: proc(r: ^Renderer, pos: [2]f32, rad, t: f32, seed: u32) {
	pal := spec_palette(.Water)
	draw_radial_bleed(r, pos, rad * 2.4, pal.deep, 0.32)
	// Clinging water ripple at the enemy's feet + shimmering wet bands
	phase := vfx_frac(t * 1.15 + vfx_rand01(seed))
	env := math.sin(phase * math.PI)
	rr := rad * (0.95 + 0.68 * phase)
	draw_elliptical_ripple({pos.x, pos.y + rad * 0.45}, rr, rr * 0.56, 12, 2.2, pal.bright, 0.72 * env)
	ang := t * 2.4 + vfx_rand01(seed + 11) * math.TAU
	draw_tapered_arc(pos, rad + 3.0, ang, ang + 2.3, 7, 2.8, pal.mid, 0.76)
	draw_tapered_arc(pos, rad + 3.0, ang + math.PI, ang + math.PI + 1.7, 6, 2.0, pal.core, 0.68)
}

render_status_crush_vfx :: proc(r: ^Renderer, pos: [2]f32, rad, t: f32, seed: u32) {
	pal := spec_palette(.Earth)
	draw_radial_bleed(r, pos, rad * 2.3, pal.deep, 0.30)
	// Radiating fractured impact ticks + faceted mineral chips gripping the staggered foe
	for k in 0 ..< 4 {
		ang := f32(k) * (math.TAU * 0.25) + 0.45 + vfx_rand_signed(seed + u32(k) * 29) * 0.25
		dir := [2]f32{math.cos(ang), math.sin(ang)}
		p0 := pos + dir * (rad * 0.75)
		p1 := pos + dir * (rad * 1.48)
		rl.DrawLineEx({p0.x, p0.y}, {p1.x, p1.y}, 2.8, color_alpha(pal.bright, 0.80))
		draw_faceted_shard(p1, ang, 7.5, 3.2, color_alpha(pal.core, 0.85), color_alpha(pal.mid, 0.84))
	}
	_ = t
}

// -----------------------------------------------------------------------------
// Specialized Projectile VFX (Bolt, Returning Knife, Mana Orb)
// -----------------------------------------------------------------------------

render_spec_bolt_vfx :: proc(
	r: ^Renderer,
	pos, vel: [2]f32,
	rad: f32,
	spec: structs.Spec_Type,
	power, t: f32,
	seed: u32,
) {
	pal := spec_palette(spec)
	p_scale := min(power, 1.35)
	speed_sq := vel.x * vel.x + vel.y * vel.y
	dir := (vel / math.sqrt(speed_sq)) if speed_sq > 1.0 else [2]f32{1, 0}
	perp := [2]f32{-dir.y, dir.x}
	ang_rad := math.atan2(dir.y, dir.x)
	ang_deg := ang_rad * (180.0 / math.PI)

	switch spec {
	case .Fire:
		flicker := 0.88 + 0.12 * math.sin(t * 26.0 + vfx_rand01(seed) * math.TAU)
		draw_radial_bleed(r, pos, rad * 15.5 * p_scale * flicker, pal.deep, 0.36)
		draw_radial_bleed(r, pos, rad * 6.5 * p_scale * flicker, pal.mid, 0.40)

		// Layered teardrop flame wake
		draw_soft_plume(r, pos - dir * 10.0, rad * 7.2 * p_scale, rad * 3.2 * flicker, ang_deg, pal.deep, 0.46)
		draw_soft_plume(r, pos - dir * 6.5, rad * 5.0 * p_scale, rad * 2.3 * flicker, ang_deg, pal.mid, 0.60)
		draw_soft_plume(r, pos - dir * 2.5, rad * 2.8 * p_scale, rad * 1.5, ang_deg, pal.bright, 0.68)
		rl.DrawCircleV({pos.x, pos.y}, max(rad * 0.78, 2.2), color_alpha(pal.core, 0.95))

		// Trailing sparks peeling off the comet tail
		for k in 0 ..< 3 {
			age := vfx_frac(t * 4.2 + f32(k) / 3.0 + vfx_rand01(seed + u32(k) * 19))
			wob := math.sin(t * 22.0 + f32(k) * 2.3) * (4.0 * age)
			sp := pos - dir * (5.0 + age * 23.0) + perp * wob
			rl.DrawCircleV({sp.x, sp.y}, max(2.2 * (1.0 - age * 0.5), 1.2), color_alpha(pal.bright, 0.90 * (1.0 - age)))
		}

	case .Water:
		draw_radial_bleed(r, pos, rad * 14.0 * p_scale, pal.deep, 0.34)
		draw_radial_bleed(r, pos, rad * 6.0 * p_scale, pal.mid, 0.36)

		// Undulating sinuous hydro-stream comet tail
		prev := pos
		for s in 1 ..= 6 {
			u := f32(s) / 6.0
			wave := math.sin(t * 20.0 - u * 5.2 + vfx_rand01(seed) * math.TAU) * (4.0 * u)
			cur := pos - dir * (u * 25.0 * p_scale) + perp * wave
			env := 1.0 - u
			rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, max(rad * 1.65 * env, 1.8), color_alpha(pal.mid, 0.76 * env))
			rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, max(rad * 0.75 * env, 1.2), color_alpha(pal.core, 0.72 * env))
			prev = cur
		}
		// Glistening water bead head + spray droplets
		draw_soft_plume(r, pos, rad * 3.2, rad * 2.2, ang_deg, pal.bright, 0.62)
		rl.DrawCircleV({pos.x + dir.x * 1.2, pos.y + dir.y * 1.2}, max(rad * 0.60, 2.0), color_alpha(pal.core, 0.95))
		for k in 0 ..< 2 {
			side: f32 = 1.0 if k == 0 else -1.0
			age := vfx_frac(t * 3.5 + f32(k) * 0.5 + vfx_rand01(seed + 7))
			dp := pos - dir * (6.0 + age * 15.0) + perp * (side * (3.2 + age * 6.5))
			rl.DrawCircleV({dp.x, dp.y}, max(1.8 * (1.0 - age * 0.4), 1.1), color_alpha(pal.bright, 0.84 * (1.0 - age)))
		}

	case .Earth:
		draw_radial_bleed(r, pos, rad * 13.0 * p_scale, pal.deep, 0.34)
		draw_radial_bleed(r, pos, rad * 5.5 * p_scale, pal.mid, 0.38)

		// Tumbling 2-tone faceted mineral boulder + gritty debris wake
		spin := t * 9.5 + vfx_rand01(seed) * math.TAU
		draw_faceted_shard(pos, spin, rad * 3.4, rad * 1.5, color_alpha(pal.core, 0.92), color_alpha(pal.mid, 0.90))
		draw_faceted_shard(pos, spin + 2.0, rad * 2.8, rad * 1.3, color_alpha(pal.bright, 0.86), color_alpha(pal.deep, 0.84))

		for k in 0 ..< 4 {
			age := vfx_frac(t * 3.2 + f32(k) * 0.25 + vfx_rand01(seed + u32(k) * 23))
			lat := vfx_rand_signed(seed + u32(k) * 41) * 6.0 * age
			gp := pos - dir * (4.0 + age * 21.0) + perp * lat
			draw_faceted_shard(gp, spin + f32(k), 6.2 * (1.0 - age * 0.35), 2.6, color_alpha(pal.core, 0.82 * (1.0 - age)), color_alpha(pal.mid, 0.80 * (1.0 - age)))
		}

	case .Wind:
		draw_radial_bleed(r, pos, rad * 13.0 * p_scale, pal.deep, 0.26)
		// Forward-facing razor crescent airblade
		draw_tapered_arc(pos - dir * (rad * 0.8), rad * 2.3 * p_scale, ang_rad - 1.18, ang_rad + 1.18, 10, 4.0, pal.mid, 0.88)
		draw_tapered_arc(pos - dir * (rad * 0.6), rad * 2.1 * p_scale, ang_rad - 0.88, ang_rad + 0.88, 8, 2.2, pal.core, 0.92)
		// Dual corkscrew slipstream ribbons trailing behind
		for side_i in 0 ..< 2 {
			sign: f32 = 1.0 if side_i == 0 else -1.0
			prev := pos
			for s in 1 ..= 5 {
				u := f32(s) / 5.0
				swirl := math.sin(t * 24.0 - u * 6.5) * 4.5 * sign * u
				cur := pos - dir * (u * 25.0 * p_scale) + perp * (swirl + sign * 2.6 * u)
				rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, max(2.4 * (1.0 - u), 1.4), color_alpha(pal.bright, 0.76 * (1.0 - u)))
				prev = cur
			}
		}

	case .Storm:
		draw_radial_bleed(r, pos, rad * 15.0 * p_scale, pal.deep, 0.40)
		step_seed := seed ~ u32(int(t * 20.0)) * 977
		tail := pos - dir * (24.0 * p_scale)
		draw_lightning_bolt(tail, pos, step_seed, 5, 6.0, pal.mid, pal.core, 0.95)
		rl.DrawCircleV({pos.x, pos.y}, max(rad * 0.9, 2.4), color_alpha(pal.core, 0.95))

	case .Ice:
		draw_radial_bleed(r, pos, rad * 14.0 * p_scale, pal.deep, 0.34)
		// Faceted forward icicle spear + frost mist trail
		draw_faceted_shard(pos + dir * 2.0, ang_rad, rad * 4.6, rad * 1.25, color_alpha(pal.core, 0.94), color_alpha(pal.mid, 0.90))
		draw_soft_plume(r, pos - dir * 8.0, rad * 5.2, rad * 1.6, ang_deg, pal.bright, 0.36)

	case .Blood, .None:
		draw_radial_bleed(r, pos, rad * 14.0 * p_scale, pal.deep, 0.38)
		draw_soft_plume(r, pos - dir * 7.0, rad * 5.5, rad * 2.1, ang_deg, pal.mid, 0.58)
		rl.DrawCircleV({pos.x, pos.y}, max(rad * 0.85, 2.2), color_alpha(pal.bright, 0.90))
		rl.DrawCircleV({pos.x, pos.y}, max(rad * 0.42, 1.3), color_alpha(pal.core, 0.92))
	}
}

render_spec_knife_vfx :: proc(
	r: ^Renderer,
	pos, vel: [2]f32,
	spec: structs.Spec_Type,
	power, t: f32,
	seed: u32,
) {
	pal := spec_palette(spec)
	p_scale := min(power, 1.35)
	ang_rad := math.atan2(vel.y, vel.x)
	ang_deg := ang_rad * (180.0 / math.PI)
	dir := [2]f32{math.cos(ang_rad), math.sin(ang_rad)}

	draw_radial_bleed(r, pos, 40.0 * p_scale, pal.deep, 0.28)
	draw_radial_bleed(r, pos, 20.0 * p_scale, pal.mid, 0.34)

	switch spec {
	case .Fire:
		draw_soft_plume(r, pos - dir * 5.0, 28.0, 11.0, ang_deg, pal.mid, 0.58)
		draw_soft_plume(r, pos + dir * 2.0, 15.0, 6.0, ang_deg, pal.bright, 0.66)
		draw_fire_embers(r, pos - dir * 6.0, 5.5, 13.0, 2, t, 0.82, seed, pal)
	case .Water:
		draw_tapered_arc(pos, 12.0, t * 14.0, t * 14.0 + 3.2, 8, 3.4, pal.bright, 0.82)
		rl.DrawLineEx({pos.x - dir.x * 13.0, pos.y - dir.y * 13.0}, {pos.x + dir.x * 10.0, pos.y + dir.y * 10.0}, 4.0, color_alpha(pal.mid, 0.86))
		rl.DrawLineEx({pos.x - dir.x * 6.0, pos.y - dir.y * 6.0}, {pos.x + dir.x * 10.0, pos.y + dir.y * 10.0}, 2.0, color_alpha(pal.core, 0.92))
	case .Earth:
		draw_faceted_shard(pos + dir * 2.0, ang_rad, 22.0, 5.6, color_alpha(pal.core, 0.90), color_alpha(pal.mid, 0.88))
	case .Wind:
		draw_tapered_arc(pos, 13.5, ang_rad - 1.3, ang_rad + 1.3, 8, 3.4, pal.bright, 0.86)
		draw_tapered_arc(pos, 11.0, t * 18.0, t * 18.0 + 2.8, 7, 2.0, pal.core, 0.80)
	case .Storm:
		step_seed := seed ~ u32(int(t * 20.0)) * 541
		draw_lightning_bolt(pos - dir * 13.0, pos + dir * 10.0, step_seed, 4, 4.5, pal.mid, pal.core, 0.92)
	case .Ice:
		draw_faceted_shard(pos + dir * 2.0, ang_rad, 22.0, 4.8, color_alpha(pal.core, 0.94), color_alpha(pal.mid, 0.88))
	case .Blood, .None:
		draw_soft_plume(r, pos - dir * 3.0, 22.0, 8.0, ang_deg, pal.mid, 0.54)
		rl.DrawLineEx({pos.x - dir.x * 12.0, pos.y - dir.y * 12.0}, {pos.x + dir.x * 10.0, pos.y + dir.y * 10.0}, 3.6, color_alpha(pal.bright, 0.88))
	}
}

render_spec_orb_vfx :: proc(
	r: ^Renderer,
	pos: [2]f32,
	rad, aura: f32,
	spec: structs.Spec_Type,
	power, t: f32,
	seed: u32,
) {
	pal := spec_palette(spec)
	p_scale := min(power, 1.35)
	pulse := 0.90 + 0.10 * math.sin(t * 9.0 + vfx_rand01(seed) * math.TAU)

	draw_radial_bleed(r, pos, aura * 1.50 * pulse, pal.deep, 0.30)
	draw_radial_bleed(r, pos, aura * 0.95 * pulse, pal.mid, 0.32 * p_scale)

	switch spec {
	case .Fire:
		// Mini blazing solar core + orbiting ember tongues
		for k in 0 ..< 3 {
			ang := t * 2.8 + f32(k) * (math.TAU / 3.0)
			bp := pos + [2]f32{math.cos(ang) * rad * 0.8, math.sin(ang) * rad * 0.6}
			draw_fire_tongue(r, bp, rad * 1.70, rad * 0.78, t, 0.88, seed + u32(k) * 31, pal)
		}
		draw_tapered_arc(pos, aura, t * 2.0, t * 2.0 + 2.4, 10, 3.0, pal.mid, 0.64)
		draw_tapered_arc(pos, aura, t * 2.0 + math.PI, t * 2.0 + math.PI + 2.4, 10, 3.0, pal.bright, 0.58)
		draw_fire_embers(r, pos, aura * 0.65, 17.0, 3, t, 0.82, seed + 89, pal)

	case .Water:
		// Concentric rippling hydro-orb aura + liquid specular rings
		for k in 0 ..< 2 {
			phase := vfx_frac(t * 0.9 + f32(k) * 0.5)
			env := math.sin(phase * math.PI)
			rr := aura * (0.28 + 0.74 * phase)
			draw_elliptical_ripple(pos, rr, rr, 16, 2.4, pal.bright, 0.68 * env)
		}
		draw_tapered_arc(pos, aura * 0.88, t * 2.2, t * 2.2 + 2.5, 10, 3.0, pal.mid, 0.70)
		draw_tapered_arc(pos, aura * 0.62, -t * 2.8, -t * 2.8 + 2.1, 8, 2.0, pal.core, 0.60)

	case .Earth:
		// Orbiting 2-tone faceted mineral shards around the aura + pulsing tremor arcs
		for k in 0 ..< 4 {
			ang := t * 2.1 + f32(k) * (math.TAU * 0.25)
			sp := pos + [2]f32{math.cos(ang) * (aura * 0.78), math.sin(ang) * (aura * 0.78)}
			draw_faceted_shard(sp, ang + 0.7, 11.5, 4.4, color_alpha(pal.core, 0.88), color_alpha(pal.mid, 0.86))
		}
		draw_tapered_arc(pos, aura, t * 1.2, t * 1.2 + 1.6, 6, 2.8, pal.mid, 0.62)
		draw_tapered_arc(pos, aura, t * 1.2 + math.PI, t * 1.2 + math.PI + 1.6, 6, 2.8, pal.mid, 0.62)

	case .Wind:
		// Miniature spinning 3-arm cyclone
		for k in 0 ..< 3 {
			ang := t * 5.8 + f32(k) * (math.TAU / 3.0)
			draw_tapered_spiral(pos, rad * 1.1, aura, ang, ang + 2.1, 10, 3.2, pal.bright, 0.74)
		}

	case .Storm:
		step_seed := seed ~ u32(int(t * 16.0)) * 613
		for k in 0 ..< 3 {
			ang := t * 2.5 + f32(k) * (math.TAU / 3.0)
			tip := pos + [2]f32{math.cos(ang) * aura, math.sin(ang) * aura}
			draw_lightning_bolt(pos, tip, step_seed + u32(k) * 43, 4, 6.0, pal.mid, pal.core, 0.86)
		}

	case .Ice, .Blood, .None:
		draw_tapered_arc(pos, aura, t * 2.2, t * 2.2 + 2.8, 10, 3.0, pal.bright, 0.74)
		draw_tapered_arc(pos, aura, t * 2.2 + math.PI, t * 2.2 + math.PI + 2.8, 10, 3.0, pal.mid, 0.66)
	}

	rl.DrawCircleV({pos.x, pos.y}, rad * 1.05 * pulse, color_alpha(pal.mid, 0.90))
	rl.DrawCircleV({pos.x, pos.y}, max(rad * 0.52, 2.0), color_alpha(pal.core, 0.95))
}

// -----------------------------------------------------------------------------
// Specialized Player Ability VFX (Sweep, Stab/Lunge, Nova, Shield/Reflect/Haste/Dash)
// -----------------------------------------------------------------------------

render_spec_sweep_vfx :: proc(
	r: ^Renderer,
	origin, swing_dir: [2]f32,
	swing_range, half_angle, strike_p, linger_p, fade: f32,
	spec: structs.Spec_Type,
	power, t: f32,
) {
	pal := spec_palette(spec)
	p_scale := min(power, 1.45)
	center_rad := math.atan2(swing_dir.y, swing_dir.x)
	// Match exact gameplay sector angle and reach
	start_rad := center_rad - half_angle
	end_rad := center_rad + half_angle
	blade_rad := start_rad + (end_rad - start_rad) * strike_p
	// During the strike, trail sweeps behind the blade; once completed, the full arc lingers & dissipates
	trail_start := max(start_rad, blade_rad - (end_rad - start_rad) * 0.92) if linger_p <= 0.001 else start_rad + (end_rad - start_rad) * (linger_p * 0.14)
	trail_end := blade_rad if linger_p <= 0.001 else end_rad

	bleed_center := origin + swing_dir * (swing_range * 0.52)
	draw_radial_bleed(r, bleed_center, swing_range * 1.65, pal.deep, 0.44 * fade * p_scale)

	seed := vfx_pos_seed(origin)

	switch spec {
	case .Fire:
		// Thick roaring flame whip hugging the exact swing sector (tangential plumes stay inside swing_range)
		draw_tapered_arc(origin, swing_range * 0.80, trail_start, trail_end, 14, 15.0, pal.deep, 0.52 * fade)
		draw_tapered_arc(origin, swing_range * 0.89, trail_start, trail_end, 14, 11.5, pal.mid, 0.78 * fade)
		draw_tapered_arc(origin, swing_range * 0.96, trail_start + 0.08, trail_end, 12, 5.0, pal.bright, 0.88 * fade)
		for k in 0 ..< 7 {
			ks := seed + u32(k) * 71 + 13
			u := f32(k) / 6.0
			ang := trail_start + (trail_end - trail_start) * u
			rr := swing_range * (0.64 + 0.22 * u)
			fp := origin + [2]f32{math.cos(ang) * rr, math.sin(ang) * rr}
			// Orient flame licks tangentially along the slash arc with organic flicker (never poking outside the hitbox)
			flicker := 0.84 + 0.16 * math.sin(t * 16.0 + f32(k) * 1.9 + vfx_rand01(ks) * math.TAU)
			tang_deg := (ang + math.PI * 0.5) * (180.0 / math.PI) + math.sin(t * 13.0 + f32(k) * 2.3) * 14.0
			plume_l := (24.0 + 12.0 * u) * flicker
			plume_w := (12.0 + 5.0 * u) * (1.0 - linger_p * 0.22)
			draw_soft_plume(r, fp, plume_l * 1.15, plume_w * 1.25, tang_deg, pal.deep, 0.36 * fade)
			draw_soft_plume(r, fp, plume_l * 0.90, plume_w * 0.88, tang_deg, pal.mid, 0.52 * fade)
			draw_soft_plume(r, fp, plume_l * 0.55, plume_w * 0.50, tang_deg, pal.bright, 0.58 * fade)
		}
		// Subtle drifting embers suspended strictly inside the slashed sector
		for k in 0 ..< 6 {
			ks := seed + u32(k) * 97 + 5
			u := (f32(k) + 0.5) / 6.0
			ang := clamp(trail_start + (trail_end - trail_start) * u + linger_p * 0.12, start_rad, end_rad)
			rr := swing_range * (0.48 + 0.42 * vfx_rand01(ks))
			ep := origin + [2]f32{math.cos(ang) * rr, math.sin(ang) * rr}
			draw_radial_bleed(r, ep, 4.8, pal.mid, 0.28 * fade)
			rl.DrawCircleV({ep.x, ep.y}, 2.2 * (1.0 - linger_p * 0.4), color_alpha(pal.core, 0.92 * fade))
		}
		tip := origin + [2]f32{math.cos(trail_end), math.sin(trail_end)} * (swing_range * 0.90)
		draw_radial_bleed(r, tip, 24.0, pal.bright, 0.44 * fade)

	case .Water:
		// Thick cresting tidal wave filling the exact sector + sparkling spray inside swing_range
		draw_tapered_arc(origin, swing_range * 0.68, trail_start, trail_end, 14, 16.0, pal.deep, 0.58 * fade)
		draw_tapered_arc(origin, swing_range * 0.85, trail_start, trail_end, 16, 11.5, pal.mid, 0.86 * fade)
		draw_tapered_arc(origin, swing_range * 0.97, trail_start + 0.06, trail_end, 14, 4.6, pal.core, 0.94 * fade)
		// Trailing caustic shimmer rolling forward up to the edge during linger
		draw_tapered_arc(origin, swing_range * (0.54 + 0.22 * linger_p), trail_start + 0.12, trail_end - 0.08, 12, 3.8, pal.bright, 0.64 * fade)
		for k in 0 ..< 10 {
			ks := seed + u32(k) * 53 + 7
			u := f32(k) / 9.0
			ang := trail_start + (trail_end - trail_start) * u
			dist := swing_range * (0.64 + (0.20 + 0.14 * linger_p) * (0.5 + 0.5 * vfx_rand01(ks + 3)))
			grav_y := linger_p * linger_p * 9.0 - math.sin(linger_p * math.PI) * 6.0
			dp := origin + [2]f32{math.cos(ang) * dist, math.sin(ang) * dist + grav_y}
			rl.DrawCircleV({dp.x, dp.y}, 3.0 * (1.0 - linger_p * 0.35), color_alpha(pal.bright, 0.88 * fade))
			rl.DrawCircleV({dp.x - 0.6, dp.y - 0.6}, 1.4, color_alpha(pal.core, 0.95 * fade))
		}

	case .Earth:
		// Heavy tectonic cleave: thick glowing stone rim + jagged fissures & faceted slabs inside swing_range
		draw_tapered_arc(origin, swing_range * 0.84, trail_start, trail_end, 12, 11.5, pal.mid, 0.72 * fade)
		draw_tapered_arc(origin, swing_range * 0.95, trail_start, trail_end, 12, 4.6, pal.bright, 0.88 * fade)
		for k in 0 ..< 5 {
			u := (f32(k) + 0.25) / 5.0
			ang := trail_start + (trail_end - trail_start) * u
			dir := [2]f32{math.cos(ang), math.sin(ang)}
			perp := [2]f32{-dir.y, dir.x}
			p0 := origin + dir * (swing_range * 0.22)
			p1 := origin + dir * (swing_range * 0.58) + perp * (7.5 if k % 2 == 0 else -7.5)
			p2 := origin + dir * (swing_range * 0.96)
			rl.DrawLineEx({p0.x, p0.y}, {p1.x, p1.y}, 4.2, color_alpha(pal.bright, 0.86 * fade))
			rl.DrawLineEx({p1.x, p1.y}, {p2.x, p2.y}, 2.8, color_alpha(pal.core, 0.84 * fade))
			hover_y := -math.sin(clamp(strike_p * 0.6 + linger_p * 0.7, f32(0.0), f32(1.0)) * math.PI) * 9.0
			sp := origin + dir * (swing_range * 0.86) + [2]f32{0, hover_y}
			draw_faceted_shard(sp, ang + linger_p * 0.7, 15.0, 6.2, color_alpha(pal.core, 0.92 * fade), color_alpha(pal.mid, 0.90 * fade))
		}

	case .Wind:
		// Triple thick razor slipstream crescents layered cleanly inside swing_range
		draw_tapered_arc(origin, swing_range * 0.97, trail_start, trail_end, 16, 5.4, pal.core, 0.94 * fade)
		draw_tapered_arc(origin, swing_range * 0.82, trail_start, trail_end, 16, 7.8, pal.mid, 0.84 * fade)
		draw_tapered_arc(origin, swing_range * 0.64, trail_start + 0.06, trail_end - 0.06, 14, 4.8, pal.bright, 0.72 * fade)
		// Whistling tangent wind needles gliding along the lingering arc inside swing_range
		for k in 0 ..< 8 {
			u := f32(k) / 7.0
			ang := clamp(trail_start + (trail_end - trail_start) * u + linger_p * 0.18, start_rad, end_rad)
			rr := swing_range * (0.56 + 0.38 * f32(k % 3) * 0.5)
			p := origin + [2]f32{math.cos(ang) * rr, math.sin(ang) * rr}
			tang := [2]f32{-math.sin(ang), math.cos(ang)}
			rl.DrawLineEx({p.x - tang.x * 11.0, p.y - tang.y * 11.0}, {p.x + tang.x * 11.0, p.y + tang.y * 11.0}, 2.4, color_alpha(pal.core, 0.86 * fade))
		}

	case .Storm:
		step_seed := u32(int(t * 22.0)) * 919
		prev := origin + [2]f32{math.cos(trail_start), math.sin(trail_start)} * (swing_range * 0.94)
		for s in 1 ..= 5 {
			ang := trail_start + (trail_end - trail_start) * (f32(s) / 5.0)
			cur := origin + [2]f32{math.cos(ang), math.sin(ang)} * (swing_range * 0.94)
			draw_lightning_bolt(prev, cur, step_seed + u32(s) * 41, 4, 7.0, pal.mid, pal.core, fade)
			prev = cur
		}

	case .Ice:
		draw_tapered_arc(origin, swing_range * 0.90, trail_start, trail_end, 14, 7.6, pal.mid, 0.82 * fade)
		draw_tapered_arc(origin, swing_range * 0.96, trail_start, trail_end, 12, 3.6, pal.core, 0.92 * fade)
		for k in 0 ..< 6 {
			ang := trail_start + (trail_end - trail_start) * (f32(k) / 5.0)
			sp := origin + [2]f32{math.cos(ang), math.sin(ang)} * (swing_range * 0.86)
			draw_faceted_shard(sp, ang, 16.0, 4.8, color_alpha(pal.core, 0.94 * fade), color_alpha(pal.mid, 0.88 * fade))
		}

	case .Blood, .None:
		draw_tapered_arc(origin, swing_range * 0.88, trail_start, trail_end, 14, 10.5, pal.mid, 0.84 * fade)
		draw_tapered_arc(origin, swing_range * 0.96, trail_start + 0.06, trail_end, 12, 4.0, pal.bright, 0.90 * fade)
	}
}

render_spec_thrust_vfx :: proc(
	r: ^Renderer,
	origin, dir: [2]f32,
	base_offset, reach, half_width, linger_p, fade: f32,
	spec: structs.Spec_Type,
	power, t: f32,
) {
	pal := spec_palette(spec)
	p_scale := min(power, 1.45)
	// Exact gameplay capsule span: origin -> origin + dir * reach, lateral half-width = half_width
	start := origin + dir * base_offset
	tip := origin + dir * reach
	length := max(reach - base_offset, f32(8.0))
	mid := (start + tip) * 0.5
	perp := [2]f32{-dir.y, dir.x}
	ang_rad := math.atan2(dir.y, dir.x)
	ang_deg := ang_rad * (180.0 / math.PI)
	seed := vfx_pos_seed(origin)

	draw_radial_bleed(r, mid, length * 1.15, pal.deep, 0.42 * fade * p_scale)
	draw_radial_bleed(r, tip - dir * (half_width * 0.4), half_width * 3.8 * p_scale, pal.mid, 0.46 * fade)

	switch spec {
	case .Fire:
		// Full-width roaring flame pillar fitting snugly inside the capsule hitbox
		draw_soft_plume(r, mid, length * 1.04, half_width * 2.2, ang_deg, pal.deep, 0.50 * fade)
		draw_soft_plume(r, mid + dir * (length * 0.04), length * 0.96, half_width * 1.55, ang_deg, pal.mid, 0.68 * fade)
		draw_soft_plume(r, tip - dir * (length * 0.24), length * 0.50, half_width * 0.92, ang_deg, pal.bright, 0.74 * fade)
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, half_width * 0.34, color_alpha(pal.core, 0.92 * fade))
		// 3 buoyant flame tongues rising along the thrust shaft
		rise_y := -linger_p * 10.0
		for k in 0 ..< 3 {
			u := 0.24 + f32(k) * 0.32
			fp := start + dir * (length * u) + [2]f32{0, rise_y}
			draw_fire_tongue(r, fp, half_width * (1.45 + 0.45 * u), half_width * (0.95 + 0.20 * u), t, fade, seed + u32(k) * 67 + 313, pal)
		}
		draw_fire_embers(r, tip - dir * (half_width * 0.5), half_width * 0.85, 22.0 + linger_p * 12.0, 5, t, fade, seed + 419, pal)

	case .Water:
		// Thick undulating pressurized hydro-jet bounded within half_width & tip
		prev := start
		for s in 1 ..= 7 {
			u := f32(s) / 7.0
			wave := math.sin(t * 28.0 - u * 7.5) * (half_width * 0.42) * math.sin(u * math.PI)
			cur := start + dir * (length * u) + perp * wave
			rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, half_width * 0.82, color_alpha(pal.mid, 0.84 * fade))
			rl.DrawLineEx({prev.x, prev.y}, {cur.x, cur.y}, half_width * 0.34, color_alpha(pal.core, 0.92 * fade))
			prev = cur
		}
		// Twin cresting foam arcs whose leading edge kisses exact `tip`
		crest_r := half_width * 0.92
		crest_c := tip - dir * crest_r
		draw_tapered_arc(crest_c, crest_r, ang_rad - 1.25, ang_rad + 1.25, 10, 5.4, pal.mid, 0.86 * fade)
		draw_tapered_arc(crest_c, crest_r * 0.96, ang_rad - 1.05, ang_rad + 1.05, 10, 3.0, pal.core, 0.94 * fade)
		draw_water_droplets(tip - dir * (half_width * 0.6), half_width * 0.95, 7, t, fade, seed + 521, pal)

	case .Earth:
		// Heavy jagged tectonic fissure spear + 5 faceted rock shards packed tightly up to exact `tip`
		p1 := start + dir * (length * 0.34) + perp * (half_width * 0.42)
		p2 := start + dir * (length * 0.68) - perp * (half_width * 0.40)
		rl.DrawLineEx({start.x, start.y}, {p1.x, p1.y}, half_width * 0.62, color_alpha(pal.mid, 0.88 * fade))
		rl.DrawLineEx({p1.x, p1.y}, {p2.x, p2.y}, half_width * 0.50, color_alpha(pal.bright, 0.90 * fade))
		rl.DrawLineEx({p2.x, p2.y}, {tip.x, tip.y}, half_width * 0.36, color_alpha(pal.core, 0.92 * fade))
		// Lateral branching crack spurs staying strictly inside half_width
		spur_a := p1 + perp * (half_width * 0.56) + dir * (half_width * 0.35)
		spur_b := p2 - perp * (half_width * 0.56) + dir * (half_width * 0.35)
		rl.DrawLineEx({p1.x, p1.y}, {spur_a.x, spur_a.y}, 3.6, color_alpha(pal.bright, 0.82 * fade))
		rl.DrawLineEx({p2.x, p2.y}, {spur_b.x, spur_b.y}, 3.6, color_alpha(pal.bright, 0.82 * fade))
		hover_y := -math.sin(linger_p * math.PI) * 7.5
		shard_base := tip - dir * (half_width * 0.62)
		for k in -2 ..= 2 {
			sa := ang_rad + f32(k) * 0.38
			sh_len := half_width * (1.05 - math.abs(f32(k)) * 0.14)
			sp := shard_base + [2]f32{math.cos(sa) * (half_width * 0.25), math.sin(sa) * (half_width * 0.25) + hover_y}
			draw_faceted_shard(
				sp,
				sa,
				sh_len,
				half_width * 0.38,
				color_alpha(pal.core, 0.92 * fade),
				color_alpha(pal.mid, 0.90 * fade),
			)
		}

	case .Wind:
		// Piercing gale lance + twin parallel slipstreams + 4 chevrons bounded strictly within [start..tip] & half_width
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, half_width * 0.36, color_alpha(pal.core, 0.94 * fade))
		for s in -1 ..= 1 {
			if s == 0 do continue
			off := perp * (f32(s) * half_width * 0.72)
			a := start + dir * (length * 0.08) + off
			b := tip - dir * (half_width * 0.25) + off
			rl.DrawLineEx({a.x, a.y}, {b.x, b.y}, 3.0, color_alpha(pal.mid, 0.80 * fade))
		}
		for k in 0 ..< 4 {
			u := clamp(0.22 + f32(k) * 0.20 + linger_p * 0.14, f32(0.18), f32(0.86))
			rad_k := half_width * (0.62 + f32(k) * 0.11)
			c := start + dir * (length * u) - dir * (rad_k * 0.45)
			draw_tapered_arc(c, rad_k, ang_rad - 1.05, ang_rad + 1.05, 10, 4.4, pal.bright, 0.88 * fade)
			draw_tapered_arc(c, rad_k * 0.95, ang_rad - 0.80, ang_rad + 0.80, 8, 2.2, pal.core, 0.86 * fade)
		}

	case .Storm:
		step_seed := u32(int(t * 24.0)) * 733
		draw_lightning_bolt(start, tip, step_seed, 6, half_width * 0.65, pal.mid, pal.core, fade)
		draw_lightning_bolt(start, tip, step_seed + 137, 5, half_width * 0.80, pal.bright, pal.core, fade * 0.78)

	case .Ice:
		draw_faceted_shard(mid + dir * (length * 0.08), ang_rad, length * 0.92, half_width * 0.68, color_alpha(pal.core, 0.94 * fade), color_alpha(pal.mid, 0.88 * fade))
		for k in -1 ..= 1 {
			if k == 0 do continue
			sa := ang_rad + f32(k) * 0.40
			draw_faceted_shard(tip - dir * (half_width * 0.6) + perp * (f32(k) * half_width * 0.35), sa, half_width * 0.95, half_width * 0.30, color_alpha(pal.core, 0.92 * fade), color_alpha(pal.mid, 0.86 * fade))
		}

	case .Blood, .None:
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, half_width * 0.82, color_alpha(pal.mid, 0.86 * fade))
		rl.DrawLineEx({start.x, start.y}, {tip.x, tip.y}, half_width * 0.34, color_alpha(pal.core, 0.92 * fade))
	}
}

render_spec_nova_vfx :: proc(
	r: ^Renderer,
	pos: [2]f32,
	radius, progress, fade: f32,
	spec: structs.Spec_Type,
	power, t: f32,
) {
	seed := vfx_pos_seed(pos)
	switch spec {
	case .Fire:
		draw_fire_blast_vfx(r, pos, radius, progress, fade, t, seed)
	case .Water:
		pal := spec_palette(.Water)
		cur_rad := radius * (0.25 + 0.75 * math.sqrt(clamp(progress, f32(0.0), f32(1.0))))
		draw_radial_bleed(r, pos, cur_rad * 1.75, pal.deep, 0.46 * fade * min(power, 1.3))
		draw_radial_bleed(r, pos, cur_rad * 1.15, pal.mid, 0.34 * fade)
		// Multi-ring surging tidal wave + cresting foam arcs
		draw_elliptical_ripple(pos, cur_rad, cur_rad, 24, 3.0, pal.core, 0.86 * fade)
		draw_elliptical_ripple(pos, max(cur_rad - 7.0, 2.0), max(cur_rad - 7.0, 2.0), 20, 2.4, pal.mid, 0.74 * fade)
		for k in 0 ..< 6 {
			ang := f32(k) * (math.TAU / 6.0) + progress * 1.2
			draw_tapered_arc(pos, cur_rad * 0.96, ang, ang + 0.85, 6, 6.0, pal.bright, 0.78 * fade)
		}
		draw_water_droplets(pos, cur_rad * 1.05, 8, t, fade, seed + 41, pal)
	case .Earth:
		draw_earth_quake_vfx(r, pos, radius, progress, fade, seed)
	case .Wind:
		draw_wind_gust_vfx(r, pos, radius, progress, fade, t, seed)
	case .Storm:
		pal := spec_palette(.Storm)
		cur_rad := radius * (0.25 + 0.75 * progress)
		draw_radial_bleed(r, pos, cur_rad * 1.7, pal.deep, 0.48 * fade)
		step_seed := seed ~ u32(int(t * 22.0)) * 829
		for k in 0 ..< 8 {
			ang := f32(k) * (math.TAU / 8.0) + vfx_rand_signed(step_seed + u32(k)) * 0.2
			tip := pos + [2]f32{math.cos(ang), math.sin(ang)} * cur_rad
			draw_lightning_bolt(pos, tip, step_seed + u32(k) * 53, 5, 8.5, pal.mid, pal.core, fade)
		}
	case .Ice:
		pal := spec_palette(.Ice)
		cur_rad := radius * (0.25 + 0.75 * progress)
		draw_radial_bleed(r, pos, cur_rad * 1.65, pal.deep, 0.44 * fade)
		for k in 0 ..< 10 {
			ang := f32(k) * (math.TAU / 10.0)
			sp := pos + [2]f32{math.cos(ang), math.sin(ang)} * (cur_rad * 0.88)
			draw_faceted_shard(sp, ang, 20.0, 5.2, color_alpha(pal.core, 0.92 * fade), color_alpha(pal.mid, 0.86 * fade))
		}
	case .Blood, .None:
		pal := spec_palette(spec)
		cur_rad := radius * (0.25 + 0.75 * progress)
		draw_radial_bleed(r, pos, cur_rad * 1.7, pal.deep, 0.48 * fade)
		draw_tapered_arc(pos, cur_rad, 0, math.TAU, 20, 5.5, pal.mid, 0.82 * fade)
		draw_tapered_arc(pos, cur_rad * 0.85, 0, math.TAU, 18, 2.8, pal.core, 0.74 * fade)
	}
}

render_spec_player_aura_vfx :: proc(
	r: ^Renderer,
	p_pos: [2]f32,
	ring_r: f32,
	spec: structs.Spec_Type,
	t: f32,
	intensity: f32,
	seed: u32,
) {
	pal := spec_palette(spec)
	pulse := 0.92 + 0.08 * math.sin(t * 10.0)
	draw_radial_bleed(r, p_pos, ring_r * 2.6 * pulse, pal.deep, 0.34 * intensity)
	draw_radial_bleed(r, p_pos, ring_r * 1.45 * pulse, pal.mid, 0.24 * intensity)

	switch spec {
	case .Fire:
		for k in 0 ..< 3 {
			ang := t * 3.0 + f32(k) * (math.TAU / 3.0)
			bp := p_pos + [2]f32{math.cos(ang) * ring_r, math.sin(ang) * ring_r * 0.85}
			draw_fire_tongue(r, bp, 15.0, 7.5, t, 0.85 * intensity, seed + u32(k) * 31, pal)
		}
		draw_tapered_arc(p_pos, ring_r, t * 2.6, t * 2.6 + 2.5, 10, 3.2, pal.bright, 0.74 * intensity)
		draw_tapered_arc(p_pos, ring_r, t * 2.6 + math.PI, t * 2.6 + math.PI + 2.5, 10, 3.2, pal.mid, 0.68 * intensity)

	case .Water:
		draw_tapered_arc(p_pos, ring_r, t * 2.4, t * 2.4 + 2.8, 12, 3.8, pal.mid, 0.78 * intensity)
		draw_tapered_arc(p_pos, ring_r, t * 2.4 + math.PI, t * 2.4 + math.PI + 2.8, 12, 3.8, pal.bright, 0.74 * intensity)
		draw_tapered_arc(p_pos, ring_r - 2.0, -t * 3.2, -t * 3.2 + 1.9, 8, 2.2, pal.core, 0.72 * intensity)

	case .Earth:
		// Interlocking floating 2-tone mineral-stone bulwark shards orbiting the player
		for k in 0 ..< 5 {
			ang := t * 1.5 + f32(k) * (math.TAU / 5.0)
			sp := p_pos + [2]f32{math.cos(ang) * ring_r, math.sin(ang) * ring_r}
			draw_faceted_shard(sp, ang + math.PI * 0.5, 12.0, 4.6, color_alpha(pal.core, 0.90 * intensity), color_alpha(pal.mid, 0.86 * intensity))
		}

	case .Wind:
		for k in 0 ..< 3 {
			ang := t * 6.2 + f32(k) * (math.TAU / 3.0)
			draw_tapered_spiral(p_pos, ring_r * 0.85, ring_r * 1.28, ang, ang + 2.05, 9, 3.2, pal.bright, 0.80 * intensity)
		}

	case .Storm:
		step_seed := seed ~ u32(int(t * 18.0)) * 509
		for k in 0 ..< 3 {
			a0 := t * 3.5 + f32(k) * (math.TAU / 3.0)
			a1 := a0 + 1.4
			p0 := p_pos + [2]f32{math.cos(a0) * ring_r, math.sin(a0) * ring_r}
			p1 := p_pos + [2]f32{math.cos(a1) * ring_r, math.sin(a1) * ring_r}
			draw_lightning_bolt(p0, p1, step_seed + u32(k) * 29, 4, 4.5, pal.mid, pal.core, intensity)
		}

	case .Ice, .Blood, .None:
		draw_tapered_arc(p_pos, ring_r, t * 2.5, t * 2.5 + 3.0, 12, 3.4, pal.bright, 0.78 * intensity)
		draw_tapered_arc(p_pos, ring_r, t * 2.5 + math.PI, t * 2.5 + math.PI + 3.0, 12, 3.4, pal.mid, 0.72 * intensity)
	}
}
