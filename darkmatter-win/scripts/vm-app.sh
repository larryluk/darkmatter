#!/usr/bin/env bash
# Deploy / start / stop the Windows app on the VMware Fusion Windows 10 VM.
# Usage: scripts/vm-app.sh deploy | start [--fresh] | stop | restart [--fresh]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/vm-lib.sh
source "$ROOT/scripts/vm-lib.sh"

WIN_HOME="C:/Users/$DM_VM_USER"
APP_DIR="C:\\Users\\$DM_VM_USER\\dmapp"
RUN_CMD="C:\\Users\\$DM_VM_USER\\dmapp\\run.cmd"
TASK='DarkMatterApp'

cmd_deploy() {
  cd "$ROOT"
  if [ ! -f dist/DarkMatter/DarkMatter.exe ]; then bash scripts/build.sh; fi
  local tmp; tmp="$(mktemp -d)"
  cp -R dist/DarkMatter "$tmp/DarkMatter"
  (cd "$tmp" && zip -qr "$ROOT/.dm-app.zip" DarkMatter)
  rm -rf "$tmp"
  vm_kill_app || true
  vm_ssh 'taskkill /IM DarkMatter.exe /F >nul 2>&1' || true
  vm_powershell 'if (Test-Path $env:USERPROFILE\dmapp) { Remove-Item -Recurse -Force $env:USERPROFILE\dmapp -ErrorAction SilentlyContinue }; New-Item -ItemType Directory -Force $env:USERPROFILE\dmapp | Out-Null'
  vm_scp_to "$ROOT/.dm-app.zip" "$WIN_HOME/dmapp/app.zip"
  vm_powershell 'Expand-Archive -Path $env:USERPROFILE\dmapp\app.zip -DestinationPath $env:USERPROFILE\dmapp -Force; Remove-Item $env:USERPROFILE\dmapp\app.zip -Force'
  rm -f "$ROOT/.dm-app.zip"
  echo "deployed to $APP_DIR\\DarkMatter"
}

write_run_cmd() {
  local fresh="${1:-}"
  local tmp; tmp="$(mktemp -d)"
  {
    printf '@echo off\r\n'
    printf 'set DM_STATE_DIR=%s\\data\\state\r\n' "$APP_DIR"
    printf 'set DM_SSH_DIR=%s\\data\\ssh\r\n' "$APP_DIR"
    printf 'set DM_SECRET_DIR=%s\\data\\secrets\r\n' "$APP_DIR"
    printf 'set DM_WEBVIEW_DIR=%s\\data\\webview\r\n' "$APP_DIR"
    printf 'cd /d %s\\DarkMatter\r\n' "$APP_DIR"
    printf '"%s\\DarkMatter\\DarkMatter.exe"\r\n' "$APP_DIR"
  } > "$tmp/run.cmd"
  if [ "$fresh" = "1" ]; then
    vm_powershell 'if (Test-Path $env:USERPROFILE\dmapp\data) { Remove-Item -Recurse -Force $env:USERPROFILE\dmapp\data -ErrorAction SilentlyContinue }; New-Item -ItemType Directory -Force $env:USERPROFILE\dmapp\data | Out-Null'
  fi
  vm_scp_to "$tmp/run.cmd" "$WIN_HOME/dmapp/run.cmd"
  rm -rf "$tmp"
}

cmd_start() {
  local fresh=0; [ "${1:-}" = "--fresh" ] && fresh=1
  vm_kill_app || true
  vm_powershell 'New-Item -ItemType Directory -Force $env:USERPROFILE\dmapp\data | Out-Null'
  write_run_cmd "$fresh"
  vm_powershell "schtasks /create /tn $TASK /tr '$RUN_CMD' /sc once /st 00:00 /it /f | Out-Null; schtasks /run /tn $TASK | Out-Null"
  echo "started $TASK; inspecting UI via OCU in a few seconds"
}

cmd_stop() {
  vm_kill_app || true
  vm_powershell "schtasks /end /tn $TASK 2>$null | Out-Null" || true
  echo stopped
}

case "${1:-start}" in
  deploy) cmd_deploy ;;
  start) cmd_start "${2:-}" ;;
  stop) cmd_stop ;;
  restart) cmd_stop; cmd_start "${2:-}" ;;
  *) echo "usage: $0 deploy|start [--fresh]|stop|restart [--fresh]"; exit 1 ;;
esac
