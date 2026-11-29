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

echo "4) pensamento (reasoning)"
# O convidado so raciocina com reasoning_effort. O proxy traduz o dialeto
# llama.cpp (chat_template_kwargs.enable_thinking) e o padrao e' com
# raciocinio. Aqui: LIGADO (no-think) nao pode ter raciocinio.
OFF="$("$CURL_BIN" -sS --max-time 120 "$BASE/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"model":"deepseek/deepseek-v4-flash","messages":[{"role":"user","content":"2+2? Think."}],"chat_template_kwargs":{"enable_thinking":false}}' \
  | grep -c 'reasoning' || true)"
ON="$("$CURL_BIN" -sS --max-time 120 "$BASE/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"model":"deepseek/deepseek-v4-flash","messages":[{"role":"user","content":"2+2? Think."}]}' \
  | grep -c 'reasoning' || true)"
echo "   enable_thinking=false -> $OFF frame(s) de reasoning (esperado: 0)"
echo "   sem parametro         -> $ON frame(s) de reasoning (esperado: > 0)"
