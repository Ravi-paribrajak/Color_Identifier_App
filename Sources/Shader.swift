/// The whole picture except the text: the lamp, the light flashes, and the liquid.
/// Compiled at launch, so building needs only the Command Line Tools.
/// Coordinates: x is centred on the notch, y runs 0 (top) to 1 (bottom), both in screen heights.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct U {
    float4 view;    // width, height in pixels, time, headroom
    float4 notch;   // half width, height, object presence 0-1, hold progress 0-1
    float4 lamp;    // rgb drive, sweep 0-1
    float4 lampOld; // rgb drive before the sweep, 1 when measuring
    float4 bg;      // colour underneath, 1 when there is one
    float4 ink;     // colour being poured, seconds since the pour began (-1 none)
    float4 other;   // colour to compare with, split 0-1
    float4 misc;    // seed, dim 0-1, glow 0-1, aspect
};
struct V { float4 pos [[position]]; };
vertex V vmain(uint i [[vertex_id]]) {
    float2 p = float2((i << 1) & 2, i & 2);
    V o; o.pos = float4(p * 2 - 1, 0, 1); return o;
}

static float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
static float h2(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
static float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(h2(i), h2(i + float2(1, 0)), f.x), mix(h2(i + float2(0, 1)), h2(i + 1), f.x), f.y);
}
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float notchDist(float2 p, constant U& u) {
    float2 d = abs(p - float2(0, 0)) - float2(u.notch.x, u.notch.y);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- liquid ----------------------------------------------------------------

constant int DRIPS = 13;
static float lead(float t) { float s = saturate(t / 1.65); return 0.035 + 1.80 * s * s * (0.35 + 0.65 * s); }

/// Signed distance to the edge of the liquid. Negative inside.
static float body(float2 p, float t, float seed, float asp) {
    float open = smoothstep(0.0, 1.15, t);
    float k = mix(7.0, 0.0, pow(open, 0.6));
    float Y = lead(t) * (1.0 + 0.09 * sin(p.x * 3.3 + seed) + 0.06 * sin(p.x * 7.9 + seed * 2.3 + t * 1.7)) - k * p.x * p.x;
    float d = (p.y - Y) / sqrt(1.0 + pow(2.0 * k * p.x, 2.0));
    for (int i = 0; i < DRIPS; i++) {
        float f = float(i), a = h1(f + seed), b = h1(f * 3.7 + seed + 9.0);
        float x = ((f + 0.5) / float(DRIPS) - 0.5) * asp * 1.02 + (a - 0.5) * 0.06;
        float dt = t - 0.10 - abs(x) * 0.62 - b * 0.10;
        if (dt < 0 || abs(p.x - x) > 0.22) continue;
        float tip = lead(t) * 0.55 * exp(-abs(x) * 0.4) + dt * dt * (1.0 + 1.5 * a) + 0.12 * dt;
        float r = 0.017 + 0.026 * b;
        float2 q = p - float2(x + 0.010 * sin(p.y * 9.0 + f + t), 0);
        float cy = clamp(q.y, -0.2, tip);
        float along = saturate((q.y + 0.1) / max(tip + 0.1, 0.01));
        float stem = length(float2(q.x, q.y - cy)) - r * mix(1.5, 0.62, along);
        float bulb = length(float2(q.x, (q.y - tip) * 0.82)) - r * 1.38;
        d = smin(d, smin(stem, bulb, 0.06), 0.11);
    }
    return d;
}

/// Thickness of the liquid at a point: a rounded lip at the edge, ripples behind it.
static float thickness(float2 p, float d, float t, float seed) {
    float q = saturate(-d / 0.115), q3 = q * q * (3.0 - 2.0 * q);
    float h = 0.046 * mix(sqrt(max(1.0 - (1.0 - q) * (1.0 - q), 0.0)), q3, 0.25);
    float live = exp(-max(t - 1.2, 0.0) * 0.62);
    h += 0.016 * exp(-pow((-d - 0.10) / 0.10, 2.0)) * live * q3;
    float amp = 0.0125 * live + 0.0011;
    h += amp * (sin(p.x * 9.0 + p.y * 5.0 - t * 5.0 + seed + 1.6 * sin(p.y * 4.0 + p.x * 3.0 - t * 1.4)) + sin(p.x * -6.0 + p.y * 12.0 - t * 6.5) * 0.8
              + sin((p.x * 0.6 + p.y) * 21.0 - t * 9.0 + sin(p.x * 8.0 + t)) * 0.35) * 0.5 * q;
    // Rings from drops landing back in the pool.
    for (int i = 0; i < 9; i++) {
        float f = float(i), t0 = 1.30 + f * 0.21 + 0.2 * h1(f + seed), a = t - t0;
        if (a < 0 || a > 2.4) continue;
        float2 c = float2((h1(f * 5.1 + seed) - 0.5) * 1.35, 0.22 + 0.7 * h1(f * 2.3 + seed));
        float r = length(p - c), w = r - a * 0.42;
        h += 0.0105 * exp(-a * 1.9) * cos(w * 85.0) * exp(-w * w * 420.0) * q;
    }
    return h;
}

/// Paint under one lamp in the notch. Flat, still paint comes out as exactly `c`.
static float3 paint(float3 c, float3 N, float3 P, float hr, float gloss, float still) {
    float3 L = normalize(float3(0, -0.03, 0.42) - P), L0 = L;
    float flatLight = 0.42 + 0.58 * saturate(L0.z), lit = 0.42 + 0.58 * saturate(dot(N, L));
    float k = lit / flatLight;
    float occl = smoothstep(-0.2, 0.75, N.z);
    float3 col = c * mix(0.30, 1.0, occl) * mix(k, 1.0, still * 0.65);
    float3 H = normalize(L + float3(0, 0, 1));
    float spec = pow(saturate(dot(N, H)), 260.0) * 1.0 + pow(saturate(dot(N, H)), 36.0) * 0.07;
    float flatSpec = pow(saturate(H.z), 260.0) + pow(saturate(H.z), 36.0) * 0.07;
    float3 R = reflect(float3(0, 0, -1), N);
    float window = smoothstep(0.30, 0.40, -R.y) * smoothstep(0.78, 0.62, -R.y) * smoothstep(0.75, 0.25, abs(R.x));
    float low = smoothstep(0.35, 0.95, R.y) * smoothstep(1.0, 0.80, R.y) * 0.22;
    float fres = pow(1.0 - saturate(N.z), 3.0);
    col += gloss * (max(spec - flatSpec, 0.0) * hr * 0.75 + window * 0.34 + low * c + fres * 0.35 * (0.4 + c));
    return col;
}

fragment float4 fmain(V in [[stage_in]], constant U& u [[buffer(0)]]) {
    float2 res = u.view.xy; float t = u.view.z, hr = u.view.w, asp = u.misc.w, seed = u.misc.x;
    float2 p = float2((in.pos.x / res.x - 0.5) * asp, in.pos.y / res.y);
    float px = 1.0 / res.y;
    float nd = notchDist(p, u);

    // Measuring: the screen is only a lamp. Nothing else may add light.
    if (u.lampOld.w > 0.5) {
        float r = length(p * float2(0.85, 1.0));
        float fall = exp(-pow(r / 0.56, 4.0));
        float edge = u.lamp.w * 1.6;
        float m = smoothstep(edge, edge - 0.10, r);
        float3 c = mix(u.lampOld.rgb, u.lamp.rgb, m) * fall * hr;
        c += u.lamp.rgb * hr * 0.5 * exp(-pow((r - edge + 0.05) / 0.02, 2.0)) * (1.0 - u.lamp.w);
        return float4(c, 1);
    }

    // What lies underneath.
    float3 under = float3(0);
    if (u.bg.w > 0.5) {
        float still = 1.0, tt = t * 0.5;
        float3 cA = u.bg.rgb;
        // Compare: two pools meeting along a living seam.
        float seam = 0, side = 1;
        if (u.other.w > 0.001) {
            float x = mix(-asp * 0.62, 0.0, u.other.w) + 0.030 * sin(p.y * 5.0 + tt * 1.6) + 0.014 * sin(p.y * 13.0 - tt * 2.1);
            seam = p.x - x; side = seam > 0 ? 1 : 0;
            if (side < 0.5) cA = u.other.rgb;
        }
        float e = 2.0 * px;
        float2 g = float2(0);
        for (int a = 0; a < 2; a++) {
            float2 o = a == 0 ? float2(e, 0) : float2(0, e);
            float A = 0, B = 0;
            float2 q = p + o; A = sin(q.x * 5.0 + q.y * 3.0 - tt * 1.3) + sin(q.x * -3.0 + q.y * 7.0 - tt * 1.7) * 0.8;
            q = p - o;        B = sin(q.x * 5.0 + q.y * 3.0 - tt * 1.3) + sin(q.x * -3.0 + q.y * 7.0 - tt * 1.7) * 0.8;
            g[a] = (A - B) / (2 * e) * 0.0042;
        }
        if (u.other.w > 0.001) { float s = exp(-pow(seam / 0.014, 2.0)); g.x += sign(seam) * -0.9 * s * smoothstep(0.0, 0.004, abs(seam)); }
        under = paint(cA, normalize(float3(-g, 1)), float3(p, 0), hr, 0.55, still);
        under *= 1.0 - 0.10 * smoothstep(0.55, 1.15, length(p - float2(0, 0.45)));
    } else {
        // Dust drifting through the lamp's beam.
        float beam = exp(-pow(p.x / (0.10 + p.y * 0.55), 2.0)) * exp(-p.y * 1.9);
        under += beam * 0.030 * float3(1.0, 0.96, 0.90);
        for (int l = 0; l < 4; l++) {
            float fl = float(l), s = 11.0 / (1.0 + fl * 0.75);
            float2 q = p * s + float2(sin(t * 0.13 + fl) * 0.6 + t * (0.05 - 0.03 * fl), -t * 0.07 * (1.0 + fl * 0.5) + 7.0 * fl);
            float2 id = floor(q), f = fract(q) - 0.5;
            float2 o = float2(h2(id + fl), h2(id + 17.0 + fl)) - 0.5;
            float d = length(f - o * 0.55), blur = 0.02 + 0.055 * fl, r = 0.010 + 0.012 * h2(id + 5.0) + 0.045 * fl;
            float tw = 0.55 + 0.45 * sin(t * (0.4 + 0.7 * h2(id)) + 6.28 * h2(id + 3.0));
            under += beam * tw * smoothstep(r + blur, max(r - blur, 0.0), d) * step(0.70, h2(id + 11.0)) * (l == 0 ? 0.9 : 0.16 / (1.0 + fl * 0.4)) * float3(1.0, 0.95, 0.88);
        }
    }
    under *= 1.0 - u.notch.w * 0.75;          // the room dims while you hold still

    float3 col = under;
    float T = u.ink.w;
    if (T >= 0.0 && T < 7.0) {
        float d = body(p, T, seed, asp);
        // Shadow the liquid throws on what is below it.
        float sh = d < -0.05 ? -1.0 : body(p - float2(0, 0.030), T, seed, asp);
        col *= mix(1.0, 0.25, smoothstep(0.045, -0.03, sh));
        float a = smoothstep(px * 1.2, -px * 1.2, d);
        if (a > 0.0) {
            float e = max(1.5 * px, 0.0012);
            float2 ex = float2(e, 0), ey = float2(0, e);
            float gx, gy;
            if (T < 2.4 && d > -0.32) {
                // Three taps around the point, wide enough to round off the creases where streams meet.
                float w = 0.0075;
                float2 a0 = p + float2(0, w), b0 = p + float2(-0.866, -0.5) * w, c0 = p + float2(0.866, -0.5) * w;
                float ha = thickness(a0, body(a0, T, seed, asp), T, seed), hb = thickness(b0, body(b0, T, seed, asp), T, seed), hc = thickness(c0, body(c0, T, seed, asp), T, seed);
                gx = (hc - hb) / (1.732 * w); gy = (ha - 0.5 * (hb + hc)) / (1.5 * w);
            } else {
                gx = (thickness(p + ex, -1, T, seed) - thickness(p - ex, -1, T, seed)) / (2 * e);
                gy = (thickness(p + ey, -1, T, seed) - thickness(p - ey, -1, T, seed)) / (2 * e);
            }
            float still = smoothstep(2.2, 6.0, T);
            float3 N = normalize(float3(-gx, -gy, 1.0));
            float3 c = paint(u.ink.rgb, N, float3(p, 0.04), hr, mix(1.0, 0.55, still), still);
            c += u.ink.rgb * hr * 0.35 * exp(-pow(d / 0.012, 2.0)) * exp(-T * 0.9);   // light caught in the thin edge
            c *= 1.0 - 0.10 * still * smoothstep(0.55, 1.15, length(p - float2(0, 0.45)));
            col = mix(col, c, a);
        }
        // Drops thrown at the viewer.
        if (T < 2.9) {
            for (int i = 0; i < 64; i++) {
                float f = float(i), a1 = h1(f * 1.31 + seed), b1 = h1(f * 2.17 + seed), c1 = h1(f * 3.91 + seed), d1 = h1(f * 4.73 + seed);
                float t0 = 0.08 + 1.25 * a1 * a1, dt = T - t0; if (dt < 0 || dt > 1.7) continue;
                float spread = min(0.10 + t0 * 0.95, asp * 0.5);
                float2 o = float2((b1 - 0.5) * 2.0 * spread, lead(t0) * (0.55 + 0.4 * c1));
                float2 v = float2((b1 - 0.5) * 1.5 + (d1 - 0.5) * 0.5, -0.55 - 1.05 * c1);
                float vz = (0.15 + 0.85 * pow(h1(f * 6.1 + seed), 1.3)) * 0.98;
                float z = 1.0 / max(1.0 - vz * dt, 0.16);
                float2 at = o + v * dt + float2(0, 1.65) * dt * dt;
                float2 c = float2(0, 0.45) + (at - float2(0, 0.45)) * z;
                float2 vel = (v + float2(0, 3.3) * dt) * z;
                float r = (0.0085 + 0.030 * pow(h1(f * 7.7 + seed), 2.0)) * z * smoothstep(0.0, 0.10, dt);
                float2 q = p - c; float sp = length(vel); float2 dir = vel / max(sp, 1e-3);
                float st = 1.0 + min(sp * 0.16, 0.75);
                float2 s = float2(dot(q, dir) / st, dot(q, float2(-dir.y, dir.x)) * sqrt(st));
                float wob = 1.0 + 0.07 * sin(atan2(s.y, s.x) * 2.0 + dt * 22.0 + f);
                float l = length(s) * wob / r; if (l > 1.5) continue;
                float soft = clamp(0.02 + (z - 2.6) * 0.09, 0.03, 0.40);
                float m = smoothstep(1.0 + soft, 1.0 - soft, l);
                float2 n2 = (dir * s.x + float2(-dir.y, dir.x) * s.y) / r; float nn = min(dot(n2, n2), 0.985);
                float3 N = float3(n2, sqrt(1.0 - nn));
                float3 dc = paint(u.ink.rgb, N, float3(c, 0.1), hr, 1.15, 0.0);
                dc += u.ink.rgb * 0.45 * pow(saturate(N.y * 0.8 + 0.2), 2.0);      // light passing through the drop
                col = mix(col, dc, m * smoothstep(1.7, 1.45, dt));
            }
        }
        // The first instant: a flash where it breaks out of the notch.
        col += hr * 0.9 * mix(float3(1), u.ink.rgb, 0.5) * exp(-T * 9.0) * exp(-max(nd, 0.0) * 9.0);
    }

    col *= 1.0 - u.misc.y * 0.86;                 // library and help sit on a darkened picture

    // The lamp around the notch. Stays the same white whatever is on screen, so the sensor can trust it.
    float g = u.misc.z, dn = max(nd, 0.0);
    float3 lamp = u.lamp.rgb * g;
    col = mix(col, max(col, lamp), 0.0) + lamp * (hr * 0.80 * exp(-pow(dn / 0.050, 1.6)) + 0.30 * exp(-dn / 0.11));
    // Rings that close in on the notch as an object is held there.
    float pr = u.notch.z;
    if (pr > 0.01) {
        for (int i = 0; i < 3; i++) {
            float R = mix(0.62 + 0.13 * i, 0.12 + 0.045 * i, smoothstep(0.0, 1.0, u.notch.w)) + 0.010 * sin(t * 2.2 + i);
            float rr = length(p * float2(0.90, 1.0)) - R;
            col += float3(1) * pr * (0.75 - 0.2 * i) * smoothstep(1.8 * px + 0.0007, 0.0, abs(rr)) * (0.5 + 1.8 * u.notch.w);
        }
    }
    col += (h2(in.pos.xy + fract(t)) - 0.5) / 420.0;
    return float4(max(col, 0.0), 1);
}
"""
