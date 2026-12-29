#!/usr/bin/env bash
# Run both templates against disposable static files, without an upstream.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d /tmp/lensisku-nginx.XXXXXXXX)
trap 'if [ -n "${pid:-}" ]; then kill "$pid" 2>/dev/null || true; wait "$pid" || true; fi; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/dist/assets" "$tmp/logs"
touch "$tmp/dist/"{index,en,jbo}.html "$tmp/mime.types"

check() {
    local headers actual
    headers=$(curl --unix-socket "$tmp/http.sock" --noproxy '*' -sS --max-time 3 \
        -D - -o /dev/null "http://${4:-lensisku.lojban.org}$1")
    actual=$(printf '%s\n' "$headers" | tr -d '\r' | awk 'NR==1 {printf "%s",$2} tolower($1)=="location:" {printf " %s",$2}')
    if [ "$actual" != "$2${3:+ $3}" ]; then
        echo "$conf $1 expected $2${3:+ $3}, got $actual" >&2
        exit 1
    fi
}

for conf in misc/nginx.conf misc/nginx-dev.conf; do
    sed -E -e "s|listen [0-9]+;|listen unix:$tmp/http.sock;|" \
        -e "s|/src/frontend/dist|$tmp/dist|g" -e 's|/etc/nginx/mime.types|mime.types|' \
        -e 's|/run/nginx.pid|nginx.pid|' -e 's|/var/log/nginx/|logs/|g' \
        -e 's/worker_processes auto;/worker_processes 1;/' "$conf" > "$tmp/nginx.conf"
    nginx -p "$tmp/" -c nginx.conf -e stderr -t
    nginx -p "$tmp/" -c nginx.conf -e stderr -g 'daemon off;' &
    pid=$!
    for i in {1..100}; do
        [ -S "$tmp/http.sock" ] && break
        sleep 0.02
    done
    check /en 200
    check /en/ 200
    check /jbo 200
    if [ "$conf" = misc/nginx.conf ]; then
        check / 302 /en
        check '/?probe=1&x=2' 302 '/en?probe=1&x=2'
        check '/en?q=1' 308 'https://lensisku.lojban.org/en?q=1' www.lensisku.lojban.org
        check /ws 301 /ws/
    else
        check / 200
    fi
    check /api 301 /api/
    check /assets 301 /assets/
    check /webrtc 301 /webrtc/
    kill "$pid"
    wait "$pid"
    pid=
done
