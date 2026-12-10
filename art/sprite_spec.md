# Project Descent — Sprite Sheet Specification

Concrete asset specification to bring the in-game world toward [concept.jpg](concept.jpg) while adhering to the 4-color + chromatic hue-bleed rendering pipeline defined in [../docs/art.md](../docs/art.md) and implemented in `src/render/pipeline.odin` and `src/render/render.odin`.

---

## 1. Global Authoring Standards

Every sprite sheet must follow these rules so assets integrate cleanly into `palette_swap.fs`, dynamic cast shadows, and Pass 3 elemental hue-bleed without mixed pixel sizes ("mixels") or contrast mud.

### 1.1 Palette & File Format
* **File format:** Uncompressed `.png` with **hard 1-bit transparency** (`alpha = 0` or `255`). No anti-aliasing, feathering, or semi-transparent pixels on Pass 1 sprites.
* **Pass 1 (Base World) — Strict 4-Tone Grayscale:** Author using **only four exact `R=G=B` values** so `palette_swap.fs` quantizes cleanly across every layer palette (`Ash Ruins`, `Sunken Crypt`, `Iron Ossuary`, `Bleached Abyss`):

| Tone Constant | Grayscale (`R=G=B`) | Hex | Visual Role |
| :--- | :--- | :--- | :--- |
| `TONE_0` | `0` | `#000000` | Bold outer silhouettes/outlines, ground cracks, deep crevices, recessed rune grooves, eye/core sockets |
| `TONE_1` | `85` | `#555555` | Primary dark fill (stone slabs, dark tunics/hides, recessed masonry, shadow planes) |
| `TONE_2` | `170` | `#AAAAAA` | Mid-tone forms (weathered stone rims, armor plates, leather straps, bark, dry grass stems) |
| `TONE_3` | `255` | `#FFFFFF` | High-contrast accents (steel blades, wand tips, bone masks/horns/teeth, shoulder rim-lights) |

* **Pass 2 (Emissive Mask Sheets) — White-on-Transparent:** For sprites with glowing elemental runes or cores (`spires_emissive.png`, `enemy_guardian_emissive.png`), author **pure white (`#FFFFFF`) pixels on transparent background** aligned 1:1 with their Pass 1 sheet. Pass 2 draws these into `vfx_rt` under `BLEND_ADDITIVE`, tinted at runtime by `spec_chromatic_color(spec)` so one asset supports Fire, Water, Earth, Wind, and Layer 2+ elements automatically.
* **Pass 4 (HUD) — Crisp Pixel Art:** Ability icons are authored in 4-tone grayscale (tinted by layer chrome or specialization hue at runtime); element badges and the protagonist portrait may use curated chromatic accents.

### 1.2 Contrast Budget
* **Terrain (`ground_tiles.png`):** Primarily `TONE_1` with `TONE_0` cracks and sparse `TONE_2` chipped edges. **Avoid `TONE_3` on floor tiles.**
* **Entities (`player.png`, enemies):** Always framed with a crisp `TONE_0` exterior outline and topped with `TONE_2`/`TONE_3` upper-body highlights so silhouettes remain immediately readable in 40+ enemy swarms.

### 1.3 Perspective, Orientation & Anchoring
* **Perspective:** **3/4 top-down angled view** (vertical front faces + top planes, matching [concept.jpg](concept.jpg)), not flat bird's-eye.
* **Default Facing:** Side-facing sprites face **Right (`+X`)**; mirror horizontally (`src.width = -cell_w`) in Odin when moving/aiming Left (`-X`).
* **Pivot / Anchor:** Characters, spires, and tall props anchor at **bottom-center (`x = 50%`, `y ≈ 80–85%`)**, aligning feet/bases directly onto each entity's circular world collision footprint (`pos`, `radius`).

### 1.4 1:1 Texel Density (`480×270` Virtual Canvas)
In `src/render/pipeline.odin`, `VIRTUAL_W = 480`, `WINDOW_WIDTH = 1280`, giving `camera.zoom = 0.375` (`3/8` virtual px per world unit, or `1` virtual px = `2.667` world units):

