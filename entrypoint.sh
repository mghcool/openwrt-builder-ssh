#!/bin/sh
set -eu

BUILD_USER=buildbot
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

case "$PUID" in ''|*[!0-9]*) echo "PUID must be numeric" >&2; exit 1;; esac
case "$PGID" in ''|*[!0-9]*) echo "PGID must be numeric" >&2; exit 1;; esac
if [ "$PUID" -eq 0 ] || [ "$PGID" -eq 0 ]; then
    echo "PUID/PGID must be > 0" >&2
    exit 1
fi

BUILD_HOME=$(getent passwd "$BUILD_USER" | cut -d: -f6)
[ -n "$BUILD_HOME" ] || { echo "user $BUILD_USER not found" >&2; exit 1; }
CUR_UID=$(id -u "$BUILD_USER")
CUR_GID=$(id -g "$BUILD_USER")

# 按 PUID/PGID 重映射 buildbot 用户的 UID/GID
if [ "$CUR_GID" != "$PGID" ]; then
    groupmod -o -g "$PGID" "$BUILD_USER"
fi
if [ "$CUR_UID" != "$PUID" ]; then
    usermod -o -u "$PUID" -g "$PGID" "$BUILD_USER"
fi
if [ "$CUR_UID" != "$PUID" ] || [ "$CUR_GID" != "$PGID" ]; then
    # 首次改变 UID/GID 时需要递归 chown；/builder 很大时可能较慢，之后启动会跳过
    chown -R "$PUID:$PGID" "$BUILD_HOME"
fi

# 用户名 + 密码登录：密码来自 USER_PASSWORD_FILE 或 USER_PASSWORD
USER_PW=""
if [ -n "${USER_PASSWORD_FILE:-}" ] && [ -f "$USER_PASSWORD_FILE" ]; then
    USER_PW=$(cat "$USER_PASSWORD_FILE")
elif [ -n "${USER_PASSWORD:-}" ]; then
    USER_PW="$USER_PASSWORD"
fi
if [ -n "$USER_PW" ]; then
    printf '%s:%s\n' "$BUILD_USER" "$USER_PW" | chpasswd
else
    # 没设密码时把 '!' 改成 '*'，避免 sshd 把账户判为 locked；此时只能靠公钥登录
    usermod -p '*' "$BUILD_USER"
fi

mkdir -p /run/sshd "$BUILD_HOME/.ssh"
chown "$PUID:$PGID" "$BUILD_HOME" "$BUILD_HOME/.ssh"
chmod 755 "$BUILD_HOME"
chmod 700 "$BUILD_HOME/.ssh"

# 公钥注入（可选）：文件 > 环境变量 > URL；都不给则沿用卷里已有的 authorized_keys
AUTH_KEYS="$BUILD_HOME/.ssh/authorized_keys"
touch "$AUTH_KEYS"
if [ -n "${PUBLIC_KEY_FILE:-}" ] && [ -f "$PUBLIC_KEY_FILE" ]; then
    cat "$PUBLIC_KEY_FILE" >> "$AUTH_KEYS"
elif [ -n "${PUBLIC_KEY:-}" ]; then
    printf '%s\n' "$PUBLIC_KEY" >> "$AUTH_KEYS"
elif [ -n "${PUBLIC_KEY_URL:-}" ]; then
    curl -fsSL "$PUBLIC_KEY_URL" >> "$AUTH_KEYS" || echo "WARN: failed to fetch PUBLIC_KEY_URL" >&2
fi
sort -u "$AUTH_KEYS" -o "$AUTH_KEYS"
chown "$PUID:$PGID" "$AUTH_KEYS"
chmod 600 "$AUTH_KEYS"

# 密码免输入的 sudo（方便用 buildbot 用户 apt 装包）；SUDO_ACCESS=false 可关闭
if [ "${SUDO_ACCESS:-true}" = "false" ]; then
    rm -f /etc/sudoers.d/buildbot
else
    printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$BUILD_USER" > /etc/sudoers.d/buildbot
    chmod 440 /etc/sudoers.d/buildbot
fi

if [ -n "${TZ:-}" ] && [ -f "/usr/share/zoneinfo/$TZ" ]; then
    ln -snf "/usr/share/zoneinfo/$TZ" /etc/localtime
    printf '%s\n' "$TZ" > /etc/timezone
fi

# 使用 Debian 默认的 /etc/ssh/sshd_config 启动 sshd（-D 前台，-e 日志到 stderr）
exec /usr/sbin/sshd -D -e
