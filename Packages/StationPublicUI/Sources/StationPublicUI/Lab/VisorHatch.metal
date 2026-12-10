// The Visor Hatch Lab's whole hardware shell in one analytic pass: brushed faceplate, machined bezel, latch pocket,
// the orange clip, and the hinged glass door ray-traced in 3D with its CRT face. Everything is in object units where
// the bezel's outer edge has radius 1, so the camera zoom stays sharp at any scale.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace visor {

constant float glassRadius = 0.865;
constant float doorThickness = 0.05;
constant float eyeDistance = 6.0;
constant float clipAngle = -0.785398;   // 1:30 on the dial, y points down
constant float clipRadius = 0.955;
constant float2 clipHalf = float2(0.172, 0.172);
constant float clipCorner = 0.05;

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

// Brushed grain: long streaks along `along`, packed tight across it. Returns roughly -0.5...0.5.
float brushed(float along, float across) {
    float fine = noise(float2(along * 0.035, across * 2.6)) - 0.5;
    float streak = noise(float2(along * 0.008, across * 0.9)) - 0.5;
    float hair = hash(float2(floor(across * 3.0), floor(along * 0.004))) - 0.5;
    return fine * 0.55 + streak * 0.3 + hair * 0.25;
}

float3 srgbToLinear(float3 c) { return pow(c, 2.2); }