```text
world_draw_size = sprite_pixel_size / 0.375
```

| Sprite Size (px) | Exact 1:1 World Size (units) | Primary Usage |
| :--- | :--- | :--- |
| `16×16` | `42.67 × 42.67` | Small clutter, physical projectiles, compact weapons |
| `24×24` | `64.00 × 64.00` | Ground tiles (exact match to `TILE :: 64`), player, Tier 1 chaser |
| `32×24` / `24×32` | `85.33 × 64.00` / `64.00 × 85.33` | Fast stalker, ranged shooter, mid props |
| `48×48` | `128.00 × 128.00` | Super-tiles, heavy brute, elite vanguard, spire guardians |
| `48×64` | `128.00 × 170.67` | Element spires, large landmarks (dead trees, crags) |
| `64×64` | `170.67 × 170.67` | Stage bosses |

---

## 2. Master Asset Manifest

Recommended storage directory: `assets/sprites/`.

| # | File | Render Pass | Format | Cell Size (px) | Layout / Count |
| :- | :--- | :--- | :--- | :--- | :--- |
| 1 | `ground_tiles.png` | Pass 1 | 4-tone gray | `24×24` (or `48×48`) | 4×4 grid (12–16 tiles) |
| 2 | `env_props.png` | Pass 1 | 4-tone gray | Variable atlas (`16×16`–`48×64`) | 18–22 static props |
| 3a | `spires.png` | Pass 1 | 4-tone gray | `48×64` | 7 frames (1 row: sealed → unlocked → 3-frame deplete → ruined) |
| 3b | `spires_emissive.png` | Pass 2 | White mask | `48×64` | 7 frames (1:1 aligned rune & core mask, incl. dim sputtering ruined frames) |
| 4a | `player.png` | Pass 1 | 4-tone gray | `24×24` | Capeless empty-handed body, 3 directions (`Side`, `Down`, `Up`), ~26 frames |
| 4b | `player_weapons.png` | Pass 1 | 4-tone gray | `24×24` | Held weapon overlays (`Sword`, `Wand`, `Dagger`) matched to stance/action |
| 5a | `enemy_chaser.png` | Pass 1 | 4-tone gray | `24×24` | 6–8 frames (Tier 1 `Basic_Chaser`) |
| 5b | `enemy_stalker.png` | Pass 1 | 4-tone gray | `32×24` | 6–8 frames (Tier 2 `Fast_Stalker`) |
| 5c | `enemy_shooter.png` | Pass 1 | 4-tone gray | `24×32` | 8–10 frames (Tier 3 `Ranged_Shooter`) |
| 5d | `enemy_brute.png` | Pass 1 | 4-tone gray | `48×48` | 6–8 frames (Tier 4 `Heavy_Brute`) |
| 5e | `enemy_vanguard.png` | Pass 1 | 4-tone gray | `48×48` | 8–10 frames (Tier 5 `Elite_Vanguard`) |
| 5f | `enemy_boss.png` | Pass 1 | 4-tone gray | `64×64` | 10–12 frames (Tier 6 `Boss`) |
| 5g | `enemy_guardian.png` | Pass 1 | 4-tone gray | `48×48` | 12–14 frames (Identical stone Spire Sentinel chassis) |
| 5h | `enemy_guardian_emissive.png` | Pass 2 | White mask | `48×48` | 12–14 frames (1:1 aligned elemental rune/visor/core mask) |
| 6 | `projectiles_phys.png` | Pass 1 | 4-tone gray | `16×16` | 4 frames (spinning `Returning_Knife`) |
| 7a | `hud_icons.png` | Pass 4 | 4-tone + color | `24×24` & `12×12` | 12 ability icons, 7 element badges, 4 focus badges, 5 status badges |
| 7b | `hud_portrait.png` | Pass 4 | Pixel color | `32×32` | 1–2 frames (capeless protagonist bust: normal + optional battered) |
| 7c | `hud_frame_9slice.png` *(opt.)* | Pass 4 | 4-tone gray | `24×24` (`8×8` cells) | 1 9-slice UI chrome panel border |

