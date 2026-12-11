package dev

import "core:fmt"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"
import "../abilities"
import "../entities"
import "../states"
import "../structs"

// -----------------------------------------------------------------------------
// Compile-Time Flag
// -----------------------------------------------------------------------------
// Enable with:
//   odin run src -out:descent -define:DEV_MODE=true
//   odin build src -out:descent -define:DEV_MODE=true
//
// When DEV_MODE is false (the default), all public hooks below compile down to
// no-ops and no developer console logic or UI is active in the game.
DEV_MODE :: #config(DEV_MODE, false)

// -----------------------------------------------------------------------------
// Public Entry Points (Only Touchpoints for the Main Game)
// -----------------------------------------------------------------------------

// Runs before states.update_state_machine.
// Returns true when the dev console is open and capturing input (pausing sim).
pre_update :: proc(state: ^structs.Game_State) -> bool {
	when DEV_MODE {
		return dev_pre_update_impl(state)
	} else {
		return false
	}
}

// Runs after states.update_state_machine and before rendering.
post_update :: proc(state: ^structs.Game_State) {
	when DEV_MODE {
		dev_post_update_impl(state)
	}
}

// Runs right before rl.EndDrawing() to draw the dev badge and command overlay.
render_overlay :: proc(state: ^structs.Game_State) {
	when DEV_MODE {
		dev_render_overlay_impl(state)
	}
}

// Executes a single console command string directly (used by console input & tests).
execute_command :: proc(state: ^structs.Game_State, raw_cmd: string) -> bool {
	when DEV_MODE {
		return dev_execute_command_impl(state, raw_cmd)
	} else {
		return false
	}
}

// Returns whether dev invulnerability is currently toggled on.
is_invuln_enabled :: proc() -> bool {
	when DEV_MODE {
		return g_console.invuln_enabled
	} else {
		return false
	}
}

// Resets internal dev console state (useful for clean unit tests).
reset_state :: proc() {
	when DEV_MODE {
		g_console = {}
	}
}

// -----------------------------------------------------------------------------
// Internal Dev Console Implementation (Unreferenced when DEV_MODE == false)
// -----------------------------------------------------------------------------

@(private = "file")
MAX_INPUT_LEN :: 256
@(private = "file")
MAX_LOG_LINES :: 64
@(private = "file")
MAX_LOG_TEXT :: 180
@(private = "file")
MAX_HISTORY :: 32

@(private = "file")
Log_Kind :: enum u8 {
	Info,
	Command,
	Success,
	Warning,
	Error,
}

@(private = "file")
Log_Line :: struct {
	buf:  [MAX_LOG_TEXT]u8,
	len:  int,
	kind: Log_Kind,
}

@(private = "file")
Dev_Console :: struct {
	initialized:      bool,
	open:             bool,
	invuln_enabled:   bool,
	saved_hp:         f32,

	input_buf:        [MAX_INPUT_LEN]u8,
	input_len:        int,
	backspace_hold:   f32,
	backspace_repeat: f32,

	logs:             [MAX_LOG_LINES]Log_Line,
	log_count:        int,

	history:          [MAX_HISTORY][MAX_INPUT_LEN]u8,
	history_lens:     [MAX_HISTORY]int,
	history_count:    int,
	history_cursor:   int, // == history_count means fresh input
}

@(private = "file")
g_console: Dev_Console

@(private = "file")
KNOWN_COMMANDS := [?]string {
	"/help",
	"/list",
	"/clear",
	"/wave_add",
	"/wave_sub",
	"/wave_set",
	"/wave",
	"/ability_add",
	"/ability_sub",
	"/ability_spec",
	"/spec_add",
	"/invuln",
	"/god",
	"/hitboxes",
}

@(private = "file")
ensure_console_init :: proc() {
	if g_console.initialized do return
	g_console.initialized = true
	log_push(.Info, "Developer console ready. Type /help for commands. Press F1 or ` to toggle.")
}

@(private = "file")
log_push :: proc(kind: Log_Kind, msg: string) {
	if g_console.log_count >= MAX_LOG_LINES {
		for i in 1 ..< MAX_LOG_LINES {
			g_console.logs[i - 1] = g_console.logs[i]
		}
		g_console.log_count = MAX_LOG_LINES - 1
	}

	entry := &g_console.logs[g_console.log_count]
	n := min(len(msg), MAX_LOG_TEXT - 1)
	for i in 0 ..< n {
		entry.buf[i] = msg[i]
	}
	entry.buf[n] = 0
	entry.len = n
	entry.kind = kind
	g_console.log_count += 1
}

