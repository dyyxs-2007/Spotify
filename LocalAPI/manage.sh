#!/usr/bin/env bash
set -euo pipefail

LABEL="com.dyyxs.spotify.ncmapi"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"
LOG_DIR="/Users/dyyxs/项目/Spotify/LocalAPI/logs"

wait_unloaded() {
  for _ in $(seq 1 20); do
    if ! launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.2
  done
}

case "${1:-status}" in
  start)
    mkdir -p "$LOG_DIR"
    if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
      launchctl kickstart -k "$DOMAIN/$LABEL"
    else
      launchctl bootstrap "$DOMAIN" "$PLIST"
      launchctl kickstart -k "$DOMAIN/$LABEL"
    fi
    echo "Started $LABEL (http://127.0.0.1:3000)"
    ;;
  stop)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    wait_unloaded
    echo "Stopped $LABEL"
    ;;
  restart)
    mkdir -p "$LOG_DIR"
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    wait_unloaded
    launchctl bootstrap "$DOMAIN" "$PLIST"
    launchctl kickstart -k "$DOMAIN/$LABEL"
    echo "Restarted $LABEL (http://127.0.0.1:3000)"
    ;;
  status)
    launchctl print "$DOMAIN/$LABEL" 2>&1 | head -n 25 || echo "$LABEL is not loaded"
    ;;
  logs)
    tail -n 50 "$LOG_DIR/stdout.log" "$LOG_DIR/stderr.log" 2>/dev/null || echo "No logs yet"
    ;;
  *)
    echo "Usage: $0 {start|stop|restart|status|logs}"
    exit 1
    ;;
esac
