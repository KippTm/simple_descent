# Ability Specializations Reference

This document details how **Element Spires** and **Specializations** work in **Project Descent**, including Layer 1 eligibility and the exact effect of every basic element (**Fire**, **Water**, **Earth**, **Wind**) on each of the 12 playable skills.

---

## 1. Rules & Scaling

* **Layer 1 Basic Element Spires:** Layer 1 spawns **exclusively** the four basic element spires — **Fire**, **Water**, **Earth**, and **Wind** — starting from **Wave 5** onward, each guarded by a specialized Elemental Spire Guardian. Deeper layers (Layer 2+) reserve distinct spire pools and advanced specializations (`Blood`, `Ice`, `Storm`).
* **Single Slot Rule:** Each ability holds **at most one specialization** at a time.
* **Infusion Cost:**
  * **First specialization** on an eligible ability is **free** (`tier = 1`).
  * **Subsequent infusions** (deepening the same element to a higher tier, or overwriting it with a different element) cost **ability levels equal to the tiers gained** (requiring at least `level > tiers_gained`).
* **Layer 1 Eligibility:** **11 of 12** abilities accept Layer 1 basic elements (`Fire`, `Water`, `Earth`, `Wind`). **`Mend`** is the sole skill unable to take any specialization on Layer 1.
* **Scaling Formula:** Elemental magnitudes scale with both specialization tier and current ability level:
  ```text
  spec_scale = spec_tier * (1.0 + 0.1 * ability_level)
  ```

---

## 2. Core Elemental Effects & Status Mechanics

### Enemy Status Effects
| Status | Triggered By | Gameplay Effect |
| :--- | :--- | :--- |
| **Burn** | Fire | Deals `8.0 HP/s` damage over time until expired. |
| **Slow** | Water (and future Ice) | Caps enemy movement speed to `50%` until expired. |
| **Crush** | Earth | Heavy stagger: caps enemy movement speed to `25%` until expired. |

### Shared On-Hit Modifiers (`apply_ability_hit`)
Every attack ability — as well as reflected hits/bolts and ticks from friendly elemental ground hazards — applies its element's on-hit effect:
* **Fire:** Applies **Burn** (`8.0 HP/s`) for `2.2 + 0.5 * spec_scale` seconds.
* **Water:** Applies **Slow** (`50%` speed) for `1.8 + 0.45 * spec_scale` seconds, and splashes enemies within `48px` of the target for `2.5 * spec_scale` damage plus `1.2 + 0.3 * spec_scale` seconds of **Slow**.
* **Earth:** Deals `+3.5 * spec_scale` bonus impact damage, applies **Crush** (`25%` speed) for `0.65 + 0.20 * spec_scale` seconds, and pushes the enemy outward by `16 * min(spec_scale, 2.5)` px.
* **Wind:** Deals `+2.5 * spec_scale` bonus shearing damage, pushes the enemy outward by `24 * min(spec_scale, 2.2)` px, and trims the ability's active cooldown by `0.04 * min(spec_scale, 3.0)` seconds per enemy hit.

### Friendly Elemental Ground Hazards
Defensive and utility specializations spawn ground hazards (`Fire_Trail`, `Water_Pool`, `Earth_Quake`, `Wind_Gust`). Every tick of a friendly hazard runs through `apply_ability_hit` under that skill's slot (inheriting its status effect and awarding kill XP to that skill). In addition, `Earth_Quake` ticks add `22px` outward knockback and `Wind_Gust` ticks add `32px` outward knockback.

---

## 3. Quick Eligibility & Summary Matrix

