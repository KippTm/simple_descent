# Art Direction & Rendering Pipeline

## 1. Visual Direction: "Souls-like 4-Color Base + Chromatic Specializations"

The game uses a strict contrast hierarchy to keep dense horde combat readable while making progression and threats immediately recognizable.

### Core Rules
* **Decaying World & Standard Entities (Strict 4-Color Palette):** All environment tiles, ruins, debris, standard enemies, and base UI chrome are restricted to a desaturated, gritty 4-color palette (e.g., deep charcoal, ash blue-gray, dead-wood brown, and bone).
* **Layer Progression via Palette Swaps:** Each vertical layer defines its own 4-color base palette. Descending or ascending shifts the atmosphere of the entire world without requiring separate tilesets per layer.
* **Chromatic Specializations (The Rule-Breakers):** Weapon specializations, upgraded magic abilities, and specialized/elite enemies intentionally break the 4-color constraint with highly saturated accent hues (e.g., arcane violet, toxic green, ember orange).
* **Environmental Hue Bleed:** When a specialized ability fires or an elite enemy moves through a crowd, its color bleeds into and tints the dull 4-color terrain and nearby grunts—making power feel physically intrusive on a dying world.

### Gameplay Benefits
* **Instant Horde Readability:** Low-contrast backgrounds and standard mobs recede visually, keeping projectiles, melee arcs, and elite enemies unmistakable during 40+ enemy swarms.
* **Tangible Progression:** Early runs feel stark and bleak; as melee and magic specializations level up, the player literally brings violent color into the world.
* **Asset Efficiency:** Standard sprites and tilesets can be authored (or adapted from cheap/free packs) in 4-tone grayscale and remapped at runtime.

---

## 2. Asset & Resolution Strategy

* **Virtual Canvas:** Render the game world to a fixed low-resolution `RenderTexture2D` (e.g., `480x270` for 16:9, which scales cleanly by integer factors to 1080p and 1440p) using `TEXTURE_FILTER_POINT`.
* **Source Sprite Format:** Store base environment and standard enemy sheets in 4-level grayscale (values roughly `0.0`, `0.33`, `0.66`, `1.0` in the red channel, with standard alpha).
* **Procedural Combat VFX:** Draw melee cleaves, spell rings, shockwaves, and particle bursts procedurally in Odin rather than baking large sprite sheets. Skill progression scales radius, particle count, and bleed intensity directly in code.
* **Lightweight Motion Juice:** Pair minimal 1–2 frame enemy sprites with procedural squash-and-stretch (`DrawTexturePro`), hit-flash overrides, and knockback.

---

## 3. Multi-Pass Rendering Pipeline (Odin + raylib)

The frame is split into three offscreen/screen passes so the 4-color world stays crisp while specialization colors bleed smoothly across it.

1. **Pass 1 — Base World (`world_rt`):** Draw tiles, props, player, and standard enemies using `palette_swap.fs`. Grayscale textures are mapped to the current layer's 4 colors.
2. **Pass 2 — Specialization & VFX Buffer (`vfx_rt`):** Clear to transparent black (`{0, 0, 0, 0}`). Draw:
	* Specialized enemy cores and auras
	* Weapon specialization trails, spell projectiles, and impact bursts
	* Soft radial "bleed" gradients around active abilities using `BLEND_ADDITIVE`
3. **Pass 3 — Composite to Screen:** Draw `world_rt` to the main window using `composite.fs`, passing `vfx_rt.texture` as a secondary sampler. The shader tints the dull world pixels beneath the VFX buffer and layers bright spell cores on top.
4. **Pass 4 — HUD:** Render crisp pixel UI on top (4-color chrome, with equipped specialization icons breaking the palette to match their element).

---

## 4. Shaders (GLSL 330)

### `assets/shaders/palette_swap.fs`
Maps 4-tone grayscale sprites to the active layer palette, with an optional white hit-flash override for damage feedback.

