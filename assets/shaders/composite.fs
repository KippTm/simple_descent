#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;     // world_rt (4-color base world)
uniform sampler2D u_vfx_tex;    // vfx_rt (chromatic specializations, elite auras & hue-bleed)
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

	// Recover pure saturated hue from additive buffer so soft glows stain richly
	vec3 vfx_hue = vfx.rgb / vfx_intensity;

	// Preserve terrain and grunt detail by weighting the stain with underlying world luminance
	float world_luma = dot(world.rgb, vec3(0.299, 0.587, 0.114));
	float stain = clamp(vfx_intensity * u_bleed_strength, 0.0, 0.92);
	vec3 stained = mix(world.rgb, vfx_hue * (0.38 + world_luma * 1.05), stain);

	// Layer bright emissive spell and elite cores on top so intense centers pop
	float core_boost = smoothstep(0.20, 1.0, vfx_intensity) * 0.75;
	vec3 combined = stained + (vfx.rgb * core_boost);

	finalColor = vec4(clamp(combined, 0.0, 1.0), 1.0);
}
