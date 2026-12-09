#version 450

layout(set = 3, binding = 0, std140) uniform CardCanvas {
    vec4 view;
    ivec4 origin;
    vec4 camera;
    vec4 waves[12];
    vec4 waveScales[3];
} u;

layout(location = 0) out vec4 out_color;

const float PI = 3.14159265359;

float rounded_box(vec2 p, vec2 half_size, float radius) {
    vec2 q = abs(p) - half_size + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

float segment_distance(vec2 p, vec2 a, vec2 b, float width) {
    vec2 ab = b - a;
    float t = clamp(dot(p - a, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    return length(p - a * (1.0 - t) - b * t) - width;
}

float coverage(float distance_value) {
    return clamp(0.5 - distance_value / max(fwidth(distance_value), 1e-5), 0.0, 1.0);
}

uint hash_cell(uvec2 p) {
    uint h = p.x * 0x9e3779b9u + p.y * 0x85ebca6bu + 0xc2b2ae35u;
    h ^= h >> 16;
    h *= 0x7feb352du;
    h ^= h >> 15;
    h *= 0x846ca68bu;
    return h ^ (h >> 16);
}

float random01(uint value) {
    return float(value & 0x00ffffffu) * (1.0 / 16777216.0);
}

vec3 hsv(float h, float s, float v) {
    vec3 p = abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
    return v * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), s);
}

float step_response(float age, float frequency, float damping) {
    if (age <= 0.0) return 0.0;
    float wd = frequency * sqrt(1.0 - damping * damping);
    return 1.0 - exp(-damping * frequency * age)
        * (cos(wd * age) + damping / sqrt(1.0 - damping * damping) * sin(wd * age));
}

float spring_toggle(float time, float period, float phase) {
    float half_period = period * 0.5;
    float local_time = mod(time - phase, half_period);
    float age0 = local_time;
    float target = mod(floor((time - phase) / half_period), 2.0);
    float delta0 = target > 0.5 ? 1.0 : -1.0;
    float value = target;
    for (int k = 0; k < 3; ++k) {
        float age = age0 + float(k) * half_period;
        float delta = delta0 * ((k & 1) == 0 ? 1.0 : -1.0);
        value += delta * (step_response(age, 13.0, 0.72) - 1.0);
    }
    return clamp(value, 0.0, 1.0);
}

float spring_wave(float time, float frequency, float phase) {
    float damping = 0.82;
    float natural = 2.0 * PI * frequency * 2.3;
    float drive = 2.0 * PI * frequency;
    float stiffness = natural * natural;
    float damping_term = 2.0 * damping * natural * drive;
    float denominator = sqrt((stiffness - drive * drive) * (stiffness - drive * drive)
                           + damping_term * damping_term);
    float lag = atan(damping_term, stiffness - drive * drive);
    float gain = stiffness / max(denominator, 1e-5);
    return 0.5 + 0.31 * gain * sin(drive * time + phase - lag);
}

vec3 live_color(uint id, float time, out float hue, out float switch_t, out float slider_t) {
    float seed = random01(id);
    hue = fract(seed * 0.73 + float((id >> 8) & 255u) / 255.0 * 0.27);
    vec3 accent = hsv(hue, 0.58, 1.0);
    switch_t = spring_toggle(time, 2.1 + seed * 0.6, seed * 6.0);
    slider_t = clamp(spring_wave(time, 0.11 + seed * 0.035, seed * 19.0), 0.08, 0.92);
    return mix(vec3(0.065, 0.078, 0.095),
        accent * (0.35 + 0.35 * slider_t) + vec3(0.025), 0.36 + 0.28 * switch_t);
}

vec4 evaluate_waves(vec2 point, out float spring_response) {
    vec3 tint_sum = vec3(0.0);
    float tint_weight = 0.0;
    float weight = 0.0;
    spring_response = 0.0;
    for (int i = 0; i < 12; ++i) {
        vec4 w = u.waves[i];
        if (w.z >= 0.0 && w.z <= 12.0) {
            float speed = max(u.waveScales[i / 4][i % 4], 0.0);
            float radius = w.z * speed;
            float dist = length(point - w.xy) - radius;
            float width = max(0.07, speed * 0.055);
            float front = exp(-0.5 * (dist / width) * (dist / width));
            float wake = exp(-max(-dist, 0.0) / (width * 4.0)) * step(dist, 0.0);
            float strength = (front + 0.38 * wake) * exp(-w.z * 0.30);
            tint_sum += hsv(w.w, 0.78, 1.0) * strength;
            tint_weight += strength;
            weight = max(weight, strength);
            if (w.z <= 4.0) spring_response = max(spring_response, strength * exp(-w.z * 0.15));
        }
    }
    vec3 tint = tint_weight > 1e-5 ? tint_sum / tint_weight : vec3(0.0);
    return vec4(tint, weight);
}

float digit_mask(vec2 p, int digit, float width) {
    const vec2 a = vec2(-0.035, -0.075);
    const vec2 b = vec2( 0.035, -0.075);
    const vec2 c = vec2( 0.041,  0.000);
    const vec2 d = vec2( 0.035,  0.075);
    const vec2 e = vec2(-0.035,  0.075);
    const vec2 f = vec2(-0.041,  0.000);
    const vec2 g0 = vec2(-0.034, 0.0);
    const vec2 g1 = vec2( 0.034, 0.0);
    int bits = int[10](0x3f, 0x06, 0x5b, 0x4f, 0x66, 0x6d, 0x7d, 0x07, 0x7f, 0x6f)[digit];
    float d0 = 1e3;
    if ((bits & 1) != 0) d0 = min(d0, segment_distance(p, a, b, width));
    if ((bits & 2) != 0) d0 = min(d0, segment_distance(p, b, c, width));
    if ((bits & 4) != 0) d0 = min(d0, segment_distance(p, c, d, width));
    if ((bits & 8) != 0) d0 = min(d0, segment_distance(p, d, e, width));
    if ((bits & 16) != 0) d0 = min(d0, segment_distance(p, e, f, width));
    if ((bits & 32) != 0) d0 = min(d0, segment_distance(p, f, a, width));
    if ((bits & 64) != 0) d0 = min(d0, segment_distance(p, g0, g1, width));
    return coverage(d0);
}

void main() {
    vec2 resolution = max(u.view.xy, vec2(1.0));
    float cell_pixels = max(u.view.z, 1e-5);
    vec2 relative = (gl_FragCoord.xy - 0.5 * resolution) / cell_pixels + u.camera.xy;
    vec2 cell_delta_f = floor(relative);
    ivec2 cell_delta = ivec2(cell_delta_f);
    vec2 local = fract(relative) - 0.5;
    uint id = hash_cell(uvec2(u.origin.xy) + uvec2(cell_delta));
    float hue;
    float switch_t;
    float slider_t;
    vec3 live_mean = live_color(id, u.view.w, hue, switch_t, slider_t);
    float seed = random01(id);
    vec3 accent = hsv(hue, 0.58, 1.0);
    vec3 secondary = hsv(fract(hue + 0.11), 0.72, 1.0);
    vec3 background = vec3(0.035, 0.045, 0.061);
    vec3 color = background;

    float detail = smoothstep(4.0, 15.0, cell_pixels);
    vec3 mean_cell = mix(live_mean, vec3(0.048, 0.058, 0.074), 0.20 + 0.18 * seed);
    color = mix(mean_cell, color, detail);

    float pulse = 0.5 + 0.5 * sin(u.view.w * (1.65 + seed * 0.55) + seed * 17.0);
    int reading = int(floor(slider_t * 999.0 + 0.5));

    vec2 spring_point = (gl_FragCoord.xy - 0.5 * resolution) / cell_pixels;
    float spring_response;
    vec4 wave_field = evaluate_waves(spring_point, spring_response);
    local *= 1.0 + spring_response * 0.012;

    if (cell_pixels > 4.0) {
        float card_d = rounded_box(local, vec2(0.425), 0.095);
        float card = coverage(card_d);
        float shadow = coverage(card_d + 0.025) * 0.22;
        color = mix(color, color * (1.0 - shadow), detail);
        vec3 card_color = mix(vec3(0.091, 0.105, 0.128), vec3(0.125, 0.139, 0.163), pulse * 0.22);
        color = mix(color, card_color, card * detail);

        float edge = coverage(abs(card_d + 0.002) - 0.006);
        color = mix(color, mix(vec3(0.20, 0.22, 0.25), accent * 0.48, 0.24), edge * detail);
        float halo = exp(-max(card_d, 0.0) * 16.0) * 0.12 * detail;
        color += accent * halo;

        vec2 switch_center = vec2(0.0, -0.255);
        vec2 sp = local - switch_center;
        float track_d = rounded_box(sp, vec2(0.155, 0.071), 0.071);
        float track = coverage(track_d);
        color = mix(color, vec3(0.040, 0.049, 0.062), track * detail);
        color = mix(color, accent * 0.70, track * switch_t * detail);
        float knob_x = mix(-0.078, 0.078, switch_t);
        float knob_d = length(sp - vec2(knob_x, 0.0)) - 0.056;
        color = mix(color, vec3(0.89, 0.92, 0.94), coverage(knob_d) * detail);
        color = mix(color, vec3(1.0), coverage(knob_d + 0.021) * 0.25 * detail);

        vec2 slider_center = vec2(-0.205, 0.045);
        vec2 lp = local - slider_center;
        float rail_d = rounded_box(lp, vec2(0.027, 0.190), 0.027);
        color = mix(color, vec3(0.041, 0.050, 0.063), coverage(rail_d) * detail);
        float thumb_y = 0.19 - 0.38 * slider_t;
        float fill_extent = max((0.19 - thumb_y) * 0.5, 0.002);
        float fill_d = rounded_box(lp - vec2(0.0, (0.19 + thumb_y) * 0.5), vec2(0.020, fill_extent), 0.020);
        color = mix(color, mix(accent, secondary, 0.20 + pulse * 0.22), coverage(fill_d) * detail);
        float thumb_d = length(lp - vec2(0.0, thumb_y)) - 0.039;
        color = mix(color, vec3(0.91, 0.93, 0.95), coverage(thumb_d) * detail);
        color = mix(color, accent, coverage(thumb_d + 0.015) * 0.35 * detail);

        vec2 readout_center = vec2(0.115, 0.075);
        float panel_d = rounded_box(local - readout_center, vec2(0.207, 0.119), 0.035);
        color = mix(color, vec3(0.055, 0.065, 0.080), coverage(panel_d) * detail);
        color = mix(color, accent * 0.32, coverage(abs(panel_d + 0.003) - 0.003) * detail);
        for (int i = 0; i < 3; ++i) {
            int divisor = i == 0 ? 100 : (i == 1 ? 10 : 1);
            int digit = (reading / divisor) % 10;
            vec2 digit_p = local - (readout_center + vec2(float(i - 1) * 0.105, 0.0));
            float ink = digit_mask(digit_p, digit, 0.0055);
            color = mix(color, mix(vec3(0.80, 0.85, 0.88), accent, 0.38), ink * detail);
        }

    }

    float micro = 1.0 - detail;
    vec3 micro_mean = live_mean;
    color = mix(color, micro_mean, micro);
    if (cell_pixels < 3.5) {
        vec2 q = relative - 0.5;
        vec2 blend = fract(q);
        ivec2 base_cell = ivec2(floor(q));
        vec3 filtered = vec3(0.0);
        for (int y = 0; y < 2; ++y) {
            for (int x = 0; x < 2; ++x) {
                ivec2 offset = ivec2(x, y);
                uint neighbor_id = hash_cell(uvec2(u.origin.xy) + uvec2(base_cell + offset));
                float neighbor_hue;
                float neighbor_switch;
                float neighbor_slider;
                vec3 neighbor_mean = live_color(neighbor_id, u.view.w,
                    neighbor_hue, neighbor_switch, neighbor_slider);
                vec2 axis_weight = mix(vec2(1.0) - blend, blend, vec2(offset));
                filtered += neighbor_mean * axis_weight.x * axis_weight.y;
            }
        }
        color = mix(filtered, color, smoothstep(1.4, 3.5, cell_pixels));
    }
    color = mix(color, wave_field.rgb * (0.50 + slider_t * 0.28),
        clamp(wave_field.a * 0.72, 0.0, 0.8));
    out_color = vec4(max(color, vec3(0.0)), 1.0);
}
