#!/usr/bin/env python3
"""生成「时笺」App 图标：SVG 设计源 + Android mipmap / 自适应图标 PNG。

设计元素：蓝紫渐变底 + 白色便签卡 + 蓝色表盘（时间）+ 红色通知圆点（通知驱动）。
- 设计源（带底）：assets/branding/app_icon.svg
- 自适应图标前景（透明底）：assets/branding/app_icon_foreground.svg
- 通知小图标（纯白剪影）：assets/branding/notification_icon.svg
- 输出：android/app/src/main/res/
    mipmap-{m,h,x,xx,xxx}dpi/ic_launcher.png           传统图标 48~192px
    mipmap-{m,h,x,xx,xxx}dpi/ic_launcher_foreground.png 自适应前景 108~432px
    mipmap-anydpi-v26/ic_launcher.xml
    drawable/ic_launcher_background.xml
    drawable-{m,h,x,xx,xxx}dpi/ic_stat_schedule.png     通知状态栏小图标 24~96px

依赖：rsvg-convert（Ubuntu: apt-get install librsvg2-bin）。
用法：python3 tools/generate_icons.py
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "android/app/src/main/res"
BRAND = ROOT / "assets/branding"

DENSITIES = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
LEGACY_DP = 48
FOREGROUND_DP = 108
NOTIFICATION_DP = 24

# 图形本体（1024 画布坐标，绕 (512,512) 逆时针 7° 摆放）
GLYPH = """
    <!-- 便签卡 -->
    <rect x="286" y="258" width="452" height="508" rx="96" fill="#FFFFFF" filter="url(#cardShadow)"/>
    <!-- 表盘 -->
    <circle cx="512" cy="474" r="126" fill="none" stroke="#0A84FF" stroke-width="46"/>
    <path d="M512 402 V474 H582" fill="none" stroke="#0A84FF" stroke-width="34"
          stroke-linecap="round" stroke-linejoin="round"/>
    <circle cx="512" cy="474" r="16" fill="#0A84FF"/>
    <!-- 便签横线 -->
    <rect x="406" y="650" width="212" height="24" rx="12" fill="#C7D8FF"/>
    <rect x="406" y="696" width="148" height="24" rx="12" fill="#DBE5FF"/>
    <!-- 通知圆点 -->
    <circle cx="664" cy="330" r="66" fill="#FF3B30" stroke="#FFFFFF" stroke-width="26"/>
"""

DEFS = """
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#2F6BFF"/>
      <stop offset="0.55" stop-color="#4A6BFF"/>
      <stop offset="1" stop-color="#7B5BFF"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.28" cy="0.2" r="0.78">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.22"/>
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="vignette" cx="0.5" cy="0.5" r="0.72">
      <stop offset="0.55" stop-color="#0B1B5C" stop-opacity="0"/>
      <stop offset="1" stop-color="#0B1B5C" stop-opacity="0.20"/>
    </radialGradient>
    <filter id="cardShadow" x="-30%" y="-30%" width="160%" height="160%">
      <feDropShadow dx="0" dy="16" stdDeviation="16" flood-color="#0A1B4D" flood-opacity="0.30"/>
    </filter>
  </defs>
"""

FULL_SVG = f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024"
     viewBox="0 0 1024 1024">
{DEFS}
  <rect width="1024" height="1024" rx="232" fill="url(#bg)"/>
  <rect width="1024" height="1024" rx="232" fill="url(#glow)"/>
  <rect width="1024" height="1024" rx="232" fill="url(#vignette)"/>
  <g transform="rotate(-7 512 512)">{GLYPH}
  </g>
</svg>
"""

# 自适应图标前景：透明底，图形放大 1.10 并居中（仍在 66/108 安全区内）
FOREGROUND_SVG = f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024"
     viewBox="0 0 1024 1024">
  <g transform="translate(512 512) scale(1.06) translate(-512 -512)">
    <g transform="rotate(-7 512 512)">{GLYPH}
    </g>
  </g>
