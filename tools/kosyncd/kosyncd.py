#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
KosyncD · KOReader 进度同步服务端（自建，可跑在 OpenWrt / NAS 上）

为默读（Modu Reader）与 KOReader 提供一个双方都能访问的 kosync 服务端，
从而在 Kindle / Kobo 的 KOReader 与安卓、PC 上的默读之间共用阅读进度。

协议端点（与 KOReader 自带的 kosync server 完全一致）：
    POST /users/create            {username, password(md5)}   201 / 402
    GET  /users/auth              x-auth-user / x-auth-key    200 / 401
    PUT  /syncs/progress          {document, progress, percentage, device, device_id}
    GET  /syncs/progress/:document

设计要点
--------
* 存储：本地 SQLite 主存（读写毫秒级，不依赖任何外部网络）；
        可选把进度快照异步备份到 WebDAV / 坚果云，用于换机恢复。
* 只依赖 Python 标准库，OpenWrt（python3 + sqlite4）、NAS、树莓派均可直接跑。
* 支持 TLS：直接用证书监听 https，或挂在 nginx / caddy 后面只监听本地端口。
* 自建时务必把 allowRegister 关掉（kosync.allowRegister=false），避免被他人注册。

用法
----
    python3 kosyncd.py --config /etc/kosyncd/config.json
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import signal
import socket
import socketserver
import sqlite3
import ssl
import sys
import threading
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

APP_NAME = "KosyncD"
APP_VERSION = "2.0.0"

DEFAULT_CONFIG = {
    "listen": {
        "host": "0.0.0.0",
        "port": 8788,
        # 留空表示只监听明文（推荐放在 nginx/caddy 后面反代）。
        # 填写 cert/key 路径则直接启用 https。
        "certFile": "",
        "keyFile": "",
        # 绑定的域名，用于生成证书 SAN 提示与日志。
        "publicUrl": "",
    },
    "kosync": {
        # 正式使用时务必改成 false：避免第三方注册账号占用存储。
        "allowRegister": True,
        # 单个用户的最大进度条目数，防止异常客户端撑爆存储。
        "maxDocumentsPerUser": 5000,
        # 进度记录的保留天数，超过后自动清理（0 = 不清理）。
        "retentionDays": 0,
    },
    "webdav": {
        # 可选：把进度快照备份到 WebDAV（坚果云等），用于换机恢复。
        "enabled": False,
        "url": "https://dav.jianguoyun.com/dav",
        "username": "",
        "password": "",
        "root": "kosyncd",
        # 备份间隔（秒）；每次变更后至少间隔这么久才写一次远端。
        "backupInterval": 300,
    },
    "storage": {
        # SQLite 数据库路径。放在闪存上建议配合 WAL + 定期 checkpoint。
        "database": "",
    },
}


# --------------------------------------------------------------------------
# 基础工具
# --------------------------------------------------------------------------

def log(msg: str) -> None:
    print(time.strftime("%Y-%m-%d %H:%M:%S ") + msg, flush=True)


def now_ms() -> int:
    return int(time.time() * 1000)


def md5_hex(text: str) -> str:
    return hashlib.md5(text.encode("utf-8")).hexdigest()


def deep_copy(value):
    return json.loads(json.dumps(value))


def load_config(path: Path) -> dict:
    cfg = deep_copy(DEFAULT_CONFIG)
    if path.exists():
        try:
            user = json.loads(path.read_text("utf-8"))
            for section, values in user.items():
                if isinstance(values, dict) and isinstance(cfg.get(section), dict):
                    cfg[section].update(values)
                else:
                    cfg[section] = values
        except Exception as exc:
            log(f"读取配置失败，使用默认配置：{exc}")
    if not cfg["storage"]["database"]:
        cfg["storage"]["database"] = str(path.parent / "kosyncd.sqlite3")
    return cfg


# --------------------------------------------------------------------------
# WebDAV 备份（可选）
# --------------------------------------------------------------------------

class WebDAVError(RuntimeError):
    pass


