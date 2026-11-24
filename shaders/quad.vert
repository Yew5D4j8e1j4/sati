#version 450

// One instance is one quad: a rounded rectangle, a glyph, a photograph, a
// shadow or a gradient. All four vertices of an instance carry the same instance
// data; only the corner each vertex represents differs, and that is derived from
// gl_VertexIndex. There
// is no per-vertex buffer: each ordered batch draws four vertices per instance
// from its own range of the shared instance buffer.
//
// The attribute locations and types must match Quad_Instance in
// sati/renderer_quad.odin, which asserts the byte layout.

layout(location = 0) in vec4 in_bounds;        // x, y, width, height in pixels
layout(location = 1) in vec4 in_radii;         // top-left, top-right, bottom-right, bottom-left
layout(location = 2) in vec4 in_color0;        // fill, glyph colour, shadow, or gradient stop 0
layout(location = 3) in vec4 in_color1;        // border colour or gradient stop 1
layout(location = 4) in vec4 in_border_width;  // left, top, right, bottom in pixels
layout(location = 5) in vec4 in_uv_rect;       // atlas cell, image rect, gradient or hole
layout(location = 6) in vec4 in_clip;          // left, top, right, bottom in pixels
layout(location = 7) in uint in_kind;          // KIND_RECT, KIND_GLYPH, KIND_IMAGE, ...
layout(location = 8) in uint in_texture_slot;  // index into the sampler array
layout(location = 9) in vec4 in_overlay;       // tint: add.rgb, scale
layout(location = 10) in vec4 in_effect;       // shadow parameters or gradient stop offsets
layout(location = 11) in uint in_rounded_clip;
layout(location = 12) in vec4 in_color2;       // gradient stop 2
layout(location = 13) in vec4 in_color3;       // gradient stop 3

layout(set = 1, binding = 0) uniform Viewport {
    vec2 size;  // in pixels, +y down
} viewport;

layout(location = 0) out vec2 out_position;  // pixels, local to the rectangle
layout(location = 1) out vec4 out_radii;
layout(location = 2) out vec4 out_color0;
layout(location = 3) out vec4 out_color1;
layout(location = 4) out vec4 out_border_width;
layout(location = 5) out vec2 out_size;
layout(location = 5, component = 2) out vec2 out_uv;
layout(location = 7) flat out uint out_kind;
layout(location = 8) flat out uint out_texture_slot;
layout(location = 9) flat out vec4 out_clip;
layout(location = 10) flat out vec4 out_overlay;
layout(location = 11) flat out vec4 out_effect;
layout(location = 12) flat out vec4 out_raw_uv;
layout(location = 13) flat out uint out_rounded_clip;
layout(location = 14) out vec2 out_screen_position;
layout(location = 15) flat out vec4 out_color2;
layout(location = 6) flat out vec4 out_color3;

void main() {
    // A triangle strip visits the corners of the unit quad in this order:
    //
    //   0 --- 1
    //   |   /
    //   2 --- 3
    vec2 corner = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
    vec2 position = in_bounds.xy + corner * in_bounds.zw;

    // Viewport coordinates run from the top-left with +y down. NDC runs from
    // (-1, -1) at the lower-left to (1, 1) at the upper-right, so y is the
    // only component that flips. SDL converts the flip for Vulkan itself.
    vec2 normalized = position / viewport.size;
    gl_Position = vec4(normalized.x * 2.0 - 1.0, 1.0 - normalized.y * 2.0, 0.0, 1.0);

    out_position = corner * in_bounds.zw;
    out_radii = in_radii;
    out_color0 = in_color0;
    out_color1 = in_color1;
    out_color2 = in_color2;
    out_color3 = in_color3;
    out_border_width = in_border_width;
    out_size = in_bounds.zw;

    // Interpolating the atlas rectangle is exact for an axis-aligned quad, and
    // cheaper than deriving it per pixel from the local position.
    out_uv = mix(in_uv_rect.xy, in_uv_rect.zw, corner);
    out_kind = in_kind;
    out_texture_slot = in_texture_slot;

    // Kinds that do not sample a texture read the same four floats as plain
    // numbers: a gradient direction, or the hole an inset shadow blurs. Numbers
    // cannot be interpolated, so this copy stays flat while out_uv ramps.
    out_raw_uv = in_uv_rect;

    // The renderer supplies the clip in absolute pixels; the fragment tests use pixels
    // local to this rectangle. Rebasing here costs one subtract per instance
    // instead of one per pixel. Flat, since all four corners share it.
    out_clip = vec4(in_clip.xy - in_bounds.xy, in_clip.zw - in_bounds.xy);

    // The overlay is already an affine transform, so it interpolates as one
    // constant and stays flat.
    out_overlay = in_overlay;
    out_effect = in_effect;
    out_rounded_clip = in_rounded_clip;
    out_screen_position = position;
}
