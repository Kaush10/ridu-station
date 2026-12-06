#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// One pass of the frost under the head's bar. `edge` is the bar's bottom in the layer's points. Below it a Gaussian
// blur along `axis` runs `band` points deep, widest at the bar and gone at the band's foot, while the content fades
// from nothing at the bar to whole at the foot. `strength` scales both, so the frost comes in as the instrument
// leaves its rest. Run once across, then once down with `fade` set, for a blur that deepens toward the bar.
[[ stitchable ]] half4 publicHeadFrost(float2 position, SwiftUI::Layer layer, float edge, float band, float radius,
                                        float strength, float2 axis, float fade) {
    float below = band > 0.0 ? saturate((position.y - edge) / band) : 1.0;
    float r = radius * strength * (1.0 - below);
    half4 color;
    if (r < 0.25) {
        color = layer.sample(position);
    } else {
        float sigma = r * 0.5;
        float stride = max(1.0, r / 8.0);
        int reach = int(ceil(r / stride));
        half4 sum = half4(0.0);
        float total = 0.0;
        for (int i = -reach; i <= reach; i++) {
            float x = float(i) * stride;
            float weight = exp(-x * x / (2.0 * sigma * sigma));
            sum += layer.sample(position + axis * x) * half(weight);
            total += weight;
        }
        color = sum / half(total);
    }
    float shown = smoothstep(0.0, 1.0, below);
    return color * half(1.0 - fade * strength * (1.0 - shown));
}
