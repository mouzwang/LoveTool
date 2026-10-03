#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

[[visible]] void memoryAtmosphere(realitykit::surface_parameters params) {
    float facing = abs(dot(normalize(params.geometry().normal()), normalize(params.geometry().view_direction())));
    half rim = half(pow(1.0 - facing, 5.0));
    params.surface().set_emissive_color(half3(0.12, 0.5, 1.0) * 1.4h);
    params.surface().set_opacity(rim * 0.35h);
}