@(private = "file")
log_printf :: proc(kind: Log_Kind, format: string, args: ..any) {
	buf: [MAX_LOG_TEXT]u8
	msg := fmt.bprintf(buf[:], format, ..args)
	log_push(kind, msg)
}

@(private = "file")
set_input :: proc(text: string) {
	n := min(len(text), MAX_INPUT_LEN - 1)
	for i in 0 ..< n {
		g_console.input_buf[i] = text[i]
	}
	g_console.input_buf[n] = 0
	g_console.input_len = n
}

@(private = "file")
push_history :: proc(cmd: string) {
	if len(cmd) == 0 do return
	// Avoid duplicating the immediately preceding entry
	if g_console.history_count > 0 {
		last_idx := g_console.history_count - 1
		last_str := string(g_console.history[last_idx][:g_console.history_lens[last_idx]])
		if last_str == cmd {
			g_console.history_cursor = g_console.history_count
			return
		}
	}

	if g_console.history_count >= MAX_HISTORY {
		for i in 1 ..< MAX_HISTORY {
			g_console.history[i - 1] = g_console.history[i]
			g_console.history_lens[i - 1] = g_console.history_lens[i]
		}
		g_console.history_count = MAX_HISTORY - 1
	}

	idx := g_console.history_count
	n := min(len(cmd), MAX_INPUT_LEN - 1)
	for i in 0 ..< n {
		g_console.history[idx][i] = cmd[i]
	}
	g_console.history[idx][n] = 0
	g_console.history_lens[idx] = n
	g_console.history_count += 1
	g_console.history_cursor = g_console.history_count
}

@(private = "file")
drain_char_queue :: proc() {
	for rl.GetCharPressed() != 0 {
	}
}

@(private = "file")
autocomplete_command :: proc() {
	cur := strings.trim_space(string(g_console.input_buf[:g_console.input_len]))
	if len(cur) == 0 do return
	// Only autocomplete the command token itself (before the first space)
	for i in 0 ..< len(cur) {
		if cur[i] == ' ' do return
	}

	prefix := cur
	if prefix[0] != '/' {
		b := strings.builder_make(context.temp_allocator)
		strings.write_byte(&b, '/')
		strings.write_string(&b, prefix)
		prefix = strings.to_string(b)
	}

	matches: [len(KNOWN_COMMANDS)]string
	match_count := 0
	for cmd in KNOWN_COMMANDS {
		if strings.has_prefix(cmd, prefix) {
			matches[match_count] = cmd
			match_count += 1
		}
	}

	if match_count == 1 {
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, matches[0])
		strings.write_byte(&b, ' ')
		set_input(strings.to_string(b))
	} else if match_count > 1 {
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, "Matches: ")
		for i in 0 ..< match_count {
			if i > 0 do strings.write_string(&b, ", ")
			strings.write_string(&b, matches[i])
		}
		log_push(.Info, strings.to_string(b))
	}
}