float3 tonemap(float3 c) {
    c = (c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14);
    return pow(saturate(c), 1.0 / 2.2);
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

float2x2 rot(float a) { float c = cos(a), s = sin(a); return float2x2(float2(c, s), float2(-s, c)); }

struct Studio {
    float3 key;      // direction toward the softbox
    float finish;    // 0 dark titanium, 1 light aluminum
};

// The studio the hardware reflects: a big top-left softbox, a thin right strip, a warm low bounce card, dark floor.
float3 environment(float3 r, Studio studio, float boxGain = 9.0) {
    float3 k = studio.key;
    float3 u = normalize(cross(k, float3(0, 0, 1) + float3(0.0001, 0, 0)));
    float3 v = cross(u, k);
    float c = dot(r, k);
    float3 color = float3(0.0);
    if (c > 0.0) {
        float2 q = float2(dot(r, u), dot(r, v)) / c;
        float box = smoothstep(1.05, 0.55, abs(q.x)) * smoothstep(0.75, 0.35, abs(q.y));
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

float fresnel(float cosTheta, float f0) { return f0 + (1.0 - f0) * pow(1.0 - saturate(cosTheta), 5.0); }

// Anisotropic sheen for brushed metal (Kajiya-Kay on the grain tangent).
float sheen(float3 t, float3 l, float3 v, float power) {
    float3 h = normalize(l + v);
    float th = dot(t, h);
    return pow(sqrt(saturate(1.0 - th * th)), power);
}

// ---------------------------------------------------------------------------------------------------------------
// Faceplate and bezel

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
        float fall = smoothstep(1.0, 0.8, x);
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

Clip clipPose(float pop) {
    Clip c;
    c.radial = float2(cos(clipAngle), sin(clipAngle));
    c.tangent = float2(-c.radial.y, c.radial.x);
    c.center = c.radial * (clipRadius + 0.2 * pop);
    c.lift = 0.035 + 0.09 * pop;
    c.tilt = 0.5 * pop;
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
// The CRT face

struct Face {
    float4 power;    // ignite, expand, level, blink
    float4 mood;     // from, to, blend, time
    float2 gaze;
    float glance;
};

float eyeRing(float2 p, float2 ab, float stroke) { return abs(sdEllipse(p, ab)) - stroke; }

float eyeShape(float2 p, int mood, float side, float time) {
    float2 ab = float2(0.232, 0.276);
    float stroke = 0.052;
    if (mood == 1) {          // happy ^ ^
        p.y -= 0.05;
        float2 arc = float2(0.215, 0.2);
        if (p.y > 0.0) {
            float2 end = float2(arc.x, 0.0);
            return min(length(p - end), length(p + end)) - stroke;
        }
        return eyeRing(p, arc, stroke);
    }
    if (mood == 2) {          // curious: one eye wide, the other narrowed and lifted
        if (side < 0.0) return eyeRing(p, ab * float2(1.1, 1.12), stroke);
        p.y += 0.03;
        return eyeRing(p, ab * float2(0.95, 0.62), stroke);
    }
    if (mood == 3) {          // loading: the ring runs as a comet
        float ring = eyeRing(p, ab, stroke);
        float a = atan2(p.y / ab.y, p.x / ab.x);
        float head = fract((a + time * 5.2 * side) / 6.2831853);
        float gap = smoothstep(0.62, 0.7, head);
        return ring + gap * 0.2;
    }
    if (mood == 4) {          // sleep: lids down
        p.y -= 0.03;
        float2 q = p;
        q.y -= 0.12 * (q.x * q.x / 0.04 - 0.5) * 0.25;
        return sdRoundBox(q, float2(0.17, 0.0), stroke);
    }
    return eyeRing(p, ab, stroke);
}

// Phosphor emission in linear light at door-local uv (radius 1 is the glass edge).
float3 phosphor(float2 uv, Face face, float pointsPerUnit, float pixel) {
    float r2 = dot(uv, uv);
    float2 b = uv * (1.0 + 0.075 * r2);         // the tube's barrel
    float ignite = face.power.x, expand = face.power.y, level = face.power.z, blink = face.power.w;
    if (level <= 0.001) return float3(0);

    float2 look = mix(face.gaze * 0.13, float2(0.12, -0.13), face.glance);
    float3 lime = float3(0.55, 1.0, 0.147);
    float3 hot = float3(0.855, 1.0, 0.39);
    float3 emerald = float3(0.03, 0.85, 0.2);

    float squash = max(expand, 0.015) * mix(1.0, 0.08, blink);
    float best = 1e3;
    float mid = 1e3;
    int from = int(face.mood.x + 0.5), to = int(face.mood.y + 0.5);
    for (int i = 0; i < 2; i++) {
        float side = i == 0 ? -1.0 : 1.0;
        float2 center = float2(side * 0.465, -0.05) + look;
        float2 p = b - center;
        p.y /= squash;
        p.x /= mix(1.0, 1.08, blink);
        float d = mix(eyeShape(p, from, side, face.mood.w), eyeShape(p, to, side, face.mood.w), face.mood.z);
        d *= mix(1.0, squash, 0.75);
        best = min(best, d);
        mid = min(mid, d + 0.052);
    }
    float aa = pixel * 1.5;
    float core = smoothstep(aa, -aa, best);
    float heat = smoothstep(0.03, -0.012, mid) * core;
    float dOut = max(best, 0.0);
    float3 light = mix(lime, hot, heat * 0.6) * core * 1.25;
    light += lime * exp(-dOut / 0.009) * 0.55;
    light += mix(lime, emerald, 0.5) * exp(-dOut / 0.03) * 0.16;
    light += emerald * exp(-dOut / 0.09) * 0.035;
    light += emerald * exp(-dOut / 0.3) * 0.008;

    // The ignition beam: a hot horizontal line that unrolls before the field opens.
    float beamWidth = smoothstep(0.0, 1.0, ignite) * 0.95;
    float beam = exp(-abs(b.y) / (0.004 + 0.02 * expand)) * smoothstep(beamWidth + 0.04, beamWidth - 0.1, abs(b.x));
    float beamFade = (1.0 - smoothstep(0.35, 1.0, expand));
    light += mix(hot, float3(0.9, 1.0, 0.8), 0.5) * beam * beamFade * 3.2;
    light += emerald * exp(-abs(b.y) / 0.12) * smoothstep(beamWidth + 0.3, beamWidth - 0.2, abs(b.x)) * beamFade * 0.18 * ignite;
    float dot_ = exp(-length(b) / 0.02) * (1.0 - smoothstep(0.0, 0.4, ignite)) * step(0.001, ignite);
    light += hot * dot_ * 4.0;

    // Velvet scanlines and a whisper of aperture grille, pinned to the glass.
    float pitch = 1.7 / pointsPerUnit;
    float scan = 0.84 + 0.16 * (0.5 + 0.5 * cos(b.y / pitch * 6.2831853));
    float grill = b.x / (1.15 / pointsPerUnit) * 6.2831853;
    float3 triad = 1.0 + 0.07 * float3(cos(grill), cos(grill - 2.094), cos(grill + 2.094));
    float vignette = smoothstep(1.02, 0.55, length(b));
    return light * scan * triad * level * vignette;
}

// ---------------------------------------------------------------------------------------------------------------
// The hinged door

struct DoorHit {
    float t;
    float3 position;
    float3 local;     // door space: x along the face, y down, z out of the face
    int part;         // 0 none, 1 front, 2 back, 3 edge
};

struct Door {
    float3 hinge;
    float3 axisX;
    float3 normal;
    float3 center;
};

Door doorPose(float angle) {
    Door d;
    d.hinge = float3(-glassRadius, 0, -doorThickness * 0.5);
    d.axisX = float3(cos(angle), 0, sin(angle));
    d.normal = float3(-sin(angle), 0, cos(angle));
    d.center = d.hinge + d.axisX * glassRadius;
    return d;
}

DoorHit traceDoor(float3 origin, float3 dir, Door door) {
    float3 o = origin - door.center;
    float3 ol = float3(dot(o, door.axisX), o.y, dot(o, door.normal));
    float3 dl = float3(dot(dir, door.axisX), dir.y, dot(dir, door.normal));
    DoorHit hit; hit.t = 1e9; hit.part = 0;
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
    if (hit.part != 0) hit.position = origin + dir * hit.t;
    return hit;
}

float doorShadow(float3 point, float3 key, Door door) {
    DoorHit h = traceDoor(point, key, door);
    float3 o = point - door.center;
    float3 ol = float3(dot(o, door.axisX), o.y, dot(o, door.normal));
    float3 dl = float3(dot(key, door.axisX), key.y, dot(key, door.normal));
    if (abs(dl.z) < 1e-4) return h.part != 0 ? 0.6 : 0.0;
    float t = -ol.z / dl.z;
    if (t <= 0.0) return 0.0;
    float2 p = (ol + dl * t).xy;
    float soft = 0.05 + t * 0.12;
    return (1.0 - smoothstep(glassRadius - soft, glassRadius + soft, length(p))) * 0.62;
}

float3 shadeGlass(DoorHit hit, float3 view, Door door, Studio studio, Face face, float pointsPerUnit, float pixel,
                  float clipLight, float cavityLight) {
    float2 uv = hit.local.xy / glassRadius;
    float r = length(uv);
    if (hit.part == 3) {
        float3 n = normalize(door.axisX * hit.local.x + float3(0, hit.local.y, 0));
        float3 refl = reflect(-view, n);
        return float3(0.02, 0.022, 0.026) + environment(refl, studio) * 0.06;
    }
    float facing = hit.part == 1 ? 1.0 : -1.0;
    float dome = 0.42 * smoothstep(0.35, 1.0, r) + 0.12 * r;
    float3 nLocal = normalize(float3(uv * dome * facing, 1.0));
    float3 n = normalize(door.axisX * nLocal.x + float3(0, nLocal.y, 0) + door.normal * nLocal.z * facing);
    float cosV = abs(dot(n, view));
    float3 refl = reflect(-view, n);
    float f = fresnel(cosV, 0.05);

    float3 deep = srgbToLinear(float3(0.027, 0.039, 0.063));
    float3 shallow = srgbToLinear(float3(0.078, 0.11, 0.169));
    float3 body = mix(shallow, deep, smoothstep(-0.6, 0.9, uv.x * 0.6 + uv.y * 0.8));
    body *= 0.75 + 0.25 * smoothstep(1.0, 0.4, r);
    float3 color = body * 0.6;

    float3 glow = phosphor(uv, face, pointsPerUnit, pixel) * (hit.part == 1 ? 1.0 : 0.25);
    color += glow * float3(0.92, 0.96, 0.95);
    color += float3(0.01, 0.2, 0.07) * cavityLight * smoothstep(1.0, 0.2, r) * 0.012;

    color = color * (1.0 - f) + environment(refl, studio, 4.2) * f;

    // Two concentric Fresnel rims where the dome's step catches the softbox.
    float2 lightDir = normalize(studio.key.xy);
    float toward = dot(normalize(uv + 1e-4), lightDir);
    float rim1 = exp(-pow((r - 0.975) / 0.012, 2.0));
    float rim2 = exp(-pow((r - 0.925) / 0.008, 2.0));
    float rimLight = 0.12 + 0.88 * smoothstep(-0.1, 0.9, toward);
    color += float3(0.75, 0.8, 0.9) * rim1 * rimLight * 0.55;
    color += float3(0.6, 0.66, 0.78) * rim2 * (0.15 + 0.45 * smoothstep(0.0, 1.0, toward)) * 0.45;
    color += float3(0.5, 0.42, 0.36) * rim1 * smoothstep(0.3, 1.0, -toward) * 0.18;
    color *= 1.0 - 0.6 * smoothstep(0.985, 1.0, r);

    // The clip's warm spill on the glass beside it.
    float2 clipDir = float2(cos(clipAngle), sin(clipAngle));
    float near = exp(-length(uv - clipDir * 0.9) / 0.2);
    color += float3(1.0, 0.28, 0.04) * near * clipLight * 0.02;
    float lowWarm = exp(-length(uv - float2(0.55, 0.55)) / 0.3) * 0.006;
    color += float3(1.0, 0.35, 0.08) * lowWarm;
    return color;
}

} // namespace visor

using namespace visor;

[[stitchable]] half4 visorHatch(float2 position, half4 tint, float4 frame, float4 camera, float4 power, float4 mood,
                                float4 motion, float4 light) {
    float2 center = frame.xy;
    float radius = frame.z;           // points from the aperture center to the bezel's outer edge
    float scale = frame.w;            // pixels per point
    float zoom = camera.x;
    float doorAngle = camera.y * 0.0174533;
    float pop = camera.z;
    float finish = camera.w;
    Face face;
    face.power = power;
    face.mood = mood;
    face.gaze = motion.xy;
    face.glance = motion.z;
    float fade = motion.w;
    Studio studio;
    studio.finish = finish;
    studio.key = normalize(float3(-0.58 + light.x * 0.35, -0.68 + light.y * 0.3, 0.62));

    float2 s = (position - center) / (radius * zoom);
    float pixel = 1.0 / (radius * zoom * scale);
    float pointsPerUnit = radius * zoom;
    float3 eye = float3(0, 0, eyeDistance);
    float3 dir = normalize(float3(s, 0) - eye);
    float3 view = -dir;

    Door door = doorPose(doorAngle);
    Clip rest = clipPose(0.0);
    Clip clip = clipPose(pop);
    float swing = saturate(camera.y / 105.0);

    // 1. The clip, nearest the camera.
    float2 cp = clipLocal(s, clip);
    float cd = sdRoundBox(cp, clipHalf, clipCorner);
    float clipMask = smoothstep(pixel, -pixel, cd);

    float3 color;
    float alpha = 1.0;

    // 2. The door.
    DoorHit hit = traceDoor(eye, dir, door);
    float clipLightOnGlass = 1.0 - pop * 0.6;
    if (hit.part != 0) {
        float cavity = power.z * (1.0 - swing);
        color = shadeGlass(hit, view, door, studio, face, pointsPerUnit, pixel, clipLightOnGlass, cavity);
        if (swing < 0.02) color *= 1.0 - clipShadow(s, clip, studio.key) * 0.85;
        if (hit.part != 3) {
            float edge = smoothstep(glassRadius, glassRadius - pixel * 2.0, length(hit.local.xy));
            color = mix(float3(0.0015), color, edge);
        }
    } else {
        float r = length(s);
        if (r < glassRadius) {
            // Open aperture: Today shows through, darkened by the cavity wall and the door's shadow.
            float wall = smoothstep(glassRadius - 0.16, glassRadius, r) * 0.55 * (1.0 - smoothstep(0.0, 1.0, zoom - 1.0) * 0.6);
            float shade = max(wall, doorShadow(float3(s, -0.09), studio.key, door));
            shade = max(shade, clipShadow(s, clip, studio.key) * 0.6);
            half4 out = half4(0, 0, 0, half(shade));
            return out * half(fade);
        }
        // 3. Faceplate and bezel.
        Bezel b = bezel(s);
        float3 n = normalize(float3(-b.slope, 1.0));
        float3 p = float3(s, b.height);
        float3 v = normalize(eye - p);
        float3 keyPos = float3(-2.4 + light.x * 1.2, -3.0 + light.y * 1.0, 3.4);
        float3 l = normalize(keyPos - p);

        float2 sp = s * radius;  // object space in points, for grain that scales with the object
        float grain;
        float3 tangent;
        if (b.zone == 0) {
            grain = brushed(sp.x, sp.y);
            tangent = float3(1, 0, 0);
        } else {
            float rr = length(sp);
            float ang = atan2(sp.y, sp.x);
            grain = brushed(ang * 140.0, rr * 1.6);
            float2 t2 = normalize(float2(-s.y, s.x) + 1e-5);
            tangent = float3(t2, 0);
        }
        n = normalize(n + float3(0, grain * 0.04, 0));

        // Studio tone for a flat patch here, read off the reference photographs; tilted faces scale by n.l.
        float2 keySpot = float2(-2.1 + light.x * 1.4, -2.7 + light.y * 1.2);
        float key = exp(-length(s - keySpot) / 2.6);
        bool anodized = b.zone >= 2;
        float tone = finish < 0.5 ? mix(0.014, 0.085, key) : mix(0.42, 1.25, key);
        float3 tint = finish < 0.5 ? float3(0.96, 0.98, 1.03) : float3(0.97, 0.98, 1.0);
        if (anodized) { tone = finish < 0.5 ? 0.004 + 0.006 * key : 0.012 + 0.02 * key; }
        float3 flatN = float3(0, 0, 1);
        float shade = saturate(dot(n, l)) / max(dot(flatN, l), 0.25);
        float spec = sheen(tangent, l, v, 22.0) * key;
        float3 specColor = tint * (finish < 0.5 ? 0.05 : 0.22) * (anodized ? 0.4 : 1.0);
        color = tint * tone * shade * (1.0 + grain * (finish < 0.5 ? 0.3 : 0.16)) + specColor * spec * (1.0 + grain * 0.8);
        color += environment(reflect(-v, n), studio, 1.0) * (anodized ? 0.004 : 0.01) * shade;

        // Occlusion in the bezel's inside corners.
        float rr = length(s);
        if (b.zone == 1) color *= 0.4 + 0.6 * smoothstep(0.915, 0.985, length(s - float2(0.012, 0.014)));
        if (b.zone == 2) color *= 0.45;
        if (b.zone == 4) color = float3(0.0015);
        if (b.zone == 3) {
            // A crisp machined catch-light on the lip's outer edge, strongest toward the softbox.
            float2 lightDir = normalize(studio.key.xy);
            float toward = dot(s / max(rr, 1e-4), lightDir);
            float edge = exp(-pow((rr - 0.905) / 0.0035, 2.0));
            color += float3(0.55, 0.57, 0.62) * edge * (0.2 + 0.8 * smoothstep(0.0, 1.0, toward)) * 0.7;
            float inner = exp(-pow((rr - 0.879) / 0.003, 2.0));
            color += float3(0.3, 0.32, 0.36) * inner * smoothstep(-0.2, 1.0, -toward) * 0.35;
        }
        if (b.zone == 0) {
            // Plate edge into the chamfer: a hairline highlight on the side that faces the light.
            float ro = length(s - float2(0.012, 0.014));
            float2 lightDir = normalize(studio.key.xy);
            float toward = dot((s - float2(0.012, 0.014)) / ro, lightDir);
            float lip = exp(-pow((ro - 1.002) / 0.004, 2.0));
            color += specColor * lip * smoothstep(0.0, 1.0, -toward) * 1.2;
            color *= 1.0 - lip * smoothstep(0.0, 1.0, toward) * 0.5;
            // Faint contact shadow the recess pulls onto the plate around the rim.
            color *= 1.0 - 0.18 * exp(-(ro - 1.0) / 0.02) * (finish > 0.5 ? 1.0 : 0.4);
        }

        // Latch pocket, opened up as the clip lifts away.
        float pocket = pocketShape(s, rest);
        if (pocket < 0.0 && rr > glassRadius) {
            float depth = smoothstep(0.0, -0.05, pocket);
            float2 local = float2(dot(s - rest.center, rest.radial), dot(s - rest.center, rest.tangent));
            float3 pocketColor = float3(0.004, 0.0042, 0.005) * (0.5 + 0.5 * depth);
            float wallLit = smoothstep(-0.03, 0.0, pocket) * smoothstep(-0.3, 0.6, dot(normalize(local + 1e-4), float2(0.7, 0.7)));
            pocketColor += float3(0.06, 0.062, 0.07) * wallLit;
            float pin = smoothstep(0.012, 0.006, abs(local.x + 0.03)) * smoothstep(0.07, 0.06, abs(local.y));
            pocketColor += float3(0.18, 0.18, 0.2) * pin * (0.55 + 0.45 * smoothstep(0.012, -0.012, local.x + 0.03));
            color = mix(color, pocketColor, smoothstep(pixel, -pixel, pocket));
        }

        color *= 1.0 - clipShadow(s, clip, studio.key);
        color *= 1.0 - doorShadow(p, studio.key, door) * 0.9;
        // The orange clip warms the bezel around it.
        color += float3(1.0, 0.3, 0.05) * exp(-length(s - clip.center) / 0.07) * 0.012 * (finish > 0.5 ? 0.4 : 1.0);
        // Cavity light from the eyes bleeding onto the inner lip.
        if (b.zone >= 2) color += float3(0.03, 0.4, 0.12) * power.z * (1.0 - swing) * exp(-(rr - glassRadius) / 0.03) * 0.012;
    }

    // 4. Clip on top.
    if (clipMask > 0.0) {
        float2 q = cp;
        float bevel = 0.032;
        float inside = -cd;
        float bevelT = saturate(inside / bevel);
        float2 grad = float2(sdRoundBox(q + float2(0.001, 0), clipHalf, clipCorner) - sdRoundBox(q - float2(0.001, 0), clipHalf, clipCorner),
                             sdRoundBox(q + float2(0, 0.001), clipHalf, clipCorner) - sdRoundBox(q - float2(0, 0.001), clipHalf, clipCorner)) / 0.002;
        float edgeSlope = (1.0 - smoothstep(0.0, 1.0, bevelT)) * 1.4;
        float2 nl = grad * edgeSlope;   // outward-facing bevel tilts the normal outward
        // Five ridges across the outer half, running tangentially.
        float ridgeZone = smoothstep(0.13, 0.108, abs(q.y)) * step(-0.02, q.x) * step(q.x, 0.13);
        float pitch = 0.03;
        float rx = (q.x + 0.02) / pitch;
        float cell = fract(rx) - 0.5;
        float ridgeIndex = floor(rx);
        float onRidge = ridgeZone * step(0.0, ridgeIndex) * step(ridgeIndex, 4.0);
        float bar = onRidge * smoothstep(0.34, 0.24, abs(cell));
        float wall = onRidge * smoothstep(0.18, 0.26, abs(cell)) * smoothstep(0.4, 0.3, abs(cell));
        nl.x += wall * sign(cell) * 2.4;
        float3 nLocal = normalize(float3(nl, 1.0));
        float2 nl2 = nLocal.x * clip.radial + nLocal.y * clip.tangent;
        float tilt = clip.tilt;
        float3 n = normalize(float3(nl2 + clip.radial * sin(tilt) * nLocal.z, nLocal.z * cos(tilt)));
        float3 p = float3(s, clip.lift);
        float3 v = normalize(eye - p);
        float3 l = studio.key;
        float3 h = normalize(l + v);
        float3 orange = srgbToLinear(float3(1.0, 0.384, 0.063));
        float diff = saturate(dot(n, l));
        float wrap = saturate((dot(n, l) + 0.4) / 1.4);
        float spec = pow(saturate(dot(n, h)), 28.0) * 0.55 + pow(saturate(dot(n, h)), 6.0) * 0.08;
        float3 c = orange * (0.16 + diff * 1.35 + wrap * 0.4);
        c += float3(1.0, 0.8, 0.65) * spec;
        c += environment(reflect(-v, n), studio) * 0.02;
        // Ridge crests catch light; troughs fall into shade.
        c *= 1.0 - (onRidge - bar) * 0.42;
        c += orange * bar * (1.0 - wall) * 0.12;
        float ao = smoothstep(-0.0, 0.07, inside + 0.02);
        c *= 0.7 + 0.3 * ao;
        // Satin micro-texture.
        c *= 1.0 + (noise(q * 900.0) - 0.5) * 0.06;
        // A dark seam where the clip meets the edge.
        c *= smoothstep(-0.0, 0.006, inside) * 0.5 + 0.5;
        color = mix(color, c, clipMask);
    }

    color = tonemap(color * 1.0);
    return half4(half3(color) * half(alpha), half(alpha)) * half(fade);
}
