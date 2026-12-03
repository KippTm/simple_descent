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
	for i in 0..<POOL_SIZE ## % (`slash`, (`~35–50 **Core **Hit **Per-Layer + --- // 1) 1. 15 2. 3. 4–5 5. :="1.0" :: Add Ambient AoE Assign Cooldown Drop Example: Gate:** Implementation Loops:** Milestones Next POOL_SIZE SFX Set:** ^Audio_Manager) ^Audio_Manager, ^Sound_Pool, `.ogg` `.wav` ``` ```` `cast`, `hit`, `play_pooled` `player_hurt`) `set_layer_music` `spec_trigger`, a am.bgm="rl.LoadMusicStream(path)" am.bgm.looping="true" am.has_bgm and base bool) cleaves combat cstring, cues destroy_audio drone/ambient enemies events. exact f32="0.45)" frame hit hitting if in into is_specialized is_specialized: layer loop minimum ms`) on once one optional path: per per-sound pitch pitch) pitch_jitter="0.05)" pitch_jitter) pitch_jitter: play_attack_impact play_pooled play_pooled(&am.sfx_hit, play_pooled(&am.sfx_spec_trigger, pool.next_idx="(pool.next_idx" proc(am: proc(pool: rand.float32_range(-pitch_jitter, rather retrigger rl.CloseAudioDevice() rl.PlayMusicStream(am.bgm) rl.PlaySound(snd) rl.SetMusicVolume(am.bgm, rl.SetSoundPitch(snd, rl.SetSoundVolume(snd, rl.StopMusicStream(am.bgm) rl.UnloadMusicStream(am.bgm) rl.UnloadSound(pool.base) rl.UnloadSoundAlias(pool.aliases[i]) rl.UpdateMusicStream(am.bgm) same set_layer_music snd so specialization stacking than the them timer times. tiny transitions. trigger unload_sound_pool(&am.sfx_hit) unload_sound_pool(&am.sfx_slash) unload_sound_pool(&am.sfx_spec_trigger) update_audio volume="0.95," volume) volume: wide wire { }>
