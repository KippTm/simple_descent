package structs

// -----------------------------------------------------------------------------
// Constants & Configuration
// -----------------------------------------------------------------------------

WINDOW_WIDTH  :: 1280
WINDOW_HEIGHT :: 720

UI_SCALE_MIN     :: 50
UI_SCALE_MAX     :: 150
UI_SCALE_STEP    :: 10
UI_SCALE_DEFAULT :: 100

Settings :: struct {
	fullscreen:       bool,
	ui_scale_percent: int,
}

default_settings :: proc() -> Settings {
	return Settings{
		fullscreen       = false,
		ui_scale_percent = UI_SCALE_DEFAULT,
	}
}

MAX_ENEMIES            :: 16384
MAX_PROJECTILES        :: 4096
MAX_HAZARDS            :: 512
MAX_SPIRES             :: 8
MAX_ABILITIES          :: 6
MAX_TOP_RUNS           :: 3
STARTING_ABILITY_COUNT :: 3
UPGRADE_FOCUS_INTERVAL :: 3 // Choose/change upgrade focus every 3rd level (3, 6, 9, ...)

// Melee Sweep, Stab & Dash Configuration
MELEE_RANGE            :: 84.0
MELEE_HALF_ANGLE       :: 0.85 // ~48 degrees half-angle (~97 degree total swing arc)
MELEE_SWING_VISUAL_DUR :: 0.38
STAB_VISUAL_DUR        :: 0.36
LUNGE_VISUAL_DUR       :: 0.38
NOVA_VISUAL_DUR        :: 0.32
MEND_BURST_VISUAL_DUR  :: 0.32
CAST_ANIM_DUR          :: 0.28
ATTACK_ANIM_DUR        :: 0.32
HURT_ANIM_DUR          :: 0.22
SPIRE_DEPLETE_ANIM_DUR :: 0.42
PLAYER_IFRAME_DURATION :: 0.55
PLAYER_BASE_MAX_MANA   :: 60.0 // Starting max mana pool
PLAYER_MANA_REGEN      :: 2.5  // Slow passive mana recovery (MP/s)
PLAYER_HP_REGEN        :: 1.0  // Very slow passive health recovery (HP/s)
DASH_DURATION          :: 0.15
DASH_SPEED             :: 760.0

// Wave Pacing & Spawning Configuration
WAVE_GAP_DURATION          :: 4.0    // Seconds between clearing a wave and spawning the next
WAVE_CLEAR_HEAL            :: 10.0   // Slight player HP restored after clearing a wave
WAVE_CLEAR_MANA_GAIN       :: 10.0   // Max mana increase granted on each cleared wave (and full refill)
WAVE_GROUP_MIN_SIZE        :: 5      // Minimum number of enemies in each spawned group
WAVE_GROUP_MIN_SPACING     :: 300.0  // Minimum target distance between enemy group centers
WAVE_GROUP_CLUSTER_RADIUS  :: 88.0   // Max radius of enemies around their group center
WAVE_SPAWN_MIN_DIST        :: 360.0  // Minimum spawn distance from player
WAVE_SPAWN_BOSS_MIN_DIST   :: 560.0  // Minimum spawn distance for bosses
WAVE_SPAWN_BASE_MAX_DIST   :: 1350.0 // Base outer spawn radius on wave 1
WAVE_SPAWN_MAX_DIST_STEP   :: 90.0   // Extra outer spawn radius per wave
WAVE_SPAWN_MAX_DIST_CAP    :: 2150.0 // Maximum outer spawn radius
WAVE_SPAWN_MIN_SPACING     :: 52.0   // Minimum spacing between members within a group

// Layer 1 Basic Element Spire Configuration
SPIRE_MIN_WAVE          :: 5      // Earliest wave on which element spires can appear
SPIRE_SPAWN_MIN_DIST    :: 1150.0 // Far enough that the player must search the arena
SPIRE_SPAWN_MAX_DIST    :: 1950.0
SPIRE_MIN_SEPARATION    :: 750.0
SPIRE_RADIUS            :: 28.0
SPIRE_INTERACT_RADIUS   :: 96.0
SPIRE_GUARDIAN_HP_MULT  :: 2.5    // Significantly tougher than standard mobs
SPIRE_GUARDIAN_DMG_MULT :: 1.25

// Spatial Hash Grid Configuration
// Using a power-of-two bucket count allows fast bitwise modulo (& (GRID_BUCKETS - 1))
GRID_CELL_SIZE :: 64.0
GRID_BUCKETS   :: 4096

// -----------------------------------------------------------------------------
// State Machine Types
// -----------------------------------------------------------------------------

State_Kind :: enum u8 {
	Menu,
	Runs,
	Settings,
	Loadout_Select,
	Playing,
	Paused,
	Upgrade_Select,
	Spire_Select,
}

Run_Record :: struct {
	wave:            int,
	wave_completion: f32, // 0.0..100.0 percentage of the wave completed before death
}

// -----------------------------------------------------------------------------
// Data-Driven Combat & Specialization Types
// -----------------------------------------------------------------------------

Ability_Category :: enum u8 {
	None,
	Physical,
	Magical,
	Utility,
}

Upgrade_Focus :: enum u8 {
	Damage,
	Range,
	Duration,
	Projectiles,
}

Upgrade_Focus_Set :: distinct bit_set[Upgrade_Focus; u8]

Ability_Id :: enum u8 {
	None,
	Sweep,
	Stab,
	Reflect,
	Knife_Throw,
	Lunge,
	Mana_Bolt,
	Mana_Shield,
	Mana_Nova,
	Mana_Orb,
	Dash,
	Haste,
	Mend,
}

Ability_Def :: struct {
	id:                     Ability_Id,
	name:                   cstring,
	short_desc:             cstring,
	category:               Ability_Category,
	cooldown_time:          f32,
	mana_cost:              f32,
	default_focus:          Upgrade_Focus,
	allowed_focuses:        Upgrade_Focus_Set,
	accepts_basic_elements: bool,
}

Spec_Type :: enum u8 {
	None,
	// Layer 1 Basic Elements (exclusively present on Layer 1 spires)
	Fire,  // Burn DoT & fire trails
	Water, // Soaking slow, splash & tidal wakes
	Earth, // Crushing knockback, stagger & seismic slams
	Wind,  // Gale pushback, shearing gusts & swiftness
	// Layer 2+ Specializations (not present on Layer 1)
	Blood, // Lifesteal / bleed
	Ice,   // Frost slow
	Storm, // Chain lightning / shock
}

LAYER_1_ELEMENTS := [4]Spec_Type {
	.Fire,
	.Water,
	.Earth,
	.Wind,
}

is_basic_element :: #force_inline proc(spec: Spec_Type) -> bool {
	return spec == .Fire || spec == .Water || spec == .Earth || spec == .Wind
}

Status_Effect :: enum u8 {
	Burn,
	Slow,
	Crush,
	Bleed,
	Shock,
}

Status_Flags :: distinct bit_set[Status_Effect; u8]

Ability :: struct {
	id:                   Ability_Id,
	level:                int,
	xp:                   f32,
	spec_type:            Spec_Type,
	spec_tier:            int,
	cooldown:             f32,
	cooldown_time:        f32,
	upgrade_focus:        Upgrade_Focus,
	focus_ranks:          [Upgrade_Focus]int,
	pending_focus_choice: bool,
}