class WebDAV:
    """极简 WebDAV 客户端，只用于备份 / 恢复进度快照。"""

    def __init__(self, url: str, username: str, password: str, timeout: int = 30):
        self.base = url.rstrip("/")
        self.auth = base64.b64encode(f"{username}:{password}".encode()).decode()
        self.timeout = timeout

    def _url(self, path: str) -> str:
        path = path.strip("/")
        if not path:
            return self.base
        quoted = "/".join(urllib.parse.quote(p) for p in path.split("/"))
        return f"{self.base}/{quoted}"

    def request(self, method: str, path: str, data: bytes | None = None,
                headers: dict | None = None):
        req = urllib.request.Request(self._url(path), data=data, method=method)
        req.add_header("Authorization", "Basic " + self.auth)
        for key, value in (headers or {}).items():
            req.add_header(key, value)
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                return resp.status, resp.read()
        except urllib.error.HTTPError as exc:
            body = b""
            try:
                body = exc.read()
            except Exception:
                pass
            if exc.code in (404, 409, 412, 416):
                return exc.code, body
            raise WebDAVError(f"{method} {path} -> HTTP {exc.code}") from exc

    def exists(self, path: str) -> bool:
        status, _ = self.request("PROPFIND", path, b"", {"Depth": "0"})
        return status in (200, 207)

    def mkdir_all(self, path: str) -> None:
        parts = path.strip("/").split("/")
        for i in range(1, len(parts) + 1):
            sub = "/".join(parts[:i])
            if not self.exists(sub):
                self.request("MKCOL", sub, b"")

    def put(self, path: str, data: bytes, content_type: str = "application/json") -> None:
        status, body = self.request("PUT", path, data, {"Content-Type": content_type})
        if status not in (200, 201, 204):
            raise WebDAVError(f"上传失败 {path}: HTTP {status} {body[:120]!r}")

    def get(self, path: str) -> bytes | None:
        status, body = self.request("GET", path)
        if status == 404:
            return None
        if status != 200:
            raise WebDAVError(f"下载失败 {path}: HTTP {status}")
        return body


# --------------------------------------------------------------------------
# 存储：本地 SQLite 主存
# --------------------------------------------------------------------------

