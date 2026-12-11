#!/bin/sh
set -eu

# 不跟随跳转；内置 HTTPS 模式也由 Nginx 保留 /api/health 的 HTTP 路由。
check_health() {
    status=$(curl --noproxy '*' -sS --connect-timeout 2 --max-time 4 \
        -o /dev/null -w '%{http_code}' "$1") || return 1
    if [ "$status" != 200 ]; then
        printf 'Health check returned HTTP %s\n' "$status" >&2
        return 1
    fi
}

check_health "http://127.0.0.1/api/health"
check_health "http://${PANSOU_HOST:-127.0.0.1}:${PANSOU_PORT:-${PORT:-8888}}/api/health"
