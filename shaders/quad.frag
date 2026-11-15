#version 450

// Three kinds share one pipeline, one vertex buffer and ordered draw batches. A
// rectangle gets its coverage from a signed distance field; a glyph gets it
// from the alpha of a coverage atlas; a photograph gets it from its own
// texture, masked by the same field. All of them write premultiplied colour, so
// the blend state is the same and the draw order in the buffer is the only
// thing that decides what covers what.

// SDL_GPU does not bind by name or reflection: it requires fixed descriptor
// sets, documented on SDL_CreateGPUShader. Fragment samplers live in set 2 and
// fragment uniform buffers in set 3; set 0 and set 1 are the vertex shader's.
// Declaring this in set 0 compiles, links and validates, but SDL then writes
// the sampler into a slot this shader never reads, so every sample returns
// zero coverage and glyphs silently vanish.
const uint SAMPLER_SLOT_CAPACITY = 16u;

// One descriptor array instead of one pipeline per texture. The instance
// carries the index, so photographs, glyphs and shapes still share one draw.
// This size must match SAMPLER_SLOT_CAPACITY in src/renderer_gpu.odin, which
// creates the shader with exactly that many samplers.
layout(set = 2, binding = 0) uniform sampler2D textures[SAMPLER_SLOT_CAPACITY];

layout(location = 0) in vec2 in_position;  // pixels, local to the rectangle
layout(location = 1) in vec4 in_radii;
layout(location = 2) in vec4 in_fill;
layout(location = 3) in vec4 in_border_color;
layout(location = 4) in vec4 in_border_width;
layout(location = 5) in vec2 in_size;
layout(location = 6) in vec2 in_uv;
layout(location = 7) flat in uint in_kind;
layout(location = 8) flat in uint in_texture_slot;
layout(location = 9) flat in vec4 in_clip;  // left, top, right, bottom, local pixels
layout(location = 10) flat in vec4 in_overlay;  // tint: add.rgb, scale

layout(location = 0) out vec4 out_color;

const uint KIND_RECT = 0u;
const uint KIND_GLYPH = 1u;
const uint KIND_IMAGE = 2u;

// The point is mirrored into one quadrant before this is called, so a single
// lookup selects between four independent radii. This is the thing the
// SDL_Renderer path cannot do: it threads one radius through the whole shape.
float pick_radius(vec2 centre_to_point, vec4 radii) {
    if (centre_to_point.x < 0.0) {
        if (centre_to_point.y < 0.0) {
            return radii.x;  // top-left
        }
        return radii.w;      // bottom-left
    }
    if (centre_to_point.y < 0.0) {
        return radii.y;      // top-right
    }
    return radii.z;          // bottom-right
}

// Picks the border width of the side this point is nearest. Distance to an edge
// is half the size minus the distance from the centre, so a wide box picks top
// or bottom almost everywhere. Comparing centre-relative magnitudes instead
// would pick "left" across the whole left half and paint the interior.
// Exact along a straight edge, approximate where two unequal widths meet at a
// corner; GPUI documents the same approximation for its inner edge.
float pick_border_width(vec2 centre_to_point, vec2 half_size, vec4 widths) {
    vec2 to_edge = half_size - abs(centre_to_point);
    if (to_edge.x <= to_edge.y) {
        if (centre_to_point.x < 0.0) {
            return widths.x;  // left
        }
        return widths.z;      // right
    }
    if (centre_to_point.y < 0.0) {
        return widths.y;      // top
    }
    return widths.w;          // bottom
}

// GLSL only allows a sampler array to be indexed by an expression that is
// dynamically uniform across the whole draw, and a flat varying differs per
// instance. Sampling with constant indexes and selecting between the results
// stays inside that rule without asking for the descriptor-indexing feature.
vec4 sample_image(uint slot, vec2 uv) {
    if (slot == 0u)  return texture(textures[0],  uv);
    if (slot == 1u)  return texture(textures[1],  uv);
    if (slot == 2u)  return texture(textures[2],  uv);
    if (slot == 3u)  return texture(textures[3],  uv);
    if (slot == 4u)  return texture(textures[4],  uv);
    if (slot == 5u)  return texture(textures[5],  uv);
    if (slot == 6u)  return texture(textures[6],  uv);
    if (slot == 7u)  return texture(textures[7],  uv);
    if (slot == 8u)  return texture(textures[8],  uv);
    if (slot == 9u)  return texture(textures[9],  uv);
    if (slot == 10u) return texture(textures[10], uv);
    if (slot == 11u) return texture(textures[11], uv);
    if (slot == 12u) return texture(textures[12], uv);
    if (slot == 13u) return texture(textures[13], uv);
    if (slot == 14u) return texture(textures[14], uv);
    if (slot == 15u) return texture(textures[15], uv);
    return vec4(0.0);
}