@(private = "file")
dev_pre_update_impl :: proc(state: ^structs.Game_State) -> bool {
	ensure_console_init()

	if rl.IsKeyPressed(.GRAVE) || rl.IsKeyPressed(.F1) {
		g_console.open = !g_console.open
		drain_char_queue()
		return g_console.open
	}

	if g_console.open {
		if rl.IsKeyPressed(.ESCAPE) {
			g_console.open = false
			drain_char_queue()
			return true
		}

		// Capture printable ASCII characters (skip backtick so it only toggles)
		for {
			ch := rl.GetCharPressed()
			if ch == 0 do break
			if ch >= 32 && ch <= 126 && ch != '`' {
				if g_console.input_len < MAX_INPUT_LEN - 1 {
					g_console.input_buf[g_console.input_len] = u8(ch)
					g_console.input_len += 1
					g_console.input_buf[g_console.input_len] = 0
				}
			}
		}

		// Backspace with smooth key-hold repeat (works across all Raylib versions)
		dt := rl.GetFrameTime()
		if rl.IsKeyPressed(.BACKSPACE) {
			if g_console.input_len > 0 {
				g_console.input_len -= 1
				g_console.input_buf[g_console.input_len] = 0
			}
			g_console.backspace_hold = 0
			g_console.backspace_repeat = 0
		} else if rl.IsKeyDown(.BACKSPACE) {
			g_console.backspace_hold += dt
			if g_console.backspace_hold >= 0.35 {
				g_console.backspace_repeat += dt
				for g_console.backspace_repeat >= 0.04 {
					g_console.backspace_repeat -= 0.04
					if g_console.input_len > 0 {
						g_console.input_len -= 1
						g_console.input_buf[g_console.input_len] = 0
					}
				}
			}
		} else {
			g_console.backspace_hold = 0
			g_console.backspace_repeat = 0
		}

		// History navigation (Up / Down)
		if rl.IsKeyPressed(.UP) && g_console.history_count > 0 {
			if g_console.history_cursor > 0 {
				g_console.history_cursor -= 1
			}
			idx := g_console.history_cursor
			set_input(string(g_console.history[idx][:g_console.history_lens[idx]]))
		}
		if rl.IsKeyPressed(.DOWN) && g_console.history_count > 0 {
			if g_console.history_cursor < g_console.history_count {
				g_console.history_cursor += 1
			}
			if g_console.history_cursor >= g_console.history_count {
				set_input("")
			} else {
				idx := g_console.history_cursor
				set_input(string(g_console.history[idx][:g_console.history_lens[idx]]))
			}
		}

		// Tab command autocomplete
		if rl.IsKeyPressed(.TAB) {
			autocomplete_command()
		}

		// Submit command on Enter
		if rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.KP_ENTER) {
			cmd := strings.trim_space(string(g_console.input_buf[:g_console.input_len]))
			if len(cmd) > 0 {
				push_history(cmd)
				dev_execute_command_impl(state, cmd)
			}
			set_input("")
		}

		return true
	}

	// Keep player invulnerable across the simulation tick when toggled on
	if g_console.invuln_enabled {
		g_console.saved_hp = state.player.hp
		state.player.invuln_timer = max(state.player.invuln_timer, f32(1.0))
	}

	return false
}

@(private = "file")
dev_post_update_impl :: proc(state: ^structs.Game_State) {
	if g_console.invuln_enabled && !g_console.open {
		// Clear invuln_timer before render so the player silhouette does not blink
		state.player.invuln_timer = 0
		if state.player.hp < g_console.saved_hp {
			state.player.hp = g_console.saved_hp
		}
	}
}

// -----------------------------------------------------------------------------
// Parsing & Formatting Helpers
// -----------------------------------------------------------------------------

@(private = "file")
normalize_ident :: proc(s: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< len(s) {
		c := s[i]
		if c == ' ' || c == '_' || c == '-' do continue
		if c >= 'A' && c <= 'Z' {
			c += 'a' - 'A'
		}
		strings.write_byte(&b, c)
	}
	return strings.to_string(b)
}

@(private = "file")
ascii_lower :: proc(s: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< len(s) {
		c := s[i]
		if c >= 'A' && c <= 'Z' {
			c += 'a' - 'A'
		}
		strings.write_byte(&b, c)
	}
	return strings.to_string(b)
}

@(private = "file")
join_tokens :: proc(tokens: []string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for tok, i in tokens {
		if i > 0 do strings.write_byte(&b, ' ')
		strings.write_string(&b, tok)
	}
	return strings.to_string(b)
}

@(private = "file")
focus_short_name :: proc(f: structs.Upgrade_Focus) -> string {
	switch f {
	case .Damage:      return "dmg"
	case .Range:       return "range"
	case .Duration:    return "dur"
	case .Projectiles: return "proj"
	}
	return "?"
}

@(private = "file")
parse_focus :: proc(tok: string, current_focus: structs.Upgrade_Focus) -> (structs.Upgrade_Focus, bool) {
	switch ascii_lower(tok) {
	case "dmg", "damage":
		return .Damage, true
	case "range", "rng", "radius", "area":
		return .Range, true
	case "dur", "duration":
		return .Duration, true
	case "proj", "projectile", "projectiles":
		return .Projectiles, true
	case "cur", "current", "default":
		return current_focus, true
	}
	return .Damage, false
}

@(private = "file")
spec_label :: proc(spec: structs.Spec_Type) -> string {
	switch spec {
	case .None:  return "None"
	case .Fire:  return "Fire"
	case .Water: return "Water"
	case .Earth: return "Earth"
	case .Wind:  return "Wind"
	case .Blood: return "Blood"
	case .Ice:   return "Ice"
	case .Storm: return "Storm"
	}
	return "None"
}