---

## 3. Detailed Sheet Specifications

### Sheet 1: `ground_tiles.png` — Cracked Ash & Ruined Stone Floor
Replaces the procedural flagstones in `render_ruined_ground` (`src/render/render.odin`). Aim for organic, dry fractured earth and broken stone—avoid rigid checkerboard seams.

* **Dimensions:** `96×96` px (`4×4` grid of `24×24` px tiles; exact 1:1 match to `TILE :: 64`). *Alternative: `48×48` px super-tiles drawn across `128×128` world units to further hide repetition.*
* **All edges must tile seamlessly** so `tile_hash(tx, ty)` can place any tile next to any other without seams.
* **Tile Breakdown (12–16 tiles):**
  * **Row 0 — Cracked Stone Plates (4 variants):** Irregular polygonal slabs divided by 1px `TONE_0` fissures, `TONE_1` interior, sparse 1px `TONE_2` chipped top-left bevels that catch Pass 3 spell light.
  * **Row 1 — Packed Ash & Eroded Earth (4 variants):** Dusty `TONE_1` patches with scattered `TONE_0` pebble flecks and partial broken slab corners (replaces empty void gaps).
  * **Row 2 — Heavy Fractures & Potholes (3 variants):** Deep `TONE_0` crevices/sinkholes with jagged cracked edges and tiny rubble chips around the rim.
  * **Row 3 — Ancient Flagstone Remnants (3 variants):** Half-buried weathered rectangular masonry slabs for subtle structural rhythm.

---

### Sheet 2: `env_props.png` — Static Ruins, Rocks, Dead Foliage & Rubble
Single-frame environmental props scattered deterministically via `tile_hash` (with mid/large props feeding into `render_dynamic_shadows`).

* **Dimensions:** Packed `256×128` or `192×192` px atlas (4-tone grayscale) with a companion Odin rect table.
* **Contents (18–22 static props):**
  * **Ground Clutter (`16×16` px — walk-over, no cast shadow):**
    * `3×` **Dry grass tufts** — spiky pale `TONE_2` blades rooted in a `TONE_0` base patch.
    * `2×` **Rubble & broken brick piles** — small scattered `TONE_1`/`TONE_2` stone chunks.
    * `2×` **Bones & weathered skulls** — crisp `TONE_3` bone highlights with `TONE_0` outlines.
  * **Mid-Size Props (`24×24` to `32×32` px — medium cast shadow):**
    * `2×` **Fallen dead logs / gnarled branches** — horizontal/angled dark timber with `TONE_0` bark cracks and `TONE_2` lit ridge.
    * `2×` **Crumbling low brick wall segments** — stair-stepped broken masonry with exposed `TONE_2` top bricks.
    * `2×` **Cracked boulders / fallen stone plinths** — replaces the current rectangular plinths.
    * `1×` **Hollow jagged tree stump** — splintered top rim with dark `TONE_0` interior hollow.
  * **Large Landmarks (`32×48` to `48×64` px — tall sweeping cast shadow):**
    * `2×` **Dead gnarled trees** — bare crooked branches, bold `TONE_0` silhouette, `TONE_2` lit trunk edge.
    * `2×` **Jagged rock crags / fluted stone spires** — towering dark rock outcrops.
    * `1×` **Ruined wall corner / broken archway** — L-shaped crumbling stonework with base debris.

---

### Sheet 3: `spires.png` + `spires_emissive.png` — Element Spires (With Depletion Transition & Sputtering Runes)
Replaces `render_spires_base` (`SPIRE_RADIUS = 24.0`). Uses a **paired two-pass sheet** so the weathered stone swaps with the layer palette in Pass 1 while the elemental runes and capstone glow in the spire's exact `Spec_Type` color (`Fire`, `Water`, `Earth`, `Wind`, etc.) in Pass 2—including **dim, sputtering elemental runes after depletion** to remind the player what element the spire granted.

