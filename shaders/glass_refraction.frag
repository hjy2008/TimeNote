#version 460 core
#include <flutter/runtime_effect.glsl>

// ── 真实背景折射着色器（Liquid Glass 2.0 光学模型）──
// 采样离屏捕获的背景纹理（uTexture），用圆角 SDF 的法线场统一驱动
// 折射、色散与镜面高光；单 pass 完成：
//   SDF 覆盖率 → SDF 数值梯度法线 → 逆幂(引力透镜)厚度剖面
//   → 沿法线向内折射采样（iOS 式边缘压缩镜像环）
//   → R/G/B 三通道独立采样色散
//   → vibrancy 饱和度 / 有色介质吸收+散射染色
//   → dot(N,-L) 双瓣法线点光高光（无常亮描边）
//   → 按压凝胶：按压点高斯下陷，径向推移采样 + 下陷环高光
// 参考：QWEA0/Liquid-Glass-Android 的 GlassLensRenderer.LENS_AGSL
//
// 内部不再有流动光带 / 扫光（波浪）：玻璃体本身是静止的，
// 「活」的观感由背后漂移的背景透过折射产生，同时也省掉每帧重绘。
//
// uniform 浮点槽位（与 Dart setFloat 顺序严格一致）:
//   0,1  uSize           2 uRadius
//   3,4  uOrigin         5,6 uBgOrigin      7,8 uBgSize
//   9    uRefract(已按短边钳)
//   10,11,12 uTint
//   13   uBevel(已按短边钳)  14 uFalloff
//   15   uDispersion     16,17 uLightDir
//   18   uSaturation     19 uTintStrength
//   20,21 uPressPos(局部px)  22 uPress(-0.55..1.30)
// sampler0: uTexture(背景纹理)

uniform vec2  uSize;
uniform float uRadius;
uniform vec2  uOrigin;
uniform vec2  uBgOrigin;
uniform vec2  uBgSize;
uniform float uRefract;
uniform vec3  uTint;
uniform float uBevel;
uniform float uFalloff;
uniform float uDispersion;
uniform vec2  uLightDir;
uniform float uSaturation;
uniform float uTintStrength;
uniform vec2  uPressPos;
uniform float uPress;
uniform sampler2D uTexture;