@(private = "file")
parse_spec :: proc(tok: string) -> (structs.Spec_Type, bool) {
	switch ascii_lower(tok) {
	case "none", "clear", "off":
		return .None, true
	case "fire":
		return .Fire, true
	case "water":
		return .Water, true
	case "earth":
		return .Earth, true
	case "wind":
		return .Wind, true
	case "blood":
		return .Blood, true
	case "ice":
		return .Ice, true
	case "storm":
		return .Storm, true
	}
	return .None, false
}

@(private = "file")
format_allowed_focuses :: proc(allowed: structs.Upgrade_Focus_Set) -> string {
	b := strings.builder_make(context.temp_allocator)
	first := true
	for f in structs.Upgrade_Focus {
		if f in allowed {
			if !first do strings.write_string(&b, ", ")
			strings.write_string(&b, focus_short_name(f))
			first = false
		}
	}
	return strings.to_string(b)
}

@(private = "file")
format_focus_ranks :: proc(ab: structs.Ability) -> string {
	b := strings.builder_make(context.temp_allocator)
	first := true
	for f in structs.Upgrade_Focus {
		if ab.focus_ranks[f] > 0 {
			if !first do strings.write_byte(&b, ' ')
			fmt.sbprintf(&b, "%s:%d", focus_short_name(f), ab.focus_ranks[f])
			first = false
		}
	}
	if first {
		return "none"
	}
	return strings.to_string(b)
}

@(private = "file")
format_equipped_names :: proc(state: ^structs.Game_State) -> string {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< state.player.ability_count {
		if i > 0 do strings.write_string(&b, ", ")
		def := abilities.ABILITY_DEFS[state.player.abilities[i].id]
		fmt.sbprintf(&b, "[%d] %s", i + 1, string(def.name))
	}
	return strings.to_string(b)
}

// Finds an equipped ability slot by 1-based slot number ("1".."3") or normalized name ("mana_bolt", "mana bolt", "sweep").
@(private = "file")
find_equipped_ability :: proc(state: ^structs.Game_State, query: string) -> int {
	trimmed := strings.trim_space(query)
	if len(trimmed) == 0 do return -1

	if slot_num, ok := strconv.parse_int(trimmed); ok {
		slot := slot_num - 1
		if slot >= 0 && slot < state.player.ability_count {
			return slot
		}
		return -1
	}

	norm_query := normalize_ident(trimmed)
	for i in 0 ..< state.player.ability_count {
		ab_id := state.player.abilities[i].id
		if ab_id == .None do continue
		def := abilities.ABILITY_DEFS[ab_id]
		if normalize_ident(string(def.name)) == norm_query {
			return i
		}
	}
	return -1
}

// -----------------------------------------------------------------------------
// Command Implementations
// -----------------------------------------------------------------------------

@(private = "file")
apply_wave_jump :: proc(state: ^structs.Game_State, target_wave: int) {
	clamped := max(target_wave, 1)
	state.wave = clamped
	state.last_healed_wave = clamped - 1
	state.wave_timer = 0
	state.spawn_timer = 0
	state.wave_kills = 0
	state.enemy_count = 0
	state.projectile_count = 0
	state.hazard_count = 0
	state.spire_count = 0
	state.active_spire_idx = -1

	states.spawn_wave(state)
	entities.grid_rebuild(state)

	if state.spire_count > 0 {
		log_printf(
			.Success,
			"Wave set to %d (%d enemies, %d spire spawned).",
			state.wave,
			state.wave_enemy_total,
			state.spire_count,
		)
	} else {
		log_printf(.Success, "Wave set to %d (%d enemies spawned).", state.wave, state.wave_enemy_total)
	}
}

