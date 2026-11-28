#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
KosyncD 自测：启动一个真实的 HTTP 服务，用 kosync 协议跑完整链路。

覆盖：
  1. 注册 / 重复注册 / 认证 / 认证失败
  2. 上报进度 → 拉取进度（跨设备）
  3. 不同用户之间互相看不到对方的进度
  4. 进度时间戳与设备信息正确回传
  5. 快照导出 / 导入恢复
  6. 非法请求的边界处理
"""

from __future__ import annotations

import hashlib
import json
import os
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
FAILURES: list[str] = []


def check(name: str, condition: bool, detail: str = "") -> None:
    global PASS, FAIL
    if condition:
        PASS += 1
        print(f"  [通过] {name}")
    else:
        FAIL += 1
        FAILURES.append(f"{name} {detail}")
        print(f"  [失败] {name} {detail}")


def md5(text: str) -> str:
    return hashlib.md5(text.encode()).hexdigest()


class Client:
    def __init__(self, base: str):
        self.base = base

    def request(self, method: str, path: str, body=None, headers=None):
        data = None
        hdrs = {"Accept": "application/vnd.koreader.v1+json"}
        if body is not None:
            data = json.dumps(body).encode()
            hdrs["Content-Type"] = "application/json"
        hdrs.update(headers or {})
        req = urllib.request.Request(self.base + path, data=data, method=method,
                                     headers=hdrs)
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                raw = resp.read()
                return resp.status, self._parse(raw)
        except urllib.error.HTTPError as exc:
            raw = exc.read()
            return exc.code, self._parse(raw)

    @staticmethod
    def _parse(raw: bytes):
        if not raw:
            return {}
        try:
            return json.loads(raw)
        except Exception:
            # 非 JSON 响应（如 robots.txt）按文本返回。
            return {"text": raw.decode("utf-8", "ignore")}

    def register(self, user: str, password: str):
        return self.request("POST", "/users/create",
                            {"username": user, "password": md5(password)})

    def auth(self, user: str, password: str):
        return self.request("GET", "/users/auth", None, {
            "x-auth-user": user, "x-auth-key": md5(password)})

    def put(self, user: str, password: str, **fields):
        headers = {"x-auth-user": user, "x-auth-key": md5(password)}
        return self.request("PUT", "/syncs/progress", fields, headers)

    def get(self, user: str, password: str, document: str):
        headers = {"x-auth-user": user, "x-auth-key": md5(password)}
        return self.request("GET", f"/syncs/progress/{document}", None, headers)

    def status(self):
        return self.request("GET", "/api/status")


def start_server(workdir: Path, allow_register: bool = True):
    config = kosyncd.deep_copy(kosyncd.DEFAULT_CONFIG)
    config["listen"]["host"] = "127.0.0.1"
    config["listen"]["port"] = 0
    config["storage"]["database"] = str(workdir / "test.sqlite3")
    config["kosync"]["allowRegister"] = allow_register
    config["webdav"]["enabled"] = False

    service = kosyncd.Service(config)
    kosyncd.SERVICE = service
    server = kosyncd.PooledHTTPServer(("127.0.0.1", 0), kosyncd.Handler)
    server.daemon_threads = True
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, service, f"http://127.0.0.1:{port}", config


def main() -> int:
    print("=" * 60)
    print("KosyncD 自测")
    print("=" * 60)

    # Windows 下 sqlite 的 WAL 文件会被进程占用，用固定目录并手动清理，
    # 避免 TemporaryDirectory 退出时因文件被占用而报错。
    workdir = Path(tempfile.gettempdir()) / "kosyncd-selftest"
    if workdir.exists():
        for item in workdir.rglob("*"):
            try:
                item.unlink()
            except OSError:
                pass
        try:
            workdir.rmdir()
        except OSError:
            pass
    workdir.mkdir(parents=True, exist_ok=True)

    server, service, base, config = start_server(workdir)
    client = Client(base)

    try:
        print("\n[1] 注册与认证")
        status, body = client.register("alice", "secret123")
        check("注册返回 201", status == 201, f"实际 {status} {body}")
        check("注册返回用户名", body.get("username") == "alice", str(body))

        status, body = client.register("alice", "secret123")
        check("重复注册返回 402", status == 402, f"实际 {status} {body}")

        status, body = client.auth("alice", "secret123")
        check("正确密码认证返回 200", status == 200, f"实际 {status} {body}")

        status, body = client.auth("alice", "wrong")
        check("错误密码认证返回 401", status == 401, f"实际 {status} {body}")

        status, body = client.auth("nobody", "secret123")
        check("不存在的用户认证返回 401", status == 401, f"实际 {status} {body}")

        print("\n[2] 上报与拉取进度")
        doc = "0123456789abcdef0123456789abcdef"
        status, body = client.put(
            "alice", "secret123", document=doc,
            progress="/body/DocFragment[7]/body/div/p[3]/text().12",
            percentage=0.4237, device="KOReader",
            device_id="kobo-clara")
        check("上报返回 200", status == 200, f"实际 {status} {body}")
        check("上报回显 document", body.get("document") == doc, str(body))
        check("上报回显 timestamp", isinstance(body.get("timestamp"), int),
              str(body))

        status, body = client.get("alice", "secret123", doc)
        check("拉取返回 200", status == 200, f"实际 {status} {body}")
        check("拉到的 progress 一致",
              body.get("progress") == "/body/DocFragment[7]/body/div/p[3]/text().12",
              str(body))
        check("拉到的 percentage 一致",
              abs(float(body.get("percentage") or 0) - 0.4237) < 1e-6, str(body))
        check("拉到的 device 一致", body.get("device") == "KOReader", str(body))
        check("拉到的 device_id 一致",
              body.get("device_id") == "kobo-clara", str(body))

        print("\n[3] 未注册的文档返回空记录（不是 404）")
        status, body = client.get("alice", "secret123", "nonexistent-doc")
        check("拉取不存在的文档返回 200", status == 200, f"实际 {status} {body}")
        check("空记录不含 percentage", "percentage" not in body, str(body))

        print("\n[4] 用户隔离")
        client.register("bob", "bobpass")
        status, body = client.get("bob", "bobpass", doc)
        check("bob 看不到 alice 的进度", "percentage" not in body, str(body))
        status, body = client.get("alice", "wrongpass", doc)
        check("密码错误读不到进度", status == 401, f"实际 {status}")

        print("\n[5] 跨设备：默读与 KOReader 交替上报")
        client.put("alice", "secret123", document=doc,
                   progress="/body/DocFragment[7]/body/div/p[9]/text().30",
                   percentage=0.55, device="Modu Windows",
                   device_id="modu-win-1")
        status, body = client.get("alice", "secret123", doc)
        check("后写覆盖前写",
              body.get("device") == "Modu Windows", str(body))
        check("百分比已更新",
              abs(float(body.get("percentage") or 0) - 0.55) < 1e-6, str(body))

        print("\n[6] 非法输入")
        status, body = client.put("alice", "secret123", percentage=0.5)
        check("缺少 document 返回 400", status == 400, f"实际 {status} {body}")
        status, body = client.put("alice", "secret123", document=doc,
                                   percentage="abc")
        check("percentage 非数字不崩溃", status == 200, f"实际 {status} {body}")
        status, body = client.request("GET", "/users/auth")
        check("缺少认证头返回 401", status == 401, f"实际 {status} {body}")
        status, body = client.request("GET", "/nonexistent")
        check("未知路径返回 404", status == 404, f"实际 {status} {body}")

        print("\n[7] 快照导出与恢复")
        store = service.store
        snapshot = store.export_snapshot()
        payload = json.loads(snapshot.decode())
        check("快照包含格式版本", payload.get("format") == 1, str(payload.get("format")))
        names = [u.get("username") for u in payload.get("users", [])
                 if isinstance(u, dict)]
        check("快照包含用户列表", "alice" in names, str(names))
        check("快照保留密码哈希",
              all(u.get("key") for u in payload.get("users", [])
                  if isinstance(u, dict)), str(payload.get("users")))
        check("快照进度条目带用户名",
              all(r.get("username") for r in payload.get("progress", [])),
              str(payload.get("progress"))[:200])
        check("快照包含进度条目", len(payload.get("progress", [])) >= 1,
              str(len(payload.get("progress", []))))

        # 模拟换机：清空后从快照恢复
        store._conn().execute("DELETE FROM progress")
        store._conn().execute("DELETE FROM users")
        check("清空后进度为 0", store.count_progress() == 0)
        restored = store.import_snapshot(snapshot)
        check("恢复条目数大于 0", restored >= 1, f"实际 {restored}")
        check("恢复后用户存在", store.user_count() >= 1, str(store.user_count()))
        status, body = client.get("alice", "secret123", doc)
        check("恢复后能读到进度", "percentage" in body, str(body))
        check("恢复后密码仍然有效",
              client.auth("alice", "secret123")[0] == 200)

        print("\n[8] 注册开关")
        server2, service2, base2, _ = start_server(workdir / "second",
                                                    allow_register=False)
        client2 = Client(base2)
        try:
            status, body = client2.register("carol", "x")
            check("关闭注册后返回 402", status == 402, f"实际 {status} {body}")
        finally:
            server2.shutdown()
            service2.store.close()
            kosyncd.SERVICE = service

            print("\n[9] 状态接口")
        status, body = client.status()
        check("状态返回 200", status == 200, f"实际 {status}")
        check("状态含版本号", body.get("version") == kosyncd.APP_VERSION,
              str(body.get("version")))
        check("状态含用户数", body.get("users", 0) >= 1, str(body.get("users")))

        print("\n[10] 官方规范补充端点")
        status, body = client.request("GET", "/healthcheck")
        check("healthcheck 返回 200 且 state=OK",
              status == 200 and body.get("state") == "OK", f"实际 {status} {body}")

        status, body = client.request("GET", "/robots.txt")
        check("robots.txt 返回 200", status == 200, f"实际 {status}")

        status, body = client.auth("alice", "secret123")
        check("users/auth 返回 last_activity",
              "last_activity" in body, str(body))

        print("\n[11] document 字段校验（官方只允许 A-Za-z0-9_）")
        status, body = client.put("alice", "secret123", document="bad:doc",
                                  percentage=0.1)
        check("含冒号的 document 被拒", status == 400, f"实际 {status} {body}")
        status, body = client.put("alice", "secret123", document="bad-doc",
                                  percentage=0.1)
        check("含连字符的 document 被拒", status == 400, f"实际 {status} {body}")
        status, body = client.put("alice", "secret123", document="good_doc1",
                                  percentage=0.1)
        check("合法 document 通过", status == 200, f"实际 {status} {body}")

        print("\n[12] 修改密码")
        status, body = client.request(
            "PUT", "/users/password", {"password": md5("newpass")},
            {"x-auth-user": "alice", "x-auth-key": md5("secret123")})
        check("改密码返回 200", status == 200, f"实际 {status} {body}")
        status, body = client.auth("alice", "newpass")
        check("新密码可登录", status == 200, f"实际 {status} {body}")
        status, body = client.auth("alice", "secret123")
        check("旧密码已失效", status == 401, f"实际 {status} {body}")
        # 改回原密码，方便后续用例
        client.request("PUT", "/users/password", {"password": md5("secret123")},
                       {"x-auth-user": "alice", "x-auth-key": md5("newpass")})

        print("\n[13] 注销账号")
        client.register("dave", "davepass")
        client.put("dave", "davepass", document="doc_dave", percentage=0.3)
        status, body = client.request(
            "DELETE", "/users/me", None,
            {"x-auth-user": "dave", "x-auth-key": md5("davepass")})
        check("注销返回 200", status == 200, f"实际 {status} {body}")
        status, body = client.auth("dave", "davepass")
        check("注销后无法登录", status == 401, f"实际 {status}")
        status, body = client.get("dave", "davepass", "doc_dave")
        check("注销后进度已删除", status == 401, f"实际 {status}")

    finally:
        server.shutdown()
        # keep-alive 的处理线程可能还持有 sqlite 连接，等它们退出再回收。
        server.server_close()
        time.sleep(0.3)
        service.store.close()

    print("\n" + "=" * 60)
    print(f"通过 {PASS} 项，失败 {FAIL} 项")
    if FAILURES:
        for item in FAILURES:
            print("  ✗ " + item)
    print("=" * 60)
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
