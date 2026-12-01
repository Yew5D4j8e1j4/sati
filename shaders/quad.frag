#version 450

// Five kinds share one pipeline, one vertex buffer and ordered draw batches. A
// rectangle gets its coverage from a signed distance field; a glyph gets it
// from the alpha of a coverage atlas; a photograph gets it from its own
// texture, masked by the same field; a shadow gets it from a blurred distance
// field; a ring subtracts the inner field from the outer one. Colour is separate:
// coverage uses a shared solid or gradient paint, or an image's own texels.
// All write premultiplied colour with the same blend state, so draw order in
// the buffer is what decides what covers what.

// SDL_GPU does not bind by name or reflection: it requires fixed descriptor
// sets, documented on SDL_CreateGPUShader. Fragment samplers live in set 2 and
// fragment uniform buffers in set 3; set 0 and set 1 are the vertex shader's.
// Declaring this in set 0 compiles, links and validates, but SDL then writes
// the sampler into a slot this shader never reads, so every sample returns
// zero coverage and glyphs silently vanish.

layout(set = 2, binding = 0) uniform sampler2D texture_0;
layout(set = 2, binding = 1) uniform sampler2D texture_1;
layout(set = 2, binding = 2) uniform sampler2D texture_2;
layout(set = 2, binding = 3) uniform sampler2D texture_3;
layout(set = 2, binding = 4) uniform sampler2D texture_4;
layout(set = 2, binding = 5) uniform sampler2D texture_5;
layout(set = 2, binding = 6) uniform sampler2D texture_6;
layout(set = 2, binding = 7) uniform sampler2D texture_7;
layout(set = 2, binding = 8) uniform sampler2D texture_8;
layout(set = 2, binding = 9) uniform sampler2D texture_9;
layout(set = 2, binding = 10) uniform sampler2D texture_10;
layout(set = 2, binding = 11) uniform sampler2D texture_11;
layout(set = 2, binding = 12) uniform sampler2D texture_12;
layout(set = 2, binding = 13) uniform sampler2D texture_13;
layout(set = 2, binding = 14) uniform sampler2D texture_14;
layout(set = 2, binding = 15) uniform sampler2D texture_15;

layout(location = 0) in vec2 in_position;  // pixels, local to the rectangle
layout(location = 1) in vec4 in_radii;
layout(location = 2) in vec4 in_color0;
layout(location = 3) flat in uint in_gradient;
layout(location = 4) in vec4 in_border_width;
layout(location = 5) in vec2 in_size;
layout(location = 5, component = 2) in vec2 in_uv;
layout(location = 7) flat in uint in_kind;
layout(location = 8) flat in uint in_texture_slot;
layout(location = 9) flat in vec4 in_clip;  // left, top, right, bottom, local pixels
layout(location = 10) flat in vec4 in_overlay;  // tint: add.rgb, scale
layout(location = 11) flat in vec4 in_effect;   // shadow: sigma, shape width, shape height, inset
layout(location = 12) flat in vec4 in_raw_uv;   // inset shadow hole
layout(location = 13) flat in uint in_rounded_clip;
layout(location = 14) in vec2 in_screen_position;
layout(location = 15) flat in uint in_overlay_index;

struct ClipNode {
    vec4 bounds;
    vec4 radii;
    uvec4 link;
};
layout(std430, set = 2, binding = 18) readonly buffer ClipTable {
    ClipNode nodes[];
} clips;

layout(location = 0) out vec4 out_color;

const uint KIND_RECT = 0u;
const uint KIND_GLYPH = 1u;
const uint KIND_IMAGE = 2u;
const uint KIND_SHADOW = 3u;
const uint KIND_RING = 4u;
const uint KIND_COLOR_GLYPH = 5u;
const uint KIND_LINE = 6u;
const uint KIND_TRIANGLE = 7u;

// Must match GRADIENT_STOP_MAX in sati/ui.odin.
const int GRADIENT_STOP_MAX = 4;