@(private = "file")
apply_ability_level_delta :: proc(
	state: ^structs.Game_State,
	slot: int,
	delta: int,
	focus: structs.Upgrade_Focus,
) -> bool {
	ab := &state.player.abilities[slot]
	def := abilities.ABILITY_DEFS[ab.id]

	if delta == 0 {
		log_printf(.Warning, "%s unchanged (Lv.%d).", string(def.name), ab.level)
		return true
	}

	if !(focus in def.allowed_focuses) {
		log_printf(
			.Error,
			"Focus '%s' is not allowed for %s. Allowed: %s",
			focus_short_name(focus),
			string(def.name),
			format_allowed_focuses(def.allowed_focuses),
		)
		return false
	}

	if delta > 0 {
		ab.level += delta
		ab.focus_ranks[focus] += delta
		ab.upgrade_focus = focus
		log_printf(
			.Success,
			"%s -> Lv.%d (+%d %s | ranks: %s)",
			string(def.name),
			ab.level,
			delta,
			focus_short_name(focus),
			format_focus_ranks(ab^),
		)
		return true
	}

	// Negative delta: decrease level (clamped to Lv.1) and keep focus ranks consistent
	want_remove := -delta
	if ab.level <= 1 {
		log_printf(.Warning, "%s is already at Lv.1.", string(def.name))
		return false
	}

	actual_remove := min(want_remove, ab.level - 1)
	ab.level -= actual_remove

	target_remove := min(actual_remove, ab.focus_ranks[focus])
	ab.focus_ranks[focus] -= target_remove

	// Keep total focus ranks <= ab.level - 1 by trimming other ranks if needed
	max_total_ranks := ab.level - 1
	total_ranks := 0
	for f in structs.Upgrade_Focus {
		total_ranks += ab.focus_ranks[f]
	}
	excess := total_ranks - max_total_ranks
	if excess > 0 {
		for f in structs.Upgrade_Focus {
			if excess <= 0 do break
			if ab.focus_ranks[f] > 0 {
				cut := min(excess, ab.focus_ranks[f])
				ab.focus_ranks[f] -= cut
				excess -= cut
			}
		}
	}

	log_printf(
		.Success,
		"%s -> Lv.%d (-%d | ranks: %s)",
		string(def.name),
		ab.level,
		actual_remove,
		format_focus_ranks(ab^),
	)
	return true
}

@(private = "file")
cmd_ability_level :: proc(state: ^structs.Game_State, tokens: []string, is_sub: bool) -> bool {
	usage := "/ability_sub <levels> <focus> <ability_name>" if is_sub else "/ability_add <levels> <focus> <ability_name>"

	if state.player.ability_count <= 0 {
		log_push(.Error, "No abilities equipped. Start a run first.")
		return false
	}

	if len(tokens) < 3 {
		log_printf(.Error, "Usage: %s", usage)
		return false
	}

	levels, lv_ok := strconv.parse_int(tokens[1])
	if !lv_ok || levels == 0 {
		log_printf(.Error, "Invalid level amount '%s'. Expected a non-zero integer.", tokens[1])
		return false
	}

	// Support both:
	//   /ability_add <levels> <focus> <ability_name...>
	//   /ability_add <levels> <ability_name...>         (uses ability's current focus)
	slot := -1
	focus: structs.Upgrade_Focus
	has_explicit_focus := false

	if len(tokens) >= 4 {
		// Try parsing tokens[2] as focus and tokens[3..] as ability name
		if _, f_ok := parse_focus(tokens[2], .Damage); f_ok {
			target_name := join_tokens(tokens[3:])
			slot = find_equipped_ability(state, target_name)
			if slot < 0 {
				log_printf(
					.Error,
					"Ability '%s' is not equipped. Equipped: %s",
					target_name,
					format_equipped_names(state),
				)
				return false
			}
			// Re-resolve "cur"/"current"/"default" using the matched ability's current focus
			focus, _ = parse_focus(tokens[2], state.player.abilities[slot].upgrade_focus)
			has_explicit_focus = true
		}
	}

	if !has_explicit_focus {
		// Check if tokens[2..] directly names an equipped ability (focus omitted)
		target_name := join_tokens(tokens[2:])
		slot = find_equipped_ability(state, target_name)
		if slot >= 0 {
			focus = state.player.abilities[slot].upgrade_focus
		} else {
			if len(tokens) >= 4 {
				log_printf(.Error, "Unknown focus '%s'. Use: dmg, range, dur, proj, or cur", tokens[2])
			} else {
				log_printf(.Error, "Usage: %s (Equipped: %s)", usage, format_equipped_names(state))
			}
			return false
		}
	}

	delta := -abs(levels) if is_sub else levels
	return apply_ability_level_delta(state, slot, delta, focus)
}

