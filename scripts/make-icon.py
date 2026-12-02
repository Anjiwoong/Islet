#!/usr/bin/env python3
"""Islet 앱 아이콘(시안 1-A '섬 위의 아일랜드')을 만든다.

바다 위 검은 캡슐(아일랜드)이 섬이 되고 야자수가 자란다. 라이트=낮 바다, 다크=밤 바다(달·별).
16·32px 용은 잎·물결·별을 줄인 단순화 버전.

사용법: scripts/make-icon.py   (Google Chrome 헤드리스로 SVG → PNG, iconutil 로 .icns)
결과:   Resources/Icon/svg/*.svg      원본 (모서리·그림자 포함, 크기별 PNG 용)
        Resources/Icon/png/*.png      크기별 PNG 세트 (라이트/다크, 16·32px 은 단순화)
        Resources/Icon/AppIcon.icns   라이트 PNG 세트로 만든 .icns (macOS 26 이전·Xcode 없을 때)
        Resources/Icon/AppIcon.icon   Icon Composer 형식 (macOS 26: 시스템이 모서리·유리 효과를 입히고 다크 모드면 밤 바다)
                                      → scripts/build-app.sh 가 actool 로 Assets.car 로 컴파일
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Resources", "Icon")
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


def art(dark: bool, simple: bool) -> str:
    L = not dark
    stars = "" if (L or simple) else "".join(
        f'<circle cx="{x}" cy="{y}" r="{r * 2}" fill="#fff" opacity=".8"/>'
        for x, y, r in [(220, 220, 3), (330, 170, 2), (420, 260, 2.5), (610, 190, 2), (860, 240, 3), (780, 150, 2), (260, 380, 2), (520, 140, 2.5)])
    sun = ('<circle cx="745" cy="300" r="150" fill="url(#sun)"/>' if L else
           '<mask id="moon"><rect width="1024" height="1024" fill="#fff"/><circle cx="772" cy="270" r="56" fill="#000"/></mask>'
           '<circle cx="745" cy="290" r="62" fill="#f6f1dc" mask="url(#moon)"/>')
    if simple:
        # 작은 크기: 잎 3장, 굵은 줄기, 큰 캡슐, 물결 없음.
        trunk = '<path d="M486 560 C 476 500, 484 450, 520 400" fill="none" stroke="{c}" stroke-width="40" stroke-linecap="round"/>'
        leaves = """<path d="M520 400 C 600 340, 690 360, 730 440 C 650 410, 590 410, 520 400z"/>
    <path d="M520 400 C 470 300, 390 280, 320 320 C 400 335, 470 360, 520 400z"/>
    <path d="M520 400 C 530 310, 580 250, 640 230 C 590 290, 560 340, 520 400z"/>"""
        pill = '<rect x="252" y="530" width="520" height="160" rx="80" fill="url(#pill)"/>'
        dot = '<circle cx="680" cy="610" r="22" fill="#30d158"/>'
        waves = ""
    else:
        trunk = '<path d="M478 560 C 470 500, 478 450, 520 392" fill="none" stroke="{c}" stroke-width="22" stroke-linecap="round"/>'
        leaves = """<path d="M520 392 C 590 350, 660 362, 700 420 C 640 400, 590 400, 520 392z"/>
    <path d="M520 392 C 580 300, 650 290, 690 310 C 630 330, 580 350, 520 392z"/>
    <path d="M520 392 C 490 310, 430 280, 370 300 C 430 320, 480 350, 520 392z"/>
    <path d="M520 392 C 450 360, 380 380, 340 440 C 400 412, 460 405, 520 392z"/>
    <path d="M520 392 C 520 320, 550 270, 590 250 C 560 300, 540 340, 520 392z"/>"""
        pill = ('<rect x="292" y="548" width="440" height="128" rx="64" fill="url(#pill)"/>'
                '<rect x="300" y="552" width="424" height="40" rx="20" fill="#fff" opacity=".07"/>')
        dot = '<circle cx="668" cy="612" r="13" fill="#30d158"/><circle cx="668" cy="612" r="26" fill="#30d158" opacity=".18"/>'
        waves = f"""<g fill="none" stroke="#fff" stroke-linecap="round" opacity="{.5 if L else .22}" stroke-width="9">
    <path d="M190 770 q 40 -18 80 0 t 80 0"/><path d="M640 830 q 40 -18 80 0 t 80 0"/><path d="M380 890 q 40 -18 80 0"/></g>"""
    trunk = trunk.format(c="#8a5a2b" if L else "#6b4524")
    return f"""
  <rect width="1024" height="1024" fill="url(#sky)"/>
  {stars}
  {sun}
  <rect y="612" width="1024" height="412" fill="url(#sea)"/>
  <rect y="610" width="1024" height="6" fill="#fff" opacity="{.55 if L else .18}"/>
  <ellipse cx="512" cy="{712 if simple else 700}" rx="{280 if simple else 250}" ry="26" fill="#000" opacity="{.22 if L else .4}"/>
  {trunk}
  <g fill="url(#leaf)">
    {leaves}
  </g>
  {pill}
  {dot}
  {waves}"""


def svg(dark: bool, simple: bool) -> str:
    L = not dark
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <clipPath id="clip"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>
    <filter id="drop" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="12" stdDeviation="14" flood-opacity="{.45 if dark else .28}"/></filter>
    <linearGradient id="rim" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#fff" stop-opacity="{.45 if dark else .85}"/><stop offset=".45" stop-color="#fff" stop-opacity="0"/>
      <stop offset=".8" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff" stop-opacity="{.2 if dark else .4}"/>
    </linearGradient>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{'#7cc8ff' if L else '#0a1433'}"/><stop offset="1" stop-color="{'#e8f7ff' if L else '#2b3a72'}"/></linearGradient>
    <linearGradient id="sea" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="{'#36a7ee' if L else '#16346b'}"/><stop offset="1" stop-color="{'#0f58b3' if L else '#050d24'}"/></linearGradient>
    <radialGradient id="sun"><stop offset="0" stop-color="#fff3c2"/><stop offset=".45" stop-color="#ffd45e"/><stop offset="1" stop-color="#ffd45e" stop-opacity="0"/></radialGradient>
    <linearGradient id="pill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2a2a2e"/><stop offset=".35" stop-color="#0b0b0d"/><stop offset="1" stop-color="#000"/></linearGradient>
    <linearGradient id="leaf" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{'#5fe08a' if L else '#3fbf74'}"/><stop offset="1" stop-color="{'#16a05a' if L else '#0f6e3e'}"/></linearGradient>
  </defs>
  <g filter="url(#drop)"><g clip-path="url(#clip)">{art(dark, simple)}
  </g></g>
  <rect x="102" y="102" width="820" height="820" rx="183" fill="none" stroke="url(#rim)" stroke-width="{8 if simple else 5}"/>
</svg>
"""