* **Dimensions (both files):** `336×64` px (`7` columns × `1` row of `48×64` px frames, aligned pixel-for-pixel).
* **Pivot:** Bottom-center (`x = 24`, `y = 52`) centered on the octagonal stone dais.
* **Frame-by-Frame Map:**

| Col | State | `spires.png` (Pass 1 — 4-Tone Stone) | `spires_emissive.png` (Pass 2 — White Rune Mask, tinted by Element) |
| :-: | :--- | :--- | :--- |
| `0` | **Sealed (Guarded)** | Intact octagonal dais + towering carved monolith with recessed `TONE_0` vertical rune channels and seated pointed capstone. | Steady rune channels glowing at medium intensity (drawn with slow pulse in code). |
| `1` | **Unlocked (Ready)** | Capstone fractured bright (`TONE_3`) and levitating `3–4 px` above the shaft, energy cracks widening along upper pillar. | Full bright rune channels + blazing capstone core + dais ring segments (strong Pass 2 hue-bleed). |
| `2` | **Deplete Frame 1 — Surge & Split** | Shaft violently splits vertically; capstone jolts tilted; glowing fracture lines spiderweb outward. | Overbright flare across cracks and shattered capstone (played once on claim, ~0.12s/frame). |
| `3` | **Deplete Frame 2 — Crumble** | Upper monolith breaks into falling stone chunks; mid-shaft shears off diagonally; dust puffs (`TONE_2`) around dais. | Discharging sparks and jagged broken rune streaks fading from top down. |
| `4` | **Deplete Frame 3 — Collapse** | Fallen capstone/pillar fragments settle as rubble around the dais; low jagged stump remains. | Residual embers/streaks dying out along the broken base runes. |
| `5` | **Ruined — Sputter A** | Depleted broken obelisk stump + settled rubble chunks on the dais (dim `TONE_1`/`TONE_2` stone). | **Dim lower rune fragment A:** 2–3 surviving carved glyph pixels on the stump base (drawn at low alpha `0.20–0.40` with irregular flicker). |
| `6` | **Ruined — Sputter B** | Identical ruined stump geometry to Col `5`. | **Dim lower rune fragment B:** alternate surviving glyph pixels + 1–2 tiny sputtering spark pixels near the broken top edge, alternating/flickering with Col `5` so the depleted spire subtly sputters in its elemental color. |

* **Runtime Playback Note:**
  * Guarded → Col `0`
  * Guardian defeated (ready to claim) → Col `1`
  * Immediately upon claiming → play Col `2 → 3 → 4` once (`~0.36–0.45s` total depletion animation, paired with a shrinking Pass 2 radial flash)
  * After depletion completes → permanently stay on ruined stump, irregularly toggling/flickering Pass 2 emissive between Col `5`, Col `6`, and brief dark pauses (`0.08–0.35` alpha, very small hue-bleed radius) so it reads as dying, sputtering elemental runes.

---

### Sheet 4: `player.png` + `player_weapons.png` — Capeless Protagonist & Skill-Matched Weapons
Replaces `render_player_base` (`player.radius = 10`). Splitting the **capeless body** from the **held weapon overlay** lets the player visibly switch between **Sword**, **Wand**, and **Dagger** depending on the active/last-used skill without tripling the character animation workload.

#### 4a. `player.png` — Capeless Body Sheet
* **Visual Design (No Cape):**
  * Compact, grounded Souls-like wanderer with a **clean, cape-free silhouette**: fitted dark gambeson/tunic (`TONE_1`), strapped leather/plate chest harness & asymmetric shoulder pauldrons (`TONE_2`), sturdy boots, and a **bare head with short tousled hair or pale iron half-helm (`TONE_3` top rim-light)** so the player never disappears into dark mobs.
  * Hands are drawn clearly at consistent grip pixel positions so weapon overlays seat naturally without floating.