@(private = "file")
cmd_ability_spec :: proc(state: ^structs.Game_State, tokens: []string) -> bool {
	if state.player.ability_count <= 0 {
		log_push(.Error, "No abilities equipped. Start a run first.")
		return false
	}

	if len(tokens) < 3 {
		log_push(.Error, "Usage: /ability_spec <spec> [tier] <ability_name>  (specs: fire, water, earth, wind, blood, ice, storm, none)")
		return false
	}

	spec, spec_ok := parse_spec(tokens[1])
	if !spec_ok {
		log_printf(.Error, "Unknown specialization '%s'. Use: fire, water, earth, wind, blood, ice, storm, none", tokens[1])
		return false
	}

	explicit_tier := 0
	name_start := 2
	if len(tokens) >= 4 {
		if parsed_tier, t_ok := strconv.parse_int(tokens[2]); t_ok {
			if parsed_tier < 1 {
				log_push(.Error, "Specialization tier must be >= 1 (use 'none' to remove).")
				return false
			}
			explicit_tier = parsed_tier
			name_start = 3
		}
	}

	target_name := join_tokens(tokens[name_start:])
	slot := find_equipped_ability(state, target_name)
	if slot < 0 {
		log_printf(.Error, "Ability '%s' is not equipped. Equipped: %s", target_name, format_equipped_names(state))
		return false
	}

	ab := &state.player.abilities[slot]
	def := abilities.ABILITY_DEFS[ab.id]

	if spec == .None {
		ab.spec_type = .None
		ab.spec_tier = 0
		log_printf(.Success, "%s specialization cleared.", string(def.name))
		return true
	}

	if explicit_tier > 0 {
		ab.spec_type = spec
		ab.spec_tier = explicit_tier
	} else if ab.spec_type == spec {
		ab.spec_tier += 1
	} else {
		ab.spec_type = spec
		ab.spec_tier = 1
	}

	log_printf(.Success, "%s -> %s Tier %d", string(def.name), spec_label(ab.spec_type), ab.spec_tier)

	if !abilities.can_accept_specialization(ab.id, spec) {
		log_printf(.Warning, "Note: %s normally rejects %s on Layer 1.", string(def.name), spec_label(spec))
	}
	return true
}

@(private = "file")
cmd_invuln :: proc(state: ^structs.Game_State, tokens: []string) -> bool {
	if len(tokens) == 1 {
		g_console.invuln_enabled = !g_console.invuln_enabled
	} else {
		switch ascii_lower(tokens[1]) {
		case "on", "true", "1":
			g_console.invuln_enabled = true
		case "off", "false", "0":
			g_console.invuln_enabled = false
		case:
			log_push(.Error, "Usage: /invuln [on|off]")
			return false
		}
	}

	if g_console.invuln_enabled {
		g_console.saved_hp = state.player.hp
		log_push(.Success, "Invulnerability: ON")
	} else {
		state.player.invuln_timer = 0
		log_push(.Success, "Invulnerability: OFF")
	}
	return true
}

@(private = "file")
cmd_hitboxes :: proc(state: ^structs.Game_State, tokens: []string) -> bool {
	if len(tokens) == 1 {
		state.debug_hitboxes = !state.debug_hitboxes
	} else {
		switch ascii_lower(tokens[1]) {
		case "on", "true", "1":
			state.debug_hitboxes = true
		case "off", "false", "0":
			state.debug_hitboxes = false
		case:
			log_push(.Error, "Usage: /hitboxes [on|off]")
			return false
		}
	}
	log_printf(.Success, "Hitbox overlay: %s", "ON" if state.debug_hitboxes else "OFF")
	return true
}

@(private = "file")
cmd_list :: proc(state: ^structs.Game_State) {
	inv_txt := "ON" if g_console.invuln_enabled else "OFF"
	log_printf(
		.Info,
		"Wave %d | Enemies: %d | HP: %.0f/%.0f | Invuln: %s",
		state.wave,
		state.enemy_count,
		state.player.hp,
		state.player.max_hp,
		inv_txt,
	)
	for i in 0 ..< state.player.ability_count {
		ab := state.player.abilities[i]
		def := abilities.ABILITY_DEFS[ab.id]
		if ab.spec_type != .None {
			log_printf(
				.Info,
				"  [%d] %s Lv.%d | ranks: %s | allowed: %s | spec: %s T%d",
				i + 1,
				string(def.name),
				ab.level,
				format_focus_ranks(ab),
				format_allowed_focuses(def.allowed_focuses),
				spec_label(ab.spec_type),
				ab.spec_tier,
			)
		} else {
			log_printf(
				.Info,
				"  [%d] %s Lv.%d | ranks: %s | allowed: %s | spec: None",
				i + 1,
				string(def.name),
				ab.level,
				format_focus_ranks(ab),
				format_allowed_focuses(def.allowed_focuses),
			)
		}
	}
}