def render(svg_path: str, png_path: str, px: int) -> None:
    html = os.path.join(os.path.dirname(png_path), "_render.html")
    with open(html, "w") as f:
        f.write(f'<html><body style="margin:0;background:transparent"><img src="file://{svg_path}" width="{px}" height="{px}"></body></html>')
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                    "--default-background-color=00000000", f"--window-size={px},{px}", f"--screenshot={png_path}",
                    f"file://{html}"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.remove(html)


def main() -> None:
    if not os.path.exists(CHROME):
        sys.exit("Google Chrome 이 필요합니다 (SVG 렌더링용).")
    svg_dir = os.path.join(OUT, "svg")
    os.makedirs(svg_dir, exist_ok=True)
    paths = {}
    for dark in (False, True):
        for simple in (False, True):
            name = f"islet-{'dark' if dark else 'light'}{'-small' if simple else ''}.svg"
            path = os.path.join(svg_dir, name)
            with open(path, "w") as f:
                f.write(svg(dark, simple))
            paths[(dark, simple)] = path

    # (pt, scale) → px. 16·32px 은 단순화 버전.
    slots = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
    appiconset = os.path.join(OUT, "png")
    shutil.rmtree(appiconset, ignore_errors=True)
    os.makedirs(appiconset)
    tmp = tempfile.mkdtemp()
    iconset = os.path.join(tmp, "AppIcon.iconset")
    os.makedirs(iconset)
    for dark in (False, True):
        for pt, scale in slots:
            px = pt * scale
            simple = px <= 32
            suffix = "-dark" if dark else ""
            fname = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}{suffix}.png"
            render(paths[(dark, simple)], os.path.join(appiconset, fname), px)
            if not dark:
                shutil.copy(os.path.join(appiconset, fname), os.path.join(iconset, fname))
            print("PNG", fname)
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(OUT, "AppIcon.icns")], check=True)
    shutil.rmtree(tmp)
    make_icon_composer(paths)
    print("완료:", os.path.join(OUT, "AppIcon.icns"), os.path.join(OUT, "AppIcon.icon"))


def make_icon_composer(paths) -> None:
    """Icon Composer(.icon) 번들: 모서리·그림자 없이 꽉 채운 그림 두 장(낮/밤)을 레이어로 두고,
    다크 모드에서는 낮 레이어를 숨기고 밤 레이어를 보인다."""
    bundle = os.path.join(OUT, "AppIcon.icon")
    shutil.rmtree(bundle, ignore_errors=True)
    os.makedirs(os.path.join(bundle, "Assets"))
    for dark in (False, True):
        src = open(paths[(dark, False)]).read()
        # 824 영역(둥근 사각형 안쪽)을 캔버스 전체로, 그림자·클립·테두리 제거.
        src = src.replace('viewBox="0 0 1024 1024"', 'viewBox="100 100 824 824"')
        src = src.replace('<g filter="url(#drop)"><g clip-path="url(#clip)">', "<g><g>")
        src = "\n".join(line for line in src.splitlines() if 'stroke="url(#rim)"' not in line)
        with open(os.path.join(bundle, "Assets", f"islet-{'dark' if dark else 'light'}.svg"), "w") as f:
            f.write(src)
    layer = lambda name, hidden_in_light: {
        "hidden-specializations": [{"value": hidden_in_light}, {"appearance": "dark", "value": not hidden_in_light}],
        "image-name": f"{name}.svg",
        "name": name,
    }
    spec = {
        "fill": "automatic",
        "groups": [{
            "layers": [layer("islet-dark", True), layer("islet-light", False)],
            "shadow": {"kind": "neutral", "opacity": 0.5},
            "translucency": {"enabled": False, "value": 0.5},
        }],
        "supported-platforms": {"squares": ["macOS"]},
    }
    with open(os.path.join(bundle, "icon.json"), "w") as f:
        json.dump(spec, f, indent=2)


if __name__ == "__main__":
    main()
