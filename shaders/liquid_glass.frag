#version 460 core
#include <flutter/runtime_effect.glsl>

// ── 液态玻璃着色器 ──
// 在模糊的玻璃层之上叠加：圆角边缘高光 / 左上镜面反射 / 流动光带 / 细微波纹折射感。
// 采用 premultiplied alpha，材质为叠加型高光。

uniform vec2  uSize;       // 0,1  画布逻辑尺寸
uniform float uTime;       // 2    动画时间（秒）
uniform float uRadius;     // 3    圆角半径（px）
uniform vec3  uTint;       // 4,5,6 玻璃色调
uniform float uHighlight;  // 7    高光强度 0..1

out vec4 fragColor;

// 圆角矩形有符号距离场（内部为负）
float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 uv   = frag / uSize;
    vec2 p    = frag - 0.5 * uSize;
    vec2 halfSize = 0.5 * uSize;

    float d = sdRoundBox(p, halfSize - vec2(uRadius), uRadius);

    float inside = smoothstep(1.5, -1.5, d);          // 内部遮罩
    float rim    = smoothstep(6.0, 0.0, abs(d)) * inside; // 边缘一圈高光

    // 左上镜面反射
    float spec = pow(clamp(1.0 - distance(uv, vec2(0.16, 0.10)) / 0.85, 0.0, 1.0), 2.4);

    // 流动斜向光带（“液态”流动感）
    float sheen = sin((uv.x * 1.15 + uv.y) * 7.5 - uTime * 1.8);
    sheen = pow(clamp(sheen, 0.0, 1.0), 6.0);

    // 细微波纹（模拟折射扰动）
    float ripple = 0.5 + 0.5 * sin((uv.x + uv.y) * 22.0 + uTime * 0.7);

    float a = (rim * 0.85 + spec * 0.30 + sheen * 0.22 + ripple * 0.04) * uHighlight;
    a = clamp(a, 0.0, 1.0);

    vec3 col = mix(vec3(1.0), uTint, 0.35);      // 略带玻璃色
    col += rim * vec3(0.05, 0.0, 0.08);          // 边缘轻微冷暖色散感

    fragColor = vec4(col * a, a);                // premultiplied
}