* **Dimensions:** `24×24` px cells (`144×192` px sheet = `6` cols × `8` rows, or packed per direction). Body occupies roughly `12×18` px inside each cell; pivot at `(12, 20)`.
* **Directions:** **3 directions** — `Side` (facing Right, horizontally flipped for Left), `Down` (front), and `Up` (back).
* **Row Layout (26 frames total):**
  * **Row 0 — Idle (`2 frames × 3 dirs` = 6 cols):** Subtle breathing/ready stance (`Side 0–1`, `Down 0–1`, `Up 0–1`).
  * **Row 1 — Walk Side (`4 frames`):** Crisp 4-frame run cycle (contact → passing → contact → passing), slight forward lean.
  * **Row 2 — Walk Down (`4 frames`):** Front-facing run cycle.
  * **Row 3 — Walk Up (`4 frames`):** Back-facing run cycle (clearly showing belt/shoulders/back of tunic—no cape).
  * **Row 4 — Melee Strike / Thrust (`2 frames × 3 dirs` = 6 cols):** Frame 0 = torso wind-up/coiled arm; Frame 1 = extended strike follow-through (used by `Sweep`, `Stab`, `Lunge`, `Reflect`, `Knife_Throw`).
  * **Row 5 — Arcane Cast / Channel (`2 frames × 3 dirs` = 6 cols):** Frame 0 = weapon hand raised/braced; Frame 1 = hand thrust forward channeling spell energy (used by `Mana_Bolt`, `Mana_Shield`, `Mana_Nova`, `Mana_Orb`, `Mend`).
  * **Row 6 — Dash / Lunge (`1 frame × 3 dirs` = 3 cols):** Low forward-leaning burst pose (`Side`, `Down`, `Up`).
  * **Row 7 — Hurt & Death (`4 frames`, side-facing):** Frame 0 = recoil stagger; Frames 1–3 = drop to knee → collapse → fallen on ground.

#### 4b. `player_weapons.png` — Skill-Appropriate Weapon Overlays
Drawn on top of (or behind, when facing `Up`) `player.png` at the frame's hand anchor, automatically switching to match the skill being cast (or the most recently used combat skill when moving/idle):

* **Dimensions:** `96×72` px (`4` cols × `3` rows of `24×24` px cells, 4-tone grayscale).
* **Skill-to-Weapon Mapping:**

| Row | Weapon | Skills Using This Weapon | Visual Design (4-Tone) |
| :-: | :--- | :--- | :--- |
| `0` | **Arming Sword / Blade** | `Sweep`, `Stab`, `Lunge`, `Reflect` | Crisp `TONE_3` steel blade with `TONE_0` outline, `TONE_2` crossguard & pommel (echoes the bright blade in [concept.jpg](concept.jpg)). |
| `1` | **Arcane Wand / Runed Rod** | `Mana_Bolt`, `Mana_Shield`, `Mana_Nova`, `Mana_Orb`, *(opt. `Mend`)* | Gnarled dark wood/iron rod (`TONE_1`/`TONE_2`) tipped with a sharp `TONE_3` bone/crystal focus. **Pass 2 tip accent:** when the active magic skill is specialized, draw a tiny `3–5 px` chromatic glow spark at the wand tip in `vfx_rt`. |
| `2` | **Throwing Dagger** | `Knife_Throw` | Compact reverse-grip `TONE_3` steel knife with dark `TONE_0` hilt (visually matches `projectiles_phys.png`). |

* **Columns per Weapon Row (4 poses):**
  * **Col `0` — Idle / Carry (`Side`):** Held diagonally down/ready.
  * **Col `1` — Carry (`Down` / `Up`):** Compact front/back grip orientation.
  * **Col `2` — Action / Strike / Aim:** Extended forward/pointing along attack direction (can also be rotated smoothly toward aim angle in `DrawTexturePro` during `Sweep`, `Stab`, `Mana_Bolt`, etc.).
  * **Col `3` — Raised / Channel:** Held upright for `Mana_Nova`, `Mana_Shield`, `Reflect`, or `Mend`.
