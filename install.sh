#!/usr/bin/env bash
# Obscurify Proxy — instalador adaptativo (detecta o ambiente e se adapta).
#
#   bash install.sh              # instala, registra o servico e sobe
#   bash install.sh --no-start   # instala sem subir
#   bash install.sh --uninstall  # remove tudo
#
# Ambientes reconhecidos:
#   termux        Termux puro no Android (node do Termux)
#   termux-proot  proot-distro Debian dentro do Termux
#   linux         PC/servidor Linux (systemd, se houver)
#   macos         macOS (launchd)
#   other         qualquer outro Unix (sobe manual)
#
# O proxy sempre escuta em 127.0.0.1:8898 (ou $OBSPROXY_PORT) e fala
# OpenAI-compatible. Sem chave, sem saldo.

set -u

# ---------------------------------------------------------------- argumentos
ACTION="install"
for arg in "$@"; do
  case "$arg" in
    --no-start)  START=0 ;;
    --uninstall) ACTION="uninstall" ;;
    --help|-h)   sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "opcao desconhecida: $arg" >&2; exit 1 ;;
  esac
done
START="${START:-1}"

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ------------------------------------------------------------------ deteccao
detect_env() {
  # Override explicito: OBSPROXY_ENV=termux|termux-proot|linux|macos|other
  if [ -n "${OBSPROXY_ENV:-}" ]; then
    echo "$OBSPROXY_ENV"; return
  fi
  local os
  os="$(uname -s)"
  if [ -d /data/data/com.termux/files/usr ]; then
    # Deteccao de proot sem auto-match: o "grep proot /proc/self/cmdline"
    # casaria com o proprio grep (o cmdline do grep contem "proot").
    # Usa o cmdline do shell ($$) e o release do kernel (PRoot-Distro).
    if [ -n "${PROOT_DISTRO:-}" ] \
       || case "$(uname -r)" in *[Pp][Rr][Oo][Oo][Tt]*) true ;; *) false ;; esac \
       || case "$(tr '\0' ' ' < /proc/$$/cmdline 2>/dev/null)" in *proot*) true ;; *) false ;; esac
    then
      echo "termux-proot"
    else
      echo "termux"
    fi
  elif [ "$os" = "Darwin" ]; then
    echo "macos"
  elif [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
    echo "linux"
  else
    echo "other"
  fi
}

# Node: procura no PATH; no Termux puro o node e do Termux.
find_node() {
  if command -v node >/dev/null 2>&1; then
    command -v node; return
  fi
  for c in /data/data/com.termux/files/usr/bin/node \
           /usr/local/bin/node /usr/bin/node /opt/homebrew/bin/node; do
    [ -x "$c" ] && { echo "$c"; return; }
  done
  echo ""
}

# curl (usado pelo watchdog/health check)
find_curl() {
  if command -v curl >/dev/null 2>&1; then command -v curl; return; fi
  for c in /data/data/com.termux/files/usr/bin/curl /usr/bin/curl /usr/local/bin/curl; do
    [ -x "$c" ] && { echo "$c"; return; }
  done
  echo ""
}

# Interpretador bash: o do ambiente, com fallback para o do Termux.
find_bash() {
  if command -v bash >/dev/null 2>&1; then command -v bash; return; fi
  for c in /data/data/com.termux/files/usr/bin/bash /bin/bash; do
    [ -x "$c" ] && { echo "$c"; return; }
  done
  echo "/bin/sh"
}

ENV_KIND="$(detect_env)"
NODE_BIN="$(find_node)"
CURL_BIN="$(find_curl)"
BASH_BIN="$(find_bash)"
PORT="${OBSPROXY_PORT:-8898}"

# Diretorio de instalacao por ambiente:
#  - termux / termux-proot: o HOME do Termux (o app Android precisa ver o
#    proxy em 127.0.0.1, e o Termux puro e quem vive no mesmo namespace).
#  - linux/macos/other: $HOME normal.
case "$ENV_KIND" in
  termux|termux-proot)
    if [ -d /data/data/com.termux/files/home ]; then
      HOME_DIR="/data/data/com.termux/files/home"
    elif [ -n "${PREFIX:-}" ]; then
      HOME_DIR="${PREFIX%/usr}/home"
    else
      HOME_DIR="$HOME"
    fi
    ;;
  *) HOME_DIR="$HOME" ;;
