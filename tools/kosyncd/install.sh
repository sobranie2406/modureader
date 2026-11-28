#!/bin/sh
# KosyncD 一键安装脚本（OpenWrt / 通用 Linux）
#
# 用法：
#   sh install.sh              # 安装到 /opt/kosyncd，注册开机自启
#   sh install.sh --no-proxy   # 同时生成一份反代提示（默认生成）
#
# 说明：
#   - 只依赖 python3（OpenWrt 需 opkg install python3 sqlite3）
#   - 默认只监听 127.0.0.1，配合 nginx/caddy 反代提供 https 域名访问

set -e

APP_DIR=/opt/kosyncd
CONF_DIR=/etc/kosyncd
DATA_DIR=/var/lib/kosyncd
SRC_DIR=$(cd "$(dirname "$0")" && pwd)

echo "=== KosyncD 安装 ==="

# --- 检查 python3 ---
if ! command -v python3 >/dev/null 2>&1; then
    echo "找不到 python3。"
    echo "  OpenWrt: opkg update && opkg install python3 sqlite3"
    echo "  Debian:  apt install python3"
    exit 1
fi

# --- 检查 sqlite3 模块 ---
if ! python3 -c "import sqlite3" 2>/dev/null; then
    echo "python3 缺少 sqlite3 模块。"
    echo "  OpenWrt: opkg install python3-sqlite3 libsqlite3"
    echo "  Debian:  apt install python3 (通常已内置)"
    exit 1
fi

echo "python3: $(python3 -V 2>&1)"

# --- 建目录 ---
mkdir -p "$APP_DIR" "$CONF_DIR" "$DATA_DIR"

# --- 复制程序 ---
cp "$SRC_DIR/kosyncd.py" "$APP_DIR/kosyncd.py"
chmod +x "$APP_DIR/kosyncd.py"
echo "已安装到 $APP_DIR/kosyncd.py"

# --- 配置文件 ---
if [ -f "$CONF_DIR/config.json" ]; then
    echo "保留已有配置 $CONF_DIR/config.json"
else
    cp "$SRC_DIR/deploy/config.json.example" "$CONF_DIR/config.json"
    # 把数据库路径指到数据目录
    sed -i "s|\"database\": \"\"|\"database\": \"$DATA_DIR/kosyncd.sqlite3\"|" \
        "$CONF_DIR/config.json"
    chmod 600 "$CONF_DIR/config.json"
    echo "已生成配置 $CONF_DIR/config.json"
    echo ""
    echo ">>> 请编辑该文件，至少确认："
    echo "    kosync.allowRegister —— 正式使用后建议改成 false（避免被他人注册）"
    echo "    listen.publicUrl    —— 填你对外的 https 域名（仅用于日志显示）"
    echo ""
fi

# --- 注册服务 ---
if [ -f /etc/init.d/kosyncd ]; then
    :
elif [ -f /etc/rc.d/init.d/kosyncd ]; then
    :
else
    if [ -f "$SRC_DIR/deploy/kosyncd.init" ]; then
        cp "$SRC_DIR/deploy/kosyncd.init" /etc/init.d/kosyncd
        chmod +x /etc/init.d/kosyncd
        /etc/init.d/kosyncd enable 2>/dev/null || true
        echo "已注册 OpenWrt 开机自启（/etc/init.d/kosyncd enable）"
    fi
fi

if [ -d /etc/systemd/system ] && [ -f "$SRC_DIR/deploy/kosyncd.service" ]; then
    cp "$SRC_DIR/deploy/kosyncd.service" /etc/systemd/system/kosyncd.service
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable kosyncd 2>/dev/null || true
    echo "已注册 systemd 开机自启（systemctl enable kosyncd）"
fi

echo ""
echo "=== 安装完成 ==="
echo "启动：   /etc/init.d/kosyncd start        （或 systemctl start kosyncd）"
echo "状态：   /etc/init.d/kosyncd status"
echo "日志：   logread -e kosyncd              （或 journalctl -u kosyncd -f）"
echo "本机测试：curl http://127.0.0.1:8788/healthcheck"
echo ""
echo "下一步：配置反向代理以启用 https 域名访问，参考 deploy/ 下的示例文件。"
