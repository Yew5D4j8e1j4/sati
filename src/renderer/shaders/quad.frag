#version 450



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

layout(location = 0) in vec2 in_position;
layout(location = 1) in vec4 in_radii;
layout(location = 2) in vec4 in_color0;
layout(location = 3) flat in uint in_gradient;
layout(location = 4) in vec4 in_border_width;
layout(location = 5) in vec2 in_size;
layout(location = 5, component = 2) in vec2 in_uv;
layout(location = 7) flat in uint in_kind;
layout(location = 8) flat in uint in_texture_slot;
layout(location = 9) flat in vec4 in_clip;
layout(location = 10) flat in vec4 in_overlay;
layout(location = 11) flat in vec4 in_effect;
layout(location = 12) flat in vec4 in_raw_uv;
layout(location = 14) in vec2 in_screen_position;
layout(location = 15) flat in uint in_overlay_index;

layout(location = 0) out vec4 out_color;

const uint KIND_RECT        = 0u;
const uint KIND_GLYPH       = 1u;
const uint KIND_IMAGE       = 2u;
const uint KIND_SHADOW      = 3u;
const uint KIND_RING        = 4u;
const uint KIND_COLOR_GLYPH = 5u;
const uint KIND_LINE        = 6u;
const uint KIND_POLYLINE    = 7u;
const uint KIND_TRIANGLE    = 8u;
const uint KIND_ARC         = 9u;

const int GRADIENT_STOP_MAX = 4;

struct GradientPaint {
    vec4 colors[4];
    vec4 offsets;
    vec4 axis;
};
layout(std430, set = 2, binding = 16) readonly buffer GradientTable {
    GradientPaint paints[];
} gradients;

struct OverlayLayer {
    uvec4 meta;
    vec4 tint;
};
layout(std430, set = 2, binding = 17) readonly buffer OverlayTable {
    OverlayLayer nodes[];
} overlays;

layout(std430, set = 2, binding = 18) readonly buffer PolylineTable {
    vec2 points[];
} polylines;

float pick_radius(vec2 centre_to_point, vec4 radii) {
    if (centre_to_point.x < 0.0) {
        if (centre_to_point.y < 0.0) {
            return radii.x;
        }
        return radii.w;
    }
    if (centre_to_point.y < 0.0) {
        return radii.y;
    }
    return radii.z;
}

float pick_border_width(vec2 centre_to_point, vec2 half_size, vec4 widths) {
    vec2 to_edge = half_size - abs(centre_to_point);
    if (to_edge.x <= to_edge.y) {
        if (centre_to_point.x < 0.0) {
            return widths.x;
        }
        return widths.z;
    }
    if (centre_to_point.y < 0.0) {
        return widths.y;
    }
    return widths.w;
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

float rounded_box_distance(vec2 centre_to_point, float radius, vec2 half_size) {
    vec2 corner_to_point = abs(centre_to_point) - half_size + radius;
    return length(max(corner_to_point, vec2(0.0)))
         + min(max(corner_to_point.x, corner_to_point.y), 0.0)
         - radius;
}

float element_coverage(vec2 centre_to_point, vec2 half_size, vec4 radii) {
    float radius = min(pick_radius(centre_to_point, radii), min(half_size.x, half_size.y));
    return clamp(0.5 - rounded_box_distance(centre_to_point, radius, half_size), 0.0, 1.0);
}

const float PI = 3.14159265358979323846;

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

PreparedBlurredRoundedRect prepare_blurred_rounded_rect(
    vec2 size, vec4 radii, float sigma
) {
    float s = max(sigma * sqrt(2.0), 1e-6);
    float s_inv = 1.0 / s;
    float min_edge = min(size.x, size.y);
    float r_max = 0.5 * min_edge;
    vec4 r = clamp(radii, vec4(0.0), vec4(r_max));
    vec4 r0 = min(sqrt(r * r + 1.15 * 1.15 * s * s), vec4(r_max));
    vec4 r1 = min(sqrt(r * r + 4.0 * s * s), vec4(r_max));

    vec2 half_extent = 0.5 * s_inv * size;
    float delta = 1.25 * s * (exp(-half_extent.x * half_extent.x)
                             - exp(-half_extent.y * half_extent.y));
    vec2 adjusted_size = vec2(size.x + min(delta, 0.0), size.y - max(delta, 0.0));
    vec4 peak = s_inv * 0.5 * (max(adjusted_size.x, adjusted_size.y) - 0.5 * r);

    PreparedBlurredRoundedRect prepared;
    prepared.shape = vec4(0.5 * adjusted_size, s_inv, min_edge);
    prepared.r1 = r1;
    prepared.exponent = 2.0 * r1 / max(r0, vec4(1e-6));
    prepared.scale = 0.5 * vec4(erf7(peak.x), erf7(peak.y), erf7(peak.z), erf7(peak.w));
    return prepared;
}

float blurred_rounded_rect(
    vec2 centre_to_point, vec2 size, vec4 radii, float sigma
) {
    if (min(size.x, size.y) <= 0.0) return 0.0;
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

    return clamp(scale * (erf7(s_inv * (min_edge + d)) - erf7(s_inv * d)), 0.0, 1.0);
}

float shadow_coverage(vec2 centre_to_point, vec2 shape_size, vec4 radii, float sigma) {
    if (sigma > 0.0) {
        return blurred_rounded_rect(centre_to_point, shape_size, radii, sigma);
    }
    vec2 half_size = shape_size * 0.5;
    float radius = min(pick_radius(centre_to_point, radii), min(half_size.x, half_size.y));
    return clamp(0.5 - rounded_box_distance(centre_to_point, radius, half_size), 0.0, 1.0);
}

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

const float DITHER_STEP = 1.0 / 255.0;

float dither_threshold(vec2 position) {
    ivec2 cell = ivec2(position) & 3;
    int z = cell.x ^ cell.y;
    int threshold = ((z & 1) << 3) | ((cell.y & 1) << 2) | (z & 2) | ((cell.y & 2) >> 1);
    return (float(threshold) + 0.5) * (1.0 / 16.0) - 0.5;
}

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
        if (t < end) {
            float start = paint.offsets[stop - 1];
            return mix(paint.colors[stop - 1], paint.colors[stop],
                       (t - start) / (end - start));
        }
    }
    return paint.colors[count - 1];
}