```glsl
#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;
uniform vec4 u_palette[4]; // 0 = darkest, 3 = lightest
uniform float u_hit_flash; // 0.0 = normal, 1.0 = solid flash

out vec4 finalColor;

void main() {
	vec4 texel = texture(texture0, fragTexCoord);
	if (texel.a < 0.01) {
		discard;
	}

	if (u_hit_flash > 0.5) {
		finalColor = vec4(u_palette[3].rgb, texel.a);
		return;
	}

	// Quantize grayscale red channel into palette index 0..3
	int idx = clamp(int(floor(texel.r * 3.999)), 0, 3);
	finalColor = vec4(u_palette[idx].rgb, texel.a * fragColor.a);
}
```

### `assets/shaders/composite.fs`
Combines the 4-color `world_rt` with the `vfx_rt` specialization buffer, letting saturated abilities stain/light the muted terrain around them.

```glsl
#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0; // world_rt
uniform sampler2D u_vfx_tex; // vfx_rt
uniform float u_bleed_strength; // e.g., 0.65

out vec4 finalColor;

void main() {
	vec4 world = texture(texture0, fragTexCoord);
	vec4 vfx = texture(u_vfx_tex, fragTexCoord);

	// Preserve terrain detail by weighting the tint with world luminance
	float world_luma = dot(world.rgb, vec3(0.299, 0.587, 0.114));
	vec3 stained = mix(world.rgb, vfx.rgb * (0.45 + world_luma * 0.9), clamp(vfx.a * u_bleed_strength, 0.0, 1.0));

	// Add bright emissive core on top so intense spell centers still pop
	vec3 combined = stained + (vfx.rgb * vfx.a * 0.65);

	finalColor = vec4(combined, 1.0);
}
```

---

## 5. Odin + raylib Pipeline Skeleton

```odin
package render

import rl "vendor:raylib"

VIRTUAL_W :: 480
VIRTUAL_H :: 270

Layer_Palette :: [4][4]f32

// Example "Souls-like" Layer 1 base palette (normalized RGBA)
PALETTE_ASH_RUINS :: Layer_Palette{
	{0.07, 0.07, 0.09, 1.0}, // Deep charcoal
	{0.20, 0.24, 0.30, 1.0}, // Ash slate
	{0.42, 0.36, 0.33, 1.0}, // Dead wood / stone
	{0.85, 0.77, 0.66, 1.0}, // Bone highlight
}

Renderer :: struct {
	world_rt: rl.RenderTexture2D,
	vfx_rt: rl.RenderTexture2D,

	palette_shader: rl.Shader,
	palette_loc: i32,
	hit_flash_loc: i32,

	composite_shader: rl.Shader,
	vfx_tex_loc: i32,
	bleed_strength_loc: i32,
}

init_renderer :: proc() -> Renderer {
	r: Renderer
	r.world_rt = rl.LoadRenderTexture(VIRTUAL_W, VIRTUAL_H)
	r.vfx_rt = rl.LoadRenderTexture(VIRTUAL_W, VIRTUAL_H)

	rl.SetTextureFilter(r.world_rt.texture, .POINT)
	rl.SetTextureFilter(r.vfx_rt.texture, .POINT)

	r.palette_shader = rl.LoadShader(nil, "assets/shaders/palette_swap.fs")
	r.palette_loc = rl.GetShaderLocation(r.palette_shader, "u_palette")
	r.hit_flash_loc = rl.GetShaderLocation(r.palette_shader, "u_hit_flash")

	r.composite_shader = rl.LoadShader(nil, "assets/shaders/composite.fs")
	r.vfx_tex_loc = rl.GetShaderLocation(r.composite_shader, "u_vfx_tex")
	r.bleed_strength_loc = rl.GetShaderLocation(r.composite_shader, "u_bleed_strength")

	set_layer_palette(&r, PALETTE_ASH_RUINS)
	return r
}

set_layer_palette :: proc(r: ^Renderer, palette: Layer_Palette) {
	p := palette
	rl.SetShaderValueV(r.palette_shader, r.palette_loc, raw_data(p[:]), .VEC4, 4)
}

set_hit_flash :: proc(r: ^Renderer, enabled: bool) {
	val: f32 = enabled ? 1.0 : 0.0
	rl.SetShaderValue(r.palette_shader, r.hit_flash_loc, &val, .FLOAT)
}

render_frame :: proc(r: ^Renderer, camera: rl.Camera2D, draw_world: proc(), draw_vfx: proc(), draw_hud: proc()) {
	// Pass 1: 4-color base world
	rl.BeginTextureMode(r.world_rt)
	rl.ClearBackground(rl.BLACK)
	rl.BeginMode2D(camera)
	rl.BeginShaderMode(r.palette_shader)
		draw_world()
	rl.EndShaderMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	// Pass 2: Chromatic specializations, elite auras & hue-bleed lights
	rl.BeginTextureMode(r.vfx_rt)
	rl.ClearBackground({0, 0, 0, 0})
	rl.BeginMode2D(camera)
	rl.BeginBlendMode(.ADDITIVE)
		draw_vfx()
	rl.EndBlendMode()
	rl.EndMode2D()
	rl.EndTextureMode()

	// Pass 3: Composite & upscale to window
	bleed: f32 = 0.65
	rl.SetShaderValue(r.composite_shader, r.bleed_strength_loc, &bleed, .FLOAT)

	// OpenGL render textures are vertically flipped; negative height corrects orientation
	src := rl.Rectangle{0, 0, VIRTUAL_W, -VIRTUAL_H}
	dst := rl.Rectangle{0, 0, f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())}

	rl.BeginDrawing()
	rl.ClearBackground(rl.BLACK)
	rl.BeginShaderMode(r.composite_shader)
		rl.SetShaderValueTexture(r.composite_shader, r.vfx_tex_loc, r.vfx_rt.texture)
		rl.DrawTexturePro(r.world_rt.texture, src, dst, {0, 0}, 0, rl.WHITE)
	rl.EndShaderMode()

	// Pass 4: Crisp HUD overlay
	draw_hud()
	rl.EndDrawing()
}

destroy_renderer :: proc(r: ^Renderer) {
	rl.UnloadRenderTexture(r.world_rt)
	rl.UnloadRenderTexture(r.vfx_rt)
	rl.UnloadShader(r.palette_shader)
	rl.UnloadShader(r.composite_shader)
}
```