@(private = "file")
cmd_help :: proc() {
	log_push(.Info, "Commands (Tab autocompletes, Up/Down cycles history):")
	log_push(.Info, "  /wave_add <n> | /wave_sub <n> | /wave_set <n> | /wave <n|+n|-n>")
	log_push(.Info, "  /ability_add <levels> <dmg|range|dur|proj|cur> <ability|slot>")
	log_push(.Info, "  /ability_sub <levels> [focus] <ability|slot>")
	log_push(.Info, "  /ability_spec <fire|water|earth|wind|blood|ice|storm|none> [tier] <ability|slot>")
	log_push(.Info, "  /invuln [on|off]   (alias: /god)")
	log_push(.Info, "  /hitboxes [on|off] (draw collision circles & hand anchor)")
	log_push(.Info, "  /list | /clear | /help")
}

@(private = "file")
dev_execute_command_impl :: proc(state: ^structs.Game_State, raw_cmd: string) -> bool {
	ensure_console_init()

	trimmed := strings.trim_space(raw_cmd)
	if len(trimmed) == 0 do return false

	log_printf(.Command, "> %s", trimmed)

	tokens := strings.fields(trimmed, context.temp_allocator)
	if len(tokens) == 0 do return false

	cmd := ascii_lower(tokens[0])
	if len(cmd) > 0 && cmd[0] == '/' {
		cmd = cmd[1:]
	}

	switch cmd {
	case "help", "?":
		cmd_help()
		return true

	case "clear", "cls":
		g_console.log_count = 0
		return true

	case "list", "status":
		cmd_list(state)
		return true

	case "wave_add":
		if len(tokens) < 2 {
			log_push(.Error, "Usage: /wave_add <amount>")
			return false
		}
		delta, ok := strconv.parse_int(tokens[1])
		if !ok {
			log_printf(.Error, "Invalid number '%s'.", tokens[1])
			return false
		}
		apply_wave_jump(state, state.wave + delta)
		return true

	case "wave_sub":
		if len(tokens) < 2 {
			log_push(.Error, "Usage: /wave_sub <amount>")
			return false
		}
		delta, ok := strconv.parse_int(tokens[1])
		if !ok {
			log_printf(.Error, "Invalid number '%s'.", tokens[1])
			return false
		}
		apply_wave_jump(state, state.wave - abs(delta))
		return true

	case "wave_set":
		if len(tokens) < 2 {
			log_push(.Error, "Usage: /wave_set <wave>")
			return false
		}
		target, ok := strconv.parse_int(tokens[1])
		if !ok || target < 1 {
			log_printf(.Error, "Invalid wave '%s'. Must be >= 1.", tokens[1])
			return false
		}
		apply_wave_jump(state, target)
		return true

	case "wave":
		if len(tokens) < 2 {
			log_push(.Error, "Usage: /wave <number|+n|-n>")
			return false
		}
		arg := tokens[1]
		val, ok := strconv.parse_int(arg)
		if !ok {
			log_printf(.Error, "Invalid wave value '%s'.", arg)
			return false
		}
		if len(arg) > 0 && (arg[0] == '+' || arg[0] == '-') {
			apply_wave_jump(state, state.wave + val)
		} else {
			if val < 1 {
				log_push(.Error, "Wave must be >= 1.")
				return false
			}
			apply_wave_jump(state, val)
		}
		return true

	case "ability_add":
		return cmd_ability_level(state, tokens, false)

	case "ability_sub":
		return cmd_ability_level(state, tokens, true)

	case "ability_spec", "spec_add":
		return cmd_ability_spec(state, tokens)

	case "invuln", "god":
		return cmd_invuln(state, tokens)

	case "hitboxes", "hitbox":
		return cmd_hitboxes(state, tokens)

	case:
		log_printf(.Error, "Unknown command '%s'. Type /help for commands.", tokens[0])
		return false
	}
}

// -----------------------------------------------------------------------------
// Overlay Rendering
// -----------------------------------------------------------------------------

@(private = "file")
log_color :: proc(kind: Log_Kind) -> rl.Color {
	switch kind {
	case .Info:    return {188, 214, 232, 255}
	case .Command: return {176, 180, 190, 255}
	case .Success: return {130, 235, 165, 255}
	case .Warning: return {245, 205, 108, 255}
	case .Error:   return {250, 118, 118, 255}
	}
	return {220, 220, 220, 255}
}

