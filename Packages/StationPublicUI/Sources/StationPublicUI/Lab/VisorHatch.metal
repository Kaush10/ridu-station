// The Visor Hatch: the closed front lid of the Ridu Station instrument. Bead-blasted anodized faceplate, machined bezel,
// latch pocket, the orange clip, and the hinged glass door ray-traced in 3D over a recessed pocket phosphor display.
// Everything is in object units where the bezel's outer edge has radius 1, so the camera zoom stays sharp at any scale.
//
// Two passes:
//  - `visorBakePlate` runs once per viewport size and finish. It bakes the static faceplate (grain, bezel normals,
//    occlusion, pocket) into a texture.
//  - `visorFragment` runs every frame. The faceplate is one texture fetch plus the light that moves with the gyro.
//    The door, clip and shadows are traced only inside their own bounds.
#include <metal_stdlib>
using namespace metal;

// smoothstep falling from 1 at `a` to 0 at `b` (a > b). Metal leaves smoothstep with reversed edges undefined.
inline float smoothfall(float a, float b, float x) { return 1.0 - smoothstep(b, a, x); }

// Layout matches `VisorUniforms` in VisorHatchRenderer.swift: twelve float4s, no padding.
struct VisorUniforms {
    float4 frame;     // aperture center (pt), bezel radius (pt), pixels per point
    float4 camera;    // zoom (with the squash), door angle (degrees), clip pop, finish (0 dark, 1 light)
    float4 power;     // texture (0 bead-blasted, 1 fine brushed), depth-of-field focus 0...1, level, glare
    float4 light;     // gyro light x, y, _, how far the aperture's shade has cleared as the camera pushes through
    float4 eyeL0;     // left eye center xy, radii xy (glass units)
    float4 eyeL1;     // bow, arc (happy), tilt, comet
    float4 eyeR0;
    float4 eyeR1;
    float4 misc;      // time (s), alpha, scan bar progress 0...1 (-1 none), scan bar gain
    float4 door;      // the door's projected bounds in object space: min xy, max xy
    float4 viewport;  // size in points, hardware (0 none, 1 straps + Torx, 2 radio), unused
    float4 readout;   // style (0 off, 1 pips, 2 bar), stages, stages lit (fractional), alpha
};

struct VisorVertexOut {
    float4 position [[position]];
};

vertex VisorVertexOut visorVertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VisorVertexOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return out;
}

namespace visor {

constant float glassRadius = 0.865;
constant float doorThickness = 0.05;
constant float eyeDistance = 6.0;
constant float clipAngle = -0.785398;   // 1:30 on the dial, y points down
constant float clipRadius = 0.955;
constant float2 clipHalf = float2(0.172, 0.172);
constant float clipCorner = 0.05;
// The phosphor stroke. Open, blinking and closed eyes all keep this exact weight.
constant float eyeStroke = 0.056;
// Pocket display matrix in glass units: rows about 4.8 pt and cells about 4.3 pt on a 402 pt wide phone.
constant float rowPitch = 0.0373;
constant float cellPitch = 0.0334;
// PublicColor.ground (#0B0C0E) in linear light: the smoke over the out-of-focus app.
constant half3 groundLinear = half3(0.00334, 0.00364, 0.00438);

float hash(float2 p) {
    p = fract(p * float2(443.897, 441.423));
    p += dot(p, p.yx + 19.19);
    return fract((p.x + p.y) * p.x);
}

float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), u.x), u.y);
}

// Identity through the token range, then a soft shoulder: keeps #141518...#2B2D34 exact and rolls highlights off.
half3 shoulder(half3 c) {
    half3 x = max(c - 0.7h, 0.0h);
    return min(c, 0.7h) + 0.3h * (x / (x + 0.3h));
}