| Skill | Category | Layer 1 Eligible | Fire | Water | Earth | Wind |
| :--- | :--- | :---: | :--- | :--- | :--- | :--- |
| **Sweep** | Physical | Yes | Arc ignites enemies with Burn | Arc slows & splashes nearby foes | Arc adds bonus dmg, Crush & knockback | Arc pushes further & trims CD per hit |
| **Stab** | Physical | Yes | Thrust ignites enemies with Burn | Thrust slows & splashes along line | Thrust adds bonus dmg, Crush & knockback | Thrust pushes further & trims CD per hit |
| **Reflect** | Physical | Yes | Parry scorch patch + burning reflected bolts | Parry tidal ripple + slowing/splashing bolts | Parry seismic quake + crushing reflected bolts | Parry gale gust + `1.65x` fast bolts + CD trim |
| **Knife Throw** | Physical | Yes | Piercing passes ignite enemies | Piercing passes slow & splash twice | Piercing passes crush & push enemies | Piercing passes gust back & trim CD |
| **Lunge** | Physical | Yes | Frontal burst ignites struck foes | Frontal burst slows & splashes | Frontal burst crushes & knocks back | Frontal burst pushes & trims CD |
| **Mana Bolt** | Magical | Yes | Bolts ignite target on impact | Bolts slow & splash around impact | Bolts add bonus dmg, Crush & knockback | Bolts push back & trim CD per bolt hit |
| **Mana Shield** | Magical | Yes | Retaliates with burning patch on absorb | Retaliates with slowing pool on absorb | `+30%/scale` shield HP + quake retaliate | Retaliates with repelling gale on absorb |
| **Mana Nova** | Magical | Yes | 360° ring ignites all hit foes | 360° ring slows & chains splashes | 360° ring crushes & slams enemies away | 360° ring gusts back & trims CD per target |
| **Mana Orb** | Magical | Yes | Orb aura pulses ignite enemies | Orb aura pulses slow & splash | Orb aura pulses crush & push outward | Orb aura pulses gust & trim CD per pulse |
| **Dash** | Utility | Yes | Leaves blazing fire trail along path | Leaves slowing tidal pools along path | Seismic quake slam on takeoff & landing | `+22%` speed, brief swiftness & gale gusts |
| **Haste** | Utility | Yes | Drops blazing footprints while moving | Leaves slowing tidal wake while moving | Emits periodic seismic tremors around you | Extra move speed + periodic gale pulses |
| **Mend** | Utility | **No** | *Unavailable on Layer 1* | *Unavailable on Layer 1* | *Unavailable on Layer 1* | *Unavailable on Layer 1* |

---

## 4. Per-Skill Specialization Details

### Physical Abilities

#### 1. Sweep
*Base:* Arced melee slash (`14` base dmg, `0.45s` CD) with knockback.
* **Fire:** Every enemy caught in the swing arc is ignited with **Burn** DoT.
* **Water:** Every struck enemy is **Slowed** and releases a `48px` soaking splash that damages and slows adjacent swarm members.
* **Earth:** Adds bonus impact damage, **Crush** stagger, and extra outward knockback on top of Sweep's base knockback.
* **Wind:** Adds bonus shearing damage, strong extra knockback, and trims Sweep's cooldown for every enemy cleaved.

#### 2. Stab
*Base:* Narrow, high-reach straight thrust (`18` base dmg, `0.55s` CD).
* **Fire:** Pierces a line of enemies and ignites every struck target with **Burn** DoT.
* **Water:** **Slows** every target in the thrust line and splashes water damage + slow onto nearby enemies on either side of the thrust.
* **Earth:** Deals bonus crushing impact damage, inflicts **Crush** stagger, and drives targets further back.
* **Wind:** Adds bonus shearing damage, extra knockback, and trims Stab's cooldown per target struck.

#### 3. Reflect
*Base:* Timed parry window (`0.22s` base, `1.80s` CD) that reflects `2x` melee contact damage and bounces enemy projectiles back at `1.4x` speed.
* **Fire:**
  * *Melee parry:* Reflected strike ignites the attacker with **Burn**, and erupts a burning counter-scorch patch (`Fire_Trail`, `58px` radius, `8.0 * (1 + 0.25 * scale)` dmg/tick every `0.40s` for `1.8s`) around the player.
  * *Projectile parry:* Reflected bolt turns fiery and ignites its target with **Burn** on impact.
* **Water:**
  * *Melee parry:* Reflected strike **Slows** and splashes around the attacker, and unleashes a soaking tidal ripple (`Water_Pool`, `66px` radius, `5.5 * (1 + 0.20 * scale)` dmg/tick every `0.45s` for `2.0s`) around the player.
  * *Projectile parry:* Reflected bolt becomes a tidal bolt that slows and splashes enemies around its impact point.
* **Earth:**
  * *Melee parry:* Reflected strike deals bonus impact damage, **Crush** stagger, and extra knockback, and triggers a seismic counter-quake (`Earth_Quake`, `74px` radius, `11.0 * (1 + 0.25 * scale)` dmg, `0.40s` lifetime) around the player.
  * *Projectile parry:* Reflected bolt becomes an earthen bolt that crushes, staggers, and knocks back its target on impact.
