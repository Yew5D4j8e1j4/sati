#version 450


layout(set = 2, binding = 0) uniform sampler2D scene;

layout(location = 0) in vec2 in_uv;
layout(location = 0) out vec4 out_color;

vec3 linear_to_srgb(vec3 linear) {
    vec3 low = linear * 12.92;
    vec3 high = 1.055 * pow(max(linear, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055;
    return mix(low, high, step(vec3(0.0031308), linear));
}

void main() {
    vec4 pixel = texture(scene, in_uv);
    if (pixel.a == 0.0) {
        out_color = vec4(0.0);
    } else if (pixel.a == 1.0) {
        out_color = vec4(linear_to_srgb(pixel.rgb), 1.0);
    } else {
        vec3 straight = clamp(pixel.rgb / pixel.a, 0.0, 1.0);
        out_color = vec4(linear_to_srgb(straight) * pixel.a, pixel.a);
    }
}
