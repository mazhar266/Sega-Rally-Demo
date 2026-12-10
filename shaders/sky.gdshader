shader_type sky;

#include "res://shaders/sky_model.gdshaderinc"

void sky() {
	vec3 dir = normalize(EYEDIR);
	// clouds hide most of the sun disc
	COLOR = skyDome(dir, u_time) + skySunDisc(dir) * (1.0 - cloudCover(dir, u_time) * 0.96);
}