* *(Utility skills `Dash` and `Haste` keep whichever weapon the player currently holds so switching never feels jarring.)*

---

### Sheet 5: Enemy Sprite Sheets (6 Core Tiers + Identical Elemental Spire Guardians)
All standard enemy sheets are **side-facing right** (horizontally flipped via `vel.x`), 4-tone grayscale, and rely on procedural squash-and-stretch + `u_hit_flash` to stay compact. Silhouettes are designed for instant tier recognition in dense swarms while fitting the grim, hunched dark-fantasy vibe of [concept.jpg](concept.jpg).

#### 5a. `enemy_chaser.png` — Tier 1 `Basic_Chaser` (`radius = 10.0`)
* **Cell / Sheet:** `24×24` px (`144×24` px, 6 frames) | Pivot: `(12, 20)`.
* **Frames:** `0–3` shambling walk, `4–5` lunging claw swipe.
* **Design:** **Ashen Husk / Bone-Masked Thrall** — hunched, wiry humanoid with ragged dark limbs (`TONE_1`), sharp shoulder/rib lines (`TONE_2`), and a **pale cracked bone mask/skull brow (`TONE_3`)** with `TONE_0` eye pits.

#### 5b. `enemy_stalker.png` — Tier 2 `Fast_Stalker` (`radius = 9.5`)
* **Cell / Sheet:** `32×24` px (`192×24` px, 6 frames) | Pivot: `(16, 20)`.
* **Frames:** `0–3` low bounding sprint, `4–5` pounce/bite lunge.
* **Design:** **Spine-Hound / Mire Skitterer** — elongated horizontal quadrupedal/feral silhouette (wider than tall, instantly distinct from upright Chasers), jagged pale dorsal spines (`TONE_3`), long forward claws, dark gaunt frame (`TONE_0`/`TONE_1`).

#### 5c. `enemy_shooter.png` — Tier 3 `Ranged_Shooter` (`radius = 11.5`)
* **Cell / Sheet:** `24×32` px (`192×32` px, 8 frames) | Pivot: `(12, 28)`.
* **Frames:** `0–1` eerie hover/idle, `2–5` gliding walk, `6–7` staff/censer raised cast telegraph.
* **Design:** **Cinder Acolyte / Hollow Censer-Bearer** — tall, narrow silhouette in tattered robes (`TONE_1`/`TONE_2`) with a pale horned cowl or bone collar (`TONE_3`), holding a tall iron staff/brazier whose dark `TONE_0` head receives a Pass 2 chromatic charge glow before firing `Enemy_Bolt`.

#### 5d. `enemy_brute.png` — Tier 4 `Heavy_Brute` (`radius = 15.0`)
* **Cell / Sheet:** `48×48` px (`288×48` px, 6 frames) | Pivot: `(24, 41)`.
* **Frames:** `0–3` heavy stomping march, `4–5` overhead slam / shoulder ram.
* **Design:** **Spiked Ash-Juggernaut / Plated Abomination** — wide, bulky, top-heavy silhouette with hunched spiked shoulders or bolted rusted iron armor (`TONE_2`), jagged `TONE_3` horn/spike ridges, and massive fists or rusted cleaver.

#### 5e. `enemy_vanguard.png` — Tier 5 `Elite_Vanguard` (`radius = 16.5`)
* **Cell / Sheet:** `48×48` px (`384×48` px, 8 frames) | Pivot: `(24, 41)`.
* **Frames:** `0–1` menacing idle, `2–5` armored stride, `6–7` sweeping polearm/blade cleave.
* **Design:** **Ossuary Knight / Horned Executioner** — tall armored champion with sweeping horned crown/helm (`TONE_3`), heavy layered pauldrons (`TONE_2`), heavy halberd/greatsword, and a **hollow dark `TONE_0` chest/visor cavity** where Pass 2 renders its chromatic elite core and eyes.