esac
TARGET="${OBSPROXY_DIR:-$HOME_DIR/obscurify-proxy}"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

# ------------------------------------------------------------------ desinstalar
if [ "$ACTION" = "uninstall" ]; then
  say "removendo o Obscurify Proxy"
  if [ -x "$TARGET/obsproxy" ]; then "$TARGET/obsproxy" stop >/dev/null 2>&1 || true; fi
  if [ "$ENV_KIND" = "linux" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user disable --now obscurify-proxy.service 2>/dev/null || true
    rm -f "$HOME_DIR/.config/systemd/user/obscurify-proxy.service"
  fi
  if [ "$ENV_KIND" = "macos" ]; then
    launchctl unload "$HOME_DIR/Library/LaunchAgents/local.obscurify-proxy.plist" 2>/dev/null || true
    rm -f "$HOME_DIR/Library/LaunchAgents/local.obscurify-proxy.plist"
  fi
  rm -f "$HOME_DIR/.termux/boot/obscurify-proxy" 2>/dev/null || true
  for rc in "$HOME_DIR/.bashrc" "$HOME_DIR/.zshrc" "$HOME_DIR/.profile"; do
    [ -f "$rc" ] && sed -i '/obscurify-proxy\/obsproxy/d;/^alias obsproxy=/d' "$rc" 2>/dev/null || true
  done
  rm -rf "$TARGET"
  say "removido (ficou em $TARGET)"
  exit 0
fi

# ------------------------------------------------------------------- instalar
say "ambiente detectado: $ENV_KIND"
say "node: ${NODE_BIN:-<nao encontrado>}"
say "curl: ${CURL_BIN:-<nao encontrado>}"
say "instalando em: $TARGET"

if [ -z "$NODE_BIN" ]; then
  warn "Node.js nao encontrado."
  case "$ENV_KIND" in
    termux)       say "instalando via pkg install nodejs"; pkg install -y nodejs ;;
    termux-proot) say "instalando via apt-get install nodejs"; apt-get update -qq && apt-get install -y nodejs ;;
    macos)        say "instalando via brew install node"; brew install node ;;
    linux)        say "instalando via apt-get install nodejs"; apt-get update -qq && apt-get install -y nodejs ;;
    *)            warn "instale o Node.js 18+ manualmente" ;;
  esac
  NODE_BIN="$(find_node)"
  [ -n "$NODE_BIN" ] || die "Node.js continua ausente — instale o Node 18+ e rode de novo"
fi
NODE_MAJOR="$("$NODE_BIN" --version | sed 's/v\([0-9]*\).*/\1/')"
[ "$NODE_MAJOR" -ge 18 ] 2>/dev/null || die "Node.js 18+ necessario (encontrado $("$NODE_BIN" --version))"

mkdir -p "$TARGET"
mkdir -p "$TARGET/test"
# Se o usuario rodar o instalador de dentro do proprio TARGET, o cp seria
# origem==destino e falharia: nesse caso apenas reaplica as permissoes.
copy_file() {
  if [ "$1" -ef "$2" ]; then return 0; fi
  cp "$1" "$2"
}
copy_file "$SRC/server.mjs"     "$TARGET/server.mjs"
copy_file "$SRC/obsproxy"       "$TARGET/obsproxy"
copy_file "$SRC/watchdog.sh"    "$TARGET/watchdog.sh"
copy_file "$SRC/test/smoke.sh"  "$TARGET/test/smoke.sh"
chmod +x "$TARGET/obsproxy" "$TARGET/watchdog.sh" "$TARGET/test/smoke.sh"

# Os scripts usam o node/curl do PATH. Fixamos os binarios encontrados para
# que o watchdog funcione mesmo sem PATH completo (e o Termux puro tem o
# node do Termux, nao o do proot).
if [ -n "$NODE_BIN" ]; then
  sed -i "s|^NODE_BIN=.*|NODE_BIN=\"\${OBSPROXY_NODE:-$NODE_BIN}\"|" "$TARGET/obsproxy" "$TARGET/watchdog.sh"
fi
if [ -n "$CURL_BIN" ]; then
  sed -i "s|^CURL_BIN=.*|CURL_BIN=\"\${OBSPROXY_CURL:-$CURL_BIN}\"|" "$TARGET/obsproxy" "$TARGET/watchdog.sh"
