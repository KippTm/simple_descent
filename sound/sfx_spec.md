# Project Descent — Sound Effects & Synth Specification

Concrete SFX catalog and synthesizer configuration spec aligned with [audio.md](audio.md) (*dry, percussive retro base combat + layered chromatic elemental accents + restrained dark ambience*) and every playable ability, enemy tier, spire state, and UI cue in the game.

## Authoring Conventions

* **Format:** 16-bit mono `.wav` at `44.1 kHz` stored under `assets/audio/sfx/` (ambient loops as `.ogg` under `assets/audio/bgm/`).
* **Synth Target:** Directly transferable to **ChipTone**, **jsfxr**, **Vital/LMMS**, or a custom procedural wave generator.
* **ADSR (`A / D / S / R`):** Attack (`ms`), Decay (`ms`), Sustain level (`%`), Release (`ms`).
* **Pitch / Arpeggio:** Slides use `→`; arpeggios use semitone offsets (`+0, +3, +7 st` = dark minor triad).
* **Pooling & Jitter:** Combat SFX default to a `4–6` alias pool (`audio.md`) with `±0.05–0.08` pitch jitter unless noted otherwise.

---

## 1. Player Physical Abilities (Dry Base Layer)

| Sound Effect | Waveform | Base Freq | Pitch / Arpeggio | ADSR (`A / D / S / R`) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`sfx_sweep`** | White Noise + Triangle | `280 Hz` (tri) / `1.4 kHz` (noise BP) | `280 → 110 Hz` fast drop | `5ms / 85ms / 0% / 50ms` | Dry airy blade whoosh; band-pass sweep `2.2 kHz → 600 Hz` on noise. |
| **`sfx_stab`** | White Noise + Pulse 25% | `520 Hz` | `520 → 190 Hz` sharp snap | `2ms / 50ms / 0% / 30ms` | Shorter, tighter, higher-bite thrust than `sweep`. |
| **`sfx_lunge`** | Pink Noise + Sawtooth | `180 Hz` | `140 → 260 → 110 Hz` | `5ms / 95ms / 15% / 60ms` | Heavy forward burst + steel thrust tail. |
| **`sfx_knife_throw`** | White Noise + Square | `900 Hz` | `900 → 1400 → 700 Hz` (fast tremolo) | `2ms / 65ms / 0% / 45ms` | Crisp metallic flick; optional softer replay at `0.85x` pitch on catch/return. |
| **`sfx_reflect_cast`** | Square + White Noise | `620 Hz` | `620 → 780 Hz` tiny rise | `3ms / 45ms / 0% / 55ms` | Brief metallic guard-raise clink (parry window active). |
| **`sfx_reflect_parry`** | Pulse 12.5% + Triangle | `1175 Hz` (`D6`) | `+0, +7 st` (`D6 → A6` instant snap) | `1ms / 110ms / 15% / 160ms` | High-contrast steel parry ring; unmistakable reward for timed deflect. |

---

## 2. Player Magical & Utility Abilities (Unaspected Base Layer)

