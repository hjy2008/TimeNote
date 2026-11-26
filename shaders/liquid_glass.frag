#version 460 core
#include <flutter/runtime_effect.glsl>

// ── 液态玻璃着色器（增强版）──
// 叠加在模糊玻璃之上，合成多种光学现象：
//   · 圆角边缘高光（rim）
//   · 菲涅尔内缘辉光（fresnel：越靠边越亮）
//   · 左上镜面反射（spec）+ 顶部光晕（topGlow）
//   · 双层焦散流光（sheen）+ 扫光带（sweep）+ 波纹（ripple）
//   · 边缘色散（RGB 分离）+ 颗粒抖动（grain，消除 banding）

uniform vec2  uSize;       // 0,1
uniform float uTime;       // 2
uniform float uRadius;     // 3
uniform vec3  uTint;       // 4,5,6
uniform float uHighlight;  // 7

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
    vec2 uv   = frag / uSize;
    vec2 p    = frag - 0.5 * uSize;
    vec2 halfSize = 0.5 * uSize;

    float d = sdRoundBox(p, halfSize - vec2(uRadius), uRadius);
    float inside = smoothstep(1.5, -1.5, d);
    float distEdge = max(-d, 0.0);                 // 距边缘的内侧距离
    float fresnel = exp(-distEdge / 9.0) * inside;

    float rim  = smoothstep(6.0, 0.0, abs(d)) * inside;
    float spec = pow(clamp(1.0 - distance(uv, vec2(0.16, 0.10)) / 0.85, 0.0, 1.0), 2.2);
    float topGlow = smoothstep(0.32, 0.0, uv.y) * smoothstep(0.0, 0.5, uv.x * (1.0 - uv.x));

    // 双层焦散流光
    float c1 = sin((uv.x * 1.15 + uv.y) * 7.5 - uTime * 1.6);
    float c2 = sin((uv.x * 0.6 - uv.y * 1.3) * 11.0 + uTime * 1.1);
    float sheen = pow(clamp(c1 * 0.5 + 0.5, 0.0, 1.0), 6.0) * 0.6
                + pow(clamp(c2 * 0.5 + 0.5, 0.0, 1.0), 8.0) * 0.4;

    // 斜向扫光带
    float sweep = pow(clamp(sin((uv.x + uv.y) * 3.0 - uTime * 0.9) * 0.5 + 0.5, 0.0, 1.0), 14.0);

    // 细微波纹（折射扰动）
    float ripple = 0.5 + 0.5 * sin((uv.x + uv.y) * 26.0 + uTime * 0.8);

    // 颗粒抖动（避免渐变 banding）
    float grain = hash21(frag * 0.75) - 0.5;

    float a = (rim * 0.90 + fresnel * 0.25 + spec * 0.30 + topGlow * 0.22
             + sheen * 0.20 + sweep * 0.18 + ripple * 0.03) * uHighlight;
    a = clamp(a, 0.0, 1.0);

    vec3 col = mix(vec3(1.0), uTint, 0.30);
    // 边缘色散：偏冷/偏品红的彩边
    col += rim * vec3(0.06, 0.0, 0.10);
    col -= rim * vec3(0.0, 0.02, 0.0);
    col += grain * 0.02;

    fragColor = vec4(col * a, a);                  // premultiplied
}
