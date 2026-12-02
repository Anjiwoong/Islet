#!/usr/bin/env python3
"""appcast.xml 에 새 버전 항목을 맨 위에 넣는다 (같은 빌드 번호 항목은 교체). scripts/release.sh 가 부른다.

사용법:
  appcast.py --appcast appcast.xml --version 1.1.0 --build 2 --url https://…/Islet-1.1.0.zip \
             --length 123456 --signature BASE64 [--min-system 14.0] [--notes-file notes.md] [--notes-url URL]
"""
import argparse
import email.utils
import html
import os
import sys
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
DC = "http://purl.org/dc/elements/1.1/"
ET.register_namespace("sparkle", SPARKLE)
ET.register_namespace("dc", DC)

EMPTY = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Islet</title>
    <link>https://github.com/Anjiwoong/Islet</link>
    <description>Islet 업데이트</description>
    <language>ko</language>
  </channel>
</rss>
"""


def notes_html(path):
    """간단한 마크다운(제목·목록·문단)을 HTML 로. Sparkle 업데이트 창에 그대로 보인다."""
    out, in_list = [], False
    with open(path, encoding="utf-8") as f:
        for raw in f:
            line = raw.rstrip()
            if line.startswith(("- ", "* ")):
                if not in_list:
                    out.append("<ul>")
                    in_list = True
                out.append(f"<li>{html.escape(line[2:])}</li>")
                continue
            if in_list:
                out.append("</ul>")
                in_list = False
            if not line:
                continue
            level = len(line) - len(line.lstrip("#"))
            if 0 < level <= 6 and line[level:level + 1] == " ":
                out.append(f"<h{min(level + 1, 6)}>{html.escape(line[level + 1:])}</h{min(level + 1, 6)}>")
            else:
                out.append(f"<p>{html.escape(line)}</p>")
    if in_list:
        out.append("</ul>")
    return "\n".join(out)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--appcast", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--build", required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--length", required=True)
    p.add_argument("--signature", required=True)
    p.add_argument("--min-system", default="14.0")
    p.add_argument("--notes-file")
    p.add_argument("--notes-url")
    a = p.parse_args()

    if os.path.exists(a.appcast):
        tree = ET.parse(a.appcast)
    else:
        tree = ET.ElementTree(ET.fromstring(EMPTY))
    channel = tree.getroot().find("channel")
    if channel is None:
        sys.exit("appcast 에 <channel> 이 없습니다")

    # 같은 빌드 번호 항목은 지운다 (다시 릴리스할 때).
    for item in channel.findall("item"):
        if item.findtext(f"{{{SPARKLE}}}version") == a.build:
            channel.remove(item)

    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Islet {a.version}"
    ET.SubElement(item, "pubDate").text = email.utils.formatdate(usegmt=True)
    ET.SubElement(item, f"{{{SPARKLE}}}version").text = a.build
    ET.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = a.version
    ET.SubElement(item, f"{{{SPARKLE}}}minimumSystemVersion").text = a.min_system
    if a.notes_url:
        ET.SubElement(item, f"{{{SPARKLE}}}fullReleaseNotesLink").text = a.notes_url
    if a.notes_file:
        ET.SubElement(item, "description").text = notes_html(a.notes_file)
    ET.SubElement(item, "enclosure", {
        "url": a.url,
        "length": str(a.length),
        "type": "application/octet-stream",
        f"{{{SPARKLE}}}edSignature": a.signature,
    })

    # <channel> 의 머리 요소(title 등) 바로 뒤, 기존 항목들 앞에 넣는다.
    children = list(channel)
    first_item = next((i for i, c in enumerate(children) if c.tag == "item"), len(children))
    channel.insert(first_item, item)

    ET.indent(tree, space="  ")
    tree.write(a.appcast, encoding="utf-8", xml_declaration=True)
    print(f"appcast 갱신: {a.appcast} ← Islet {a.version} ({a.build})")


if __name__ == "__main__":
    main()
