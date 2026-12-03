# Implementation Roadmap: Project Descent

This roadmap tracks completed milestones and upcoming work for **Project Descent**, grounded in [spec.md](spec.md) and [art.md](art.md).

---

## Completed Foundation (Phases 0–3)

### Phase 0: Modular Architecture — *Done*
- Split codebase into focused packages: `src/structs/`, `src/entities/`, `src/abilities/`, `src/states/`, `src/render/`, plus unit tests in `tests/`.
- `#soa` fixed-capacity pools (`Enemy`, `Projectile`, `Ground_Hazard`) with $O(1)$ swap-and-pop removal and zero-allocation spatial hash grid (`grid_rebuild`).
- State machine covering Menu, Loadout Select, Playing, Paused, Settings (resolution/fullscreen), Top-3 Best Runs (`runs.save`), Upgrade Focus Select, and Spire Infusion Select.

### Phase 1: Core Combat, 12 Abilities & Loadout — *Done*
- Full 12-ability registry across Physical (`Sweep`, `Stab`, `Reflect`, `Knife_Throw`, `Lunge`), Magical (`Mana_Bolt`, `Mana_Shield`, `Mana_Nova`, `Mana_Orb`), and Utility (`Dash`, `Haste`, `Mend`) with 3-slot loadout selection.
- "Muscle Memory" usage-based XP & exponential leveling, plus milestone Upgrade Focus selection every 3 levels.
- Player HP, slow passive HP regen, mana pool/regen, i-frames, full HP & mana restoration between waves, and wave progress + wave timer HUD tracker.

### Phase 2: Layer 1 Basic Elements & Multi-Pass Lighting Pipeline — *Done*
- Data-driven Layer 1 basic element specializations (`Fire`, `Water`, `Earth`, `Wind`) with single-slot level-cost trade-offs, status effects (`Burn`, `Slow`, `Crush`), and `#soa` `Ground_Hazard` pool (11/12 abilities eligible; `Mend` excluded on Layer 1).
- Multi-pass `480×270` 4-color `palette_swap.fs` + chromatic bleed `composite.fs` pipeline with ambient darkness, player lantern, spell illumination pools, and dynamic directional cast shadows.

### Phase 3: Enemy Roster, Wave Pacing & Layer 1 Element Spires — *Done (Layer 1 Core)*
- 6-tier enemy roster (`Basic_Chaser`, `Fast_Stalker`, `Ranged_Shooter` with projectile-only damage, `Heavy_Brute`, `Elite_Vanguard`, `Boss`) with spread-out pack spawning, aggro ranges, and gentle per-wave scaling.
- Searchable Layer 1 Basic Element Spires spawning from Wave 5+, sealed behind Elemental Spire Guardians (including the Fire Spire Guardian's 2-ability Layer 1 kit: Exploding Fireball + Flame Dash).

---

## Phase 4 (Current Next Priority): Art, Audio & Steam Demo Readiness
**Goal:** Replace placeholder procedural shapes and silence with cohesive pixel art, sound effects, music, and combat juice so playable demos, screenshots, GIFs, and trailers can be produced for Steam and public showcases.

- **Deliverables:**
  1. **Pixel-Art Sprite Pipeline (4-Tone Grayscale -> `palette_swap.fs`):**
     - Author 4-tone grayscale (`0, 85, 170, 255`) sprite sheets so all layer palette swaps and chromatic lighting work automatically:
       - Player wanderer (idle, run, attack/cast, dash, hurt frames).
       - 6 enemy tiers + distinct Spire Guardian silhouettes/crowns.
       - Layer 1 ruined tileset (flagstones, cracked slabs, moss/ash variants, broken pillars, plinths) and carved Element Spire obelisks.
       - Crisp pixel-art HUD ability icons and UI chrome frames.
  2. **Audio Engine & Soundscape (`raylib` Audio):**
     - Initialize audio device and add Master / SFX / Music volume sliders and mute toggles to the Settings menu (persisted across sessions).
     - **Combat & UI SFX:** Melee swing/stab whooshes, mana bolt/orb/nova casts, fireball launch & explosion, Reflect parry clang, enemy hit/death thuds, player hurt, dash burst, ability level-up chime, wave clear fanfare, Spire Guardian unlock, Spire infusion, and menu navigation clicks.
     - **Music & Ambience:** Looping dark atmospheric Layer 1 track + subtle ambient wind/ruin bed (with boss/guardian intensity layer or clean loop transitions).
  3. **Game Feel & Combat Juice:**
     - Directional micro screen-shake (heavy hits, fireball blasts, parries, nova), brief hitstop on crits/parries/boss kills, floating damage & level-up popups, and crisp particle bursts.
  4. **Demo & Steam Packaging:**
     - Tight vertical-slice demo flow (clear onboarding controls/tooltips, clean game-over summary, quick restart).
     - Reproducible Linux & Windows release builds with bundled assets.
     - Steam store readiness: high-contrast gameplay capture clips/GIFs showcasing 4-color ruins, dynamic shadows, and chromatic elemental specializations.
- **Done When:** A stranger can launch the build, immediately feel the audiovisual punch of combat and atmosphere, and the game looks and sounds sharp enough to record Steam trailer footage and distribute a public demo.

---

## Phase 5: Guardian Kits, Wave Limits & Multi-Layer Progression (MVP Complete)
**Goal:** Deepen Layer 1 boss encounters, introduce the Teleporter / Stage Descent loop, and expand into Layer 2+.

- **Deliverables:**
  1. **Complete Layer 1 Spire Guardian Kits:**
     - Upgrade Water, Earth, and Wind Spire Guardians to distinct 2-ability kits (matching the Fire Guardian's primary + utility design).
  2. **Wave Clear Time Limits & Pressure Mechanics:**
     - Build on the HUD wave timer (`wave_timer`) to support optional/escalating wave clear time limits or bonus rewards for fast clears.
  3. **Teleporter Event & Multi-Layer Descent:**
     - Spawn the Stage Teleporter upon meeting the zone quota; lock the player into a Teleporter holdout boss event and descend to Layer 2+ with steeper scaling and new layer palettes.
  4. **Layer 2+ Monuments & Advanced Specializations:**
     - Introduce Layer 2+ specializations (`Blood`, `Ice`, `Storm`) and additional Monument archetypes (Proximity, Sacrifice, Skill-Check challenges for unlocking ability slots 4–6).
- **Done When:** You can descend across multiple distinct layers via the Teleporter event, fighting distinct multi-ability guardians and unlocking deeper specializations.

---

## Phase 6: Scale, Performance & Pre-Launch Polish
**Goal:** Lock in rock-solid performance at extreme horde densities and long-run balance.

- **Deliverables:**
  - **Stress Testing:** Profile 5,000–16,384 active enemies with sprite batching, spatial hash queries, and dynamic shadows to verify 60+ FPS with zero mid-frame heap allocations.
  - **Balance & Meta Tuning:** Tune wave curves, ability focus scaling, passive HP regen, and mana economy across deep endless runs.
