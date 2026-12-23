#!/usr/bin/env bash
# Run the official Playit daemon directly, without systemd.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLAYIT_HOME="$ROOT/.playit"
SOCKET="$PLAYIT_HOME/playitd.sock"
SECRET="$PLAYIT_HOME/playit.toml"
LOG="$ROOT/server/logs/playit.log"

mkdir -p "$PLAYIT_HOME" "$ROOT/server/logs"
chmod 700 "$PLAYIT_HOME"

if ! command -v screen >/dev/null 2>&1; then
  echo "ERROR: falta screen. Ejecutá bash .devcontainer/setup.sh."
  exit 1
fi

PLAYITD="$(command -v playitd || true)"
if [ -z "$PLAYITD" ] && [ -x /opt/playit/playitd ]; then
  PLAYITD="/opt/playit/playitd"
fi
if [ -z "$PLAYITD" ] || [ ! -x "$PLAYITD" ]; then
  echo "ERROR: no encuentro playitd. Instalá el agente con bash .devcontainer/setup.sh."
  exit 1
fi

# Evitar la antigua CLI que intentaba usar el servicio inexistente de systemd.
screen -S playit -X quit >/dev/null 2>&1 || true

# Tras suspender/reanudar el Codespace pueden quedar sesiones "Dead" y un socket
# viejo. Solo damos el daemon por vivo si el socket responde de verdad.
screen -wipe >/dev/null 2>&1 || true

playit_ready() {
  command -v playit >/dev/null 2>&1 || return 1
  playit --socket-path "$SOCKET" status 2>&1 | grep -q 'playitd daemon status'
}

daemon_live=false
if [ -S "$SOCKET" ] && playit_ready; then
  daemon_live=true
fi

if [ "$daemon_live" = "true" ]; then
  echo "El daemon Playit ya está ejecutándose."
else
  screen -S playitd -X quit >/dev/null 2>&1 || true
  rm -f "$SOCKET"
  echo "Iniciando playitd directamente, sin systemd..."
  screen -dmS playitd bash -lc \
    'exec "$1" --secret-path "$2" --socket-path "$3" -l "$4"' \
    _ "$PLAYITD" "$SECRET" "$SOCKET" "$LOG"
fi

ready=false
for i in $(seq 1 20); do
  if [ -S "$SOCKET" ]; then
    if command -v playit >/dev/null 2>&1; then
      if playit_ready; then
        ready=true
        break
      fi
    else
      ready=true
      break
    fi
  fi
  sleep 1
done

if [ "$ready" = "true" ]; then
  chmod 600 "$SECRET" 2>/dev/null || true
  echo "Playit daemon listo. Socket privado: $SOCKET"
  echo "Log: $LOG"
  exit 0
fi

echo "ERROR: playitd no respondió en el socket."
echo "Últimas líneas del log:"
tail -n 60 "$LOG" 2>/dev/null || true
echo "Consola de screen:"
screen -S playitd -X hardcopy "$PLAYIT_HOME/playitd-screen.txt" >/dev/null 2>&1 || true
tail -n 40 "$PLAYIT_HOME/playitd-screen.txt" 2>/dev/null || true
exit 1