float sdRoundBox(float2 p, float2 half_, float r) {
    float2 q = abs(p) - half_ + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float sdEllipse(float2 p, float2 ab) {
    float k0 = length(p / ab);
    float k1 = length(p / (ab * ab));
    if (k0 < 0.2) return (k0 - 1.0) * min(ab.x, ab.y);
    return k0 * (k0 - 1.0) / k1;
}

struct Studio {
    float3 key;      // direction toward the softbox
    float finish;    // 0 dark anodized, 1 light anodized
};

// The studio the hardware reflects: a big top-left softbox, a thin right strip, a warm low bounce card, dark floor.
float3 environment(float3 r, Studio studio, float boxGain) {
    float3 k = studio.key;
    float3 u = normalize(cross(k, float3(0.0001, 0, 1)));
    float3 v = cross(u, k);
    float c = dot(r, k);
    float3 color = float3(0.0);
    if (c > 0.0) {
        float2 q = float2(dot(r, u), dot(r, v)) / c;
        float box = smoothfall(1.05, 0.55, abs(q.x)) * smoothfall(0.75, 0.35, abs(q.y));
        color += float3(1.0, 0.98, 0.95) * box * boxGain;
    }
    float3 strip = normalize(float3(0.85, -0.15, 0.5));
    color += float3(0.75, 0.82, 1.0) * smoothstep(0.93, 0.99, dot(r, strip)) * 1.6;
    float3 warm = normalize(float3(0.55, 0.65, 0.5));
    color += float3(1.0, 0.36, 0.08) * smoothstep(0.80, 0.98, dot(r, warm)) * 0.55;
    float sky = saturate(-r.y * 0.5 + 0.5);
    color += mix(float3(0.012, 0.013, 0.016), float3(0.05, 0.052, 0.058), sky) * (1.0 + studio.finish * 6.0);
    return color;
}

float fresnel(float cosTheta, float f0) {
    float m = 1.0 - saturate(cosTheta);
    float m2 = m * m;
    return f0 + (1.0 - f0) * m2 * m2 * m;
}

// ---------------------------------------------------------------------------------------------------------------
// Faceplate and bezel geometry (baked)

struct Bezel {
    float height;     // z, the faceplate surface is 0
    float2 slope;     // dz/dx, dz/dy
    int zone;         // 0 plate, 1 chamfer, 2 floor, 3 lip, 4 gasket
};

Bezel bezel(float2 s) {
    float2 offset = float2(0.012, 0.014);
    float rOuter = length(s - offset);
    float r = length(s);
    float2 dirOuter = (s - offset) / max(rOuter, 1e-4);
    float2 dir = s / max(r, 1e-4);
    Bezel b;
    if (rOuter >= 1.0) {
        b.height = 0.0; b.slope = float2(0); b.zone = 0;
    } else if (rOuter >= 0.915) {
        float depth = 0.1;
        float x = (1.0 - rOuter) / 0.085;
        float rounded = smoothstep(0.0, 0.18, x);
        b.height = -depth * x;
        b.slope = dirOuter * depth / 0.085 * rounded;
        b.zone = 1;
    } else if (r >= 0.906) {
        b.height = -0.1; b.slope = float2(0); b.zone = 2;
    } else if (r >= 0.875) {
        float x = (0.912 - r) / 0.037;
        float rise = smoothstep(0.0, 0.25, x);
        float fall = smoothfall(1.0, 0.8, x);
        b.height = -0.075 + 0.035 * rise * fall;
        float d = 0.035 / (0.037 * 0.25);
        b.slope = (x < 0.25 ? -dir * d * (1.0 - abs(x / 0.25 - 0.5) * 2.0) * 0.9
                 : x > 0.8 ? dir * d * 0.8 * (1.0 - abs((x - 0.8) / 0.2 - 0.5) * 2.0) : float2(0));
        b.zone = 3;
    } else {
        b.height = -0.09; b.slope = float2(0); b.zone = 4;
    }
    return b;
}

struct Clip {
    float2 center;
    float2 radial;
    float2 tangent;
    float lift;      // world height of the clip top
    float tilt;      // radians, outer edge up
    float scale;
};

// `pop` runs from a small negative anticipation dip (the clip presses in) through 1 (popped, with spring overshoot).
Clip clipPose(float pop) {
    Clip c;
    c.radial = float2(cos(clipAngle), sin(clipAngle));
    c.tangent = float2(-c.radial.y, c.radial.x);
    c.center = c.radial * (clipRadius + 0.2 * pop);
    c.lift = max(0.035 + 0.09 * pop, 0.012);
    c.tilt = 0.5 * max(pop, 0.0);
    c.scale = 1.0 + 0.1 * pop;
    return c;
}

// Clip-local coordinates: x radial (outward), y tangential.
float2 clipLocal(float2 s, Clip c) {
    float2 d = s - c.center;
    float2 p = float2(dot(d, c.radial), dot(d, c.tangent)) / c.scale;
    p.x /= cos(c.tilt);
    return p;
}

// Soft occlusion the clip throws on whatever sits under it, light from the top left.
float clipShadow(float2 s, Clip c, float3 key) {
    float2 throwDir = -normalize(key.xy) * (c.lift + 0.01) * 0.9;
    float2 q = s - throwDir - c.center;
    if (dot(q, q) > 0.2) return 0.0;   // outside the shadow's reach (radius ~0.45)
    float2 p = clipLocal(s - throwDir, c);
    float blur = 0.02 + c.lift * 0.45;
    float d = sdRoundBox(p, clipHalf, clipCorner);
    float contact = 1.0 - smoothstep(-blur, blur * 1.6, d);
    return contact * (0.78 - c.lift * 2.5);
}

float pocketShape(float2 s, Clip rest) {
    float2 d = s - rest.center;
    float2 p = float2(dot(d, rest.radial) + 0.02, dot(d, rest.tangent));
    return sdRoundBox(p, float2(0.105, 0.115), 0.03);
}

// ---------------------------------------------------------------------------------------------------------------
// The pocket display

// One eye: a constant-stroke ring around an ellipse whose vertical radius collapses to 0 as it closes. At 0 the ring
// becomes a capsule with round caps, the same weight as the open eye, bowed into a sleeping lid.
float eyeField(float2 p, float2 radii, float4 shape, float side, float time) {
    float bow = shape.x, arc = shape.y, tilt = shape.z, comet = shape.w;
    float c = cos(tilt), s = sin(tilt);
    p = float2(c * p.x + s * p.y, -s * p.x + c * p.y);
    float ax = max(radii.x, 0.02);
    float ay = max(radii.y, 0.0);
    float u = clamp(p.x / ax, -1.0, 1.0);
    p.y -= bow * (1.0 - u * u);
    float slope = 2.0 * bow * u / ax;
    float ring = abs(sdEllipse(p, float2(ax, max(ay, 0.004))));
    float lid = length(float2(p.x - clamp(p.x, -ax, ax), p.y));
    float d = mix(ring, lid, smoothfall(0.07, 0.0, ay));
    if (arc > 0.001) {
        // Happy: the ring trims from the bottom up, through every in-between, to its top arc (`^`), always ending in
        // round caps. `theta` is the reach either side of the top: pi is the whole ring, pi / 2 the top half.
        float h = max(ay, 0.004);
        float theta = 3.14159265 - arc * 1.5707963;
        float phi = atan2(abs(p.x) / ax, -p.y / h);
        if (phi > theta) d = length(float2(abs(p.x), p.y) - float2(ax * sin(theta), -h * cos(theta)));
    }
    d = d * rsqrt(1.0 + slope * slope) - eyeStroke;
    if (comet > 0.001) {
        float a = atan2(p.y / max(ay, 0.02), p.x / ax);
        float head = fract((a + time * 5.2 * side) / 6.2831853);
        d += smoothstep(0.62, 0.7, head) * 0.2 * comet;
    }
    return d;
}

// The recessed panel behind the glass, in linear light, at glass uv (radius 1 is the glass edge).
half3 display(float2 uv, constant VisorUniforms& u, float pixel) {
    float level = u.power.z;
    float time = u.misc.x;
    // The panel sits behind the dome: it slides against the glass as the phone tilts.
    float2 parallax = u.light.xy * 0.035;
    float r2 = dot(uv, uv);
    float2 b = uv * (1.0 + 0.06 * r2) + parallax;
    float vignette = smoothfall(1.02, 0.62, length(b));

    // The phosphor matrix: flat-topped rows with crisp dark gaps, split into cells.
    float aaRow = pixel / rowPitch * 1.2;
    float row = fract(b.y / rowPitch);
    float rowBar = smoothstep(0.17 - aaRow, 0.17 + aaRow, row) * smoothfall(0.83 + aaRow, 0.83 - aaRow, row);
    float aaCell = pixel / cellPitch * 1.2;
    float cell = fract(b.x / cellPitch);
    float cellBar = smoothstep(0.07 - aaCell, 0.07 + aaCell, cell) * smoothfall(0.93 + aaCell, 0.93 - aaCell, cell);
    half matrix = half(rowBar * cellBar);
    half scan = mix(0.48h, 1.0h, half(rowBar)) * mix(0.8h, 1.0h, half(cellBar));

    // Unlit substrate: charcoal-olive dots you can see even where nothing glows.
    half3 color = half3(0.0105h, 0.0118h, 0.0078h) * matrix * half(vignette);
    if (level <= 0.001) return color;

    // Always lime: a slow network never tints the visor.
    const half3 lime = half3(0.52h, 1.0h, 0.13h);
    const half3 hot = half3(0.88h, 1.0h, 0.42h);
    const half3 emerald = half3(0.03h, 0.85h, 0.2h);

    float dL = eyeField(b - u.eyeL0.xy, u.eyeL0.zw, u.eyeL1, -1.0, time);
    float dR = eyeField(b - u.eyeR0.xy, u.eyeR0.zw, u.eyeR1, 1.0, time);
    float best = min(dL, dR);

    float aa = pixel * 1.25;
    half core = half(smoothfall(aa, -aa, best));
    half spine = half(smoothfall(0.0, -eyeStroke * 0.85, best));
    float dOut = max(best, 0.0);
    half near = half(exp(-dOut / 0.011));
    half3 emit = mix(lime, hot, spine * 0.65h) * core * 1.35h + lime * near * 0.5h;
    // Glow diffused in the glass sits above the matrix, so it is not quantized.
    half3 bloom = mix(lime, emerald, 0.5h) * half(exp(-dOut / 0.034)) * 0.17h;
    bloom += emerald * half(exp(-dOut / 0.1)) * 0.045h;
    bloom += emerald * half(exp(-dOut / 0.32)) * 0.012h;

    half energy = half(level * vignette);
    color += (emit * scan + bloom) * energy;

    // The progress readout under the eyes: blocks of whole matrix cells, lit by the launch's real stages. Laid out in
    // cell indices so every block has the same cells. Done blocks burn as bright as the eyes, the pending one
    // breathes at half, waiting ones are faint slots: three clear steps at arm's length.
    float style = u.readout.x;
    if (style > 0.5 && u.readout.w > 0.001) {
        float steps = u.readout.y, lit = u.readout.z;
        float2 pitch = float2(cellPitch, rowPitch);
        float2 cellIndex = floor(b / pitch);
        bool pips = style < 1.5;
        // Pips: 7 by 4 cells a stage (30 by 19 pt on a phone), 2 apart. Bar: 8 by 3 cells a stage, 1 apart.
        float w = pips ? 7.0 : 8.0, h = pips ? 4.0 : 3.0, gapCells = pips ? 2.0 : 1.0;
        float stride = w + gapCells;
        float x0 = -floor((steps * stride - gapCells) * 0.5);
        float y0 = round(0.52 / rowPitch) - floor(h * 0.5);
        float2 l = cellIndex - float2(x0, y0);
        float slot = floor(l.x / stride);
        float within = l.x - slot * stride;
        float glyph = 0.0, done = 0.0;
        if (slot >= 0.0 && slot < steps && within < w && l.y >= 0.0 && l.y < h) {
            // A bar segment fills cell by cell as its stage lands; a pip lights whole.
            float fill = pips ? saturate(lit - slot) : step(slot + (within + 0.5) / w, lit + 0.001);
            float pending = step(lit, slot) * step(slot, lit + 0.999);
            // Linear light: waiting reads as a faint slot, pending as a breathing half-tone, done as full burn.
            glyph = 0.035 + 0.965 * fill + pending * (0.085 + 0.045 * sin(time * 3.1));
            done = fill;
        }
        // Lit blocks glow in the glass, above the matrix, so they read at a glance.
        float near = clamp(floor((b.x / cellPitch - x0) / stride), 0.0, steps - 1.0);
        float2 rc = (float2(x0 + near * stride, y0) + float2(w, h) * 0.5) * pitch;
        float rd = length(max(abs(b - rc) - float2(w, h) * 0.5 * pitch, 0.0));
        float glow = exp(-rd / 0.035) * saturate(lit - near) * 0.16;
        half fade = half(u.readout.w * level * vignette);
        color += mix(lime, hot, half(done * 0.55)) * half(glyph) * matrix * scan * fade * 1.4h;
        color += mix(lime, emerald, 0.4h) * half(glow) * fade;
    }

    // The rare scan bar: a soft band of brighter cells drifting down the display at its own speed and gain.
    float sweep = u.misc.z;
    if (sweep >= 0.0) {
        float y = mix(-1.15, 1.15, sweep);
        float band = exp(-pow((b.y - y) / 0.09, 2.0)) + 0.35 * exp(-pow((b.y - y + 0.12) / 0.16, 2.0));
        color += lime * half(band * u.misc.w * 0.05 * matrix * vignette * level);
    }
    return color;
}

// ---------------------------------------------------------------------------------------------------------------
// The hinged door

struct DoorHit {
    float t;
    float3 local;     // door space: x along the face, y down, z out of the face
    int part;         // 0 none, 1 front, 2 back, 3 edge
};

struct Door {
    float3 axisX;
    float3 normal;
    float3 center;
};

Door doorPose(float angle) {
    Door d;
    float3 hinge = float3(-glassRadius, 0, -doorThickness * 0.5);
    d.axisX = float3(cos(angle), 0, sin(angle));
    d.normal = float3(-sin(angle), 0, cos(angle));
    d.center = hinge + d.axisX * glassRadius;
    return d;
}

DoorHit traceDoor(float3 origin, float3 dir, Door door) {
    float3 o = origin - door.center;
    float3 ol = float3(dot(o, door.axisX), o.y, dot(o, door.normal));
    float3 dl = float3(dot(dir, door.axisX), dir.y, dot(dir, door.normal));
    DoorHit hit; hit.t = 1e9; hit.part = 0; hit.local = float3(0);
    float half_ = doorThickness * 0.5;
    if (abs(dl.z) > 1e-5) {
        for (int i = 0; i < 2; i++) {
            float z = i == 0 ? half_ : -half_;
            float t = (z - ol.z) / dl.z;
            float3 p = ol + dl * t;
            if (t > 0.0 && t < hit.t && length(p.xy) <= glassRadius) {
                hit.t = t; hit.local = p; hit.part = z > 0.0 ? 1 : 2;
            }
        }
    }
    float a = dot(dl.xy, dl.xy);
    if (a > 1e-6) {
        float bq = dot(ol.xy, dl.xy);
        float cq = dot(ol.xy, ol.xy) - glassRadius * glassRadius;
        float disc = bq * bq - a * cq;
        if (disc > 0.0) {
            float t = (-bq - sqrt(disc)) / a;
            float3 p = ol + dl * t;
            if (t > 0.0 && t < hit.t && abs(p.z) <= half_) { hit.t = t; hit.local = p; hit.part = 3; }
        }
    }
    return hit;
}

// The door's shadow on the plane below it: one plane projection, no second trace.
float doorShadow(float3 point, float3 key, Door door) {
    float3 o = point - door.center;
    float3 ol = float3(dot(o, door.axisX), o.y, dot(o, door.normal));
    float3 dl = float3(dot(key, door.axisX), key.y, dot(key, door.normal));
    if (abs(dl.z) < 1e-4) return 0.0;
    float t = -ol.z / dl.z;
    if (t <= 0.0) return 0.0;
    float2 p = (ol + dl * t).xy;
    float soft = 0.05 + t * 0.12;
    return (1.0 - smoothstep(glassRadius - soft, glassRadius + soft, length(p))) * 0.62;
}

half3 shadeGlass(DoorHit hit, float3 view, Door door, Studio studio, constant VisorUniforms& u, float pixel,
                 float clipLight, float cavityLight) {
    float2 uv = hit.local.xy / glassRadius;
    float r = length(uv);
    if (hit.part == 3) {
        float3 n = normalize(door.axisX * hit.local.x + float3(0, hit.local.y, 0));
        float3 refl = reflect(-view, n);
        return half3(float3(0.02, 0.022, 0.026) + environment(refl, studio, 9.0) * 0.06 * (studio.finish > 0.5 ? 1.0 : 0.55));
    }
    float facing = hit.part == 1 ? 1.0 : -1.0;
    float dome = 0.42 * smoothstep(0.35, 1.0, r) + 0.12 * r;
    float3 nLocal = normalize(float3(uv * dome * facing, 1.0));
    float3 n = normalize(door.axisX * nLocal.x + float3(0, nLocal.y, 0) + door.normal * nLocal.z * facing);
    float cosV = abs(dot(n, view));
    float3 refl = reflect(-view, n);
    float f = fresnel(cosV, 0.05);

    // Smoked sapphire: deep blue-black, a touch lighter toward the softbox.
    half3 deep = half3(0.0021h, 0.0030h, 0.0052h);
    half3 shallow = half3(0.0068h, 0.0115h, 0.0242h);
    half3 body = mix(shallow, deep, half(smoothstep(-0.6, 0.9, uv.x * 0.6 + uv.y * 0.8)));
    body *= half(0.75 + 0.25 * smoothfall(1.0, 0.4, r));
    half3 color = body * 0.6h;

    half3 glow = display(uv, u, pixel / glassRadius) * (hit.part == 1 ? 1.0h : 0.25h);
    color += glow;
    // Cavity glow: the eyes light the recessed gasket wall from inside.
    color += half3(0.02h, 0.3h, 0.08h) * half(cavityLight * exp(-(1.0 - r) / 0.07) * 0.06);

    // Dark: the studio reflection at the lab's Glare strength, a soft sheen over the chassis tone. Light stays crisp.
    float glare = u.power.w;
    color = color * half(1.0 - f) + half3(environment(refl, studio, 2.4) * f * 0.8 * glare);

    // Two concentric Fresnel rims where the dome's step catches the softbox.
    float2 lightDir = normalize(studio.key.xy);
    float toward = dot(uv / max(r, 1e-4), lightDir);
    float x1 = (r - 0.975) / 0.012, x2 = (r - 0.925) / 0.008;
    float rim1 = exp(-x1 * x1);
    float rim2 = exp(-x2 * x2);
    float rimLight = 0.12 + 0.88 * smoothstep(-0.1, 0.9, toward);
    float3 rims = float3(0.75, 0.8, 0.9) * rim1 * rimLight * 0.55;
    rims += float3(0.6, 0.66, 0.78) * rim2 * (0.15 + 0.45 * smoothstep(0.0, 1.0, toward)) * 0.45;
    rims += float3(0.5, 0.42, 0.36) * rim1 * smoothstep(0.3, 1.0, -toward) * 0.18;
    color += half3(rims * glare);
    color *= half(1.0 - 0.6 * smoothstep(0.985, 1.0, r));

    // The clip's warm spill on the glass beside it.
    float2 clipDir = float2(cos(clipAngle), sin(clipAngle));
    float spill = exp(-length(uv - clipDir * 0.9) / 0.2) * clipLight * 0.02;
    spill += exp(-length(uv - float2(0.55, 0.55)) / 0.3) * 0.002;
    color += half3(1.0h, 0.3h, 0.06h) * half(spill);
    return color;
}

// Finish palette anchored to the app's chassis tokens, in linear light.
struct Finish {
    half3 low;        // the plate turned away from the key light
    half3 high;       // the plate under the softbox
    half3 spec;       // satin sheen colour
    float grain;      // bead-blast grain amplitude
    float sheen;      // satin strength across the open plate (edges and catch-lights keep full `spec`)
};

Finish finishFor(float finish) {
    Finish f;
    if (finish < 0.5) {
        // The app's own chassis: sidebarGround #141518 across the plate, lifting to the Top Drawer's slab #24262A
        // under the softbox, so the hatch reads as the same hardware as the sidebar and the drawer.
        f.low = half3(0.0070h, 0.0075h, 0.0091h);
        f.high = half3(0.0176h, 0.0194h, 0.0232h);
        f.spec = half3(0.052h, 0.06h, 0.078h);       // half of chromeGraphiteRim #5B616E: machined catch-lights
        f.grain = 0.16;
        f.sheen = 0.2;    // a broad dark sheen reads as milky haze on obsidian
    } else {
        f.low = half3(0.5395h, 0.5647h, 0.6584h);    // chromeSatinShade #C2C6D4
        f.high = half3(0.6445h, 0.6724h, 0.7305h);   // chromeSatinLit #D2D6DE
        f.spec = half3(0.28h, 0.285h, 0.296h);       // a third of chromeSatinRim #ECEEF2
        f.grain = 0.045;
        f.sheen = 1.0;
    }
    return f;
}

// ---------------------------------------------------------------------------------------------------------------
// Radio enclosure. Distances are in bezel radii, before the launch camera moves.
half3 radioHousing(float2 s, half3 base, Finish look, float finish, float3 keyPos, float key,
                   float pixel, float edge) {
    // The seam sits 62% of the way from the optical center to each end of the phone.
    // Keep a clear shoulder on short displays and center the grille on the remaining metal.
    float seam = max(1.31, edge * 0.62);
    float side = sign(s.y);
    float d = abs(s.y) - seam;
    if (d < -0.29) return base;

    bool light = finish > 0.5;
    float2 keyDir = normalize(keyPos.xy);
    half3 color = base;
    if (d > -0.012) {
        float roll = smoothstep(1.17, 1.45, abs(s.x));
        float grain = hash(floor(s * 455.0)) - 0.5;
        float brush = noise(float2(s.x * 12.0, s.y * 252.0)) - 0.5;
        float tone = 1.0 + look.grain * (0.81 * grain + 0.5 * brush);
        half3 panel = light ? mix(look.low, look.high, half(key)) * 1.12h
                            : half3(0.017h, 0.018h, 0.020h) + half3(0.019h, 0.021h, 0.022h) * half(key);
        panel *= half(tone * (1.0 - 0.35 * roll));
        color = mix(base, panel, half(smoothstep(-0.01, 0.01, d)));
    }
    // A narrow shadow in the joint and a catchlight on the upward-facing lip.
    color *= half(1.0 - 0.80 * exp(-abs(d) * 72.0) - 0.15 * exp(-abs(d) * 17.0));
    float bevel = (d + 0.017 * side) / 0.005;
    color += look.spec * half(0.57 * exp(-bevel * bevel) * (0.65 + 0.35 * key));

    // Five staggered rows of drilled holes. Light catches only the far wall of each bore.
    float grille = max(0.19, (edge - seam) * 0.33);
    float2 p = float2(s.x, (d - grille) * side);
    if (abs(p.y) < 0.14 && abs(p.x) < 0.94) {
        float2 pitch = float2(0.060, 0.052);
        float row = round(p.y / pitch.y);
        float stagger = 0.5 * fmod(abs(row), 2.0);
        float2 cell = float2(round(p.x / pitch.x - stagger) + stagger, row) * pitch;
        if (sdRoundBox(cell, float2(0.902, 0.145), 0.20) < 0.0) {
            float2 local = p - cell;
            float hole = length(local) - 0.016;
            float rim = (hole - 0.0035) / 0.0039;
            color *= half(1.0 - 0.93 * smoothfall(pixel, -pixel, hole));
            color += look.spec * half(0.53 * exp(-rim * rim) * saturate(dot(local, -keyDir) / 0.023));
        }
    }

    // A pair of diagonally opposed, recessed quarter-turn fasteners.
    float2 q = float2(s.x + side * 1.113, side * (d + 0.19)) * 1.32;
    float r = length(q);
    if (r < 0.096) {
        float facing = dot(q, keyDir) / 0.076;
        color *= half(1.0 - 0.87 * smoothfall(0.085, 0.078, r));
        color += look.spec * half(0.71 * saturate(-facing) * smoothfall(0.005, 0.001, abs(r - 0.083)));
        half3 steel = light ? look.low * 0.65h : half3(0.034h, 0.036h, 0.041h);
        steel *= half(1.0 + 0.50 * facing);
        float slot = abs(dot(q, float2(0.707, 0.707)));
        steel *= half(1.0 - 0.94 * smoothfall(0.010, 0.006, slot) * smoothfall(0.047, 0.041, r));
        color = mix(color, steel, half(smoothfall(0.062, 0.055, r)));
    }
    return color;
}

struct Part {
    float d;          // signed distance to the part's outline, in glass units
    float2 local;     // relative to the part's center
    float2 head;      // the nearest fastener's offset
};

Part strapPart(float2 s) {
    Part part;
    float side = s.y < 0.0 ? -1.0 : 1.0;
    part.local = s - float2(0.0, side * 1.46);
    part.d = sdRoundBox(part.local, float2(1.2, 0.105), 0.07);
    part.head = part.local - float2(sign(part.local.x) * 1.04, 0.0);
    return part;
}

half3 straps(float2 s, half3 base, Finish look, float finish, float3 eye, float3 keyPos, float key,
               float pixel) {
    if (abs(s.y) < 1.18 || abs(s.y) > 1.78) return base;
    Part part = strapPart(s);
    float2 keyDir = normalize(keyPos.xy);
    // Drop shadow on the plate, thrown away from the key light; the part stands 0.03 off the face.
    Part shadowPart = strapPart(s + keyDir * 0.03);
    float shadow = (1.0 - smoothstep(-0.01, 0.045, shadowPart.d)) * 0.55;
    half3 color = base * half(1.0 - shadow * step(0.0, part.d));
    float coverage = smoothfall(pixel, -pixel, part.d);
    if (coverage <= 0.0) return color;

    bool light = finish > 0.5;
    half3 low = light ? half3(0.5149h, 0.5333h, 0.6724h) : half3(0.0194h, 0.0212h, 0.0252h);    // polished shade / bezel
    half3 high = light ? half3(0.7913h, 0.8228h, 0.8796h) : half3(0.0423h, 0.0467h, 0.0545h);   // polished lit / machined
    half3 recess = light ? half3(0.06h, 0.062h, 0.07h) : half3(0.0086h, 0.0091h, 0.0110h);     // recess #17181B

    // A 45 degree bevel round the edge, then a flat machined top brushed along its length.
    float inside = -part.d;
    float bevelT = saturate(inside / 0.022);
    float2 grad = normalize(float2(strapPart(s + float2(0.002, 0)).d - strapPart(s - float2(0.002, 0)).d,
                                   strapPart(s + float2(0, 0.002)).d - strapPart(s - float2(0, 0.002)).d) + 1e-6);
    float2 slope = grad * (1.0 - smoothstep(0.0, 1.0, bevelT)) * 1.1;
    float sp = s.y * 260.0;
    float brushed = (hash(float2(floor(sp), 3.0)) - 0.5) * (0.6 + 0.4 * noise(float2(s.x * 9.0, floor(sp) * 0.37)));
    slope.y += brushed * 0.02 * bevelT;
    float tone = 1.0 + brushed * (light ? 0.05 : 0.12);

    // Domed Torx head with a six-lobe socket.
    float2 h = part.head;
    float hr = length(h);
    float headMask = smoothfall(0.062 + pixel, 0.062 - pixel, hr);
    float dome = saturate(hr / 0.062);
    slope = mix(slope, h / 0.062 * 0.9 * dome, headMask);
    float star = 0.025 + 0.0075 * cos(6.0 * atan2(h.y, h.x));
    float socket = smoothfall(star + pixel, star - pixel, hr) * headMask;
    slope += normalize(h + 1e-5) * -0.8 * socket;
    // The head's own contact shadow on the strap.
    float headShadow = (1.0 - smoothstep(0.055, 0.09, length(h + keyDir * 0.014))) * (1.0 - headMask) * 0.6;

    // `slope` here is the normal's lean: outward on the bevels and the dome, inward on the socket walls.
    float3 n = normalize(float3(slope, 1.0));
    float3 p = float3(s, 0.03);
    float3 l = normalize(keyPos - p);
    float3 v = normalize(eye - p);
    float3 hv = normalize(l + v);
    float diff = saturate(dot(n, l)) / max(l.z, 0.25);
    float nh = saturate(dot(n, hv));
    float nh2 = nh * nh, nh4 = nh2 * nh2, nh8 = nh4 * nh4, nh16 = nh8 * nh8;
    float spec = nh16 * nh16 * 0.9 + nh8 * 0.12;
    // The fasteners are machined steel a clear step off the strap or plate, lighter on the dark finish and darker on
    // the light one, so they read as metal at phone size.
    half3 headLow = light ? half3(0.3h, 0.31h, 0.36h) : half3(0.075h, 0.08h, 0.09h);
    half3 headHigh = light ? half3(0.56h, 0.58h, 0.64h) : half3(0.2h, 0.21h, 0.235h);
    half3 c = mix(mix(low, high, half(key)), mix(headLow, headHigh, half(key)), half(headMask))
        * half(diff * tone * (1.0 - headShadow));
    half3 sheen = light ? half3(0.5h, 0.5h, 0.52h) : half3(0.16h, 0.17h, 0.2h);
    c += sheen * half(spec * (0.4 + 0.6 * key) * (1.0 + 2.0 * headMask));
    // The bevel's outer edge catches a hairline toward the light.
    float edgeLine = exp(-pow((inside - 0.003) / 0.003, 2.0)) * saturate(dot(grad, keyDir) * 0.5 + 0.5);
    c += look.spec * half(edgeLine * 1.6);
    c = mix(c, recess, half(socket));
    return mix(color, c, half(coverage));
}

} // namespace visor