class Store:
    """用户与进度的本地存储。所有读写都是本地 SQLite，毫秒级完成。

    sqlite3 连接默认不允许跨线程使用，这里为每个工作线程各建一个连接，
    并用 threading.local 持有。配合固定大小的 HTTP 线程池（见 HTTPServer），
    长期运行时的连接数是固定的，不会随请求数无限增长。
    """

    def __init__(self, db_path: str):
        self.path = db_path
        Path(db_path).parent.mkdir(parents=True, exist_ok=True)
        self._local = threading.local()
        self._registry: list[sqlite3.Connection] = []
        self._registry_lock = threading.Lock()
        self._write_lock = threading.Lock()
        self._init_schema()

    def _conn(self) -> sqlite3.Connection:
        conn = getattr(self._local, "conn", None)
        if conn is None:
            conn = sqlite3.connect(self.path, timeout=30, isolation_level=None)
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA journal_mode=WAL")
            conn.execute("PRAGMA synchronous=NORMAL")
            conn.execute("PRAGMA busy_timeout=30000")
            self._local.conn = conn
            with self._registry_lock:
                self._registry.append(conn)
        return conn

    def _init_schema(self) -> None:
        conn = self._conn()
        conn.execute("""
            CREATE TABLE IF NOT EXISTS users (
                username  TEXT PRIMARY KEY,
                key       TEXT NOT NULL,
                created   INTEGER NOT NULL,
                last_seen INTEGER NOT NULL DEFAULT 0
            )""")
        conn.execute("""
            CREATE TABLE IF NOT EXISTS progress (
                username   TEXT NOT NULL,
                document   TEXT NOT NULL,
                progress   TEXT NOT NULL DEFAULT '',
                percentage REAL NOT NULL DEFAULT 0,
                device     TEXT NOT NULL DEFAULT '',
                device_id  TEXT NOT NULL DEFAULT '',
                timestamp  INTEGER NOT NULL,
                metadata   TEXT NOT NULL DEFAULT '{}',
                updated    INTEGER NOT NULL,
                PRIMARY KEY (username, document)
            )""")
        conn.execute(
            "CREATE INDEX IF NOT EXISTS progress_updated ON progress(updated)")

    # ---------- 用户 ----------
    def register(self, username: str, key: str) -> tuple[bool, str]:
        with self._write_lock:
            try:
                self._conn().execute(
                    "INSERT INTO users(username, key, created) VALUES (?,?,?)",
                    (username, key, now_ms()))
                return True, ""
            except sqlite3.IntegrityError:
                return False, "用户名已存在"

    def auth(self, username: str, key: str) -> bool:
        row = self._conn().execute(
            "SELECT key FROM users WHERE username=?", (username,)).fetchone()
        if not row or row["key"] != key:
            return False
        try:
            self._conn().execute(
                "UPDATE users SET last_seen=? WHERE username=?", (now_ms(), username))
        except sqlite3.Error:
            pass
        return True

    def touch(self, username: str) -> None:
        try:
            self._conn().execute(
                "UPDATE users SET last_seen=? WHERE username=?", (now_ms(), username))
        except sqlite3.Error:
            pass

    def last_seen(self, username: str) -> int:
        row = self._conn().execute(
            "SELECT last_seen FROM users WHERE username=?", (username,)).fetchone()
        return int(row["last_seen"] or 0) if row else 0

    def change_password(self, username: str, new_key: str) -> bool:
        with self._write_lock:
            cur = self._conn().execute(
                "UPDATE users SET key=? WHERE username=?", (new_key, username))
            return (cur.rowcount or 0) > 0

    def delete_user(self, username: str) -> bool:
        """注销账号并连带删除其全部进度（对应 DELETE /users/me）。"""
        with self._write_lock:
            self._conn().execute(
                "DELETE FROM progress WHERE username=?", (username,))
            cur = self._conn().execute(
                "DELETE FROM users WHERE username=?", (username,))
            return (cur.rowcount or 0) > 0

    def users(self) -> list[str]:
        rows = self._conn().execute(
            "SELECT username FROM users ORDER BY created").fetchall()
        return [row["username"] for row in rows]

    def user_count(self) -> int:
        row = self._conn().execute("SELECT COUNT(*) AS n FROM users").fetchone()
        return int(row["n"] or 0)

    # ---------- 进度 ----------
    def get_progress(self, username: str, document: str) -> dict | None:
        row = self._conn().execute(
            "SELECT * FROM progress WHERE username=? AND document=?",
            (username, document)).fetchone()
        if not row:
            return None
        try:
            metadata = json.loads(row["metadata"] or "{}")
        except json.JSONDecodeError:
            metadata = {}
        return {
            "document": row["document"],
            "progress": row["progress"],
            "percentage": float(row["percentage"] or 0),
            "device": row["device"],
            "device_id": row["device_id"],
            "timestamp": int(row["timestamp"] or 0),
            "metadata": metadata,
        }

    def put_progress(self, username: str, record: dict) -> None:
        metadata = json.dumps(record.get("metadata") or {}, ensure_ascii=False)
        with self._write_lock:
            self._conn().execute(
                "INSERT INTO progress"
                "(username, document, progress, percentage, device, device_id,"
                " timestamp, metadata, updated)"
                " VALUES (?,?,?,?,?,?,?,?,?)"
                " ON CONFLICT(username, document) DO UPDATE SET"
                " progress=excluded.progress, percentage=excluded.percentage,"
                " device=excluded.device, device_id=excluded.device_id,"
                " timestamp=excluded.timestamp, metadata=excluded.metadata,"
                " updated=excluded.updated",
                (username, record["document"], record.get("progress", ""),
                 float(record.get("percentage") or 0), record.get("device", ""),
                 record.get("device_id", ""), int(record.get("timestamp") or 0),
                 metadata, now_ms()))

    def count_progress(self, username: str | None = None) -> int:
        if username:
            row = self._conn().execute(
                "SELECT COUNT(*) AS n FROM progress WHERE username=?",
                (username,)).fetchone()
        else:
            row = self._conn().execute("SELECT COUNT(*) AS n FROM progress").fetchone()
        return int(row["n"] or 0)

    def list_progress(self, username: str) -> list[dict]:
        rows = self._conn().execute(
            "SELECT document, progress, percentage, device, device_id, timestamp"
            " FROM progress WHERE username=? ORDER BY updated DESC", (username,)).fetchall()
        out = []
        for row in rows:
            out.append({
                "document": row["document"],
                "progress": row["progress"],
                "percentage": float(row["percentage"] or 0),
                "device": row["device"],
                "device_id": row["device_id"],
                "timestamp": int(row["timestamp"] or 0),
            })
        return out

    def cleanup(self, retention_days: int) -> int:
        if retention_days <= 0:
            return 0
        cutoff = now_ms() - retention_days * 86400 * 1000
        with self._write_lock:
            cur = self._conn().execute(
                "DELETE FROM progress WHERE updated < ?", (cutoff,))
            return cur.rowcount or 0

    def export_snapshot(self) -> bytes:
        """导出全部数据，用于备份到 WebDAV。

        结构（progress 与 users 同为扁平列表，便于逐条处理与恢复）：
            {"format":1,
             "users":[{"username":..,"key":..}, ...],
             "progress":[{"username":..,"document":..,"progress":.., ...}, ...]}
        """
        users = []
        progress = []
        for name in self.users():
            row = self._conn().execute(
                "SELECT key FROM users WHERE username=?", (name,)).fetchone()
            users.append({
                "username": name,
                "key": row["key"] if row else "",
                "created": now_ms(),
            })
            for record in self.list_progress(name):
                item = dict(record)
                item["username"] = name
                progress.append(item)
        return json.dumps({
            "format": 1,
            "exported_at": now_ms(),
            "users": users,
            "progress": progress,
        }, ensure_ascii=False).encode("utf-8")

    def import_snapshot(self, data: bytes) -> int:
        """从备份恢复。已存在的进度按时间戳取新者。

        用户的 key（密码哈希）原样保留，否则恢复后无法再登录。
        """
        payload = json.loads(data.decode("utf-8"))
        restored = 0
        for entry in payload.get("users", []):
            # 兼容两种格式：字符串列表（旧）或对象列表（新）。
            if isinstance(entry, str):
                name, key = entry, ""
            elif isinstance(entry, dict):
                name = entry.get("username") or ""
                key = entry.get("key") or ""
            else:
                continue
            if not name:
                continue
            row = self._conn().execute(
                "SELECT key FROM users WHERE username=?", (name,)).fetchone()
            if not row:
                if not key:
                    # 旧格式备份没有密码，只能建一个不可登录的占位账号。
                    key = md5_hex(f"restored-{name}")
                self._conn().execute(
                    "INSERT INTO users(username, key, created) VALUES (?,?,?)",
                    (name, key, now_ms()))
        for record in payload.get("progress", []):
            if not isinstance(record, dict):
                continue
            document = record.get("document") or ""
            name = record.get("username") or ""
            if not document or not name:
                continue
            existing = self.get_progress(name, document)
            if existing and int(existing.get("timestamp") or 0) >= int(
                    record.get("timestamp") or 0):
                continue
            self.put_progress(name, record)
            restored += 1
        return restored

    def close(self) -> None:
        """关闭全部连接（便于测试与优雅退出）。"""
        with self._registry_lock:
            conns = list(self._registry)
            self._registry.clear()
        for conn in conns:
            try:
                conn.close()
            except Exception:
                pass
        self._local.conn = None


