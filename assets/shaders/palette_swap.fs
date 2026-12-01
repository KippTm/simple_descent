#version 330

in vec2 fragTexCoord;
in vec4 fragColor;

uniform sampler2D texture0;
uniform vec4 u_palette[4]; // 0 = darkest, 3 = lightest
uniform float u_hit_flash; // 0.0 = normal, 1.0 = solid bone flash

out vec4 finalColor;

void main() {
	vec4 texel = texture(texture0, fragTexCoord);
	float alpha = texel.a * fragColor.a;
	if (alpha < 0.01) {
		discard;
	}

	if (u_hit_flash > 0.5) {
		finalColor = vec4(u_palette[3].rgb, alpha);
		return;
	}

	// Quantize grayscale tone into palette index 0..3.
	// Multiplying texel.r * fragColor.r supports both 4-tone grayscale sprites (tinted WHITE)
	// and untextured procedural shapes (which bind raylib's 1x1 white default texture).
	float tone = texel.r * fragColor.r;
	int idx = clamp(int(floor(tone * 3.999)), 0, 3);
	finalColor = vec4(u_palette[idx].rgb, alpha);
}