| Sound Effect | Waveform | Base Freq | Pitch / Arpeggio | ADSR (`A / D / S / R`) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`sfx_mana_bolt`** | Sine + Pulse 25% | `660 Hz` (`E5`) | `880 → 440 Hz` rapid chirp | `3ms / 70ms / 0% / 45ms` | Crisp arcane wand snap; keep dry so specialized layers shine. |
| **`sfx_mana_shield_cast`** | Triangle + Sine | `220 Hz` (`A3`) | `+0, +7, +12 st` (40ms steps) | `15ms / 120ms / 35% / 140ms` | Resonant protective hum settling into a hollow glass-like chime. |
| **`sfx_mana_shield_hit`** | Sine + White Noise | `740 Hz` | `740 → 980 Hz` quick bounce | `2ms / 55ms / 0% / 65ms` | Tight glassy absorption ping when barrier blocks damage. |
| **`sfx_mana_shield_break`** | White Noise + Square | `1100 Hz` | `1100 → 240 Hz` stepped crumble | `2ms / 140ms / 0% / 120ms` | Brittle crystalline shatter when shield HP hits 0. |
| **`sfx_mana_nova`** | Sawtooth + Pink Noise | `110 Hz` (`A2`) | `220 → 55 Hz` wide sweep | `10ms / 180ms / 20% / 220ms` | Heavy 360° force-wave boom; low-pass filter sweep `2.4 kHz → 180 Hz`. |
| **`sfx_mana_orb_cast`** | Sine + Triangle | `330 Hz` (`E4`) | `+0, +5, +12 st` (55ms steps) | `12ms / 100ms / 25% / 110ms` | Soft arcane summon tone. |
| **`sfx_mana_orb_pulse`** | Sine | `392 Hz` (`G4`) | `392 → 310 Hz` gentle dip | `8ms / 65ms / 0% / 60ms` | Low volume (`0.25–0.35`) + `80ms` cooldown gate so 3+ orbs don't clutter. |
| **`sfx_dash`** | Pink Noise (BP) | `700 Hz` (filter) | `500 → 1600 → 400 Hz` filter arc | `5ms / 75ms / 0% / 55ms` | Fast, dry air-slice; zero melodic tone so it stays crisp on spam. |
| **`sfx_haste`** | Triangle + White Noise | `330 Hz` (`E4`) | `+0, +3, +7, +12 st` (35ms steps) | `10ms / 90ms / 20% / 90ms` | Swift ascending breeze/chime cue. |
| **`sfx_mend`** | Sine + Triangle | `293 Hz` (`D4`) | `+0, +4, +7 st` slow warm arp | `35ms / 160ms / 40% / 220ms` | The lone warm, pure cue (matches `Mend` staying unspecialized on Layer 1). |

---

## 3. Chromatic Specialization Accent Layers (Layered on Cast / Hit)

Triggered *on top of* dry base SFX whenever a specialized skill fires or hits (`audio.md`). Keep each element in a distinct frequency band so it reinforces rather than muddies the base attack.

| Sound Effect | Waveform | Base Freq | Pitch / Arpeggio | ADSR (`A / D / S / R`) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`sfx_spec_fire`** | White Noise (BP) + Saw | `240 Hz` / `1.2 kHz` | `240 → 150 Hz` + noise sputter | `5ms / 110ms / 15% / 90ms` | Searing flare + dry ember crackle (AM-modulate noise at ~`35 Hz`). |
| **`sfx_spec_water`** | Sine + Pink Noise (BP) | `420 Hz` | `320 → 780 → 260 Hz` bubble sweep | `8ms / 100ms / 10% / 85ms` | Resonant wet splash/bloop; resonant bandpass sweep on noise (`Q ≈ 4`). |
| **`sfx_spec_earth`** | Triangle + Brown Noise | `75 Hz` | `95 → 42 Hz` sub-drop | `2ms / 130ms / 0% / 95ms` | Heavy seismic thump + low gravel crunch (`LPF 350 Hz`). |
| **`sfx_spec_wind`** | White Noise (HP) + Sine | `1300 Hz` | `1100 → 2100 → 900 Hz` whistle | `10ms / 90ms / 10% / 80ms` | High-pass (`1.0 kHz+`) shearing gale; reinforces knockback & CD-trim zip. |
| **`sfx_spec_blood`** *(L2+)* | Sawtooth + Pink Noise | `190 Hz` | `160 → 280 Hz` reverse swell | `25ms / 85ms / 0% / 75ms` | Dark metallic crimson hiss/siphon. |
| **`sfx_spec_ice`** *(L2+)* | Pulse 12.5% + Sine | `1760 Hz` (`A6`) | `+0, +7, +14 st` (18ms shimmer) | `1ms / 80ms / 0% / 110ms` | Brittle glassy frost ping. |
| **`sfx_spec_storm`** *(L2+)* | Bitcrushed Square + Noise | `1400 Hz` | Rapid random step (`800–2400 Hz`) | `1ms / 75ms / 0% / 60ms` | Sharp electric arc crackle. |