vec4 gradient_paint(uint index) {
    vec4 colour = gradient_color(index);
    if (colour.a <= 0.0) return vec4(0.0);
    vec3 encoded = linear_to_encoded(colour.rgb / colour.a)
        + dither_threshold(in_screen_position) * DITHER_STEP;
    return vec4(encoded_to_linear(clamp(encoded, 0.0, 1.0)) * colour.a, colour.a);
}

vec4 sample_paint() {
    if (in_gradient == 0u) return vec4(in_color0.rgb * in_color0.a, in_color0.a);
    return gradient_paint(in_gradient);
}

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

float sdf_coverage(float signed_distance, bool curved, vec3 linear_rgb) {
    if (!curved) {
        return clamp(0.5 - signed_distance, 0.0, 1.0);
    }
    float c = smoothstep(0.70, -0.70, signed_distance);
    if (c > 0.0 && c < 1.0) {
        float lum = dot(linear_rgb, vec3(0.2126, 0.7152, 0.0722));
        if (lum > 0.25) {
            float p = 1.0 + 0.85 * min((lum - 0.25) / 0.75, 1.0);
            c = pow(c, p);
        } else if (lum < 0.08) {
            float p = 1.0 + 0.65 * ((0.08 - lum) / 0.08);
            c = 1.0 - pow(1.0 - c, p);
        }
    }
    return c;
}

float border_mask(
    vec2 half_size, vec2 centre_to_point, float signed_distance, float outer_coverage, bool curved, vec3 linear_rgb
) {
    float border_width = pick_border_width(centre_to_point, half_size, in_border_width);
    float inner_coverage = sdf_coverage(signed_distance + border_width, curved, linear_rgb);

    return max(outer_coverage - inner_coverage, 0.0);
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float denom = dot(ba, ba);
    float h = denom > 1e-8 ? clamp(dot(pa, ba) / denom, 0.0, 1.0) : 0.0;
    return length(pa - ba * h);
}

float sd_oriented_box(vec2 p, vec2 a, vec2 b, float thickness) {
    float l = length(b - a);
    if (l <= 1e-6) {
        return length(p - a) - thickness * 0.5;
    }
    vec2 d = (b - a) / l;
    vec2 q = p - (a + b) * 0.5;
    vec2 r = vec2(dot(q, d), dot(q, vec2(-d.y, d.x)));
    r = abs(r) - vec2(l * 0.5, thickness * 0.5);
    return length(max(r, 0.0)) + min(max(r.x, r.y), 0.0);
}

