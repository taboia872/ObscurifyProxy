#!/usr/bin/env bash
# Watchdog: mantem o proxy no ar. Se o node cair, ele volta.
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${OBSPROXY_PORT:-8898}"
LOG="$DIR/proxy.log"
NODE_BIN="${OBSPROXY_NODE:-/data/data/com.termux/files/usr/bin/node}"
CURL_BIN="${OBSPROXY_CURL:-/data/data/com.termux/files/usr/bin/curl}"
mkdir -p "$DIR"
while true; do
  if ! "$CURL_BIN" -sS --max-time 5 -o /dev/null "http://127.0.0.1:$PORT/_status" 2>/dev/null; then
    sleep 2
    PORT="$PORT" HOST=127.0.0.1 "$NODE_BIN" "$DIR/server.mjs" >> "$LOG" 2>&1
  fi
  sleep 5
done