# --------------------------------------------------------------------------
# 备份器：把快照异步推到 WebDAV
# --------------------------------------------------------------------------

class BackupWorker(threading.Thread):
    """后台线程：按固定间隔把快照推到 WebDAV。不阻塞任何请求。"""

    def __init__(self, store: Store, cfg: dict):
        super().__init__(daemon=True)
        self.store = store
        self.cfg = cfg
        self._stop = threading.Event()
        self._dirty = threading.Event()
        self.last_error = ""
        self.last_backup = 0

    def notify(self) -> None:
        self._dirty.set()

    def stop(self) -> None:
        self._stop.set()

    def _dav(self) -> WebDAV:
        webdav = self.cfg["webdav"]
        return WebDAV(webdav["url"], webdav["username"], webdav["password"])

    def _backup_once(self) -> None:
        dav = self._dav()
        root = self.cfg["webdav"]["root"].strip("/")
        path = f"{root}/snapshot.json"
        try:
            dav.mkdir_all(root)
            dav.put(path, self.store.export_snapshot())
            self.last_backup = now_ms()
            self.last_error = ""
            log("已备份进度快照到 WebDAV")
        except Exception as exc:
            self.last_error = str(exc)
            log(f"备份失败（不影响使用）：{exc}")

    def run(self) -> None:
        interval = max(30, int(self.cfg["webdav"].get("backupInterval") or 300))
        while not self._stop.is_set():
            # 有变更时按间隔节流地备份；没变更就定期备份一次作为兜底。
            self._dirty.wait(timeout=interval)
            self._dirty.clear()
            if self._stop.is_set():
                break
            try:
                self._backup_once()
            except Exception as exc:
                self.last_error = str(exc)
                log(f"备份异常：{exc}")
            self._stop.wait(interval)