@(private = "file")
dev_render_overlay_impl :: proc(state: ^structs.Game_State) {
	sw := states.screen_width()
	sh := states.screen_height()

	// Compact badge in top-right when console is closed
	if !g_console.open {
		badge: cstring = "DEV [F1/`] | INVULN ON" if g_console.invuln_enabled else "DEV [F1/`]"
		font_sz: i32 = 16
		tw := rl.MeasureText(badge, font_sz)
		bx := sw - tw - 24
		by: i32 = 12
		bg := rl.Color{14, 16, 22, 185}
		border := rl.Color{245, 200, 88, 220} if g_console.invuln_enabled else rl.Color{110, 155, 195, 180}
		txt_col := rl.Color{255, 220, 120, 255} if g_console.invuln_enabled else rl.Color{185, 215, 240, 220}

		rl.DrawRectangle(bx, by, tw + 14, 26, bg)
		rl.DrawRectangleLines(bx, by, tw + 14, 26, border)
		rl.DrawText(badge, bx + 7, by + 5, font_sz, txt_col)
		return
	}

	// Open drop-down terminal overlay
	panel_h := clamp(i32(f32(sh) * 0.50), i32(300), i32(440))
	pad: i32 = 14

	// Subtle dim below console so it stands out cleanly
	rl.DrawRectangle(0, panel_h, sw, sh - panel_h, {0, 0, 0, 80})

	// Terminal body
	rl.DrawRectangle(0, 0, sw, panel_h, {12, 14, 20, 238})
	rl.DrawLine(0, panel_h, sw, panel_h, {115, 170, 220, 240})

	// Header row 1: live status
	inv_str := "ON" if g_console.invuln_enabled else "OFF"
	header := fmt.ctprintf(
		"DEV CONSOLE  |  Wave: %d  |  Enemies: %d  |  HP: %.0f/%.0f  |  Invuln: %s   (F1 / ` / ESC to close)",
		state.wave,
		state.enemy_count,
		state.player.hp,
		state.player.max_hp,
		inv_str,
	)
	rl.DrawRectangle(0, 0, sw, 54, {18, 22, 32, 248})
	rl.DrawText(header, pad, 8, 16, {235, 240, 250, 255})

	// Header row 2: equipped abilities quick-reference
	if state.player.ability_count > 0 {
		b := strings.builder_make(context.temp_allocator)
		for i in 0 ..< state.player.ability_count {
			if i > 0 do strings.write_string(&b, "   |   ")
			ab := state.player.abilities[i]
			def := abilities.ABILITY_DEFS[ab.id]
			if ab.spec_type != .None {
				fmt.sbprintf(&b, "[%d] %s Lv.%d (%s) [%s T%d]", i + 1, string(def.name), ab.level, format_focus_ranks(ab), spec_label(ab.spec_type), ab.spec_tier)
			} else {
				fmt.sbprintf(&b, "[%d] %s Lv.%d (%s)", i + 1, string(def.name), ab.level, format_focus_ranks(ab))
			}
		}
		ab_line := fmt.ctprintf("%s", strings.to_string(b))
		rl.DrawText(ab_line, pad, 30, 15, {165, 198, 228, 255})
	} else {
		rl.DrawText("No active abilities equipped (start a run to inspect slots)", pad, 30, 15, {145, 152, 166, 255})
	}
	rl.DrawLine(0, 54, sw, 54, {52, 64, 86, 255})

	// Input bar at bottom of terminal
	input_h: i32 = 34
	input_y := panel_h - input_h - 8
	rl.DrawRectangle(pad, input_y, sw - pad * 2, input_h, {20, 24, 34, 255})
	rl.DrawRectangleLines(pad, input_y, sw - pad * 2, input_h, {105, 155, 205, 230})

	blink := (int(rl.GetTime() * 2.2) % 2) == 0
	cursor := "_" if blink else " "
	prompt := fmt.ctprintf("> %s%s", string(g_console.input_buf[:g_console.input_len]), cursor)
	rl.DrawText(prompt, pad + 10, input_y + 8, 18, {245, 248, 255, 255})

	// Scrollback log area between header and input bar
	log_top: i32 = 62
	log_bottom := input_y - 8
	line_h: i32 = 20
	max_visible := int(max((log_bottom - log_top) / line_h, 1))
	start_idx := max(g_console.log_count - max_visible, 0)

	y := log_top
	for i := start_idx; i < g_console.log_count; i += 1 {
		entry := g_console.logs[i]
		line_cstr := fmt.ctprintf("%s", string(entry.buf[:entry.len]))
		rl.DrawText(line_cstr, pad + 4, y, 16, log_color(entry.kind))
		y += line_h
	}
}
