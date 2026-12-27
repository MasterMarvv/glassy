// Glassy wallpaper renderer - a small path tracer for fanned glass panes in front of a low sun.
// Build:  gcc -O3 -march=native -pthread render.c -o render -lm
//         (no -ffast-math: it breaks the refraction)
// Usage:  ./render dark|light WIDTH HEIGHT SAMPLES out.ppm      (SAMPLES is per axis, e.g. 3 = 3x3)
// License: MIT
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float x, y, z; } v3;
static inline v3 V(float x, float y, float z) { return (v3){x, y, z}; }
static inline v3 add(v3 a, v3 b) { return V(a.x + b.x, a.y + b.y, a.z + b.z); }
static inline v3 sub(v3 a, v3 b) { return V(a.x - b.x, a.y - b.y, a.z - b.z); }
static inline v3 mul(v3 a, float s) { return V(a.x * s, a.y * s, a.z * s); }
static inline float dot(v3 a, v3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline v3 norm(v3 a) { return mul(a, 1.f / sqrtf(dot(a, a))); }
static inline float clampf(float x, float a, float b) { return x < a ? a : x > b ? b : x; }
static inline float mixf(float a, float b, float t) { return a + (b - a) * t; }
static inline float smooth(float a, float b, float x) { float t = clampf((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
static inline float gauss(float d, float s) { return expf(-(d * d) / (2 * s * s)); }

#define PANES 7
typedef struct { float m[9]; v3 c; } pane;   // rows = local axes
static pane P[PANES];
static int LIGHT = 0;
static const float HW = 0.74f, HH = 1.66f, HT = 0.052f, CORNER = 0.26f, EDGE = 0.046f;
static const float PIVOT_X = 1.10f, PIVOT_Y = -1.78f;

static void setup(void) {
    for (int i = 0; i < PANES; i++) {
        float t = (float)i / (PANES - 1);                    // 0 = back, 1 = front
        float rz = mixf(0.80f, -0.98f, t);                   // fan angle
        float ry = -0.16f, rx = -0.10f;                      // same tilt for all, so panes never cut each other
        float cz = cosf(rz), sz = sinf(rz), cy = cosf(ry), sy = sinf(ry), cx = cosf(rx), sx = sinf(rx);
        // R = Rx * Ry * Rz, stored transposed (world -> local)
        float R[9] = {cy * cz, -cy * sz, sy,                  // tilt * fan
                      cx * sz + sx * sy * cz, cx * cz - sx * sy * sz, -sx * cy,
                      sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy};
        for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++) P[i].m[r * 3 + c] = R[c * 3 + r];
        float len = HH * 1.02f;                              // pane centre, measured from the pivot
        float gap = mixf(-0.80f, 0.70f, t);                  // stacked along the shared pane normal
        P[i].c = V(PIVOT_X + R[1] * len + R[2] * gap, PIVOT_Y + R[4] * len + R[5] * gap, R[7] * len + R[8] * gap);
    }
}

static inline float pane_sdf(const pane *p, v3 q) {
    v3 d = sub(q, p->c);
    float x = fabsf(p->m[0] * d.x + p->m[1] * d.y + p->m[2] * d.z);
    float y = fabsf(p->m[3] * d.x + p->m[4] * d.y + p->m[5] * d.z);
    float z = fabsf(p->m[6] * d.x + p->m[7] * d.y + p->m[8] * d.z);
    float ax = x - HW + CORNER, ay = y - HH + CORNER;        // rounded rectangle outline ...
    float mx = ax > 0 ? ax : 0, my = ay > 0 ? ay : 0;
    float o = sqrtf(mx * mx + my * my) + fminf(fmaxf(ax, ay), 0) - CORNER + EDGE;
    float h = z - HT + EDGE;                                 // ... extruded with a soft bevel
    float ox = o > 0 ? o : 0, hx = h > 0 ? h : 0;
    return sqrtf(ox * ox + hx * hx) + fminf(fmaxf(o, h), 0) - EDGE;
}

static inline float scene(v3 q, int *id) {
    float best = 1e9f;
    for (int i = 0; i < PANES; i++) { float d = pane_sdf(&P[i], q); if (d < best) { best = d; *id = i; } }
    return best;
}

static v3 normal(int id, v3 q) {
    const float e = 0.0012f;
    const pane *p = &P[id];
    float a = pane_sdf(p, V(q.x + e, q.y - e, q.z - e)), b = pane_sdf(p, V(q.x - e, q.y - e, q.z + e));
    float c = pane_sdf(p, V(q.x - e, q.y + e, q.z - e)), d = pane_sdf(p, V(q.x + e, q.y + e, q.z + e));
    return norm(V(a - b - c + d, -a - b + c + d, -a + b - c + d));
}

// ---- light behind and in front of the glass -------------------------------------------------
// "frost" grows with every pane the light has passed: the sun is crisp in the open and milky behind glass.
static float backdrop(float x, float y, float frost, int ch) {
    static const float D_TOP[3] = {.006f, .014f, .030f}, D_MID[3] = {.007f, .036f, .056f}, D_LOW[3] = {.004f, .012f, .024f};
    static const float L_TOP[3] = {.58f, .71f, .79f},    L_MID[3] = {.79f, .87f, .90f},    L_LOW[3] = {.66f, .77f, .83f};
    static const float SUN_A[3] = {1.90f, .74f, .26f},   SUN_B[3] = {1.55f, .17f, .16f};
    static const float LS_A[3] = {1.12f, .74f, .46f},    LS_B[3] = {1.02f, .46f, .40f};
    float v = clampf((y + 2.8f) / 5.6f, 0, 1);
    const float *lo = LIGHT ? L_LOW : D_LOW, *mi = LIGHT ? L_MID : D_MID, *hi = LIGHT ? L_TOP : D_TOP;
    float c = v < .5f ? mixf(lo[ch], mi[ch], smooth(0, .5f, v)) : mixf(mi[ch], hi[ch], smooth(.5f, 1, v));

    static const float SEA[3] = {.012f, .34f, .43f};         // cool light, low on the right
    float ix = x - 3.7f, iy = y + 1.3f;
    float sea = gauss(sqrtf(ix * ix * .42f + iy * iy), 1.35f);
    if (LIGHT) c = mixf(c, c * (.55f + SEA[ch] * 1.02f), sea * .75f); else c += SEA[ch] * sea * 1.05f;

    float dx = x - .62f, dy = y - 1.02f, r = sqrtf(dx * dx + dy * dy);
    float soft = .022f + .30f * frost;
    float disc = 1 - smooth(1.12f - soft, 1.12f + soft * 1.25f, r);
    float g = clampf((dy + 1.15f) / 2.2f, 0, 1);
    const float *sa = LIGHT ? LS_A : SUN_A, *sb = LIGHT ? LS_B : SUN_B;
    float sun = mixf(sb[ch], sa[ch], g * g * (3 - 2 * g));
    float halo = gauss(r, 1.30f);
    if (LIGHT) c = mixf(c, sun, halo * .20f); else c += halo * sb[ch] * .10f;
    return mixf(c, sun, disc * (LIGHT ? .94f : .97f));
}

static float studio(v3 d, int ch) {                          // softboxes that only show up in reflections
    static const float COOL[3] = {.78f, .95f, 1.0f}, WARM[3] = {1.0f, .70f, .52f};
    float key = smooth(.30f, .75f, d.y) * smooth(-.9f, -.1f, -d.x) * smooth(-.35f, .25f, d.z);
    float strip = gauss(d.x - .72f, .10f) * smooth(-.8f, .1f, d.y);
    float fill = .10f + .16f * (d.y * .5f + .5f);
    float k = LIGHT ? 1.5f : 1.9f;
    return k * (key * COOL[ch] * 1.25f + strip * WARM[ch] * 1.6f) + fill * COOL[ch] * (LIGHT ? 2.6f : .55f);
}

static float environment(v3 o, v3 d, float frost, int ch) {
    if (d.z < -.02f) {
        float t = (-3.2f - o.z) / d.z;
        return backdrop(clampf(o.x + d.x * t, -9, 9), clampf(o.y + d.y * t, -6, 6), frost, ch);
    }
    return studio(d, ch);
}

static float fresnel(float c, float n) {
    float r0 = (1 - n) / (1 + n); r0 *= r0;
    float k = 1 - c;
    return r0 + (1 - r0) * k * k * k * k * k;
}

static float trace(v3 o, v3 d, int ch) {
    static const float IOR[3] = {1.445f, 1.470f, 1.500f};    // dispersion
    static const float ABS_D[3] = {1.05f, .30f, .22f}, ABS_L[3] = {.62f, .20f, .14f};
    const float n = IOR[ch], absorb = (LIGHT ? ABS_L : ABS_D)[ch];
    static const float HAZE_D[3] = {.10f, .30f, .37f}, HAZE_L[3] = {.95f, 1.02f, 1.04f};
    float T = 1, col = 0, frost = 0;
    int cur = -1;                                            // pane we are inside of, -1 = air
    for (int b = 0; b < 40 && T > .004f; b++) {
        float t = 0; int id = 0, hit = 0;
        for (int s = 0; s < 220; s++) {
            v3 q = add(o, mul(d, t));
            float h = cur < 0 ? scene(q, &id) : -pane_sdf(&P[cur], q);
            if (h < .00035f && s > 0) { hit = 1; break; }
            t += fmaxf(h * .96f, .00045f);
            if (cur < 0 && (q.z < -2.6f || q.z > 7 || t > 16)) break;
            if (cur >= 0 && t > 6) break;
        }
        if (!hit) break;
        v3 q = add(o, mul(d, t));
        if (cur < 0) {
            v3 N = normal(id, q);
            float c = clampf(-dot(d, N), 0, 1), F = fresnel(c, n);
            v3 r = sub(d, mul(N, 2 * dot(d, N)));
            col += T * F * environment(q, r, frost + .5f, ch);
            T *= 1 - F;
            const pane *p = &P[id];                          // light scattered by the frosted face, brighter towards the tip
            v3 l = sub(q, p->c);
            float up = clampf((p->m[3] * l.x + p->m[4] * l.y + p->m[5] * l.z) / HH * .5f + .5f, 0, 1);
            float haze = (LIGHT ? .16f : .13f) * up * up;
            col += T * haze * (LIGHT ? HAZE_L : HAZE_D)[ch];
            T *= 1 - haze;
            frost += 1;
            float eta = 1 / n, k = 1 - eta * eta * (1 - c * c);
            d = norm(add(mul(d, eta), mul(N, eta * c - sqrtf(k))));
            o = sub(q, mul(N, .0016f));
            cur = id;
        } else {
            T *= expf(-absorb * t);
            v3 N = mul(normal(cur, q), -1);
            float c = clampf(-dot(d, N), 0, 1), k = 1 - n * n * (1 - c * c);
            if (k <= 0) {                                    // total internal reflection
                d = norm(sub(d, mul(N, 2 * dot(d, N))));
                o = add(q, mul(N, .0016f));
            } else {
                d = norm(add(mul(d, n), mul(N, n * c - sqrtf(k))));
                o = sub(q, mul(N, .0016f));
                cur = -1;
            }
        }
    }
    return col + T * environment(o, d, frost < 2.6f ? frost : 2.6f, ch);
}

static float tone(float x) {                                 // filmic shoulder, then sRGB
    if (LIGHT) x = x < .8f ? x : .8f + .2f * (1 - expf(-(x - .8f) / .2f));
    else x = 1 - expf(-x * 1.25f);
    x = clampf(x, 0, 1);
    return x <= .0031308f ? 12.92f * x : 1.055f * powf(x, 1 / 2.4f) - .055f;
}

static int W, H, S;
static unsigned char *img;
static atomic_int next_row;
static unsigned hash(unsigned x) { x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; return x ^ (x >> 16); }

static void *worker(void *arg) {
    (void)arg;
    for (int y; (y = atomic_fetch_add(&next_row, 1)) < H;) {
        for (int x = 0; x < W; x++) {
            float c[3] = {0, 0, 0};
            for (int k = 0; k < S * S; k++) {
                float px = (x + (k % S + .5f) / S - W * .5f) / (H * .5f);
                float py = -(y + (k / S + .5f) / S - H * .5f) / (H * .5f);
                v3 ro = V(px * .30f, py * .30f, 6.5f), rd = norm(V(px * .272f, py * .272f, -1));
                for (int ch = 0; ch < 3; ch++) c[ch] += trace(ro, rd, ch);
            }
            for (int ch = 0; ch < 3; ch++) {                 // triangular dither against banding
                unsigned h = hash((unsigned)(y * W + x) * 3u + ch);
                float n = ((h & 0xffff) + (h >> 16)) / 65535.f - 1;
                img[(y * W + x) * 3 + ch] = (unsigned char)clampf(tone(c[ch] / (S * S)) * 255 + n * 1.1f + .5f, 0, 255);
            }
        }
    }
    return NULL;
}

int main(int argc, char **argv) {
    if (argc != 6 || (W = atoi(argv[2])) < 16 || (H = atoi(argv[3])) < 16 || (S = atoi(argv[4])) < 1) {
        fprintf(stderr, "usage: render dark|light WIDTH HEIGHT SAMPLES out.ppm\n");
        return 1;
    }
    LIGHT = !strcmp(argv[1], "light");
    if (!(img = malloc((size_t)W * H * 3))) return 1;
    setup();
    pthread_t th[64];
    int n = 4;
    const char *e = getenv("THREADS");
    if (e && atoi(e) > 0 && atoi(e) <= 64) n = atoi(e);
    for (int i = 0; i < n; i++) pthread_create(&th[i], NULL, worker, NULL);
    for (int i = 0; i < n; i++) pthread_join(th[i], NULL);
    FILE *f = fopen(argv[5], "wb");
    if (!f) { perror(argv[5]); return 1; }
    fprintf(f, "P6\n%d %d\n255\n", W, H);
    fwrite(img, 3, (size_t)W * H, f);
    return fclose(f) ? 1 : 0;
}
