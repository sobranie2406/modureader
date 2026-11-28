#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
端到端互通验证：模拟 KOReader 客户端与默读客户端，通过 KosyncD 同步进度。

关键点：KOReader 的 document 键是 partialMD5（12 段 1KB 采样），
与默读内置的 PartialMd5.ofFile() 算法一致。两端算出同一个 document，
才能命中同一条进度记录。
"""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))

import kosyncd  # noqa: E402

PASS = 0
FAIL = 0


def check(name: str, condition: bool, detail: str = "") -> None:
    global PASS, FAIL
    if condition:
        PASS += 1
        print(f"  [通过] {name}")
    else:
        FAIL += 1
        print(f"  [失败] {name} {detail}")


def partial_md5(path: Path) -> str:
    """复刻 KOReader util.partialMD5 的采样算法。"""
    size = path.stat().st_size
    digest = hashlib.md5()
    with path.open("rb") as handle:
        for i in range(-1, 11):
            shift = 2 * i
            offset = (1024 << shift) if shift >= 0 else (1024 >> -shift)
            if offset >= size:
                break
            handle.seek(offset)
            chunk = handle.read(1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def md5(text: str) -> str:
    return hashlib.md5(text.encode()).hexdigest()


def request(base: str, method: str, path: str, body=None, headers=None):
    data = None
    hdrs = {"Accept": "application/vnd.koreader.v1+json"}
    if body is not None:
        data = json.dumps(body).encode()
        hdrs["Content-Type"] = "application/json"
    hdrs.update(headers or {})
    req = urllib.request.Request(base + path, data=data, method=method, headers=hdrs)
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            raw = resp.read()
            return resp.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as exc:
        raw = exc.read()
        try:
            return exc.code, (json.loads(raw) if raw else {})
        except Exception:
            return exc.code, {}


def main() -> int:
    print("=" * 60)
    print("KosyncD 端到端互通验证（KOReader ⇄ 默读）")
    print("=" * 60)

    workdir = Path(tempfile.gettempdir()) / "kosyncd-e2e"
    workdir.mkdir(parents=True, exist_ok=True)
    db = workdir / "e2e.sqlite3"
    for suffix in ("", "-wal", "-shm"):
        item = Path(str(db) + suffix)
        if item.exists():
            try:
                item.unlink()
            except OSError:
                pass

    config = kosyncd.deep_copy(kosyncd.DEFAULT_CONFIG)
    config["listen"]["host"] = "127.0.0.1"
    config["listen"]["port"] = 0
    config["storage"]["database"] = str(db)
    config["kosync"]["allowRegister"] = True
    config["webdav"]["enabled"] = False

    service = kosyncd.Service(config)
    kosyncd.SERVICE = service
    server = kosyncd.PooledHTTPServer(("127.0.0.1", 0), kosyncd.Handler)
    server.daemon_threads = True
    base = f"http://127.0.0.1:{server.server_address[1]}"
    threading.Thread(target=server.serve_forever, daemon=True).start()

    try:
        # 造两本"书"：Kindle 上的和 PC 上的（内容完全一致 → 指纹相同）
        book_bytes = bytes(range(256)) * 4000  # 约 1MB
        kindle_book = workdir / "novel.epub"
        pc_book = workdir / "copy-of-novel.epub"
        kindle_book.write_bytes(book_bytes)
        pc_book.write_bytes(book_bytes)

        doc_kindle = partial_md5(kindle_book)
        doc_pc = partial_md5(pc_book)
        print(f"\nKOReader 侧 document = {doc_kindle}")
        print(f"默读  侧 document = {doc_pc}")
        check("同一本书算出同一个 document", doc_kindle == doc_pc,
              f"{doc_kindle} != {doc_pc}")
        check("document 符合官方字符规范（只含 A-Za-z0-9_）",
              all(c.isalnum() or c == "_" for c in doc_kindle), doc_kindle)

        # 1. KOReader 注册（用 md5(密码)）
        status, body = request(base, "POST", "/users/create",
                               {"username": "reader", "password": md5("hunter2")})
        check("KOReader 注册成功", status == 201, f"实际 {status} {body}")

        # 2. 默读端登录同一账号
        status, body = request(base, "GET", "/users/auth", None,
                               {"x-auth-user": "reader", "x-auth-key": md5("hunter2")})
        check("默读用同一账号登录成功", status == 200, f"实际 {status} {body}")

        # 3. KOReader 上报进度（XPointer 位置）
        xpointer = "/body/DocFragment[12]/body/div/p[7]/text().45"
        status, body = request(base, "PUT", "/syncs/progress",
                               {"document": doc_kindle, "progress": xpointer,
                                "percentage": 0.3172, "device": "Kobo Clara",
                                "device_id": "kobo-001"},
                               {"x-auth-user": "reader", "x-auth-key": md5("hunter2")})
        check("KOReader 上报成功", status == 200, f"实际 {status} {body}")

        # 4. 默读端拉取进度
        status, body = request(base, "GET", f"/syncs/progress/{doc_pc}", None,
                               {"x-auth-user": "reader", "x-auth-key": md5("hunter2")})
        check("默读拉到进度", status == 200, f"实际 {status} {body}")
        check("拿到的位置是 KOReader 的 XPointer",
              body.get("progress") == xpointer, str(body.get("progress")))
        check("拿到的百分比一致",
              abs(float(body.get("percentage") or 0) - 0.3172) < 1e-6, str(body))
        check("知道来源设备", body.get("device") == "Kobo Clara", str(body))

        # 5. 默读端上报（换设备名）
        status, body = request(base, "PUT", "/syncs/progress",
                               {"document": doc_pc, "progress": xpointer,
                                "percentage": 0.42, "device": "Modu Windows",
                                "device_id": "modu-win"},
                               {"x-auth-user": "reader", "x-auth-key": md5("hunter2")})
        check("默读上报成功", status == 200, f"实际 {status} {body}")

        # 6. KOReader 再拉，看到默读的新进度
        status, body = request(base, "GET", f"/syncs/progress/{doc_kindle}", None,
                               {"x-auth-user": "reader", "x-auth-key": md5("hunter2")})
        check("KOReader 拉到默读的新进度",
              body.get("device") == "Modu Windows", str(body))
        check("百分比已更新",
              abs(float(body.get("percentage") or 0) - 0.42) < 1e-6, str(body))

        # 7. 时间戳存在且合理
        check("记录带时间戳",
              isinstance(body.get("timestamp"), int) and body["timestamp"] > 0,
              str(body.get("timestamp")))

        # 8. 服务端存储确实落库
        check("服务端已落库", service.store.count_progress("reader") == 1,
              str(service.store.count_progress("reader")))

        # 9. 另一本书（不同内容）应是独立的 document
        other_book = workdir / "other.epub"
        other_book.write_bytes(b"totally different content" * 1000)
        doc_other = partial_md5(other_book)
        check("不同文件算出不同 document", doc_other != doc_kindle,
              f"{doc_other} == {doc_kindle}")
        status, body = request(base, "GET", f"/syncs/progress/{doc_other}", None,
                               {"x-auth-user": "reader", "x-auth-key": md5("hunter2")})
        check("另一本书没有进度记录", "percentage" not in body, str(body))

    finally:
        server.shutdown()
        server.server_close()
        time.sleep(0.3)
        service.store.close()

    print("\n" + "=" * 60)
    print(f"通过 {PASS} 项，失败 {FAIL} 项")
    print("=" * 60)
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