out vec4 fragColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// 视图局部像素 → 背景纹理 UV；钳制到内容区，避免采到透明黑
vec2 bgUv(vec2 fragPx) {
    vec2 gp = uOrigin + fragPx;
    return clamp((gp - uBgOrigin) / max(uBgSize, vec2(1.0)),
                 vec2(0.0), vec2(1.0));
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 p = frag - 0.5 * uSize;
    vec2 halfSize = 0.5 * uSize;
    // 注意：sdRoundBox(p, b, r) 的 b 就是半尺寸（圆角向内收），
    // 不能写成 halfSize - uRadius，否则整块玻璃会内缩一个圆角半径，
    // 小控件（FAB / 胶囊）会整个落到盒外，着色器完全不生效。
    vec2 inner = halfSize;

    float d = sdRoundBox(p, inner, uRadius);
    float inside = smoothstep(1.5, -1.5, d);

    // ── SDF 数值梯度 → 屏幕空间外法线（折射 / 色散 / 高光共享同一法线场）──
    float e = 1.0;
    float dx = sdRoundBox(p + vec2(e, 0.0), inner, uRadius)
             - sdRoundBox(p - vec2(e, 0.0), inner, uRadius);
    float dy = sdRoundBox(p + vec2(0.0, e), inner, uRadius)
             - sdRoundBox(p + vec2(0.0, -e), inner, uRadius);
    vec2 nrm = normalize(vec2(dx, dy) + vec2(1e-5));

    // ── 厚度剖面：逆幂(引力透镜)衰减，弯折压在最外几像素 ──
    // t=1 内部平坦，t=0 边缘；slope = ((1+4t)^-p - 5^-p)/(1-5^-p)
    // p=0 退化为平方斜面 (1-t)^2，弯折沿整条带均匀铺开
    float t = clamp(-d / max(uBevel, 1.0), 0.0, 1.0);
    float pf = max(uFalloff, 0.001);
    float gB = pow(5.0, -pf);
    float invPow = (pow(1.0 + 4.0 * t, -pf) - gB) / max(1.0 - gB, 0.001);
    float square = (1.0 - t) * (1.0 - t);
    float slope = mix(square, invPow, step(0.001, uFalloff));

    // ── 折射：取外法线的负方向 = 向内采样（iOS 默认）──
    vec2 offset = -nrm * (slope * uRefract);

    // ── 按压凝胶：按压点为中心的高斯下陷，把采样点沿径向推开 ──
    // uPress<0 是松手后的回弹（表面向外鼓一下），clamp 在 Dart 侧给的区间内
    vec2 pd = frag - uPressPos;
    float pr = length(pd);
    float R = 0.62 * min(uSize.x, uSize.y);
    float bulge = uPress * exp(-(pr * pr) / max(R * R, 1.0));
    offset += (pd / max(pr, 1.0)) * bulge * uRefract * 0.55;

    // ── 色散：三通道折射率不同，各自采样（关掉时只采样一次）──
    float disp = uDispersion * slope;
    vec3 bg;
    if (disp < 0.003) {
        bg = texture(uTexture, bgUv(frag + offset)).rgb;
    } else {
        bg = vec3(
            texture(uTexture, bgUv(frag + offset * (1.0 - disp))).r,
            texture(uTexture, bgUv(frag + offset)).g,
            texture(uTexture, bgUv(frag + offset * (1.0 + disp))).b
        );
    }

    // ── vibrancy 饱和度：低饱和多提、高饱和少提、高光保护 ──
    float lum0 = dot(bg, vec3(0.2126, 0.7152, 0.0722));
    float satNow = max(bg.r, max(bg.g, bg.b)) - min(bg.r, min(bg.g, bg.b));
    float room = 1.0 - smoothstep(0.2, 0.85, satNow);
    float hl = 1.0 - smoothstep(0.75, 0.98, lum0);
    float amount = 1.0 + (uSaturation - 1.0) * mix(0.3, 1.0, room * hl);
    vec3 col = clamp(mix(vec3(lum0), bg, max(amount, 0.0)), 0.0, 1.0);

    // ── 本体染色：有色介质「吸收 + 少量散射」（高光之前，属于透射）──
    float lumT = dot(col, vec3(0.2126, 0.7152, 0.0722));
    vec3 absorbed = col * mix(vec3(1.0), uTint, 0.85);
    vec3 scattered = uTint * (0.38 * (1.0 - lumT));
    col = mix(col, clamp(absorbed + scattered, 0.0, 1.0),
              clamp(uTintStrength, 0.0, 1.0));

    // ── 镜面高光：dot(N,-L) 两道对称角度瓣（迎光侧 + 背光侧内壁反射）──
    // 没有与方向无关的常亮项：侧向自然归零，不会留一圈固定描边
    vec2 L = normalize(uLightDir);
    float facing = dot(nrm, -L);
    float lobeF = pow(max(facing, 0.0), 4.5);
    float lobeB = pow(max(-facing, 0.0), 4.5);
    float hair = clamp(1.0 - abs(d + 1.0) / 2.0, 0.0, 1.0) * inside;
    float bandW = clamp(uBevel * 0.3, 2.0, 6.0);
    float glowIn = clamp((-d - 1.0) / 2.0, 0.0, 1.0);
    float glow = glowIn *
        pow(clamp(1.0 - (-d - 3.0) / bandW, 0.0, 1.0), 1.5) * inside;
    float specular = hair * 1.05 * (lobeF + lobeB) + glow * 0.22 * lobeF;

    // ── 按压高光：下陷中心提亮 + 下陷边缘聚光，沿光线方向偏置 ──
    float k = max(bulge, 0.0);
    float rimR = R * 0.52;
    float pressRim = exp(-pow((pr - rimR) / (R * 0.30), 2.0));
    vec2 pdir = pd / max(pr, 1.0);
    float dirSide = clamp(0.5 + 0.5 * dot(pdir, -L), 0.0, 1.0); // 1 = 朝光源
    float pressLight = (k * 0.08
                      + k * pressRim * (0.07 + 0.30 * dirSide)
                      + k * pow(dirSide, 3.0) * 0.18) * inside;

    // ── 颗粒抖动：仅用于打散渐变 banding，是静态噪声，不需要时间维 ──
    float grain = fract(sin(dot(frag, vec2(127.1, 311.7))) * 43758.5453) - 0.5;
    col += vec3(specular + pressLight + grain * 0.012);

    col = clamp(col, 0.0, 1.0);

    // 边缘完全不透明（压缩环要"实"），内部略透出下层模糊 → 磨砂玻璃感
    float nearEdge = 1.0 - clamp(-d / max(uBevel, 1.0), 0.0, 1.0);
    float a = inside * mix(0.88, 1.0, nearEdge);
    fragColor = vec4(col * a, a);   // premultiplied
}
