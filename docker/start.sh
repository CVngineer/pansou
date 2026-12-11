#!/bin/bash
set -e

# 后端监听端口与 Nginx 代理端口统一；PANSOU_PORT 优先于 PORT。
export PANSOU_PORT=${PANSOU_PORT:-${PORT:-8888}}
export PORT=$PANSOU_PORT
export PANSOU_HOST=${PANSOU_HOST:-127.0.0.1}
export DOMAIN=${DOMAIN:-localhost}
export CACHE_PATH=${CACHE_PATH:-/app/data/cache}
export LOG_PATH=${LOG_PATH:-/app/data/logs}

# PID 1 持有两个直接子进程；任何一个退出都交给 Docker restart 策略恢复。
BACKEND_PID=
NGINX_PID=
cleanup() {
    local exit_code=$?
    trap - EXIT
    trap '' TERM INT QUIT
    echo "正在关闭 PanSou 与 Nginx..."
    if [ -n "$NGINX_PID" ]; then
        kill -QUIT "$NGINX_PID" 2>/dev/null || true
    fi
    if [ -n "$BACKEND_PID" ]; then
        kill -TERM "$BACKEND_PID" 2>/dev/null || true
    fi
    if [ -n "$NGINX_PID" ]; then
        wait "$NGINX_PID" 2>/dev/null || true
    fi
    if [ -n "$BACKEND_PID" ]; then
        wait "$BACKEND_PID" 2>/dev/null || true
    fi
    exit "$exit_code"
}
trap cleanup EXIT
trap 'exit 0' TERM INT QUIT

echo "========================================"
echo "正在启动PanSou服务"
echo "========================================"
echo "配置信息："
echo "- 后端地址: ${PANSOU_HOST}:${PANSOU_PORT}"
echo "- 域名: ${DOMAIN}"
echo "- 前端目录: /app/frontend/dist"
echo "- 缓存目录: ${CACHE_PATH}"
echo "- 日志目录: ${LOG_PATH}"
echo "========================================"

# 创建必要的目录（统一在/app/data下）
mkdir -p /app/data/cache
mkdir -p /app/data/logs/backend
mkdir -p /app/data/logs/nginx
mkdir -p /app/data/ssl

# 为nginx日志创建软链接（nginx默认在/var/log/nginx写日志）
rm -rf /var/log/nginx
ln -sf /app/data/logs/nginx /var/log/nginx

# 检测SSL证书是否存在
SSL_AVAILABLE=false
if [ -f "/app/data/ssl/fullchain.pem" ] && [ -f "/app/data/ssl/privkey.pem" ]; then
    SSL_AVAILABLE=true
    echo "✓ 检测到SSL证书，将启用HTTPS"
else
    echo "○ 未检测到SSL证书，将仅使用HTTP"
fi