* **Wind:**
  * *Melee parry:* Reflected strike deals bonus shearing damage, extra knockback, and trims cooldown, and unleashes a repelling gale (`Wind_Gust`, `80px` radius, `6.5 * (1 + 0.20 * scale)` dmg, `0.35s` lifetime) around the player.
  * *Projectile parry:* Accelerates reflected bolts to **`1.65x`** speed (up from `1.4x`), trims Reflect's cooldown immediately by `0.12 * min(scale, 2.5)` seconds, and applies Wind's on-hit knockback/cooldown trim when the bolt hits an enemy.

#### 4. Knife Throw
*Base:* Throws a piercing boomerang knife (`12` base dmg, `0.75s` CD) that hits on both outward and return flights.
* **Fire:** Ignites every enemy pierced on both the outward throw and the returning pass with **Burn**.
* **Water:** **Slows** and triggers soaking splashes on every pierced target along both passes.
* **Earth:** Adds bonus crushing damage, **Crush** stagger, and outward knockback on every pierce.
* **Wind:** Adds bonus wind damage, strong knockback, and trims Knife Throw's cooldown on every enemy pierced (scales strongly with extra knives from `Projectiles` focus).

#### 5. Lunge
*Base:* Short forward dash-strike (`16` base dmg, `1.35s` CD) with a compact frontal hitbox.
* **Fire:** Ignites enemies struck during the lunge burst with **Burn** DoT.
* **Water:** **Slows** struck enemies and splashes soaking damage + slow onto nearby enemies along your lunge path.
* **Earth:** Deals bonus crushing damage, **Crush** stagger, and heavy outward knockback to enemies hit by the lunge.
* **Wind:** Deals bonus shearing damage, blasts struck targets away, and reduces Lunge's cooldown per target hit.

---

### Magical Abilities

#### 6. Mana Bolt
*Base:* Fast aimed projectile (`15` base dmg, `0.65s` CD; scales bolt count with `Projectiles` focus).
* **Fire:** Bolts ignite struck enemies with **Burn** DoT.
* **Water:** Bolts **Slow** their target and burst into a `48px` soaking splash around the impact point.
* **Earth:** Bolts deal bonus impact damage, apply **Crush** stagger, and knock targets back.
* **Wind:** Bolts deal bonus shearing damage, push targets back, and trim Mana Bolt's cooldown per hit.

#### 7. Mana Shield
*Base:* Timed damage-absorbing barrier (`12` base shield HP, `1.75s` duration, `5.0s` CD).
* **Fire:** Whenever the shield absorbs incoming damage, erupts a burning `Fire_Trail` patch around the player (`64px` radius, `9.0 * (1 + 0.25 * scale)` dmg/tick every `0.40s` for `1.6s`), igniting nearby enemies.
* **Water:** Whenever the shield absorbs damage, unleashes a slowing `Water_Pool` around the player (`72px` radius, `6.0 * (1 + 0.20 * scale)` dmg/tick every `0.45s` for `2.0s`).
* **Earth:** **Earthen Bulwark** fortifies shield HP on cast by `1.0 + 0.30 * min(scale, 2.5)` (`+30%` absorb per scale, up to `+75%`), AND retaliates on damage absorption with an `Earth_Quake` slam (`78px` radius, `12.0 * (1 + 0.25 * scale)` dmg, `0.40s` lifetime) that crushes and knocks back surrounding enemies.
* **Wind:** Whenever the shield absorbs damage, blasts nearby enemies away with a `Wind_Gust` (`84px` radius, `7.0 * (1 + 0.20 * scale)` dmg, `0.35s` lifetime).

#### 8. Mana Nova
*Base:* High-cooldown 360° ring of damage and knockback (`24` base dmg, `115px` radius, `4.50s` CD).
* **Fire:** Ignites every enemy inside the 360° blast ring with **Burn** DoT.
* **Water:** **Slows** every hit enemy and triggers overlapping `48px` soaking splashes across dense crowds.
* **Earth:** Adds bonus impact damage, **Crush** stagger, and amplified outward knockback across the full ring.
* **Wind:** Adds bonus wind damage, massive pushback, and trims Mana Nova's long cooldown for every enemy caught in the blast.

