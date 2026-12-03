#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;     // world_rt (4-color base world + ground cast shadows)
uniform sampler2D u_vfx_tex;    // vfx_rt (lantern light, spell light pools, specializations & elite auras)
uniform float u_bleed_strength; // e.g., 0.78

out vec4 finalColor;

void main() {
	vec4 world = texture(texture0, fragTexCoord);
	vec4 vfx = texture(u_vfx_tex, fragTexCoord);

	// Atmospheric dim gloom + subtle edge vignette so dynamic lights dramatically illuminate the ruins
	vec2 centered = fragTexCoord * 2.0 - 1.0;
	float vig = clamp(1.0 - dot(centered, centered) * 0.22, 0.68, 1.0);
	float ambient = 0.46 * vig;

	float vfx_intensity = max(vfx.r, max(vfx.g, vfx.b));
	if (vfx_intensity < 0.002) {
		finalColor = vec4(world.rgb * ambient, 1.0);
		return;
	}

	// Recover light hue and saturation (0 = warm/silver lantern light, 1 = vivid elemental magic)
	vec3 vfx_hue = vfx.rgb / vfx_intensity;
	float vfx_min = min(vfx.r, min(vfx.g, vfx.b));
	float vfx_sat = (vfx_intensity - vfx_min) / max(vfx_intensity, 0.001);

	// 1. Dynamic lighting: dark ambient stone and mobs brighten vividly under nearby light pools,
	//    while cast ground shadows stay dark because light scales with underlying world reflectance.
	float light = clamp(vfx_intensity, 0.0, 1.6);
	vec3 light_tint = mix(vec3(1.0), vfx_hue, 0.58 * vfx_sat);
	float world_luma = dot(world.rgb, vec3(0.299, 0.587, 0.114));
	vec3 lit_world = world.rgb * (ambient + light * 1.45 * light_tint)
	               + vfx.rgb * (0.04 + world_luma * 0.34);

	// 2. Chromatic hue-bleed: saturated specializations & elites vividly stain illuminated terrain,
	//    while desaturated lantern/silver glows act as clean torchlight brightening the 4-color world.
	float lit_luma = dot(lit_world, vec3(0.299, 0.587, 0.114));
	float stain = clamp(vfx_intensity * u_bleed_strength * vfx_sat, 0.0, 0.82);
	vec3 stained = mix(lit_world, vfx_hue * (0.18 + lit_luma * 1.25), stain);

	// 3. Emissive core lift so spell centers, fireballs, sparks, and elite hearts glow crisply
	float core_boost = smoothstep(0.32, 1.0, vfx_intensity) * 0.72;
	vec3 combined = stained + (vfx.rgb * core_boost);

	finalColor = vec4(clamp(combined, 0.0, 1.0), 1.0);
}
