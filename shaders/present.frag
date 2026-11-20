#version 450

// The last step of the frame. The scene was drawn into an sRGB texture, so a
// sample here is linear light: the hardware decoded it on read. The swapchain
// has no sRGB format SDL_GPU can request, so its bytes are read by the display
// as sRGB and this pass has to do the encoding itself.
//
// Sampling and encoding the same curve is not a no-op: blending happened in
// linear light inside the scene pass, which is the whole point of the detour,
// and this is where that linear result rejoins the display's encoding.

// SDL_GPU binds by fixed descriptor set: fragment samplers are set 2.
layout(set = 2, binding = 0) uniform sampler2D scene;

layout(location = 0) in vec2 in_uv;
layout(location = 0) out vec4 out_color;

// The IEC 61966-2-1 encoding, the inverse of the decode in
// sati/renderer_image.odin. The two pieces meet at 0.0031308 linear. The linear
// segment is expressed as a multiplication rather than the division the
// decoder uses, because this is the encode direction.
vec3 linear_to_srgb(vec3 linear) {
    vec3 low = linear * 12.92;
    vec3 high = 1.055 * pow(max(linear, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055;
    return mix(low, high, step(vec3(0.0031308), linear));
}

void main() {
    vec3 linear = texture(scene, in_uv).rgb;
    // Alpha is not carried to the swapchain: every layer was composited over
    // an opaque clear, so the stored value is the display value.
    out_color = vec4(linear_to_srgb(linear), 1.0);
}
