#version 460 core
#include <flutter/runtime_effect.glsl>

// ── 液态玻璃高光叠加层（非折射模式）──
// 与 glass_refraction.frag 共用同一套法线光学：常亮描边改为
// dot(N,-L) 双瓣镜面高光（迎光侧 + 背光侧内壁反射，侧向归零），
// 保留菲涅尔 / 双层焦散流光 / 扫光 / 波纹 / 颗粒，动效权重下调。
//
// uniform 浮点槽位（与 Dart setFloat 顺序严格一致）:
//   0,1 uSize   2 uTime   3 uRadius   4,5,6 uTint   7 uHighlight
//   8,9 uLightDir(光线传播方向，-L 指向光源)

uniform vec2  uSize;
uniform float uTime;
uniform float uRadius;
uniform vec3  uTint;
uniform float uHighlight;
uniform vec2  uLightDir;

out vec4 fragColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

float hash21(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 uv = frag / max(uSize, vec2(1.0));
    vec2 p = frag - 0.5 * uSize;
    vec2 halfSize = 0.5 * uSize;
    // b = 半尺寸（圆角向内收）；写成 halfSize - uRadius 会让小控件整个落在盒外
    vec2 inner = halfSize;

    float d = sdRoundBox(p, inner, uRadius);
    float inside = smoothstep(1.5, -1.5, d);
    float distEdge = max(-d, 0.0);

    // SDF 数值梯度法线
    float e = 1.0;
    float dx = sdRoundBox(p + vec2(e, 0.0), inner, uRadius)
             - sdRoundBox(p - vec2(e, 0.0), inner, uRadius);
    float dy = sdRoundBox(p + vec2(0.0, e), inner, uRadius)
             - sdRoundBox(p - vec2(0.0, e), inner, uRadius);
    vec2 nrm = normalize(vec2(dx, dy) + vec2(1e-5));

    // 法线点光双瓣：整圈亮边的明暗只由 dot(N,-L) 决定
    vec2 L = normalize(uLightDir);
    float facing = dot(nrm, -L);
    float lobeF = pow(max(facing, 0.0), 4.5);
    float lobeB = pow(max(-facing, 0.0), 4.5);
    float hair = clamp(1.0 - abs(d + 1.0) / 2.0, 0.0, 1.0) * inside;
    float rimLit = hair * 0.85 * (lobeF + lobeB);

    float fresnel = exp(-distEdge / 9.0) * inside;
    float topGlow = smoothstep(0.32, 0.0, uv.y) *
                    smoothstep(0.0, 0.5, uv.x * (1.0 - uv.x));

    // 双层焦散流光
    float c1 = sin((uv.x * 1.15 + uv.y) * 7.5 - uTime * 1.6);
    float c2 = sin((uv.x * 0.6 - uv.y * 1.3) * 11.0 + uTime * 1.1);
    float sheen = pow(clamp(c1 * 0.5 + 0.5, 0.0, 1.0), 6.0) * 0.6
                + pow(clamp(c2 * 0.5 + 0.5, 0.0, 1.0), 8.0) * 0.4;

    // 斜向扫光带
    float sweep = pow(clamp(
        sin((uv.x + uv.y) * 3.0 - uTime * 0.9) * 0.5 + 0.5, 0.0, 1.0), 14.0);

    // 细微波纹 / 颗粒抖动（避免渐变 banding）
    float ripple = 0.5 + 0.5 * sin((uv.x + uv.y) * 26.0 + uTime * 0.8);
    float grain = hash21(frag * 0.75) - 0.5;

    float a = (rimLit * 0.90 + fresnel * 0.22 + sheen * 0.18
             + sweep * 0.14 + topGlow * 0.14 + ripple * 0.025) * uHighlight;
    a = clamp(a, 0.0, 1.0);

    vec3 col = mix(vec3(1.0), uTint, 0.30);
    // 边缘色散（跟随实际亮起的边，不再是一圈固定彩边）
    col += rimLit * vec3(0.06, 0.0, 0.10);
    col -= rimLit * vec3(0.0, 0.02, 0.0);
    col += grain * 0.02;

    fragColor = vec4(col * a, a);   // premultiplied
}