// SDL places fragment storage buffers after the sampler bindings, in set 2.
struct GradientPaint {
    vec4 colors[4]; // premultiplied linear light
    vec4 offsets;
    vec4 axis;
};
layout(std430, set = 2, binding = 16) readonly buffer GradientTable {
    GradientPaint paints[];
} gradients;

// Overlay tints use the same storage-buffer set. A node names its parent, so a
// command only stores the innermost index and nesting costs one node per layer.
struct OverlayLayer {
    uvec4 meta; // parent, gradient index, unused, unused
    vec4 tint;  // premultiplied linear light for solid tints
};
layout(std430, set = 2, binding = 17) readonly buffer OverlayTable {
    OverlayLayer nodes[];
} overlays;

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

vec4 sample_image() {
    vec2 uv_per_pixel = (in_raw_uv.zw - in_raw_uv.xy) / in_size;
    vec2 dx = vec2(uv_per_pixel.x, 0.0);
    vec2 dy = vec2(0.0, uv_per_pixel.y);
    switch (in_texture_slot) {
        case 0u:  return textureGrad(texture_0,  in_uv, dx, dy);
        case 1u:  return textureGrad(texture_1,  in_uv, dx, dy);
        case 2u:  return textureGrad(texture_2,  in_uv, dx, dy);
        case 3u:  return textureGrad(texture_3,  in_uv, dx, dy);
        case 4u:  return textureGrad(texture_4,  in_uv, dx, dy);
        case 5u:  return textureGrad(texture_5,  in_uv, dx, dy);
        case 6u:  return textureGrad(texture_6,  in_uv, dx, dy);
        case 7u:  return textureGrad(texture_7,  in_uv, dx, dy);
        case 8u:  return textureGrad(texture_8,  in_uv, dx, dy);
        case 9u:  return textureGrad(texture_9,  in_uv, dx, dy);
        case 10u: return textureGrad(texture_10, in_uv, dx, dy);
        case 11u: return textureGrad(texture_11, in_uv, dx, dy);
        case 12u: return textureGrad(texture_12, in_uv, dx, dy);
        case 13u: return textureGrad(texture_13, in_uv, dx, dy);
        case 14u: return textureGrad(texture_14, in_uv, dx, dy);
        case 15u: return textureGrad(texture_15, in_uv, dx, dy);
        default:  return vec4(0.0);
    }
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

// Coverage of the element's own rounded shape: the distance field, ramped over
// one pixel. A pixel centre within half a pixel of the edge is partially
// covered, and one pixel is one unit of the field, so the ramp is a constant and
// no derivatives are needed.
float element_coverage(vec2 centre_to_point, vec2 half_size, vec4 radii) {
    float radius = min(pick_radius(centre_to_point, radii), min(half_size.x, half_size.y));
    return clamp(0.5 - rounded_box_distance(centre_to_point, radius, half_size), 0.0, 1.0);
}

float clip_coverage() {
    uint index = in_rounded_clip;
    float coverage = 1.0;
    while (index != 0u && coverage > 0.0) {
        ClipNode node = clips.nodes[index];
        if (node.bounds.z <= 0.0 || node.bounds.w <= 0.0) return 0.0;
        vec2 half_size = node.bounds.zw * 0.5;
        vec2 point = in_screen_position - node.bounds.xy - half_size;
        // Intersection uses the minimum, not a product: coincident masks must
        // not darken an antialiased edge each time a container nests.
        coverage = min(coverage, element_coverage(point, half_size, node.radii));
        index = node.link.x;
    }
    return coverage;
}

// GLSL has no built-in pi.
const float PI = 3.14159265358979323846;

// GPUI's seven-term approximation of the error function, used by the blur
// below. Clamped because the polynomial is only accurate near the origin, and
// because anything past ten sigma has already reached its limit.
float erf7(float value) {
    float x = clamp(value, -10.0, 10.0) * (2.0 / sqrt(PI));
    float xx = x * x;
    float y = x + (0.24295 + (0.03395 + 0.0104 * xx) * xx) * (x * xx);
    return y / sqrt(1.0 + y * y);
}

struct PreparedBlurredRoundedRect {
    vec4 shape;
    vec4 r1;
    vec4 exponent;
    vec4 scale;
};

// Raph Levien's blurred rounded rectangle approximation, whose blur s is
// sigma * sqrt(2):
// https://raphlinus.github.io/graphics/2020/04/21/blurred-rounded-rects.html
PreparedBlurredRoundedRect prepare_blurred_rounded_rect(
    vec2 size, vec4 radii, float sigma
) {
    float s = max(sigma * sqrt(2.0), 1e-6);
    float s_inv = 1.0 / s;
    float min_edge = min(size.x, size.y);
    float r_max = 0.5 * min_edge;
    vec4 r0 = min(sqrt(radii * radii + 1.15 * 1.15 * s * s), vec4(r_max));
    vec4 r1 = min(sqrt(radii * radii + 4.0 * s * s), vec4(r_max));

    vec2 half_extent = 0.5 * s_inv * size;
    float delta = 1.25 * s * (exp(-half_extent.x * half_extent.x)
                             - exp(-half_extent.y * half_extent.y));
    vec2 adjusted_size = vec2(size.x + min(delta, 0.0), size.y - max(delta, 0.0));
    vec4 peak = s_inv * 0.5 * (max(adjusted_size.x, adjusted_size.y) - 0.5 * radii);

    PreparedBlurredRoundedRect prepared;
    prepared.shape = vec4(0.5 * adjusted_size, s_inv, min_edge);
    prepared.r1 = r1;
    prepared.exponent = 2.0 * r1 / r0;
    prepared.scale = 0.5 * vec4(erf7(peak.x), erf7(peak.y), erf7(peak.z), erf7(peak.w));
    return prepared;
}

// Coverage of a rounded rectangle after a Gaussian blur of the given sigma. The
// quad this is evaluated over is three sigma larger than the shape on every
// side, so the fade has somewhere to happen; the shape's centre is the quad's
// centre, which is why the local position only needs the quad size.
float blurred_rounded_rect(
    vec2 centre_to_point, vec2 size, vec4 radii, float sigma
) {
    PreparedBlurredRoundedRect prepared =
        prepare_blurred_rounded_rect(size, radii, sigma);

    float r1 = pick_radius(centre_to_point, prepared.r1);
    float exponent = pick_radius(centre_to_point, prepared.exponent);
    float scale = pick_radius(centre_to_point, prepared.scale);
    float s_inv = prepared.shape.z;
    float min_edge = prepared.shape.w;

    vec2 p0 = abs(centre_to_point) - (prepared.shape.xy - r1);
    vec2 p1 = max(p0, vec2(0.0));
    float d_pos;
    if (p1.x > 0.0 && p1.y > 0.0) {
        d_pos = pow(pow(p1.x, exponent) + pow(p1.y, exponent), 1.0 / exponent);
    } else {
        d_pos = p1.x + p1.y;
    }

    float d_neg = min(max(p0.x, p0.y), 0.0);
    float d = d_pos + d_neg - r1;

    // The approximation can overshoot by a fraction of a percent, and coverage
    // outside 0..1 would break premultiplied blending.
    return clamp(scale * (erf7(s_inv * (min_edge + d)) - erf7(s_inv * d)), 0.0, 1.0);
}

// Coverage of a rounded rectangle after a Gaussian blur, or the sharp distance
// field when there is no blur at all. `centre_to_point` is relative to the
// shape's own centre, which for an outset shadow is the quad's centre and for an
// inset shadow is the hole's.
float shadow_coverage(vec2 centre_to_point, vec2 shape_size, vec4 radii, float sigma) {
    if (sigma > 0.0) {
        return blurred_rounded_rect(centre_to_point, shape_size, radii, sigma);
    }
    vec2 half_size = shape_size * 0.5;
    float radius = min(pick_radius(centre_to_point, radii), min(half_size.x, half_size.y));
    return clamp(0.5 - rounded_box_distance(centre_to_point, radius, half_size), 0.0, 1.0);
}

// Coverage of a shadow. An outset shadow is a blurred
// rounded rectangle drawn on a quad that was dilated to give the blur room, so
// its shape is centred on the quad. An inset shadow is the same shape used as a
// hole: the element is shadowed wherever the hole is not, and only inside its
// own rounded edge, or the shadow would spill past the corners.
float shadow_mask() {
    float sigma = in_effect.x;
    vec2 shape_size = in_effect.yz;
    float alpha;
    if (in_effect.w > 0.5) {
        vec2 hole_centre = in_raw_uv.xy + shape_size * 0.5;
        float hole = shadow_coverage(
            in_position - hole_centre, shape_size, in_border_width, sigma
        );
        vec2 half_size = in_size * 0.5;
        float inside = element_coverage(in_position - half_size, half_size, in_radii);
        alpha = (1.0 - hole) * inside;
    } else {
        float coverage = shadow_coverage(
            in_position - in_size * 0.5, shape_size, in_radii, sigma
        );
        alpha = coverage;
    }
    return alpha;
}

// The scene target is R8G8B8A8_UNORM_SRGB, so the hardware encodes whatever this
// shader writes and rounds it to eight bits. A gradient changes colour so slowly
// across a box that the rounding shows as bands, and the only way to break a band
// is to move the value by a fraction of one code before it is rounded. That has
// to happen in encoded space, which is why the transfer functions are here; the
// mix itself stays in linear light like every other colour in this shader.
vec3 linear_to_encoded(vec3 linear) {
    return mix(
        linear * 12.92,
        1.055 * pow(max(linear, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
        step(vec3(0.0031308), linear)
    );
}

vec3 encoded_to_linear(vec3 encoded) {
    return mix(
        encoded / 12.92,
        pow((encoded + 0.055) / 1.055, vec3(2.4)),
        step(vec3(0.04045), encoded)
    );
}

// One 8-bit code: the smallest step the display can show.
const float DITHER_STEP = 1.0 / 255.0;

// GPUI's ordered (Bayer 4x4) dither threshold, remapped to [-1, +1]. Four levels
// per axis repeat every four pixels, which is fine enough to disappear at a
// normal viewing distance. Screen positions keep the pattern continuous
// between glyphs and other quads sharing the same gradient.
float dither_threshold(vec2 position) {
    ivec2 cell = ivec2(position) & 3;
    int z = cell.x ^ cell.y;
    int threshold = ((z & 1) << 3) | ((cell.y & 1) << 2) | (z & 2) | ((cell.y & 2) >> 1);
    return (float(threshold) + 0.5) * (1.0 / 8.0) - 1.0;
}

// An image is its own colour, masked by the element's shape. A photo is stored
// in an sRGB texture, so the sample is already linear light. The same distance
// field that rounds a rectangle rounds the image, which is what keeps a rounded
// picture from showing square corners. Clay's per-image background colour is not
// painted; the box decides whether a picture has one behind it.
vec4 image_layer(float coverage) {
    return sample_image() * coverage;
}

vec4 gradient_color(uint index) {
    GradientPaint paint = gradients.paints[index];
    float t = clamp(dot(in_screen_position, paint.axis.xy) + paint.axis.z, 0.0, 1.0);
    int count = clamp(int(paint.axis.w), 0, GRADIENT_STOP_MAX);
    if (count <= 0) return vec4(0.0);

    if (t < paint.offsets.x) return paint.colors[0];
    for (int stop = 1; stop < count; stop += 1) {
        float end = paint.offsets[stop];
        // A strict comparison skips coincident stops, so the last one wins at t.
        if (t < end) {
            float start = paint.offsets[stop - 1];
            return mix(paint.colors[stop - 1], paint.colors[stop],
                       (t - start) / (end - start));
        }
    }
    return paint.colors[count - 1];
}

// Gradients are dithered so the 8-bit target cannot draw the interpolation as
// bands. The interpolation itself happens in premultiplied linear light.
vec4 gradient_paint(uint index) {
    vec4 colour = gradient_color(index);
    if (colour.a <= 0.0) return vec4(0.0);
    vec3 encoded = linear_to_encoded(colour.rgb / colour.a)
        + dither_threshold(in_screen_position) * DITHER_STEP;
    return vec4(encoded_to_linear(clamp(encoded, 0.0, 1.0)) * colour.a, colour.a);
}

// The paint source alone, independent of coverage: either the inline solid or a
// gradient shared by every primitive that uses the same paint domain.
vec4 sample_paint() {
    if (in_gradient == 0u) return vec4(in_color0.rgb * in_color0.a, in_color0.a);
    return gradient_paint(in_gradient);
}

// Clay tints an overlay's element and everything inside it with
// mix(rgb, tint.rgb, tint.a), leaving alpha alone. A purely solid chain is
// collapsed by the CPU into one affine transform up to the first gradient.
// Walk from inner to outer: each tint's contribution is attenuated by all the
// tints inside it, so no per-fragment reversal or stack is needed.
vec4 apply_overlays(vec4 painted) {
    painted.rgb = painted.rgb * in_overlay.a + in_overlay.rgb * painted.a;
    if (in_overlay_index == 0u || painted.a <= 0.0) return painted;
    vec3 add = vec3(0.0);
    float keep = 1.0;
    uint index = in_overlay_index;
    while (index != 0u && keep > 0.0) {
        OverlayLayer node = overlays.nodes[index - 1u];
        vec4 tint = node.meta.y != 0u ? gradient_paint(node.meta.y) : node.tint;
        add += tint.rgb * keep;
        keep *= 1.0 - tint.a;
        index = node.meta.x;
    }
    painted.rgb = painted.rgb * keep + add * painted.a;
    return painted;
}

// The ring covers the band between the inner and outer edges.
float border_mask(
    vec2 half_size, vec2 centre_to_point, float signed_distance, float outer_coverage
) {
    float border_width = pick_border_width(centre_to_point, half_size, in_border_width);
    float inner_coverage = clamp(0.5 - (signed_distance + border_width), 0.0, 1.0);

    return max(outer_coverage - inner_coverage, 0.0);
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

    if (in_kind == KIND_COLOR_GLYPH) {
        vec4 glyph = sample_image() * sample_paint().a;
        out_color = apply_overlays(glyph) * clip_coverage();
        return;
    }

    float coverage;
    if (in_kind == KIND_SHADOW) {
        coverage = shadow_mask();
    } else if (in_kind == KIND_GLYPH) {
        // The atlas stores coverage only, so colour is free: one glyph serves
        // every foreground colour, and no re-rasterisation is needed when it
        // changes. The page is whichever slot this instance names.
        coverage = sample_image().r;
    } else if (in_kind == KIND_TRIANGLE) {
        coverage = 1.0;
    } else if (in_kind == KIND_LINE) {
        vec2 segment = in_effect.zw - in_effect.xy;
        vec2 offset = in_position - in_effect.xy;
        float length_squared = dot(segment, segment);
        float along = length_squared > 0.0 ? clamp(dot(offset, segment) / length_squared, 0.0, 1.0) : 0.0;
        coverage = clamp(in_radii.x + 0.5 - length(offset - along * segment), 0.0, 1.0);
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

        coverage = in_kind == KIND_RING
            ? border_mask(half_size, centre_to_point, signed_distance, outer_coverage)
            : outer_coverage;
    }

    vec4 painted = in_kind == KIND_IMAGE
        ? image_layer(coverage)
        : sample_paint() * coverage;

    // Premultiplied output, blended with (ONE, ONE_MINUS_SRC_ALPHA). That pair
    // is what makes the coverage ramp exact: interpolating a premultiplied
    // colour is the same as compositing it with partial coverage.
    out_color = apply_overlays(painted) * clip_coverage();
}