---

## 4. Combat Impacts, Enemies & Player Damage

| Sound Effect | Waveform | Base Freq | Pitch / Arpeggio | ADSR (`A / D / S / R`) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`sfx_enemy_hit`** | Triangle + White Noise | `175 Hz` | `220 → 85 Hz` tight punch | `1ms / 45ms / 0% / 25ms` | **Pool 6 + `40ms` cooldown gate.** Dry percussive bone/flesh thwack. |
| **`sfx_enemy_death_small`** | White Noise + Square | `260 Hz` | `260 → 70 Hz` rough drop | `2ms / 85ms / 0% / 65ms` | Short bone/ash crumble for Chaser, Stalker, Shooter (`35ms` gate). |
| **`sfx_enemy_death_heavy`** | Sawtooth + Pink Noise | `120 Hz` | `130 → 45 Hz` heavy sag | `5ms / 180ms / 15% / 140ms` | Deeper iron/flesh collapse for Heavy Brute & Elite Vanguard. |
| **`sfx_enemy_bolt`** | Pulse 25% | `440 Hz` (`A4`) | `520 → 260 Hz` nasal pew | `3ms / 65ms / 0% / 40ms` | Distinct hostile ranged cue (`Ranged_Shooter` / `Boss` volley). |
| **`sfx_enemy_fireball_cast`** | Pink Noise + Sawtooth | `160 Hz` | `120 → 280 → 140 Hz` | `15ms / 140ms / 20% / 110ms` | Chunky whoosh warning before hostile fireball travels. |
| **`sfx_enemy_fireball_blast`** | Brown Noise + Triangle | `68 Hz` | `110 → 36 Hz` sub boom | `3ms / 220ms / 20% / 240ms` | Heavy low-end detonation + high crackle tail (`Fire_Blast`). |
| **`sfx_guardian_dash`** | Sawtooth + White Noise | `150 Hz` | `150 → 340 Hz` grind | `10ms / 130ms / 15% / 90ms` | Heavy stone-scraping surge telegraph (layer `sfx_spec_*` over it). |
| **`sfx_guardian_death`** | Brown Noise + Square | `95 Hz` | `140 → 42 Hz` + `+0, -5, -12 st` | `5ms / 280ms / 25% / 320ms` | Monolithic stone shatter; leads cleanly into `sfx_spire_unlock`. |
| **`sfx_boss_spawn`** | Sawtooth (LPF) + Sub Sine | `55 Hz` (`A1`) | `55 → 52 Hz` dread bend | `180ms / 400ms / 60% / 500ms` | Distant dark brass/war-horn drone announcing Wave 5+ Boss. |
| **`sfx_boss_death`** | Sub Sine + Pink Noise | `65 Hz` | `+0, -2, -5, -12 st` slow toll | `15ms / 450ms / 30% / 600ms` | Deep cathedral-like collapse + settling rubble. |
| **`sfx_player_hurt`** | Square + White Noise | `150 Hz` | `210 → 75 Hz` harsh crunch | `1ms / 110ms / 10% / 80ms` | High priority (`vol 1.0`, zero pitch jitter) so damage is unmistakable. |
| **`sfx_player_death`** | Sawtooth (LPF) + Triangle | `146 Hz` (`D3`) | `+0, -1, -5, -12 st` slow descent | `20ms / 350ms / 35% / 550ms` | Bleak descending minor toll fading into silence. |
| **`sfx_ability_denied`** | Triangle | `115 Hz` | `115 → 95 Hz` tiny thud | `2ms / 35ms / 0% / 25ms` | Subtle muted click when out of mana or on cooldown (`200ms` gate). |

---

## 5. Element Spires, Progression & Wave Loop