#### 9. Mana Orb
*Base:* Spawns 3 slow-moving orbs (`7` base dmg per pulse every `0.40s`, `44px` aura radius, `4.00s` CD).
* **Fire:** Every aura pulse refreshes **Burn** DoT on enemies within orb range.
* **Water:** Every aura pulse **Slows** targets and splashes nearby foes, turning drifting orbs into crowd-control zones.
* **Earth:** Every aura pulse deals bonus crushing damage, applies **Crush** stagger, and shoves enemies outward.
* **Wind:** Every aura pulse deals bonus wind damage, gusts enemies away, and continuously shaves down Mana Orb's cooldown.

---

### Utility Abilities

#### 10. Dash
*Base:* Quick directional movement burst (`760 px/s` for `0.15s`, `2.0s` CD) with invulnerability frames.
* **Fire:** Spawns a blazing `Fire_Trail` patch at takeoff and drops additional fire patches every `0.032s` along the dash path (radius `24 + 4 * min(scale, 3.0)` px, `7.0 * (1 + 0.25 * scale)` dmg/tick every `0.35s`, lifetime `2.5 + 0.35 * min(scale, 3.0)` s).
* **Water:** Spawns a soaking `Water_Pool` at takeoff and trails additional pools every `0.038s` along the dash (radius `28 + 4 * min(scale, 3.0)` px, `4.0 * (1 + 0.20 * scale)` dmg/tick every `0.40s`, lifetime `2.8 + 0.40 * min(scale, 3.0)` s).
* **Earth:** Triggers two seismic `Earth_Quake` shockwaves — one on takeoff (radius `58 + 8 * min(scale, 3.0)` px, `10.0 * (1 + 0.25 * scale)` dmg) and a heavier slam on landing (radius `72 + 10 * min(scale, 3.0)` px, `14.0 * (1 + 0.25 * scale)` dmg) that crush and knock back enemies.
* **Wind:** Rides a tailwind for **`+22%` dash speed**, grants a brief swiftness buff after landing (`1.25x` move speed for `0.85s`), and unleashes `Wind_Gust` blasts on takeoff (radius `54 + 6 * min(scale, 3.0)` px, `6.0 * (1 + 0.22 * scale)` dmg) and every `0.055s` along the dash path (radius `44 + 5 * min(scale, 3.0)` px, `5.5 * (1 + 0.22 * scale)` dmg).

#### 11. Haste
*Base:* Temporary movement speed boost (`1.45x` speed for `3.0s`, `5.5s` CD).
* **Fire:** Drops blazing `Fire_Trail` footprints every `0.22s` while moving (radius `20 + 3 * min(scale, 3.0)` px, `6.0 * (1 + 0.22 * scale)` dmg/tick every `0.35s`, lifetime `2.0 + 0.30 * min(scale, 3.0)` s).
* **Water:** Leaves slowing `Water_Pool` wake patches every `0.26s` while moving (radius `26 + 3.5 * min(scale, 3.0)` px, `3.5 * (1 + 0.20 * scale)` dmg/tick every `0.40s`, lifetime `2.4 + 0.35 * min(scale, 3.0)` s).
* **Earth:** Emits periodic `Earth_Quake` tremors centered on the player every `0.55s` while active (radius `62 + 8 * min(scale, 3.0)` px, `9.0 * (1 + 0.22 * scale)` dmg).
* **Wind:** Adds `+0.16 * min(scale, 2.5)` extra movement speed multiplier on cast, AND emits periodic `Wind_Gust` pulses around the player every `0.42s` (radius `64 + 8 * min(scale, 3.0)` px, `6.5 * (1 + 0.22 * scale)` dmg).

#### 12. Mend
*Base:* Slow heal over time (`4.0 HP/s` for `4.0s`, `7.50s` CD).
* **Layer 1 Eligibility:** **Ineligible.** `Mend` cannot take any basic element specialization (`Fire`, `Water`, `Earth`, `Wind`) on Layer 1. Attempting to infuse `Mend` at a Layer 1 Element Spire is rejected, leaving it pure on the first layer.

---

## 5. Layer 2+ Reserved Specializations

The specialization system also defines advanced types reserved for deeper layers (never spawned on Layer 1 Spires):
* **Blood:** Lifesteal on hit (`+0.5 * spec_scale` player HP per hit).
* **Ice:** Frost slow on hit (`Slow` for `1.5 + 0.4 * spec_scale` s).
* **Storm:** High bonus shock damage on hit (`+4.0 * spec_scale`).
