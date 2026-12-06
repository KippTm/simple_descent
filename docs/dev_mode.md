# Developer Mode & Command-Line Overlay

Project Descent includes an opt-in, compile-time **Developer Mode** implemented as a standalone package (`src/dev/dev_mode.odin`) so it stays completely separate from core game systems and can be removed cleanly later.

---

## Building & Running

Developer Mode is controlled by Odin's built-in `#config(DEV_MODE, false)` flag. By default it is **disabled** and all dev console logic compiles down to empty no-ops.

```bash
# Normal run / release build (Developer Mode compiled out)
odin run src -out:descent
odin build src -out:descent -o:speed

# Run with Developer Mode enabled
odin run src -out:descent -define:DEV_MODE=true

# Build a binary with Developer Mode enabled
odin build src -out:descent -define:DEV_MODE=true

# Run tests (both default and DEV_MODE builds)
odin test tests
odin test tests -define:DEV_MODE=true
```

---

## Using the Console Overlay

When built with `-define:DEV_MODE=true`, a compact `DEV [F1/`]` badge appears in the top-right corner of the window (it highlights as `DEV [F1/`] | INVULN ON` whenever invulnerability is enabled).

| Key | Action |
| :--- | :--- |
| **`F1`** or **`` ` ``** (backtick) | Toggle the command-line overlay open / closed |
| **`ESC`** | Close the overlay (without opening the Pause menu) |
| **`Enter`** | Execute the typed command |
| **`Up` / `Down`** | Cycle through previous commands in history |
| **`Tab`** | Autocomplete the current `/command` prefix |
| **`Backspace`** | Delete character (hold to repeat) |

While the overlay is open, the game simulation pauses automatically so you can inspect your equipped abilities (shown in the console header) and run commands safely.

---

## Command Reference

Leading `/` is recommended (and accepted optionally). Commands, focus names, specialization names, and ability names are **case-insensitive**. Multi-word ability names accept spaces, underscores, or hyphens (e.g., `mana_bolt`, `mana bolt`, `mana-bolt`), or you can pass the 1-based slot number (`1`, `2`, `3`).

### Wave Commands

| Command | Description | Examples |
| :--- | :--- | :--- |
| `/wave_add <amount>` | Increase wave by `<amount>` (also accepts negative values) and spawn the new wave. | `/wave_add 1`, `/wave_add 5` |
| `/wave_sub <amount>` | Decrease wave by `<amount>` (clamped to `>= 1`) and spawn that wave. | `/wave_sub 1`, `/wave_sub 3` |
| `/wave_set <wave>` | Jump directly to wave `<wave>` (must be `>= 1`). | `/wave_set 10` |
| `/wave <n \| +n \| -n>` | Shorthand: sets wave to `n`, or adjusts relatively when prefixed with `+` or `-`. | `/wave 5`, `/wave +2`, `/wave -1` |

> Jumping waves clears active enemies, projectiles, hazards, and spires, then spawns the target wave cleanly (including Bosses on multiples of 5 and Layer 1 Element Spires on Waves 5, 7, 9, ...).

---

### Ability Level Commands

| Command | Description | Examples |
| :--- | :--- | :--- |
| `/ability_add <levels> <focus> <ability_name>` | Add `<levels>` to an equipped ability and apply those ranks to `<focus>`. Negative `<levels>` subtracts levels. | `/ability_add 3 dmg sweep`<br>`/ability_add 2 proj mana_bolt`<br>`/ability_add 4 range 1` |
| `/ability_sub <levels> [focus] <ability_name>` | Subtract `<levels>` from an equipped ability (clamped to Lv.1) and remove ranks from `[focus]` (defaults to the ability's current focus if omitted). | `/ability_sub 2 dmg sweep`<br>`/ability_sub 1 mana bolt` |

*(If `<focus>` is omitted from `/ability_add <levels> <ability_name>`, the ability's current `upgrade_focus` is used automatically.)*

#### Valid `<focus>` Values

| Focus | Accepted Aliases |
| :--- | :--- |
| **Damage** | `dmg`, `damage` |
| **Range** | `range`, `rng`, `radius`, `area` |
| **Duration** | `dur`, `duration` |
| **Projectiles** | `proj`, `projectile`, `projectiles` |
| **Current focus** | `cur`, `current`, `default` |

#### Ability Names & Allowed Focuses

| Ability | Name Inputs (Examples) | Allowed Focuses | Layer 1 Basic Elements? |
| :--- | :--- | :--- | :--- |
| Sweep | `sweep` | `dmg`, `range` | Yes |
| Stab | `stab` | `dmg`, `range` | Yes |
| Reflect | `reflect` | `dmg`, `dur` | Yes |
| Knife Throw | `knife_throw`, `knife throw` | `dmg`, `range`, `proj` | Yes |
| Lunge | `lunge` | `dmg`, `range` | Yes |
| Mana Bolt | `mana_bolt`, `mana bolt` | `dmg`, `range`, `proj` | Yes |
| Mana Shield | `mana_shield`, `mana shield` | `dmg`, `dur` | Yes |
| Mana Nova | `mana_nova`, `mana nova` | `dmg`, `range` | Yes |
| Mana Orb | `mana_orb`, `mana orb` | `dmg`, `range`, `proj` | Yes |
| Dash | `dash` | `range`, `dur` | Yes |
| Haste | `haste` | `range`, `dur` | Yes |
| Mend | `mend` | `dmg`, `dur` | No (warning printed if applied) |

---

### Ability Specialization Commands

| Command | Description | Examples |
| :--- | :--- | :--- |
| `/ability_spec <spec> [tier] <ability_name>`<br>*(alias: `/spec_add`)* | Apply or upgrade a specialization on an equipped ability without sacrificing ability levels. | `/ability_spec fire sweep`<br>`/ability_spec water 3 mana_bolt`<br>`/ability_spec wind 2`<br>`/ability_spec none sweep` |

- **Valid `<spec>` values:**
  - Layer 1 Basic Elements: `fire`, `water`, `earth`, `wind`
  - Layer 2+ Specializations: `blood`, `ice`, `storm`
  - Clear specialization: `none` (aliases: `clear`, `off`)
- **Optional `[tier]`:**
  - Omit `[tier]` to set Tier 1 on a new specialization, or increment `+1` tier if the ability already has that specialization.
  - Provide a positive integer `[tier]` (e.g., `/ability_spec fire 4 sweep`) to jump straight to that tier.

---

### Invulnerability & Utility Commands

| Command | Description | Examples |
| :--- | :--- | :--- |
| `/invuln [on\|off]` *(alias: `/god`)* | Toggle player invulnerability (or explicitly set `on` / `off`). Blocks all enemy contact, projectile, fireball, and hazard damage without flickering the player sprite. | `/invuln`, `/invuln on`, `/god off` |
| `/list` *(alias: `/status`)* | Print current wave, enemy count, player HP, invulnerability state, and detailed ability slot info. | `/list` |
| `/clear` *(alias: `/cls`)* | Clear console output history. | `/clear` |
| `/help` | Show command summary inside the overlay. | `/help` |

---

## Removing Developer Mode Later

All Developer Mode state, commands, and overlay rendering live outside the main game packages. To strip it completely from the repository:

1. Delete the standalone package and its tests & docs:
   - `src/dev/`
   - `tests/dev_mode_test.odin`
   - `docs/dev_mode.md`
2. Remove the `import "dev"` and the 4 `dev.*` hook lines in `src/main.odin`.
3. *(Optional)* Remove the `overlay: Overlay_Proc = nil` parameter from `render_game` in `src/render/render.odin` (it defaults to `nil`, so leaving or removing it is safe).
