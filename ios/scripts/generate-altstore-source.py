#!/usr/bin/env python3
"""Generate an AltStore / SideStore v2 source JSON for VerraPad."""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import plistlib
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    repo_root = Path(__file__).resolve().parents[2]
    info_plist_path = repo_root / "ios" / "VerraPad" / "App" / "Info.plist"
    with info_plist_path.open("rb") as fh:
        info = plistlib.load(fh)

    version = str(info.get("CFBundleShortVersionString", "0.16.0"))
    build_version = str(info.get("CFBundleVersion", "1"))
    default_ipa = repo_root / "dist" / f"VerraPad-{version}-unsigned.ipa"
    default_out = repo_root / "dist" / "altstore-source.json"

    parser = argparse.ArgumentParser(description="生成 AltStore / SideStore 免费应用源 JSON")
    parser.add_argument("--ipa", type=Path, default=default_ipa, help="未签名 VerraPad.ipa 路径")
    parser.add_argument("--output", type=Path, default=default_out, help="输出 JSON 路径")
    parser.add_argument(
        "--download-url",
        default=f"https://github.com/WuTong260/verra/releases/download/v{version}/VerraPad-{version}-unsigned.ipa",
        help="公网可下载 VerraPad.ipa 的直链",
    )
    parser.add_argument(
        "--icon-url",
        default="https://raw.githubusercontent.com/WuTong260/verra/main/web/icon-512.png",
        help="应用图标直链",
    )
    parser.add_argument(
        "--website",
        default="https://github.com/WuTong260/verra",
        help="项目主页链接",
    )
    parser.add_argument(
        "--release-notes",
        default="澄镜 VerraPad 首个公开发行版：100% 无状态栏 2× Retina 真全屏、Apple Pencil Pro 悬停/压感/倾角/旋转角、软键盘中文直通、Keychain 免扫码重连。",
        help="版本更新说明",
    )
    args = parser.parse_args()

    if not args.ipa.is_file():
        raise SystemExit(f"错误：未找到 IPA 文件：{args.ipa}")

    size_bytes = args.ipa.stat().st_size
    digest = sha256_file(args.ipa)
    today_iso = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    source = {
        "name": "澄镜 Verra 应用源",
        "subtitle": "在 iPad 上无状态栏 2× Retina 远程控制你的 Mac",
        "description": "澄镜 Verra 开源自托管远程桌面原生 iPadOS 客户端，搭配你自己的免费 Cloudflare Worker 使用，端到端加密、兼容日常 VPN。",
        "iconURL": args.icon_url,
        "website": args.website,
        "tintColor": "#0EA5E9",
        "featuredApps": ["com.verra.ipad"],
        "apps": [
            {
                "name": "澄镜",
                "bundleIdentifier": "com.verra.ipad",
                "developerName": "Verra Contributors",
                "subtitle": "iPad 真全屏低延迟远程控制 Mac",
                "localizedDescription": (
                    "澄镜 VerraPad 是一款专为无外接键盘 iPad 与 Apple Pencil Pro 打造的远程桌面客户端：\n"
                    "- 彻底隐藏 iPadOS 顶部状态栏，自动适配 2× Retina 虚拟屏\n"
                    "- 支持 Apple Pencil Pro 悬停、240Hz 压感、倾角、笔身旋转角与轻捏快捷栏\n"
                    "- 支持 iPadOS 软键盘中文输入与内置常用 macOS 组合键胶囊\n"
                    "- 与日常 VPN 和谐共存，无需 Tailscale，无需付费服务器"
                ),
                "iconURL": args.icon_url,
                "tintColor": "#0EA5E9",
                "category": "utilities",
                "versions": [
                    {
                        "version": version,
                        "buildVersion": build_version,
                        "date": today_iso,
                        "localizedDescription": args.release_notes,
                        "downloadURL": args.download_url,
                        "size": size_bytes,
                        "sha256": digest,
                        "minOSVersion": "17.0",
                    }
                ],
                "appPermissions": {
                    "entitlements": [],
                    "privacy": {
                        "NSCameraUsageDescription": info.get(
                            "NSCameraUsageDescription",
                            "用于扫描 Mac 端澄镜生成的配对二维码，不会保存任何影像。",
                        ),
                        "NSLocalNetworkUsageDescription": info.get(
                            "NSLocalNetworkUsageDescription",
                            "用于在局域网内与你的 Mac 端澄镜建立低延迟点对点加密连接。",
                        ),
                    },
                },
            }
        ],
        "news": [],
    }

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(source, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f">>> 已生成 AltStore 源清单：{args.output} (size={size_bytes}, sha256={digest[:16]}...)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