using namespace visor;

// ---------------------------------------------------------------------------------------------------------------
// Bake: the static faceplate at zoom 1, one texel per drawable pixel.
//   r: albedo / 2.5 (grain, occlusion, zone tone), gb: surface normal xy, a: specular mask.

fragment half4 visorBakePlate(VisorVertexOut in [[stage_in]], constant VisorUniforms& u [[buffer(0)]]) {
    float scale = u.frame.w;
    float2 center = u.frame.xy;
    float radius = u.frame.z;
    float finish = u.camera.w;
    float2 s = (in.position.xy / scale - center) / radius;
    float2 sp = s * radius;     // points, so the grain keeps its size on every phone
    Bezel b = bezel(s);
    Finish look = finishFor(finish);

    // Bead-blasted: isotropic pixel-fine micro-grain and a soft mottle under a whisper of satin.
    // Fine brushed: ultra-fine linear hairlines along the plate, low contrast, fading in and out along their length.
    bool brushed = u.power.x > 0.5;
    float grit = hash(floor(sp * 3.0)) - 0.5;
    float mottle = noise(sp * 0.9) - 0.5;
    float satin;
    float rr = length(s);
    if (b.zone == 0) {
        satin = noise(float2(sp.x * 0.05, sp.y * 1.4)) - 0.5;
    } else {
        // The bezel is turned on a lathe: the faint satin follows the circle.
        float ang = atan2(sp.y, sp.x);
        satin = noise(float2(ang * 120.0, length(sp) * 1.8)) - 0.5;
    }
    float grain;
    float2 slope;
    if (brushed && b.zone == 0) {
        float line = floor(sp.y * 3.0);
        float run = noise(float2(sp.x * 0.035, line * 0.61));
        float hair = (hash(float2(line, 17.0)) - 0.5) * (0.45 + 0.75 * run);
        float streak = noise(float2(sp.x * 0.012, sp.y * 0.6)) - 0.5;
        grain = hair * 0.55 + streak * 0.25 + grit * 0.12;
        slope = b.slope + float2(0.0, hair) * 0.018;
    } else {
        grain = grit * 0.62 + mottle * 0.22 + satin * 0.4;
        slope = b.slope + float2(grit, mottle) * 0.012;
    }
    float albedo = 1.0 + grain * look.grain;
    float specMask = 1.0;

    float2 offset = float2(0.012, 0.014);
    float ro = length(s - offset);
    if (b.zone == 0) {
        // Faint contact shadow the recess pulls onto the plate around the rim.
        albedo *= 1.0 - 0.18 * exp(-(ro - 1.0) / 0.02) * (finish > 0.5 ? 1.0 : 0.45);
    } else if (b.zone == 1) {
        albedo *= 0.45 + 0.55 * smoothstep(0.915, 0.985, ro);
    } else if (b.zone == 2) {
        albedo *= finish > 0.5 ? 0.22 : 0.42;
        specMask = 0.4;
    } else if (b.zone == 3) {
        albedo *= finish > 0.5 ? 0.3 : 0.55;
        specMask = 0.7;
    } else {
        // Recessed obsidian gasket.
        albedo = finish > 0.5 ? 0.012 : 0.18;
        specMask = 0.05;
    }

    // Latch pocket the clip sits in.
    Clip rest = clipPose(0.0);
    float pocket = pocketShape(s, rest);
    if (pocket < 0.004 && rr > glassRadius) {
        float depth = smoothfall(0.0, -0.05, pocket);
        float2 local = float2(dot(s - rest.center, rest.radial), dot(s - rest.center, rest.tangent));
        float floorTone = (finish > 0.5 ? 0.008 : 0.25) * (0.5 + 0.5 * depth);
        float wallLit = smoothstep(-0.03, 0.0, pocket)
                      * smoothstep(-0.3, 0.6, dot(normalize(local + 1e-4), float2(0.7, 0.7)));
        float pin = smoothfall(0.012, 0.006, abs(local.x + 0.03)) * smoothfall(0.07, 0.06, abs(local.y));
        float pinLit = 0.55 + 0.45 * smoothfall(0.012, -0.012, local.x + 0.03);
        float pocketAlbedo = floorTone + wallLit * (finish > 0.5 ? 0.12 : 1.4) + pin * pinLit * (finish > 0.5 ? 0.3 : 2.4);
        float inside = smoothfall(1.5 / (radius * scale), -1.5 / (radius * scale), pocket);
        albedo = mix(albedo, pocketAlbedo, inside);
        slope = mix(slope, float2(0), inside);
        specMask = mix(specMask, 0.1, inside);
    }

    float3 n = normalize(float3(-slope, 1.0));
    return half4(half(saturate(albedo / 2.5)), half(n.x * 0.5 + 0.5), half(n.y * 0.5 + 0.5), half(specMask));
}