# 动态生成Nginx配置
cat > /etc/nginx/conf.d/default.conf << EOF
map \$uri \$pansou_log_uri {
    default \$uri;
    ~^/(gying|qqpd|weibo|panlian|woniu)/ /\$1/:redacted;
}
log_format pansou_safe '\$remote_addr - \$request_method \$pansou_log_uri \$status \$body_bytes_sent \$request_time';
# HTTP服务器
server {
    listen 80;
    server_name ${DOMAIN};
    
    # 设置客户端最大请求体大小
    client_max_body_size 50M;
    # 压缩
    gzip on;
    gzip_buffers 32 4K;
    gzip_comp_level 9;
    gzip_min_length 100;
    gzip_types text/plain application/xml application/json application/javascript text/css text/xml application/x-javascript;
    gzip_disable "MSIE [1-6]\."; #配置禁用gzip条件，支持正则。此处表示ie6及以下不启用gzip（因为ie低版本不支持）
    gzip_vary on;
    
    # 日志配置（统一到/app/data/logs/nginx）
    access_log /app/data/logs/nginx/access.log pansou_safe;
    error_log /app/data/logs/nginx/error.log;

$(if [ "$SSL_AVAILABLE" = true ]; then
    echo "    # 健康检查保留 HTTP 200 路由，其余请求跳转到 HTTPS。"
    echo "    location = /api/health {"
    echo "        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/api/health;"
    echo "        proxy_set_header Host \$http_host;"
    echo "        proxy_connect_timeout 2s;"
    echo "        proxy_read_timeout 4s;"
    echo "        proxy_buffering off;"
    echo "    }"
    echo "    location / {"
    echo "        return 301 https://\$host\$request_uri;"
    echo "    }"
    echo "}"
    echo ""
    echo "# HTTPS服务器"
    echo "server {"
    echo "    listen 443 ssl http2;"
    echo "    server_name ${DOMAIN};"
    echo ""
    echo "    # SSL配置"
    echo "    ssl_certificate /app/data/ssl/fullchain.pem;"
    echo "    ssl_certificate_key /app/data/ssl/privkey.pem;"
    echo "    ssl_protocols TLSv1.2 TLSv1.3;"
    echo "    ssl_prefer_server_ciphers on;"
    echo "    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;"
    echo "    ssl_session_timeout 1d;"
    echo "    ssl_session_cache shared:SSL:10m;"
    echo "    ssl_session_tickets off;"
    echo ""
    echo "    # 安全头部"
    echo "    add_header Strict-Transport-Security \"max-age=63072000; includeSubDomains; preload\" always;"
    echo "    add_header X-Content-Type-Options nosniff;"
    echo "    add_header X-Frame-Options SAMEORIGIN;"
    echo "    add_header X-XSS-Protection \"1; mode=block\";"
    echo ""
    echo "    # 设置客户端最大请求体大小"
    echo "    client_max_body_size 50M;"
    echo ""
    echo "    # 日志配置（统一到/app/data/logs/nginx）"
    echo "    access_log /app/data/logs/nginx/access.log pansou_safe;"
    echo "    error_log /app/data/logs/nginx/error.log;"
else
    echo "    # HTTP配置"
fi)

    # 管理后台必须交由后端处理，不能回退到公共 SPA。
    location = /admin {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/admin;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_buffering off;
    }

    location = /admin/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/admin/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_buffering off;
    }

    # API健康检查 - 优先级最高
    location = /api/health {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/api/health;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_connect_timeout 5s;
        proxy_read_timeout 10s;
        proxy_send_timeout 5s;
        proxy_buffering off;
    }

    # API搜索接口 - 优先级第二
    location = /api/search {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/api/search;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_connect_timeout 15s;
        proxy_read_timeout 60s;
        proxy_send_timeout 15s;
        proxy_buffering off;
    }

    # QQPD插件请求 - 代理到Go后端
    location /qqpd/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/qqpd/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_buffering off;
    }

    location /gying/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/gying/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_connect_timeout 15s;
        proxy_read_timeout 180s;
        proxy_send_timeout 30s;
        proxy_buffering off;
    }

    location /weibo/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/weibo/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_buffering off;
    }

    location /panlian/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/panlian/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_buffering off;
    }

    # 蜗牛插件请求 - 代理到Go后端
    # 缺这一块时 /woniu/xxx 会落进下面 location / 的 SPA 回退（try_files ... /index.html），
    # 返回 200 的 index.html，后端根本没收到请求，前端拿不到 302 里的 hash。
    # 登录与测试搜索要等站点在 Cloudflare 后面握手并抓详情页，超时向 gying 看齐。
    location /woniu/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/woniu/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_connect_timeout 15s;
        proxy_read_timeout 180s;
        proxy_send_timeout 30s;
        proxy_buffering off;
    }

    # 其他API请求 - 代理到Go后端
    location ^~ /api/admin/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/api/admin/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_connect_timeout 15s;
        proxy_read_timeout 180s;
        proxy_send_timeout 30s;
        proxy_buffering off;
    }

    location /api/ {
        proxy_pass http://${PANSOU_HOST}:${PANSOU_PORT}/api/;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Referer \$http_referer;
        proxy_buffering off;
    }

    # 静态资源 - 启用缓存
    location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg|woff|woff2|ttf|eot)$ {
        root /app/frontend/dist;
        expires 30d;
        add_header Cache-Control "public, max-age=2592000";
        add_header X-Content-Type-Options nosniff;
    }

    # 前端应用 - SPA路由支持
    location / {
        root /app/frontend/dist;
        index index.html;
        try_files \$uri \$uri/ /index.html;
        
        # 防止缓存HTML文件
        location ~* \.html$ {
            add_header Cache-Control "no-cache, no-store, must-revalidate";
            add_header Pragma "no-cache";
            add_header Expires "0";
        }
    }
}
EOF

echo "✓ Nginx配置已生成"

# 在后台启动两个直接子进程，Bash 保持 PID 1 并统一转发停止信号。
cd /app
./pansou >> /app/data/logs/backend/pansou.log 2>&1 &
BACKEND_PID=$!
echo "PanSou 后端已启动 (PID: $BACKEND_PID)"

# 后端就绪后再启动 Nginx，避免暂时把 API 请求送往未就绪的后端。
backend_ready=false
for ((attempt = 1; attempt <= 30; attempt++)); do
    if ! kill -0 "$BACKEND_PID" 2>/dev/null; then
        echo "PanSou 后端提前退出，请检查 /app/data/logs/backend/pansou.log" >&2
        exit 1
    fi
    if status=$(curl --noproxy '*' -sS --connect-timeout 2 --max-time 5 \
        -o /dev/null -w '%{http_code}' \
        "http://${PANSOU_HOST}:${PANSOU_PORT}/api/health" 2>/dev/null) && [ "$status" = 200 ]; then
        backend_ready=true
        break
    fi
    sleep 1
done
if [ "$backend_ready" != true ]; then
    echo "PanSou 后端未就绪，请检查 /app/data/logs/backend/pansou.log" >&2
    exit 1
fi

nginx -t
nginx -g "daemon off;" &
NGINX_PID=$!
echo "Nginx 已启动 (PID: $NGINX_PID)"

# 避免在监控子 shell 内重启后端导致 PID 丢失。任一服务退出即停止另一服务，
# 由容器 restart 策略重启完整服务；正常 docker stop 则由信号 trap 优雅结束。
set +e
wait -n "$BACKEND_PID" "$NGINX_PID"
service_exit_code=$?
set -e
if [ "$service_exit_code" -eq 0 ]; then
    service_exit_code=1
fi
echo "服务进程意外退出，容器将退出 (状态: $service_exit_code)" >&2
exit "$service_exit_code"
