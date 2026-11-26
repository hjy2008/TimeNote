#version 460 core
#include <flutter/runtime_effect.glsl>

// ── 真实背景折射着色器 ──
// 采样离屏捕获的背景纹理（uTexture），按圆角玻璃的表面法线偏移 UV，
// 实现边缘放大/扭曲的「真实折射」效果；再叠加边缘高光与顶部光晕。
//
// uniform 浮点槽位（与 Dart setFloat 顺序严格一致）:
//   0,1  uSize(卡片逻辑尺寸)   2 uRadius
//   3,4  uOrigin(卡片全局原点) 5,6 uBgOrigin(背景图全局原点)
//   7,8  uBgSize(背景逻辑尺寸) 9 uRefract(折射强度px)
//   10,11,12 uTint             13 uTime
// sampler0: uTexture(背景纹理)

uniform vec2  uSize;
uniform float uRadius;
uniform vec2  uOrigin;
uniform vec2  uBgOrigin;
uniform vec2  uBgSize;
uniform float uRefract;
uniform vec3  uTint;
uniform float uTime;
uniform sampler2D uTexture;

out vec4 fragColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 p    = frag - 0.5 * uSize;
    vec2 halfSize = 0.5 * uSize;
    vec2 inner = halfSize - vec2(uRadius);

    float d = sdRoundBox(p, inner, uRadius);
    float inside = smoothstep(1.5, -1.5, d);

    // SDF 梯度 => 表面法线（边缘处朝外，模拟圆角玻璃的弧面）
    float e = 1.0;
    float dx = sdRoundBox(p + vec2(e, 0.0), inner, uRadius)
             - sdRoundBox(p - vec2(e, 0.0), inner, uRadius);
    float dy = sdRoundBox(p + vec2(0.0, e), inner, uRadius)
             - sdRoundBox(p - vec2(0.0, e), inner, uRadius);
    vec2 nrm = normalize(vec2(dx, dy) + vec2(1e-5));

    // 越靠近边缘折射越强
    float edgeFactor = 1.0 - smoothstep(0.0, uRadius * 1.25, max(-d, 0.0));
    vec2 offset = nrm * edgeFactor * uRefract;

    // 映射到背景纹理 UV
    vec2 globalPx = uOrigin + frag + offset;
    vec2 uv = (globalPx - uBgOrigin) / max(uBgSize, vec2(1.0));
    uv = clamp(uv, vec2(0.0), vec2(1.0));

    vec3 bg = texture(uTexture, uv).rgb;

    // 高光：边缘一圈 + 左上镜面 + 流动光带
    float rim = smoothstep(6.0, 0.0, abs(d)) * inside;
    vec2 uvn = frag / uSize;
    float spec = pow(clamp(1.0 - distance(uvn, vec2(0.16, 0.10)) / 0.85, 0.0, 1.0), 2.2);
    float sheen = pow(clamp(sin((uvn.x * 1.15 + uvn.y) * 7.5 - uTime * 1.6) * 0.5 + 0.5, 0.0, 1.0), 6.0);
    float highlight = rim * 0.55 + spec * 0.22 + sheen * 0.10;

    vec3 col = mix(bg, uTint, 0.10);   // 轻微玻璃染色
    col += vec3(highlight);            // 叠加高光
    // 边缘轻微色散彩边
    col += rim * vec3(0.03, 0.0, 0.05);

    float a = inside;                  // 圆角内不透明，外透明
    fragColor = vec4(col * a, a);      // premultiplied
}
