#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

constant float3 kWeights = float3(0.25, 0.5, 0.25);

static half grey(half4 c) { return half(dot(float3(c.rgb), kWeights)); }

/* Swaps red and blue. */
[[ stitchable ]] half4 swapped(float2 position, half4 color) {
    return half4(color.b, color.g, color.r, color.a);
}

// Moves the content `amount` points to the right.
[[ stitchable ]] float2 pushed(float2 position, float amount) {
    return float2(position.x - amount, position.y);
}

// The grey of the pixel mirrored in the layer.
[[ stitchable ]] half4 mirrored(float2 position, SwiftUI::Layer layer, float2 size) {
    half4 c = layer.sample(float2(size.x - position.x, position.y));
    half g = grey(c);
    return half4(g, g, g, c.a);
}

[[ stitchable ]] half4 striped(float2 position, float width, half4 first, half4 second) {
    int stripe = int(floor(position.x / width));
    return (stripe + 4) * 3 % int(2.0) == 0 ? first : second;
}