</svg>
"""

# 通知状态栏小图标：纯白剪影（系统会按状态栏深浅单色着色）
# 便签卡外框 + 表盘圆环 + 指针，与 App 图标同一视觉家族。
NOTIFICATION_SVG = """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
  <path fill="#FFFFFF" fill-rule="evenodd" d="M7.4 2.4h9.2a5 5 0 0 1 5 5v9.2a5 5 0 0 1-5 5H7.4a5 5 0 0 1-5-5V7.4a5 5 0 0 1 5-5Z M12 5.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13Z"/>
  <path fill="#FFFFFF" fill-rule="evenodd" d="M12 7.1a4.9 4.9 0 1 0 0 9.8 4.9 4.9 0 0 0 0-9.8Z M12 8.9a3.1 3.1 0 1 1 0 6.2 3.1 3.1 0 0 1 0-6.2Z"/>
  <path fill="#FFFFFF" d="M10.8 9.1h2.4v3.2l2.3 1.45-1.15 1.75-3.55-2.25V9.1Z"/>
</svg>
"""

ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""

BACKGROUND_XML = """<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <gradient
        android:angle="315"
        android:centerColor="#4A6BFF"
        android:centerX="0.45"
        android:centerY="0.35"
        android:endColor="#7B5BFF"
        android:startColor="#2F6BFF"
        android:type="linear" />
</shape>
"""


def render(svg: str, out: Path, size: int) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    svg_path = out.with_suffix(".tmp.svg")
    svg_path.write_text(svg, encoding="utf-8")
    cmd = ["rsvg-convert", "-w", str(size), "-h", str(size), "-o", str(out), str(svg_path)]
    subprocess.run(cmd, check=True)
    svg_path.unlink()


def main() -> int:
    if subprocess.run(["bash", "-lc", "command -v rsvg-convert"],
                      capture_output=True).returncode != 0:
        print("缺少 rsvg-convert：sudo apt-get install librsvg2-bin", file=sys.stderr)
        return 1

    BRAND.mkdir(parents=True, exist_ok=True)
    (BRAND / "app_icon.svg").write_text(FULL_SVG, encoding="utf-8")
    (BRAND / "app_icon_foreground.svg").write_text(FOREGROUND_SVG, encoding="utf-8")
    (BRAND / "notification_icon.svg").write_text(NOTIFICATION_SVG, encoding="utf-8")

    preview = ROOT / "build" / "icon_preview.png"
    preview.parent.mkdir(parents=True, exist_ok=True)
    render(FULL_SVG, preview, 512)
    render(NOTIFICATION_SVG, ROOT / "build" / "notification_icon_preview.png", 192)

    for density, scale in DENSITIES.items():
        d = RES / f"mipmap-{density}"
        render(FULL_SVG, d / "ic_launcher.png", round(LEGACY_DP * scale))
        render(FOREGROUND_SVG, d / "ic_launcher_foreground.png",
               round(FOREGROUND_DP * scale))
        # 通知状态栏小图标（24dp 各密度），系统按状态栏颜色单色着色
        render(NOTIFICATION_SVG,
               RES / f"drawable-{density}" / "ic_stat_schedule.png",
               round(NOTIFICATION_DP * scale))

    (RES / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
    (RES / "mipmap-anydpi-v26" / "ic_launcher.xml").write_text(ADAPTIVE_XML, encoding="utf-8")
    (RES / "drawable").mkdir(parents=True, exist_ok=True)
    (RES / "drawable" / "ic_launcher_background.xml").write_text(BACKGROUND_XML, encoding="utf-8")
    # 2.10.0：通知图标从旧日历矢量图换成品牌剪影 PNG，旧的矢量文件不再使用
    legacy = RES / "drawable" / "ic_stat_schedule.xml"
    if legacy.exists():
        legacy.unlink()

    print(f"已生成：{preview}")
    print(f"已写入 SVG：{BRAND / 'app_icon.svg'} / app_icon_foreground.svg / notification_icon.svg")
    print(f"已写入 mipmap：{', '.join(DENSITIES)} + anydpi-v26")
    print(f"已写入通知小图标：drawable-{{{','.join(DENSITIES)}}}/ic_stat_schedule.png")
    return 0


if __name__ == "__main__":
    sys.exit(main())