fi
sed -i "s|^PORT=.*|PORT=\"\${OBSPROXY_PORT:-8898}\"|" "$TARGET/obsproxy" "$TARGET/watchdog.sh"

say "registrando o proxy"

case "$ENV_KIND" in
  termux)
    BOOTDIR="$HOME_DIR/.termux/boot"
    mkdir -p "$BOOTDIR"
    cat > "$BOOTDIR/obscurify-proxy" <<EOF
#!$BASH_BIN
$TARGET/obsproxy start
EOF
    chmod +x "$BOOTDIR/obscurify-proxy"
    say "script de boot criado: $BOOTDIR/obscurify-proxy"
    if ! pm list packages 2>/dev/null | grep -q com.termux.boot; then
      warn "Termux:Boot nao instalado — para subir sozinho no boot, instale o app Termux:Boot"
    fi
    ;;
  termux-proot)
    warn "dentro do proot-distro o proxy morre quando a sessao proot morre."
    warn "recomendado: instale tambem no Termux puro (o app Android so alcanca o Termux puro)"
    ;;
  linux)
    UNIT_DIR="$HOME_DIR/.config/systemd/user"
    mkdir -p "$UNIT_DIR"
    cat > "$UNIT_DIR/obscurify-proxy.service" <<EOF
[Unit]
Description=Obscurify Proxy (OpenAI-compatible local)
After=network-online.target

[Service]
Type=simple
ExecStart=$BASH_BIN $TARGET/watchdog.sh
Restart=always
RestartSec=5
Environment=PORT=$PORT

[Install]
WantedBy=default.target
EOF
    systemctl --user daemon-reload 2>/dev/null || true
    systemctl --user enable --now obscurify-proxy.service 2>/dev/null \
      || warn "nao foi possivel ativar o servico systemd (rode: systemctl --user enable --now obscurify-proxy)"
    say "servico systemd: obscurify-proxy.service"
    ;;
  macos)
    PLIST_DIR="$HOME_DIR/Library/LaunchAgents"
    mkdir -p "$PLIST_DIR"
    cat > "$PLIST_DIR/local.obscurify-proxy.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.obscurify-proxy</string>
  <key>ProgramArguments</key>
  <array>
    <string>$BASH_BIN</string>
    <string>$TARGET/watchdog.sh</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>EnvironmentVariables</key>
  <dict><key>PORT</key><string>$PORT</string></dict>
</dict>
</plist>
EOF
    launchctl unload "$PLIST_DIR/local.obscurify-proxy.plist" 2>/dev/null || true
    launchctl load "$PLIST_DIR/local.obscurify-proxy.plist" 2>/dev/null \
      || warn "nao foi possivel carregar o launchd (rode: launchctl load $PLIST_DIR/local.obscurify-proxy.plist)"
    say "launchd: local.obscurify-proxy"
    ;;
  other)
    warn "sem gerenciador de servico detectado: o proxy sera iniciado com 'obsproxy start'"
    ;;
esac

# alias no shell rc: escolhe o rc pelo $SHELL e cria se nao existir
SHELL_RC=""
case "$(basename "${SHELL:-/bin/bash}")" in
  zsh)  SHELL_RC="$HOME_DIR/.zshrc" ;;
  bash) SHELL_RC="$HOME_DIR/.bashrc" ;;
  *)    SHELL_RC="$HOME_DIR/.bashrc" ;;
esac
if [ -f "$HOME_DIR/.zshrc" ] && [ -z "$(command -v bash >/dev/null 2>&1 && echo x)" ]; then
  SHELL_RC="$HOME_DIR/.zshrc"
fi
touch "$SHELL_RC"
if ! grep -q "alias obsproxy=" "$SHELL_RC" 2>/dev/null; then
  cat >> "$SHELL_RC" <<EOF

# Obscurify Proxy (OpenAI-compatible local, sem chave/saldo)
alias obsproxy='$TARGET/obsproxy'
EOF
  say "alias 'obsproxy' adicionado em $SHELL_RC"
fi

if [ "$START" = "1" ]; then
  say "subindo o proxy"
  "$TARGET/obsproxy" start
  "$TARGET/obsproxy" test
  cat <<EOF

$(say "pronto")
  endpoint : http://127.0.0.1:$PORT/v1
  modelo   : deepseek/deepseek-v4-flash
  controle: obsproxy start|stop|status|logs|test
EOF
fi