float sd_triangle(vec2 p, vec2 p0, vec2 p1, vec2 p2) {
    vec2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
    vec2 v0 = p  - p0, v1 = p  - p1, v2 = p  - p2;
    vec2 pq0 = v0 - e0 * clamp(dot(v0, e0) / max(dot(e0, e0), 1e-8), 0.0, 1.0);
    vec2 pq1 = v1 - e1 * clamp(dot(v1, e1) / max(dot(e1, e1), 1e-8), 0.0, 1.0);
    vec2 pq2 = v2 - e2 * clamp(dot(v2, e2) / max(dot(e2, e2), 1e-8), 0.0, 1.0);
    float area2 = e0.x * e2.y - e0.y * e2.x;
    float d2 = min(dot(pq0, pq0), min(dot(pq1, pq1), dot(pq2, pq2)));
    if (abs(area2) <= 1e-8) {
        return sqrt(d2);
    }
    float s = sign(area2);
    float side = min(
        min(s * (v0.x * e0.y - v0.y * e0.x),
            s * (v1.x * e1.y - v1.y * e1.x)),
        s * (v2.x * e2.y - v2.y * e2.x)
    );
    return -sqrt(d2) * sign(side);
}

float sd_arc(vec2 p, vec2 sc, float ra, float rb) {
    p.x = abs(p.x);
    return ((sc.y * p.x > sc.x * p.y) ? length(p - sc * ra) : abs(length(p) - ra)) - rb;
}

void main() {
    if (in_position.x < in_clip.x || in_position.y < in_clip.y ||
        in_position.x >= in_clip.z || in_position.y >= in_clip.w) {
        discard;
    }

    if (in_kind == KIND_COLOR_GLYPH) {
        vec4 glyph = sample_image() * sample_paint().a;
        out_color = apply_overlays(glyph);
        return;
    }

    vec4 paint = (in_kind == KIND_IMAGE || in_kind == KIND_COLOR_GLYPH)
        ? vec4(0.0)
        : sample_paint();
    vec3 paint_rgb = paint.a > 1e-5 ? paint.rgb / paint.a : vec3(0.0);

    float coverage;
    if (in_kind == KIND_SHADOW) {
        coverage = shadow_mask();
    } else if (in_kind == KIND_GLYPH) {
        coverage = sample_image().r;
    } else if (in_kind == KIND_LINE) {
        float half_t = in_effect.x;
        float d = in_effect.y > 0.5
            ? sd_oriented_box(in_position, in_radii.xy, in_radii.zw, half_t * 2.0)
            : sd_segment(in_position, in_radii.xy, in_radii.zw) - half_t;
        bool diag = abs(in_radii.x - in_radii.z) > 0.01 && abs(in_radii.y - in_radii.w) > 0.01;
        coverage = sdf_coverage(d, diag, paint_rgb);
    } else if (in_kind == KIND_POLYLINE) {
        uint start = uint(in_effect.x + 0.5);
        uint count = uint(in_effect.y + 0.5);
        float d = 1e30;
        for (uint i = 0u; i + 1u < count; i += 1u) {
            d = min(d, sd_segment(in_screen_position, polylines.points[start + i], polylines.points[start + i + 1u]));
        }
        d -= in_border_width.z;
        coverage = sdf_coverage(d, true, paint_rgb);
    } else if (in_kind == KIND_TRIANGLE) {
        float d = sd_triangle(in_position, in_radii.xy, in_radii.zw, in_border_width.xy) - in_border_width.w;
        if (in_border_width.z > 0.0) {
            d = abs(d) - in_border_width.z * 0.5;
        }
        coverage = sdf_coverage(d, true, paint_rgb);
    } else if (in_kind == KIND_ARC) {
        vec2 p = in_position - in_radii.zw;
        float d;
        if (in_effect.x > 0.5) {
            d = abs(length(p) - in_border_width.z) - in_border_width.w;
        } else {
            vec2 u = in_radii.xy;
            vec2 v = vec2(-u.y, u.x);
            vec2 q = vec2(dot(p, v), dot(p, u));
            d = sd_arc(q, in_border_width.xy, in_border_width.z, in_border_width.w);
        }
        coverage = sdf_coverage(d, true, paint_rgb);
    } else {
        vec2 half_size = in_size * 0.5;
        vec2 centre_to_point = in_position - half_size;

        float radius = min(
            pick_radius(centre_to_point, in_radii),
            min(half_size.x, half_size.y)
        );
        float signed_distance = rounded_box_distance(centre_to_point, radius, half_size);
        vec2 corner_to_point = abs(centre_to_point) - half_size + radius;
        bool curved = radius > 0.5 && corner_to_point.x > 0.0 && corner_to_point.y > 0.0;

        float outer_coverage = sdf_coverage(signed_distance, curved, paint_rgb);

        coverage = in_kind == KIND_RING
            ? border_mask(half_size, centre_to_point, signed_distance, outer_coverage, curved, paint_rgb)
            : outer_coverage;
    }

    vec4 painted = in_kind == KIND_IMAGE
        ? image_layer(coverage)
        : paint * coverage;

    out_color = apply_overlays(painted);
}