// Signed distance to a rounded box: negative inside, zero on the edge,
// positive outside. An axis-aligned rectangle inset by `radius` and then
// dilated by `radius` is the same shape, and `min(max(...), 0.0)` is what
// keeps the straight parts straight.
float rounded_box_distance(vec2 centre_to_point, float radius, vec2 half_size) {
    vec2 corner_to_point = abs(centre_to_point) - half_size + radius;
    return length(max(corner_to_point, vec2(0.0)))
         + min(max(corner_to_point.x, corner_to_point.y), 0.0)
         - radius;
}

void main() {
    // Clay's scissor is a half-open pixel rectangle, so a fragment sitting on
    // the right or bottom edge is already outside it. Discarding here is what
    // avoids splitting batches for clips: the alternative is a new draw per clip
    // region, because a draw has one scissor and cannot change it part way.
    // There is no depth buffer, so losing early-Z to the discard costs nothing.
    if (in_position.x < in_clip.x || in_position.y < in_clip.y ||
        in_position.x >= in_clip.z || in_position.y >= in_clip.w) {
        discard;
    }

    // Premultiplied colour of the element and its total coverage. The three
    // kinds differ only in those two values; the overlay below is shared, so a
    // new kind adds a branch, not a second output path.
    vec3 premultiplied;
    float alpha;

    if (in_kind == KIND_GLYPH) {
        // The atlas stores coverage only, so colour is free: one glyph serves
        // every foreground colour, and no re-rasterisation is needed when it
        // changes. The page is whichever slot this instance names.
        float coverage = sample_image(in_texture_slot, in_uv).r;
        alpha = in_fill.a * coverage;
        premultiplied = in_fill.rgb * alpha;
    } else {
        vec2 half_size = in_size * 0.5;
        vec2 centre_to_point = in_position - half_size;

        // Clay clamps radii to half the short side; clamping here as well keeps
        // the shader correct for any radius it is handed.
        float radius = min(
            pick_radius(centre_to_point, in_radii),
            min(half_size.x, half_size.y)
        );
        float signed_distance = rounded_box_distance(centre_to_point, radius, half_size);

        // A pixel centre within half a pixel of the edge is partially covered.
        // One pixel is one unit of the distance field, so the ramp is a constant
        // and no derivatives are needed.
        float outer_coverage = clamp(0.5 - signed_distance, 0.0, 1.0);

        if (in_kind == KIND_IMAGE) {
            // A photo is stored in an sRGB texture, so the sample is already
            // linear light. The same distance field that rounds a rectangle
            // rounds the image, which is what keeps a rounded picture from
            // showing square corners. Clay's per-image background colour is not
            // painted; the SDL_Renderer path ignores it as well.
            vec4 texel = sample_image(in_texture_slot, in_uv);
            alpha = texel.a * outer_coverage;
            premultiplied = texel.rgb * alpha;
        } else {
            float border_width = pick_border_width(
                centre_to_point, half_size, in_border_width
            );
            float inner_coverage = clamp(0.5 - (signed_distance + border_width), 0.0, 1.0);

            float fill_alpha = in_fill.a * inner_coverage;
            float border_alpha = in_border_color.a * (outer_coverage - inner_coverage);

            // Both contributions are already weighted by their own coverage, so
            // the sum is the premultiplied colour and the sum of the weights is
            // the alpha. No division by the total is needed.
            alpha = fill_alpha + border_alpha;
            premultiplied = in_fill.rgb * fill_alpha + in_border_color.rgb * border_alpha;
        }
    }

    // Colour overlay: Clay asks for mix(rgb, tint.rgb, tint.a) over an element
    // and all its children, with alpha unchanged. The renderer collapses any
    // nesting into rgb * scale + add, so in premultiplied terms it is
    // (rgb * scale + add) * alpha, one multiply-add and no division.
    premultiplied = premultiplied * in_overlay.a + in_overlay.rgb * alpha;

    // Premultiplied output, blended with (ONE, ONE_MINUS_SRC_ALPHA). That pair
    // is what makes the coverage ramp exact: interpolating a premultiplied
    // colour is the same as compositing it with partial coverage.
    out_color = vec4(premultiplied, alpha);
}
