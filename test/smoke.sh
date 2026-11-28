#!/usr/bin/env bash
# Teste de ponta a ponta do Obscurify Proxy.
set -u
PORT="${OBSPROXY_PORT:-8898}"
CURL_BIN="$(command -v curl || echo /data/data/com.termux/files/usr/bin/curl)"
BASE="http://127.0.0.1:$PORT"

echo "1) catalogo"
"$CURL_BIN" -sS --max-time 15 "$BASE/v1/models" || exit 1
echo
echo "2) chat (stream)"
"$CURL_BIN" -sS --max-time 120 "$BASE/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"model":"deepseek/deepseek-v4-flash","messages":[{"role":"user","content":"Reply exactly: ok"}]}' \
  | tail -5
echo "3) status"
"$CURL_BIN" -sS --max-time 10 "$BASE/_status"; echo
