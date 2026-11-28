#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 KosyncD 打包成可直接部署到 OpenWrt / NAS 的压缩包。"""

from __future__ import annotations

import hashlib
import os
import zipfile
from pathlib import Path

BASE = Path(__file__).resolve().parent
OUT_DIR = BASE.parent
NAME = "kosyncd-2.0.0"

FILES = [
    "kosyncd.py",
    "install.sh",
    "DEPLOY.md",
    "deploy/kosyncd.init",
    "deploy/kosyncd.service",
    "deploy/Caddyfile.example",
    "deploy/nginx.conf.example",
    "deploy/config.json.example",
    "tests/test_kosyncd.py",
    "tests/test_e2e_sync.py",
]


def main() -> int:
    target = OUT_DIR / f"{NAME}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for rel in FILES:
            source = BASE / rel
            if not source.exists():
                print(f"  跳过（不存在）：{rel}")
                continue
            # 保持 POSIX 路径分隔符，否则 Linux 上解压会出问题。
            arcname = f"{NAME}/{rel}".replace("\\", "/")
            info = zipfile.ZipInfo(arcname, date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            # 保留可执行位（install.sh / init 脚本需要）。
            mode = 0o755 if rel.endswith((".sh", ".init")) else 0o644
            info.external_attr = (mode << 16) | 0o600
            archive.writestr(info, source.read_bytes())
            print(f"  + {rel}")

    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    (OUT_DIR / f"{NAME}.zip.sha256").write_text(
        f"{digest}  {NAME}.zip\n", encoding="utf-8")
    print(f"\n已生成 {target.name}  ({target.stat().st_size} bytes)")
    print(f"sha256 {digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
