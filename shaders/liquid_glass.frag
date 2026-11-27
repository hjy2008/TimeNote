#version 460 core
#include <flutter/runtime_effect.glsl>

// ── 液态玻璃高光叠加层（非折射模式）──
// 与 glass_refraction.frag 共用同一套法线光学：
// dot(N,-L) 双瓣镜面高光（迎光侧 + 背光侧内壁反射，侧向归零）+ 菲涅尔 + 顶部受光。
//
// 内部不做流动光带 / 扫光 / 波纹：那些是「假的活」，既费每帧重绘，
// 又和真实玻璃的静止质感冲突。玻璃体静止，观感靠背后漂移的背景透出来；
// 交互的「活」由按压凝胶（uPress）提供。
//
// uniform 浮点槽位（与 Dart setFloat 顺序严格一致）:
//   0,1 uSize   2 uRadius   3,4,5 uTint   6 uHighlight
//   7,8 uLightDir(光线传播方向，-L 指向光源)
//   9,10 uPressPos(局部px)  11 uPress(-0.55..1.30)

uniform vec2  uSize;
uniform float uRadius;
uniform vec3  uTint;
uniform float uHighlight;
uniform vec2  uLightDir;
uniform vec2  uPressPos;
uniform float uPress;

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
             - sdRoundBox(p + vec2(0.0, -e), inner, uRadius);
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

    // ── 按压凝胶：按压点玻璃变薄 → 局部提亮，下陷边缘聚一圈光 ──
    // 方向性光晕：亮斑沿光线方向偏置（朝光源一侧更亮），像指尖折射出的光
    vec2 pd = frag - uPressPos;
    float pr = length(pd);
    float R = 0.60 * min(uSize.x, uSize.y);
    float bulge = uPress * exp(-(pr * pr) / max(R * R, 1.0));
    float pressRim = exp(-pow((pr - R * 0.52) / (R * 0.30), 2.0));
    vec2 pdir = pd / max(pr, 1.0);
    float dirSide = clamp(0.5 + 0.5 * dot(pdir, -L), 0.0, 1.0); // 1 = 朝光源
    float gel = max(bulge, 0.0);
    float pressGel = (bulge * 0.24
                    + gel * pressRim * (0.09 + 0.30 * dirSide)
                    + gel * pow(dirSide, 3.0) * 0.18) * inside;

    // 颗粒抖动：静态噪声，打散渐变 banding（无时间维）
    float grain = hash21(frag * 0.75) - 0.5;

    float a = (rimLit * 0.90 + fresnel * 0.22 + topGlow * 0.14) * uHighlight
            + pressGel;
    a = clamp(a, 0.0, 1.0);

    vec3 col = mix(vec3(1.0), uTint, 0.30);
    // 边缘色散（跟随实际亮起的边，不再是一圈固定彩边）
    col += rimLit * vec3(0.06, 0.0, 0.10);
    col -= rimLit * vec3(0.0, 0.02, 0.0);
    col += grain * 0.02;

    fragColor = vec4(col * a, a);   // premultiplied
}