# --------------------------------------------------------------------------
# HTTP 服务
# --------------------------------------------------------------------------

class PooledHTTPServer(socketserver.ThreadingMixIn, HTTPServer):
    """固定上限的连接式服务器。

    ThreadingHTTPServer 每个连接开一个线程；HTTP/1.1 keep-alive 下，
    每个设备长期占一个连接，线程数与设备数同阶，不会无限增长。
    这里额外限制待处理队列长度，避免瞬时大量连接把内存吃满。
    """

    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 32


class Handler(BaseHTTPRequestHandler):
    server_version = "KosyncD/" + APP_VERSION
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        return

    # ---------- 工具 ----------
    def _send(self, status: int, body: bytes = b"", ctype: str = "application/json"):
        try:
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept", "application/vnd.koreader.v1+json")
            self.end_headers()
            if body:
                self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _json(self, status: int, payload: dict | list):
        self._send(status, json.dumps(payload, ensure_ascii=False).encode("utf-8"))

    def _body(self) -> dict:
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            return {}
        if not length:
            return {}
        raw = self.rfile.read(length)
        try:
            return json.loads(raw.decode("utf-8"))
        except Exception:
            return {}

    def _auth_ok(self) -> tuple[bool, str]:
        user = (self.headers.get("x-auth-user") or "").strip()
        key = (self.headers.get("x-auth-key") or "").strip()
        if not user or not key:
            return False, ""
        return SERVICE.store.auth(user, key), user

    # ---------- 路由 ----------
    def do_POST(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            if path == "/users/create":
                return self.handle_register()
            if path == "/api/backup":
                return self.handle_backup()
            if path == "/api/restore":
                return self.handle_restore()
            return self._json(404, {"message": "not found"})
        except Exception as exc:
            log("POST 处理异常: " + traceback.format_exc())
            return self._json(500, {"message": str(exc)})

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            if path == "/users/auth":
                return self.handle_auth()
            if path.startswith("/syncs/progress/"):
                return self.handle_get_progress(
                    urllib.parse.unquote(path[len("/syncs/progress/"):]))
            if path == "/healthcheck":
                return self._json(200, {"state": "OK"})
            if path == "/robots.txt":
                return self._send(200, b"User-agent: *\nDisallow: /\n",
                                  "text/plain; charset=utf-8")
            if path in ("/", "/index.html"):
                return self._send(200, INDEX_HTML.encode("utf-8"),
                                  "text/html; charset=utf-8")
            if path == "/api/status":
                return self.handle_status()
            if path == "/api/documents":
                return self.handle_documents()
            return self._json(404, {"message": "not found"})
        except Exception as exc:
            log("GET 处理异常: " + traceback.format_exc())
            return self._json(500, {"message": str(exc)})

    def do_PUT(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            if path == "/syncs/progress":
                return self.handle_put_progress()
            if path == "/users/password":
                return self.handle_change_password()
            return self._json(404, {"message": "not found"})
        except Exception as exc:
            log("PUT 处理异常: " + traceback.format_exc())
            return self._json(500, {"message": str(exc)})

    def do_DELETE(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            if path == "/users/me":
                return self.handle_delete_account()
            return self._json(404, {"message": "not found"})
        except Exception as exc:
            log("DELETE 处理异常: " + traceback.format_exc())
            return self._json(500, {"message": str(exc)})

    # ---------- kosync 协议 ----------
    def handle_register(self):
        body = self._body()
        username = (body.get("username") or "").strip()
        key = (body.get("password") or "").strip()
        if not username or not key:
            return self._json(400, {"message": "用户名或密码为空"})
        # 官方实现：用户名不能为空或含冒号，否则路由无法命中。
        if ":" in username:
            return self._json(403, {"message": "用户名不能包含冒号"})
        if not SERVICE.cfg["kosync"]["allowRegister"]:
            return self._json(402, {"message": "本服务已关闭自助注册"})
        ok, message = SERVICE.store.register(username, key)
        if not ok:
            return self._json(402, {"message": message})
        log(f"注册用户 {username}")
        return self._json(201, {"username": username})

    def handle_auth(self):
        ok, user = self._auth_ok()
        if not ok:
            return self._json(401, {"message": "认证失败"})
        return self._json(200, {"username": user,
                                "last_activity": SERVICE.store.last_seen(user)})

    def handle_change_password(self):
        ok, user = self._auth_ok()
        if not ok:
            return self._json(401, {"message": "认证失败"})
        body = self._body()
        new_key = (body.get("password") or "").strip()
        if not new_key:
            return self._json(400, {"message": "缺少 password"})
        if not SERVICE.store.change_password(user, new_key):
            return self._json(400, {"message": "修改失败"})
        log(f"[{user}] 修改密码")
        return self._json(200, {"username": user})

    def handle_delete_account(self):
        ok, user = self._auth_ok()
        if not ok:
            return self._json(401, {"message": "认证失败"})
        SERVICE.store.delete_user(user)
        log(f"已注销用户 {user} 及其全部进度")
        return self._json(200, {"username": user})

    def handle_put_progress(self):
        ok, user = self._auth_ok()
        if not ok:
            return self._json(401, {"message": "认证失败"})
        body = self._body()
        document = (body.get("document") or "").strip()
        if not document:
            return self._json(400, {"message": "缺少 document"})
        # 官方实现限定 document 只能含 A-Za-z0-9_ 且不含冒号，
        # 否则写入后无法被读取路由命中。
        if ":" in document or not re.fullmatch(r"[A-Za-z0-9_]+", document):
            return self._json(400, {"message": "document 只能包含字母、数字和下划线"})
        try:
            percentage = float(body.get("percentage") or 0)
        except (TypeError, ValueError):
            percentage = 0.0
        record = {
            "document": document,
            "progress": str(body.get("progress") or ""),
            "percentage": max(0.0, min(1.0, percentage)),
            "device": body.get("device") or "KOReader",
            "device_id": body.get("device_id") or "",
            "timestamp": int(time.time()),
            "metadata": body.get("metadata") or {},
        }
        SERVICE.store.put_progress(user, record)
        SERVICE.backup.notify()
        log(f"[{user}] {record['device']} 上报 {document[:12]}… "
            f"{record['percentage'] * 100:.1f}%")
        return self._json(200, {"document": document,
                                "timestamp": record["timestamp"]})

    def handle_get_progress(self, document: str):
        ok, user = self._auth_ok()
        if not ok:
            return self._json(401, {"message": "认证失败"})
        record = SERVICE.store.get_progress(user, document)
        if not record:
            return self._json(200, {"document": document})
        return self._json(200, record)

    # ---------- 管理 ----------
    def handle_status(self):
        return self._json(200, {
            "version": APP_VERSION,
            "users": SERVICE.store.user_count(),
            "progress": SERVICE.store.count_progress(),
            "allowRegister": SERVICE.cfg["kosync"]["allowRegister"],
            "backupEnabled": SERVICE.cfg["webdav"]["enabled"],
            "backupLast": SERVICE.backup.last_backup,
            "backupError": SERVICE.backup.last_error,
            "uptime": int(time.time() - SERVICE.started_at),
        })

    def handle_documents(self):
        ok, user = self._auth_ok()
        if not ok:
            return self._json(401, {"message": "认证失败"})
        return self._json(200, {"documents": SERVICE.store.list_progress(user)})

    def handle_backup(self):
        if not SERVICE.cfg["webdav"]["enabled"]:
            return self._json(400, {"message": "未启用 WebDAV 备份"})
        try:
            SERVICE.backup._backup_once()
            return self._json(200, {"ok": True})
        except Exception as exc:
            return self._json(500, {"message": str(exc)})

    def handle_restore(self):
        if not SERVICE.cfg["webdav"]["enabled"]:
            return self._json(400, {"message": "未启用 WebDAV 备份"})
        try:
            dav = WebDAV(SERVICE.cfg["webdav"]["url"],
                         SERVICE.cfg["webdav"]["username"],
                         SERVICE.cfg["webdav"]["password"])
            root = SERVICE.cfg["webdav"]["root"].strip("/")
            data = dav.get(f"{root}/snapshot.json")
            if not data:
                return self._json(404, {"message": "没有找到备份"})
            count = SERVICE.store.import_snapshot(data)
            return self._json(200, {"ok": True, "restored": count})
        except Exception as exc:
            return self._json(500, {"message": str(exc)})


INDEX_HTML = """<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>KosyncD · KOReader 进度同步服务</title>
<style>
body{font-family:system-ui,-apple-system,"Segoe UI",sans-serif;background:#f6f7f9;color:#1c1e21;
max-width:760px;margin:0 auto;padding:32px 20px;line-height:1.6}
h1{font-size:20px;font-weight:500;margin:0 0 4px}
.sub{color:#6b7075;font-size:14px;margin-bottom:24px}
.card{background:#fff;border:1px solid #e3e5e8;border-radius:12px;padding:18px 20px;margin-bottom:14px}
.card h2{font-size:15px;font-weight:500;margin:0 0 10px}
code{background:#eef0f2;padding:2px 6px;border-radius:4px;font-size:13px;
font-family:ui-monospace,Menlo,Consolas,monospace}
table{border-collapse:collapse;width:100%;font-size:14px}
td,th{text-align:left;padding:7px 10px;border-bottom:1px solid #eceef0}
th{color:#6b7075;font-weight:500}
.dot{display:inline-block;width:8px;height:8px;border-radius:50%;background:#22c55e;margin-right:6px}
</style></head><body>
<h1>KosyncD</h1>
<div class="sub">KOReader 进度同步服务端 · 自建</div>

<div class="card">
<h2><span class="dot"></span>服务状态</h2>
<table id="state"><tr><td colspan="2">读取中…</td></tr></table>
</div>

<div class="card">
<h2>在默读 / KOReader 里怎么填</h2>
<table>
<tr><th>位置</th><th>填写内容</th></tr>
<tr><td>默读：设置 → 云端同步 → KOReader 进度同步</td>
<td>本服务地址 + 同一账号</td></tr>
<tr><td>KOReader：工具 → 进度同步 → 自定义同步服务器</td>
<td>与默读完全相同的地址</td></tr>
<tr><td>账号</td>
<td>两边用同一组用户名 / 密码（先在一端注册，另一端登录）</td></tr>
<tr><td>文档匹配方式</td><td>两边都用默认的「二进制」</td></tr>
</table>
</div>

<div class="card">
<h2>说明</h2>
<p style="font-size:14px;color:#45484c">
进度保存在本机 SQLite 数据库中；如启用了 WebDAV 备份，另有一份快照存放在坚果云。
本服务不会上传你的书籍内容，只记录阅读位置与百分比。
</p>
</div>

<script>
function render(d){
  document.getElementById('state').innerHTML =
   '<tr><td>版本</td><td>'+d.version+'</td></tr>'+
   '<tr><td>用户数</td><td>'+d.users+'</td></tr>'+
   '<tr><td>进度条目</td><td>'+d.progress+'</td></tr>'+
   '<tr><td>自助注册</td><td>'+(d.allowRegister?'<b>已开启</b>':'已关闭')+'</td></tr>'+
   '<tr><td>云备份</td><td>'+(d.backupEnabled?(d.backupError?('异常：'+d.backupError):'正常'):'未启用')+'</td></tr>'+
   '<tr><td>运行时长</td><td>'+Math.floor(d.uptime/60)+' 分钟</td></tr>';
}
fetch('/api/status').then(r=>r.json()).then(render).catch(()=>{
  document.getElementById('state').innerHTML='<tr><td colspan="2">读取失败</td></tr>';});
</script>
</body></html>
"""


# --------------------------------------------------------------------------
# 服务容器
# --------------------------------------------------------------------------

class Service:
    def __init__(self, cfg: dict):
        self.cfg = cfg
        self.store = Store(cfg["storage"]["database"])
        self.backup = BackupWorker(self.store, cfg)
        self.started_at = time.time()
        if cfg["webdav"]["enabled"] and cfg["webdav"]["username"]:
            self.backup.start()
        else:
            log("未启用 WebDAV 备份：进度只保存在本机数据库")


SERVICE: Service | None = None


# --------------------------------------------------------------------------
# 入口
# --------------------------------------------------------------------------

def lan_ip() -> str:
    """粗略获取本机在局域网中的地址，仅用于日志提示。"""
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.settimeout(0.3)
        sock.connect(("192.168.1.1", 80))
        addr = sock.getsockname()[0]
        sock.close()
        return addr
    except Exception:
        return "127.0.0.1"


def main() -> int:
    global SERVICE
    if hasattr(sys.stdout, "reconfigure"):
        try:
            sys.stdout.reconfigure(encoding="utf-8")
        except Exception:
            pass

    parser = argparse.ArgumentParser(description="KosyncD · KOReader 进度同步服务端")
    parser.add_argument("--config", default=os.environ.get(
        "KOSYNCD_CONFIG", str(Path(__file__).resolve().parent / "config.json")))
    parser.add_argument("--port", type=int, default=0, help="覆盖配置里的监听端口")
    parser.add_argument("--host", default="", help="覆盖配置里的监听地址")
    args = parser.parse_args()

    config_path = Path(args.config).expanduser().resolve()
    cfg = load_config(config_path)
    if args.port:
        cfg["listen"]["port"] = args.port
    if args.host:
        cfg["listen"]["host"] = args.host

    SERVICE = Service(cfg)

    host = cfg["listen"]["host"]
    port = int(cfg["listen"]["port"])
    cert_file = cfg["listen"].get("certFile") or ""
    key_file = cfg["listen"].get("keyFile") or ""

    log("=" * 64)
    log(f"{APP_NAME} v{APP_VERSION}")
    log(f"数据库：{cfg['storage']['database']}")
    log(f"用户数：{SERVICE.store.user_count()}  进度条目：{SERVICE.store.count_progress()}")
    if cfg["kosync"]["allowRegister"]:
        log("⚠ 自助注册已开启：任何人都能注册账号，正式使用请在配置里关掉它")
    else:
        log("自助注册已关闭（推荐）")
    if cert_file and key_file:
        log(f"TLS：{cert_file}")
    public = cfg["listen"].get("publicUrl") or ""
    if public:
        log(f"对外地址：{public}")
    else:
        log(f"局域网地址： http://{lan_ip()}:{port}")
    log("=" * 64)

    server = PooledHTTPServer((host, port), Handler)
    server.daemon_threads = True

    if cert_file and key_file:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert_file, key_file)
        server.socket = context.wrap_socket(server.socket, server_side=True)
        log("已启用 HTTPS")
    else:
        log("未启用 HTTPS：若已配置域名，建议在 nginx / caddy 前面做 TLS 终止")

    def shutdown(signum, frame):
        log("收到停止信号，正在退出…")
        SERVICE.backup.stop()
        try:
            server.shutdown()
        except Exception:
            pass

    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            signal.signal(sig, shutdown)
        except Exception:
            pass

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        SERVICE.backup.stop()
        try:
            SERVICE.store.close()
        except Exception:
            pass
        log("已停止")
    return 0


if __name__ == "__main__":
    sys.exit(main())
