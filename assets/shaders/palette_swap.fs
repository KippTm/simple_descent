#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;
uniform vec4 u_palette[4]; // 0 = darkest, 3 = lightest
uniform float u_hit_flash; // 0.0 = normal, 1.0 = solid bone flash

out vec4 finalColor;

void main() {
	vec4 texel = texture(texture0, fragTexCoord);
	// Hard cutout on texture alpha keeps mipmapped/trilinear sprite silhouettes razor-sharp
	// while untextured procedural shapes (1x1 opaque white texture) keep full fragColor.a control.
	if (texel.a < 0.45) {
		discard;
	}

	float alpha = fragColor.a;
	if (alpha < 0.01) {
		discard;
	}

	if (u_hit_flash > 0.5) {
		finalColor = vec4(u_palette[3].rgb, alpha);
		return;
	}

	// Recover un-darkened foreground luminance on mipmapped borders (transparent pixels are 0,0,0,0)
	// and quantize strictly into the 4 exact layer palette bands.
	float src_r = clamp(texel.r / max(texel.a, 0.001), 0.0, 1.0);
	float tone = src_r * fragColor.r;
	int idx = clamp(int(floor(tone * 3.999)), 0, 3);
	finalColor = vec4(u_palette[idx].rgb, alpha);
}