// ---------------------------------------------------------------------------------------------------------------
// Every frame.

fragment half4 visorFragment(VisorVertexOut in [[stage_in]], constant VisorUniforms& u [[buffer(0)]],
                             texture2d<half> plate [[texture(0)]]) {
    // Mirrored: the squash pulls the screen's edge past the baked plate, and the grain reflects seamlessly there.
    constexpr sampler linear(filter::linear, address::mirrored_repeat);
    float scale = u.frame.w;
    float2 position = in.position.xy / scale;
    float2 center = u.frame.xy;
    float radius = u.frame.z;
    float zoom = u.camera.x;
    float doorAngle = u.camera.y * 0.0174533;
    float pop = u.camera.z;
    float finish = u.camera.w;
    float2 tilt = u.light.xy;
    float dissolve = u.light.w;
    float alpha = u.misc.y;
    float swing = saturate(u.camera.y / 105.0);

    Studio studio;
    studio.finish = finish;
    studio.key = normalize(float3(-0.58 + tilt.x * 0.35, -0.68 + tilt.y * 0.3, 0.62));

    float2 s = (position - center) / (radius * zoom);
    float pixel = 1.0 / (radius * zoom * scale);
    float3 eye = float3(0, 0, eyeDistance);
    float3 dir = normalize(float3(s, 0) - eye);
    float3 view = -dir;
    float r = length(s);

    Door door = doorPose(doorAngle);
    Clip clip = clipPose(pop);

    half3 color;

    // 1. The door, only inside its projected bounds.
    DoorHit hit;
    hit.part = 0;
    if (all(s >= u.door.xy) && all(s <= u.door.zw)) hit = traceDoor(eye, dir, door);

    if (hit.part != 0) {
        float cavity = u.power.z * (1.0 - swing);
        color = shadeGlass(hit, view, door, studio, u, pixel, 1.0 - max(pop, 0.0) * 0.6, cavity);
        if (swing < 0.02) color *= half(1.0 - clipShadow(s, clip, studio.key) * 0.85);
        if (hit.part != 3) {
            float edge = smoothfall(glassRadius, glassRadius - pixel * 2.0, length(hit.local.xy));
            color = mix(half3(0.0015h), color, half(edge));
        }
    } else if (r < glassRadius) {
        // 2. Open aperture: the app shows through, darkened by the cavity wall and the door's shadow, behind an
        //    optical depth of field. The camera focuses on the hardware first: the app is blurred by the veil beneath
        //    the hatch, with a faint smoke toward the rim, and the lens racks onto it as the camera lands.
        float edge = r / glassRadius;
        float feather = smoothstep(glassRadius - 0.22, glassRadius, r);
        float wall = feather * feather * 0.6 * (1.0 - smoothstep(0.0, 1.0, zoom - 1.0) * 0.6);
        float shade = wall;
        if (doorAngle > 0.001) shade = max(shade, doorShadow(float3(s, -0.09), studio.key, door));
        shade = max(shade, clipShadow(s, clip, studio.key) * 0.6);
        float blur = 1.0 - u.power.y;
        float haze = blur * blur * (0.02 + 0.12 * smoothstep(0.55, 1.0, edge));
        shade *= 1.0 - dissolve;
        haze *= 1.0 - dissolve;
        // Premultiplied: a faint cool smoke over the app, under the black of the shade.
        float a = 1.0 - (1.0 - shade) * (1.0 - haze);
        half3 frost = groundLinear * 2.2h * half(haze * (1.0 - shade));
        return half4(frost * half(alpha), half(a * alpha));
    } else {
        // 3. Faceplate and bezel: the baked surface, lit by the moving softbox.
        float2 uvPlate = (s * radius + center) / u.viewport.xy;
        half4 t = plate.sample(linear, uvPlate);
        Finish look = finishFor(finish);
        float albedo = float(t.r) * 2.5;
        float2 nxy = float2(t.gb) * 2.0 - 1.0;
        float3 n = float3(nxy, sqrt(saturate(1.0 - dot(nxy, nxy))));
        float3 p = float3(s, 0.0);
        float3 v = normalize(eye - p);
        float3 keyPos = float3(-2.4 + tilt.x * 1.2, -3.0 + tilt.y * 1.0, 3.4);
        float3 l = normalize(keyPos - p);
        float2 keySpot = float2(-2.1 + tilt.x * 1.4, -2.7 + tilt.y * 1.2);
        float key = exp(-length(s - keySpot) / 2.6);
        float shadeTerm = saturate(dot(n, l)) / max(l.z, 0.25);
        float3 h = normalize(l + v);
        float nh = saturate(dot(n, h));
        float nh2 = nh * nh, nh4 = nh2 * nh2, nh8 = nh4 * nh4, nh16 = nh8 * nh8;
        float satin = nh16 * nh8 * 0.7 + nh4 * nh2 * 0.12;
        color = mix(look.low, look.high, half(key)) * half(albedo * shadeTerm)
              + look.spec * half(satin * float(t.a) * (0.35 + 0.65 * key) * look.sheen);
        if (u.viewport.z > 1.5) {
            float edge = s.y < 0.0 ? center.y : u.viewport.y - center.y;
            color = radioHousing(s, color, look, finish, keyPos, key, pixel, edge / radius);
        } else if (u.viewport.z > 0.5) {
            color = straps(s, color, look, finish, eye, keyPos, key, pixel);
        }

        float2 lightDir = normalize(studio.key.xy);
        if (r < 0.93) {
            // A crisp machined catch-light on the lip's outer edge, strongest toward the softbox.
            float toward = dot(s / max(r, 1e-4), lightDir);
            float x1 = (r - 0.905) / 0.0035, x2 = (r - 0.879) / 0.003;
            float3 lip = float3(0.42, 0.44, 0.5) * exp(-x1 * x1) * (0.2 + 0.8 * smoothstep(0.0, 1.0, toward)) * 0.7;
            lip += float3(0.22, 0.24, 0.27) * exp(-x2 * x2) * smoothstep(-0.2, 1.0, -toward) * 0.35;
            color += half3(lip * (finish > 0.5 ? 0.6 : 1.0));
            // Cavity light from the eyes bleeding onto the inner lip.
            color += half3(0.03h, 0.4h, 0.12h) * half(u.power.z * (1.0 - swing) * exp(-(r - glassRadius) / 0.03) * 0.012);
        }
        float ro = length(s - float2(0.012, 0.014));
        if (ro > 0.985 && ro < 1.02) {
            // Plate edge into the chamfer: a hairline highlight on the side that faces away from the light.
            float toward = dot((s - float2(0.012, 0.014)) / ro, lightDir);
            float x = (ro - 1.002) / 0.004;
            float lip = exp(-x * x);
            color += look.spec * half(lip * smoothstep(0.0, 1.0, -toward) * 2.4);
            color *= half(1.0 - lip * smoothstep(0.0, 1.0, toward) * 0.5);
        }
        color *= half(1.0 - clipShadow(s, clip, studio.key));
        if (doorAngle > 0.001) color *= half(1.0 - doorShadow(float3(s, 0.0), studio.key, door) * 0.9);
        float2 toClip = s - clip.center;
        if (dot(toClip, toClip) < 0.16) {
            // The orange clip warms the bezel around it.
            color += half3(1.0h, 0.3h, 0.05h) * half(exp(-length(toClip) / 0.07) * 0.012 * (finish > 0.5 ? 0.4 : 1.0));
        }
    }

    // 4. Clip on top, only inside its bounds.
    float2 toClip = s - clip.center;
    if (dot(toClip, toClip) < 0.13) {
        float2 cp = clipLocal(s, clip);
        float cd = sdRoundBox(cp, clipHalf, clipCorner);
        float clipMask = smoothfall(pixel, -pixel, cd);
        if (clipMask > 0.0) {
            float2 q = cp;
            float bevel = 0.032;
            float inside = -cd;
            float bevelT = saturate(inside / bevel);
            float2 grad = float2(sdRoundBox(q + float2(0.001, 0), clipHalf, clipCorner) - sdRoundBox(q - float2(0.001, 0), clipHalf, clipCorner),
                                 sdRoundBox(q + float2(0, 0.001), clipHalf, clipCorner) - sdRoundBox(q - float2(0, 0.001), clipHalf, clipCorner)) / 0.002;
            float edgeSlope = (1.0 - smoothstep(0.0, 1.0, bevelT)) * 1.4;
            float2 nl = grad * edgeSlope;
            // Five satin-molded ridges across the outer half, running tangentially.
            float ridgeZone = smoothfall(0.13, 0.108, abs(q.y)) * step(-0.02, q.x) * step(q.x, 0.13);
            float rx = (q.x + 0.02) / 0.03;
            float cellX = fract(rx) - 0.5;
            float ridgeIndex = floor(rx);
            float onRidge = ridgeZone * step(0.0, ridgeIndex) * step(ridgeIndex, 4.0);
            float bar = onRidge * smoothfall(0.34, 0.24, abs(cellX));
            float wallR = onRidge * smoothstep(0.18, 0.26, abs(cellX)) * smoothfall(0.4, 0.3, abs(cellX));
            nl.x += wallR * sign(cellX) * 2.4;
            float3 nLocal = normalize(float3(nl, 1.0));
            float2 nl2 = nLocal.x * clip.radial + nLocal.y * clip.tangent;
            float3 n = normalize(float3(nl2 + clip.radial * sin(clip.tilt) * nLocal.z, nLocal.z * cos(clip.tilt)));
            float3 p = float3(s, clip.lift);
            float3 v = normalize(eye - p);
            float3 l = studio.key;
            float3 h = normalize(l + v);
            float3 orange = float3(1.0, 0.1221, 0.0052);    // #FF6210 in linear light
            float diff = saturate(dot(n, l));
            float wrap = saturate((dot(n, l) + 0.4) / 1.4);
            float nh = saturate(dot(n, h));
            float nh2 = nh * nh, nh4 = nh2 * nh2, nh8 = nh4 * nh4, nh16 = nh8 * nh8;
            float spec = nh16 * nh8 * nh4 * 0.55 + nh4 * nh2 * 0.08;
            float3 c = orange * (0.16 + diff * 1.35 + wrap * 0.4);
            c += float3(1.0, 0.8, 0.65) * spec;
            c += environment(reflect(-v, n), studio, 9.0) * 0.02;
            c *= 1.0 - (onRidge - bar) * 0.42;
            c += orange * bar * (1.0 - wallR) * 0.12;
            c *= 0.7 + 0.3 * smoothstep(0.0, 0.07, inside + 0.02);
            c *= 1.0 + (hash(floor(q * 900.0)) - 0.5) * 0.06;
            c *= smoothstep(0.0, 0.006, inside) * 0.5 + 0.5;
            color = mix(color, half3(c), half(clipMask));
        }
    }

    color = shoulder(color);
    return half4(color * half(alpha), half(alpha));
}

// The focus pull: the hatch, blurred at half size, laid back over the screen. Already premultiplied.
fragment half4 visorComposite(VisorVertexOut in [[stage_in]], constant float2& size [[buffer(0)]],
                              texture2d<half> blurred [[texture(0)]]) {
    constexpr sampler linear(filter::linear, address::clamp_to_edge);
    return blurred.sample(linear, in.position.xy / size);
}
