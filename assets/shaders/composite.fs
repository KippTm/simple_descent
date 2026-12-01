#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;     // world_rt (4-color base world)
uniform sampler2D u_vfx_tex;    // vfx_rt (candlelight pools, spell glows, specializations & elite auras)
uniform float u_bleed_strength; // e.g., 0.72

out vec4 finalColor;

void main() {
	vec4 world = texture(texture0, fragTexCoord);
	vec4 vfx = texture(u_vfx_tex, fragTexCoord);

	float vfx_intensity = max(vfx.r, max(vfx.g, vfx.b));
	if (vfx_intensity < 0.002) {
		finalColor = vec4(world.rgb, 1.0);
		return;
	}

	// Recover light hue and saturation (0 = pure neutral/silver candlelight, 1 = vivid elemental magic)
	vec3 vfx_hue = vfx.rgb / vfx_intensity;
	float vfx_min = min(vfx.r, min(vfx.g, vfx.b));
	float vfx_sat = (vfx_intensity - vfx_min) / max(vfx_intensity, 0.001);

	// 1. Candlelight illumination: brightens nearby stone and silhouettes proportional to surface
	//    reflectance plus a soft ambient bounce so even dark ruins catch warm/silver light.
	float light = clamp(vfx_intensity, 0.0, 1.35);
	vec3 light_tint = mix(vec3(1.0), vfx_hue, 0.45 * vfx_sat);
	vec3 lit_world = world.rgb * (1.0 + light * 0.95 * light_tint) + (vfx.rgb * 0.18);

	// 2. Chromatic hue-bleed: saturated specializations & elites stain illuminated terrain richly,
	//    while desaturated neutral/silver glows behave like clean candlelight brightening the 4-color world.
	float world_luma = dot(lit_world, vec3(0.299, 0.587, 0.114));
	float stain = clamp(vfx_intensity * u_bleed_strength * vfx_sat, 0.0, 0.85);
	vec3 stained = mix(lit_world, vfx_hue * (0.34 + world_luma * 1.05), stain);

	// 3. Emissive core lift so spell centers, sparks, and elite hearts stay crisp
	float core_boost = smoothstep(0.28, 1.0, vfx_intensity) * 0.68;
	vec3 combined = stained + (vfx.rgb * core_boost);

	finalColor = vec4(clamp(combined, 0.0, 1.0), 1.0);
}