| Sound Effect | Waveform | Base Freq | Pitch / Arpeggio | ADSR (`A / D / S / R`) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`sfx_spire_unlock`** | Triangle + Sine | `220 Hz` (`A3`) | `+0, +7, +12, +15 st` (90ms steps) | `25ms / 220ms / 40% / 380ms` | Ancient stone shift + hollow harmonic chord when Guardian is defeated. |
| **`sfx_spire_deplete`** | Sawtooth (LPF) + Noise + Sine | `165 Hz` (`E3`) | Surge (`+12 st`) → crumble drop (`165 → 55 Hz`) | `10ms / 320ms / 20% / 340ms` | Timed to the ~`0.40s` 3-frame spire collapse (`../art/sprite_spec.md`), ending in a faint elemental sputter. |
| **`sfx_spire_sputter`** *(opt.)* | White Noise (BP) + Sine | `950 Hz` | Random tiny ticks (`800–1300 Hz`) | `2ms / 25ms / 0% / 30ms` | Ultra-quiet (`vol 0.10–0.15`), proximity-gated irregular crackle near ruined spires. |
| **`sfx_spire_reject`** | Square (LPF) | `130 Hz` (`C3`) | `+0, -3 st` (70ms) | `5ms / 90ms / 0% / 80ms` | Dull stone clunk when trying to infuse `Mend` or lacking ability levels. |
| **`sfx_ability_level_up`** | Triangle + Pulse 25% | `440 Hz` (`A4`) | `+0, +3, +7, +12 st` (45ms steps) | `5ms / 90ms / 20% / 140ms` | Crisp, brief dark-minor chime; clean enough not to fatigue during dense waves. |
| **`sfx_focus_prompt`** | Sine + Triangle | `293 Hz` (`D4`) | `+0, +7, +10, +14 st` (70ms steps) | `15ms / 180ms / 35% / 260ms` | Opens every-3rd-level Upgrade Focus modal. |
| **`sfx_wave_clear`** | Sine + Triangle (LPF) | `196 Hz` (`G3`) | `+0, +7, +12 st` (120ms slow swell) | `40ms / 280ms / 45% / 420ms` | Sparse relief swell signaling inter-wave heal & mana refill. |
| **`sfx_wave_start`** | Sawtooth (LPF) + Sub Sine | `73 Hz` (`D2`) | `73 → 69 Hz` ominous toll | `60ms / 350ms / 50% / 450ms` | Low iron-bell / distant horn marking the next wave's arrival. |

---

## 6. UI & Menu Chrome

| Sound Effect | Waveform | Base Freq | Pitch / Arpeggio | ADSR (`A / D / S / R`) | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`sfx_ui_hover`** | Triangle | `520 Hz` | Static | `1ms / 18ms / 0% / 12ms` | Ultra-short dry bone/stone tick (`vol 0.35`). |
| **`sfx_ui_confirm`** | Pulse 25% + Triangle | `440 Hz` (`A4`) | `+0, +7 st` (30ms snap) | `2ms / 55ms / 0% / 65ms` | Crisp metallic/stone confirm click. |
| **`sfx_ui_back`** | Triangle | `260 Hz` | `260 → 175 Hz` drop | `2ms / 50ms / 0% / 45ms` | Muted lower clack for back / pause toggle. |

---

## 7. Layer Ambient Loops (`.ogg`, Restrained Dark Drones)

Mapped to the 4 layer palettes in `src/render/pipeline.odin`:

| File | Layer Theme | Drone / Texture Spec |
| :--- | :--- | :--- |
| **`bgm_ash_ruins.ogg`** | Ash Ruins | Low `D2 (73 Hz)` bowed drone + sparse band-passed desolate wind noise. |
| **`bgm_sunken_crypt.ogg`** | Sunken Crypt | Slow `C2 (65 Hz)` hollow sub-pad + occasional distant dripping water pings (`1.4 kHz` sine w/ reverb). |
| **`bgm_iron_ossuary.ogg`** | Iron Ossuary | Gritty `B1 (61 Hz)` detuned saw drone + slow rhythmic metallic anvil/chain thuds. |
| **`bgm_bleached_abyss.ogg`** | Bleached Abyss | Eerie high crystalline harmonic pad (`A4`/`E5` sine drift) over deep `A1 (55 Hz)` void rumble. |
