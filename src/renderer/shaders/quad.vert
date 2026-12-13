#version 450


layout(location = 0) in vec4 in_bounds;
layout(location = 1) in vec4 in_radii;
layout(location = 2) in vec4 in_color0;
layout(location = 3) in vec4 in_border_width;
layout(location = 4) in vec4 in_uv_rect;
layout(location = 5) in vec4 in_clip;
layout(location = 6) in uint in_kind;
layout(location = 7) in uint in_texture_slot;
layout(location = 8) in vec4 in_overlay;
layout(location = 9) in vec4 in_effect;
layout(location = 10) in uint in_gradient;
layout(location = 11) in uint in_overlay_index;

layout(set = 1, binding = 0) uniform Viewport {
    vec2 size;
} viewport;

layout(location = 0) out vec2 out_position;
layout(location = 1) out vec4 out_radii;
layout(location = 2) out vec4 out_color0;
layout(location = 3) flat out uint out_gradient;
layout(location = 4) out vec4 out_border_width;
layout(location = 5) out vec2 out_size;
layout(location = 5, component = 2) out vec2 out_uv;
layout(location = 7) flat out uint out_kind;
layout(location = 8) flat out uint out_texture_slot;
layout(location = 9) flat out vec4 out_clip;
layout(location = 10) flat out vec4 out_overlay;
layout(location = 11) flat out vec4 out_effect;
layout(location = 12) flat out vec4 out_raw_uv;
layout(location = 14) out vec2 out_screen_position;
layout(location = 15) flat out uint out_overlay_index;

void main() {
    vec2 corner = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
    vec2 position = in_bounds.xy + corner * in_bounds.zw;

    vec2 normalized = position / viewport.size;
    gl_Position = vec4(normalized.x * 2.0 - 1.0, 1.0 - normalized.y * 2.0, 0.0, 1.0);

    out_position = corner * in_bounds.zw;
    out_size = in_bounds.zw;
    out_clip = vec4(in_clip.xy - in_bounds.xy, in_clip.zw - in_bounds.xy);
    if (in_kind == 0u || in_kind == 4u) {
        float pad = in_effect.x;
        vec2 shape_origin = in_bounds.xy + vec2(pad);
        out_position = position - shape_origin;
        out_size = max(in_bounds.zw - vec2(2.0 * pad), vec2(0.0));
        out_clip = vec4(in_clip.xy - shape_origin, in_clip.zw - shape_origin);
    }
    out_radii = in_radii;
    out_color0 = in_color0;
    out_gradient = in_gradient;
    out_border_width = in_border_width;

    out_uv = mix(in_uv_rect.xy, in_uv_rect.zw, corner);
    out_kind = in_kind;
    out_texture_slot = in_texture_slot;

    out_raw_uv = in_uv_rect;

    out_overlay = in_overlay;
    out_effect = in_effect;
    out_overlay_index = in_overlay_index;
    out_screen_position = position;
}