---

## 6. Moving Toward `art/concept.jpg`: Sprites vs. Procedural/Polygonal Breakdown

Because `palette_swap.fs` multiplies `texel.r * fragColor.r`, **4-tone grayscale pixel-art sprites** (drawn tinted `WHITE` in Pass 1) drop directly into the existing pipeline alongside procedural geometry—inheriting layer palette swaps, bone hit-flashes, dynamic cast shadows, and Pass 3 elemental hue-bleed automatically.

### Asset vs. Procedural Overview

| Visual Element (`art/concept.jpg`) | Recommended Approach | Why & How It Fits the Pipeline |
| :--- | :--- | :--- |
| **Player character** (cloaked wanderer + weapon) | **Sprite sheet** (4-tone grayscale, optional cloak accent) | Organic hood folds, cape flow, and stance cannot be faked cleanly with primitives. Needs a compact sheet (~2–4 walk frames, 1–2 idle frames, horizontal flip or 2–4 directions). |
| **Enemies** (horned beasts, stalkers, spiky brutes, imps) | **Sprite sheets** (4-tone grayscale) | Organic anatomy (horns, teeth, claws, spines) drives horde readability. Pair 2–4 walk frames with procedural squash-and-stretch bob and hit-flash overrides. |
| **Cracked stone floor & dirt patches** | **Small pixel-art tileset** (4–8 seamless `32x32` or `64x64` 4-tone tiles) | Replaces flat procedural flagstone rectangles in `render_ruined_ground` via `DrawTexturePro` picked deterministically with `tile_hash(tx, ty)`. |
| **Ruins, dead trees, dry grass, boulders, bones** | **Static 1-frame pixel-art props** (4-tone grayscale) | Hand-pixelated silhouettes add major environmental atmosphere with zero animation frames; scatter deterministically with `tile_hash`. |
| **HUD portrait & skill/item icons** | **Static pixel-art icons** (`16x16` or `24x24`) | Gives clear visual identity on the skill bar and loadout/inventory screens. |
| **Elemental slashes, trails, sparks & spells** | **Pure procedural / polygonal + shaders** (`src/render/vfx.odin`) | Abilities dynamically scale in range, arc angle, projectile count, and specialization—procedural meshes/ribbons stay hitbox-accurate without an explosion of sprite sheets. |
| **Orange glow lighting nearby mobs & floor** | **Pure shader + radial glow** (`vfx_rt` + `composite.fs`) | Already handled by Pass 2 additive light pools (`glow_tex`) and Pass 3 luminance-weighted hue-bleed. |
| **Ground shadows & contact AO** | **Pure polygonal** (`render_dynamic_shadows`) | Soft ellipses and directional shadow quads projected away from nearby lights work automatically beneath sprite sheets. |
| **Enemy glowing eyes / Elite & Boss cores** | **Procedural dots/plumes** in Pass 2 | Drawn at offsets on top of the Pass 1 sprite inside `vfx_rt`—no separate emissive sprite animation required. |
| **HUD frames, HP/MP bars, "LAYER 1" box, minimap** | **Pure polygonal rectangles/lines** (or optional 9-slice border) | Crisp bordered boxes in Pass 4 already match the concept art's UI chrome. |
| **Distant clouds / fog / vignette** | **Procedural polygons / shader** | Layered scrolling shapes or lightweight shader noise if horizon edges are added later. |

