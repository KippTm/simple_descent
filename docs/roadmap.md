# Implementation Roadmap: Project Descent

This roadmap outlines the implementation milestones for **Project Descent**, grounded in [spec.md](spec.md) and the starter prototype in [main.odin](../src/main.odin).

---

## Current Baseline (Already in `src/main.odin`)
- `#soa` fixed-capacity pools (`Enemy`, `Projectile`) with $O(1)$ swap-and-pop removal
- Zero-allocation spatial hash grid (`grid_rebuild`) for broad-phase queries
- Basic player movement, camera tracking, and auto-firing projectile loop
- Scaffolding for `grant_ability_xp`, `grant_specialization`, and `apply_ability_hit`

---

## Phase 0: Split it out
**Goal:** Outline the game architecture fully in terms of entities and split main.odin into multiple files.

- **Deliverables:**
  - **Code Organization:** Split `src/main.odin` into focused files (`sim.odin`, `render.odin`, `abilities.odin`, `monuments.odin`).

## Phase 1: Core Combat & The 3 Starting Abilities
**Goal:** Replace the single auto-firing prototype with the full 3-ability loadout and "Muscle Memory" usage-based leveling.

- **Deliverables:**
  1. **3 Base Abilities:**
     - *Melee Sweep* (short-range arc/cone using spatial hash neighborhood query)
     - *Targeted Projectile* (cursor-aimed ranged attack)
     - *Defensive Dash / Shield* (mobility + i-frames or damage block)
  2. **Muscle Memory Leveling:**
     - Award ability XP on successful execution (hit landed, damage blocked/dodged).
     - Tune `xp_for_next_level` curve and flat-% stat scaling per level.
  3. **Player Health & Game Over Loop:**
     - Player HP, invulnerability frames on hit, and a clean death/restart flow.
  4. **Minimal Combat HUD:**
     - Ability cooldowns, current ability levels/XP bars, and player HP.
- **Done When:** You can fight waves using all 3 abilities, see them level up from use, and die/restart cleanly.

---

## Phase 2: Layer 1 Basic Element Specializations & Status Effects
**Goal:** Make Layer 1's four basic element specializations (`Fire`, `Water`, `Earth`, `Wind`) mechanically distinct and data-driven (reserving other specializations such as `Blood`, `Ice`, `Storm` for Layer 2+).

- **Deliverables:**
  1. **Status Effect & Ground Hazard System:**
     - Add status timers (`Burn`, `Slow`, `Crush`) to the `#soa` enemy pool and a zero-allocation `#soa` `Ground_Hazard` pool for elemental trails, pools, seismic slams, and wind gusts.
  2. **Specialization Eligibility & Creative Utility Scaling:**
     - Allow almost all abilities (11 of 12, including `Reflect`) to take Layer 1 basic elements while leaving `Mend` unable to take any specialization on Layer 1, with creative defensive/utility evolutions (e.g., Fire Dash leaves a burning fire trail, Water Dash leaves slowing pools, Earth Dash slams on takeoff/landing, Wind Dash surges with gale gusts; elemental Reflect parry bursts & infused bolts, Haste wakes/pulses, and Mana Shield retaliation/fortify — see [specializations.md](specializations.md)).
     - Enforce the single-slot rule and level-cost trade-off in `grant_specialization` (first is free at tier 1; deepening or overwriting costs levels equal to tiers gained).
  3. **Visual Readability:**
     - Distinct chromatic hues and environmental hue-bleed via the multi-pass 4-color + VFX pipeline ([art.md](art.md)).
- **Done When:** Each of the 4 Layer 1 basic elements visibly and mechanically alters eligible physical, magical, and utility abilities.

---

## Phase 3: Element Spires, Guardians & Risk/Reward Exploration
**Goal:** Turn the open arena into an exploration-driven map with guarded Spires and Risk vs. Reward decisions.

- **Deliverables:**
  1. **Layer 1 Basic Element Spires (Wave 5+):**
     - Spawn **only** `Fire`, `Water`, `Earth`, and `Wind` spires on Layer 1, never earlier than Wave 5, placed far out so the player must search the ruins to find them. (Layer 2+ may introduce different spire pools.)
  2. **Specialized Spire Guardians:**
     - Each Spire is sealed and defended by a significantly tougher Elemental Spire Guardian wielding that Spire's element in combat; defeating it unlocks the Spire.
  3. **Spire Infusion UI & Future Monument Types:**
     - World-space prompts (`[E]`) and an infusion overlay displaying eligibility, element effects, and level cost; extensible to Proximity, Sacrifice, and Skill-Check monuments on deeper layers.
- **Done When:** Layer 1 basic element spires spawn from Wave 5+, must be searched for and unlocked by defeating their Guardian, and infuse eligible abilities.

---

## Phase 4: Enemy Variety, Teleporter Loop & Difficulty Scaling (MVP Complete)
**Goal:** Complete the *Risk of Rain 2*-inspired stage loop and hit the MVP milestone.

- **Deliverables:**
  1. **Enemy Roster (MVP):**
     - *Basic Chaser* (swarm separation + player steering)
     - *Ranged Shooter* (maintains distance, fires enemy projectiles)
     - *Stage Boss* (high HP, telegraphed attacks, spawns during Teleporter event)
  2. **Mob Quota & Teleporter Event:**
     - Track stage kills against a quota; spawn the Teleporter once met.
     - Activating locks the player in a confined arena radius and spawns the Boss/elite horde.
     - Surviving advances to the next Stage (resets map/monuments, keeps player loadout).
  3. **Continuous + Stage Difficulty Scaling:**
     - Scale enemy HP, speed, and spawn density continuously over time and steeply per stage.
- **Done When:** You can play an endless run across multiple stages, scaling in difficulty, fighting both enemy types and bosses.

---

## Phase 5: Polish, Architecture & Audio/Visual Juice
**Goal:** Elevate game feel, performance at scale, and code modularity.

- **Deliverables:**
  - **Audio & Juice:** Hitstop/screen-shake, damage numbers, pixel-art sprites, and `raylib` SFX for hits, level-ups, and monument activations.
  - **Stress Testing:** Profile 5,000–16,384 active enemies to verify 60+ FPS with zero mid-frame heap allocations.