#### 5f. `enemy_boss.png` — Tier 6 `Boss` (`radius = 22.0`)
* **Cell / Sheet:** `64×64` px (`384×128` px, `6` cols × `2` rows = 12 frames) | Pivot: `(32, 54)`.
* **Frames:** Row 0: `0–1` idle, `2–5` heavy march. Row 1: `0–2` volley/cast (arms spread, ribcage flaring for 3-bolt spread), `3–5` death collapse.
* **Design:** **Hollow Sovereign / Ashen Behemoth** — towering multi-horned dark-fantasy colossus with ribbed bone carapace (`TONE_2`/`TONE_3`), huge clawed arms, and an open blazing chest heart + crown sockets for Pass 2 chromatic bleed.

#### 5g & 5h. `enemy_guardian.png` + `enemy_guardian_emissive.png` — Elemental Spire Sentinels
Used for all **Spire Guardians** (`is_spire_guardian == true`). Every Spire Guardian shares the **exact same monolithic Sentinel silhouette** in Pass 1, while its paired Pass 2 emissive mask blazes in its spire's elemental color (`Fire` orange, `Water` azure, `Earth` umber, `Wind` gale-mint—and seamlessly supports Layer 2+ `Blood`/`Ice`/`Storm`).

* **Dimensions (both files):** `288×144` px (`6` cols × `3` rows of `48×48` px cells, aligned 1:1) | Pivot: `(24, 41)`.
* **Visual Design:**
  * **Pass 1 (`enemy_guardian.png`, 4-tone grayscale):** Faceless, towering **Carved Runic Sentinel** constructed from dark weathered monolith stone and ancient iron plates (`TONE_1`/`TONE_2`, chipped `TONE_3` stone edges) visually echoing the architecture of `spires.png`. Features deep `TONE_0` recessed channels across its blank visor slit, chest core, broad shoulder monoliths, and gauntlets/halberd.
  * **Pass 2 (`enemy_guardian_emissive.png`, white mask):** Pure white pixels filling the visor slit, chest core, shoulder/forearm rune channels, and weapon/knuckle edge. Tinted at runtime by `spec_chromatic_color(enemy.spec_type)` in `vfx_rt`, causing the entire sentinel to burn/radiate with its element and stain the surrounding stone floor.
* **Row Layout (14 frames total):**
  * **Row 0 — Idle & March (`6 frames`):** `0–1` stern sentinel stance (subtle rune throb), `2–5` heavy measured stride.
  * **Row 1 — Elemental Specials & Dash (`5 frames`):** `0–2` elemental cast/slam wind-up & release (for `special_timer` attacks like Fireball / Water / Earth / Wind specials; emissive mask flares brighter on frame 2), `3–4` forward surge / dash posture (for `dash_timer` mobility utilities like Flame Dash).
  * **Row 2 — Shatter / Death (`3 frames`):** Sentinel fractures and collapses into inert stone slabs while the emissive mask flickers and dies out—giving an unmistakable visual cue that its Element Spire is now unlocked.

---

### Sheet 6: `projectiles_phys.png` — Physical Projectiles
* **Dimensions:** `64×16` px (`4` frames of `16×16` px), 4-tone grayscale | Pivot: `(8, 8)`.
* **Contents:** **Spinning `Returning_Knife`** — 4 crisp rotation/motion-smear frames (`0°`, `45°`, `90°`, `135°`) with bright `TONE_3` cutting edge, `TONE_2` flat, and `TONE_0` hilt/outline.
* *(All energy projectiles—`Mana_Bolt`, `Mana_Orb`, `Enemy_Bolt`, `Enemy_Fireball`—remain procedural + Pass 2 chromatic VFX.)*

---

### Sheet 7: `hud_icons.png`, `hud_portrait.png` & Optional `hud_frame_9slice.png`
Replaces the procedural vector icons in `render_skill_bar` (`src/render/render.odin`) and adds the character badge aesthetic from [concept.jpg](concept.jpg).

