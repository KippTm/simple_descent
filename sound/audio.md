# Audio Direction & Sound Pipeline

## 1. Audio Direction: "Sparse Bleak Ambience + Punchy Chromatic SFX"

Like the visual pipeline, the audio design relies on contrast so dense horde combat stays clear and progression feels tangible.

### Core Rules
* **Restrained Layer Ambience:** Background music stays minimal—slow dark drones, low strings/pads, or sparse dungeon synth—so it establishes dread without competing with rapid combat SFX.
* **Layer Progression via Track Shifts:** Swap or crossfade ambient loops per layer (desolate wind/drones on upper layers, heavier sub-bass and unsettling textures deeper down or during boss waves).
* **Dry Base Combat + Layered Specializations:** Standard melee swings and basic enemy hits use dry, percussive retro SFX. When a weapon specialization or upgraded magic ability triggers, layer a distinct tonal/elemental accent (chime, crackle, sub-thump) over the base hit.
* **Horde Readability:** Limit simultaneous identical SFX via pooling and subtle pitch variation so 40+ enemies taking damage never clips into white noise.

---

## 2. Asset & Format Strategy

* **Background Music (`.ogg`):** Use seamless loops streamed from disk (`rl.Music`). `.ogg` keeps build sizes small while preserving clean loop points.
* **Sound Effects (`.wav`):** Use uncompressed 16-bit mono `.wav` files at 44.1 kHz for zero-latency combat hits, slashes, casts, and UI cues.
* **Recommended Sources:**
	* *Music:* itch.io dark ambient / dungeon synth packs, Dark Fantasy Studio, StockTune.
	* *Combat SFX:* Helton Yan's *FREE Pixel Combat SFX* (itch.io), Leohpaz's *Minifantasy Dungeon Audio*, or synthesized retro cues via `jsfxr` / `ChipTone`.

---

## 3. Audio Pipeline (Odin + raylib)

1. **Device Init:** Call `rl.InitAudioDevice()` once at startup and `rl.CloseAudioDevice()` on shutdown.
2. **Music Streaming:** Load one active `rl.Music` stream per layer (`rl.LoadMusicStream`), enable `music.looping = true`, and call `rl.UpdateMusicStream` every frame.
3. **Sound Alias Pooling:** In raylib, a single `rl.Sound` cannot overlap with itself cleanly. Load each base `.wav` once, then create 4–6 aliases (`rl.LoadSoundAlias`) in a round-robin ring buffer for rapid multi-hit attacks.
4. **Micro Pitch Randomization:** Shift pitch slightly (`0.90`–`1.10`) on every playback (`rl.SetSoundPitch`) to prevent ear fatigue during sustained swarms.

---

## 4. Odin + raylib Audio Skeleton

```odin
package audio

import "core:math/rand"
import rl "vendor:raylib"

POOL_SIZE :: 6

Sound_Pool :: struct {
	base: rl.Sound,
	aliases: [POOL_SIZE]rl.Sound,
	next_idx: int,
}

Audio_Manager :: struct {
	bgm: rl.Music,
	has_bgm: bool,
	sfx_slash: Sound_Pool,
	sfx_hit: Sound_Pool,
	sfx_spec_trigger: Sound_Pool,
}

init_audio :: proc() -> Audio_Manager {
	rl.InitAudioDevice()

	am: Audio_Manager
	am.sfx_slash = load_sound_pool("assets/audio/sfx/slash.wav")
	am.sfx_hit = load_sound_pool("assets/audio/sfx/hit.wav")
	am.sfx_spec_trigger = load_sound_pool("assets/audio/sfx/spec_trigger.wav")
	return am
}

load_sound_pool :: proc(path: cstring) -> Sound_Pool {
	pool: Sound_Pool
	pool.base = rl.LoadSound(path)
	for i in 0..<POOL_SIZE {
		pool.aliases[i] = rl.LoadSoundAlias(pool.base)
	}
	return pool
}

unload_sound_pool :: proc(pool: ^Sound_Pool) {
	for i in 0..<POOL_SIZE {
		rl.UnloadSoundAlias(pool.aliases[i])
	}
	rl.UnloadSound(pool.base)
}

set_layer_music :: proc(am: ^Audio_Manager, path: cstring, volume: f32 = 0.45) {
	if am.has_bgm {
		rl.StopMusicStream(am.bgm)
		rl.UnloadMusicStream(am.bgm)
	}
	am.bgm = rl.LoadMusicStream(path)
	am.bgm.looping = true
	rl.SetMusicVolume(am.bgm, volume)
	rl.PlayMusicStream(am.bgm)
	am.has_bgm = true
}

update_audio :: proc(am: ^Audio_Manager) {
	if am.has_bgm {
		rl.UpdateMusicStream(am.bgm)
	}
}

play_pooled :: proc(pool: ^Sound_Pool, volume: f32 = 1.0, pitch_jitter: f32 = 0.05) {
	snd := pool.aliases[pool.next_idx]
	pool.next_idx = (pool.next_idx + 1) % POOL_SIZE
	pitch := 1.0 + rand.float32_range(-pitch_jitter, pitch_jitter)
	rl.SetSoundPitch(snd, pitch)
	rl.SetSoundVolume(snd, volume)
	rl.PlaySound(snd)
}

// Example: layer a specialization accent over the base dry hit
play_attack_impact :: proc(am: ^Audio_Manager, is_specialized: bool) {
	play_pooled(&am.sfx_hit, volume = 0.95, pitch_jitter = 0.05)
	if is_specialized {
		play_pooled(&am.sfx_spec_trigger, volume = 0.95, pitch_jitter = 0.05)
	}
}

destroy_audio :: proc(am: ^Audio_Manager) {
	if am.has_bgm {
		rl.StopMusicStream(am.bgm)
		rl.UnloadMusicStream(am.bgm)
	}
	unload_sound_pool(&am.sfx_slash)
	unload_sound_pool(&am.sfx_hit)
	unload_sound_pool(&am.sfx_spec_trigger)
	rl.CloseAudioDevice()
}
```

---

## 5. Next Implementation Milestones

1. **Core SFX Set:** Drop 4–5 `.wav` cues (`slash`, `hit`, `cast`, `spec_trigger`, `player_hurt`) into `assets/audio/sfx/` and wire them to combat events (see [sfx_spec.md](sfx_spec.md) for the complete sound list and synth specs).
2. **Hit Cooldown Gate:** Add a tiny per-sound minimum retrigger timer (`~35–50 ms`) so wide AoE cleaves hitting 15 enemies on the exact same frame trigger `hit` once rather than stacking 15 times.
3. **Per-Layer Ambient Loops:** Assign one `.ogg` drone/ambient loop per layer and trigger `set_layer_music` on layer transitions.

