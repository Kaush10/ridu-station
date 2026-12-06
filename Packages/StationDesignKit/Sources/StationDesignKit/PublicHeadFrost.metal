#include <metal_stdlib>
using namespace metal;

// The inputs are the pixels of an alpha mask. Live instruments stay in the native compositor.
[[ stitchable ]] half4 publicHeadFrostMask(float2 position, half4 color, float band, float strength, float backdrop) {
    float frost = strength * (1.0 - smoothstep(0.0, band, position.y));
    return color * half(backdrop > 0.0 ? frost : 1.0 - frost);
}
