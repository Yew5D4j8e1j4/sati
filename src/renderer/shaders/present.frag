#version 450

layout(set = 2, binding = 0) uniform sampler2D scene;

layout(std430, set = 2, binding = 1) readonly buffer TilePaintFrame {
    uint frames[];
} tile_frames;

layout(std140, set = 3, binding = 0) uniform PresentParams {
    uvec4 info; // fine_x, fine_y, frame_seq, highlight_dirty_tiles
    uvec4 extent; // active width and height, excluding texture headroom
} params;

layout(location = 0) in vec2 in_uv;
layout(location = 0) out vec4 out_color;

void main() {
    uvec2 size = params.extent.xy;
    uvec2 px = min(uvec2(in_uv * vec2(size)), size - 1u);
    vec4 pixel = texelFetch(scene, ivec2(px), 0);
    if (params.info.w != 0u) {
        uvec2 tile = px >> 4u;
        uint tile_id = tile.y * params.info.x + tile.x;
        uint last_frame = tile_frames.frames[tile_id];
        uint age = params.info.z - last_frame;
        if (last_frame != 0u && age < 24u) {
            float fade = 1.0 - float(age) / 24.0;
            bool border = (px.x & 15u) == 0u || (px.y & 15u) == 0u;
            vec3 tint = border ? vec3(0.45, 0.95, 0.45) : vec3(0.25, 0.78, 0.35);
            float tint_a = border ? (0.45 * fade + 0.08) : (0.18 * fade);
            pixel.rgb = mix(pixel.rgb, tint * max(pixel.a, tint_a), tint_a);
            pixel.a = max(pixel.a, tint_a);
        }
    }
    out_color = pixel;
}