### Achieving Pixel-Crisp Elemental VFX (Like `art/concept.jpg`)
In `art/concept.jpg`, the fire arc combines **sharp, stepped pixel edges** (bright yellow-white core, jagged orange flame licks, tiny crisp ember flecks) with a **soft warm glow** staining the nearby beasts and cracked stones. This can stay 100% procedural by pairing:
1. Soft `glow_tex` pools in `vfx_rt` for **environmental lighting and hue-bleed**, and
2. Crisp jagged polygon ribbons and ember flecks rasterized onto a `.POINT`-filtered `480x270` target so the spell shapes snap to the exact same pixel grid as the world sprites.

### Recommended Incremental Migration Order
Swap elements in one slice at a time—polygons and 4-tone sprites coexist seamlessly in Pass 1:

1. **Ground tiles & static props:** Author 4–6 seamless `64x64` 4-tone grayscale ground tiles and 5–6 static ruin/grass/rock prop sprites (transforms ~70% of screen area immediately).
2. **Player sprite sheet:** Add a `16x16` or `24x24` 4-tone grayscale wanderer sheet (idle + 2–4 walk frames).
3. **Enemy sprite sheets (one tier at a time):** Replace silhouettes incrementally—Basic Chaser → Fast Stalker → Ranged Shooter → Heavy Brute → Elite Vanguard → Boss/Guardians.
4. **HUD ability icons & portrait:** Replace vector skill-bar icons with `16x16` / `24x24` pixel-art icons.
5. **Keep VFX, shadows, lighting & UI chrome procedural:** Continue iterating on polygonal elemental meshes, hit-accurate trails, dynamic shadows, and `composite.fs` hue-bleed directly in Odin.

---

## 7. Next Implementation Milestones

1. **Grayscale Asset Conversion:** Build a small script to quantize prototype tiles/sprites into 4 exact luminance bands (`0, 85, 170, 255`) so `palette_swap.fs` maps cleanly without stray mid-tones.
2. **Layer-Scoped Specialization Color Table:** Maintain the data-driven chromatic palette for Layer 1's exclusive basic element spires (`Fire` ember orange, `Water` vivid azure, `Earth` deep earthy umber-brown, `Wind` luminous gale-mint) shared by spires, spire guardians, ground hazards, player skills, and HUD icons, while keeping room for distinct Layer 2+ specialization hues (`Blood`, `Ice`, `Storm`).
3. **Pixel-Crisp vs. Soft VFX Split (Optional Polish):** Evaluate splitting crisp `.POINT`-filtered spell ribbons from soft `.BILINEAR` hue-bleed light pools to match `art/concept.jpg`'s sharp flame edges.
4. **Integer Letterboxing:** Upgrade `dst` in Pass 3 to snap to the largest integer scale factor that fits the window (with black bars if needed) to eliminate pixel shimmer on non-16:9 monitors.
