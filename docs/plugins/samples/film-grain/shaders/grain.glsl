// Film grain for mpv (gpu-next). MIT licence, see LICENSE.
//
// Works on the brightness (LUMA) of the film, at the film's own resolution,
// before it is scaled: the grain grows with the picture, as on film.

//!HOOK LUMA
//!BIND HOOKED
//!DESC Film grain

// How strong the grain is (0.0 is none; 0.03 is subtle, 0.10 is a lot).
#define STRENGTH 0.045
// The size of a grain in the film's pixels.
#define SIZE 1.5

// A random number from 0 to 1 for a point of the grid, another one for
// every frame.
float grain_random(ivec2 p) {
    uint n = uint(p.x) * 73856093u ^ uint(p.y) * 19349663u ^ uint(frame) * 83492791u;
    n = (n ^ (n >> 15)) * 2246822519u;
    n = (n ^ (n >> 13)) * 3266489917u;
    n ^= n >> 16;
    return float(n & 0xFFFFFFu) / float(0xFFFFFF);
}

// -1 to 1, small values more often than large ones.
float grain_point(ivec2 p) {
    return grain_random(p) + grain_random(p + ivec2(4096, 8192)) - 1.0;
}

vec4 hook() {
    vec4 color = HOOKED_tex(HOOKED_pos);

    // Between four points of the grid.
    vec2 at = HOOKED_pos * HOOKED_size / SIZE;
    ivec2 cell = ivec2(floor(at));
    vec2 part = smoothstep(0.0, 1.0, fract(at));
    float top = mix(grain_point(cell), grain_point(cell + ivec2(1, 0)), part.x);
    float bottom = mix(grain_point(cell + ivec2(0, 1)), grain_point(cell + ivec2(1, 1)), part.x);
    float grain = mix(top, bottom, part.y);

    // Most of it in the mid-tones, none in black and white.
    float y = clamp(color.r, 0.0, 1.0);
    color.r += grain * STRENGTH * 4.0 * y * (1.0 - y);
    return color;
}