#### 7a. `hud_icons.png`
* **Section A — 12 Ability Icons (`24×24` px each, 4-tone grayscale for dynamic chrome/spec tinting):**
  * *Physical:* `Sweep` (curved slash arc + blade), `Stab` (piercing forward blade), `Reflect` (cracked buckler/deflecting spark), `Knife_Throw` (curved throwing dagger + return arc), `Lunge` (thrusting forward silhouette/blade).
  * *Magical:* `Mana_Bolt` (sharp arcane shard + wand spark), `Mana_Shield` (runic hex barrier), `Mana_Nova` (360° starburst shockwave ring), `Mana_Orb` (orbiting tri-orb cluster).
  * *Utility:* `Dash` (motion-streaked boot/afterimage), `Haste` (wind-swept/winged boot), `Mend` (glowing restoration sigil/vial).
* **Section B — 7 Element / Specialization Badges (`12×12` or `16×16` px, chromatic color):**
  * Layer 1: `Fire` (flame), `Water` (droplet/wave), `Earth` (cracked boulder), `Wind` (gale swirl).
  * Layer 2+: `Blood` (crimson fang/drop), `Ice` (frost crystal), `Storm` (forked lightning).
* **Section C — 4 Upgrade Focus Badges (`12×12` px, 4-tone):** `Damage` (crossed blade), `Range` (expanding arrows), `Duration` (hourglass), `Projectiles` (triple darts).
* **Section D — 5 Status Effect Badges (`12×12` px, chromatic color):** `Burn`, `Slow`, `Crush`, `Bleed`, `Shock` (for the compact status strip beneath the top-left HP/MP bars).

#### 7b. `hud_portrait.png`
* **Dimensions:** `64×32` px (`2` frames of `32×32` px).
* **Contents:** Pixel-art bust of the **capeless protagonist** matching `player.png`'s head/hair/pauldron design:
  * Frame `0`: Normal resolute expression.
  * Frame `1`: Low-HP battered/bruised variant (shown below ~30% HP).

#### 7c. `hud_frame_9slice.png` *(Optional Polish)*
* **Dimensions:** `24×24` px (`3×3` grid of `8×8` px tiles, 4-tone grayscale).
* **Contents:** Notched iron/bone corner and edge pieces for upgrading the HUD HP/MP panels, skill bar frame, and `LAYER 1` header box.

---

## 4. What Stays Procedural (No Sprite Sheets Needed)

Keep these in Odin/GLSL (`src/render/vfx.odin`, `src/render/render.odin`, `assets/shaders/composite.fs`) so they scale cleanly with ability levels, radii, and specializations:
* Elemental melee sweeps, thrusts, shockwaves, fire trails, water pools, earth quakes, and wind gusts.
* Magical projectiles (`Mana_Bolt`, `Mana_Orb`, `Enemy_Bolt`, `Enemy_Fireball`).
* Soft radial glow pools (`glow_tex`) and luminance-weighted environmental hue-bleed.
* Standard enemy glowing eye dots and non-guardian elite aura pulses in Pass 2.
* Dynamic cast shadows (`render_dynamic_shadows`) and solid bone hit-flashes (`u_hit_flash`).
* HP, MP, Mana Shield, XP, and cooldown bar fills.

---

## 5. Recommended Incremental Production Order

Because 4-tone sprites and existing procedural geometry coexist in Pass 1, ship in four playable vertical slices:
1. **World Atmosphere:** `ground_tiles.png`, `env_props.png`, `spires.png` + `spires_emissive.png`.
2. **Protagonist & Swarm Core:** `player.png`, `player_weapons.png`, `enemy_chaser.png`, `enemy_stalker.png`.
3. **Full Bestiary & Guardians:** `enemy_guardian.png` + `enemy_guardian_emissive.png`, `enemy_shooter.png`, `enemy_brute.png`, `enemy_vanguard.png`, `enemy_boss.png`, `projectiles_phys.png`.
4. **HUD Polish:** `hud_icons.png`, `hud_portrait.png`, and optional `hud_frame_9slice.png`.
