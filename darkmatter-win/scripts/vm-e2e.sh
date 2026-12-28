#!/usr/bin/env bash
# Deploy dist/DarkMatter to the Windows VM and run one E2E script through the app's DM_E2E_* hooks.
# Usage: scripts/vm-e2e.sh <script-name-or-path> [--name NAME] [--timeout SEC] [--preserve-state] [--env KEY=VALUE]...
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/vm-lib.sh
source "$ROOT/scripts/vm-lib.sh"

WIN_HOME="C:/Users/$DM_VM_USER"
WIN_HOME_BS="C:\\Users\\$DM_VM_USER"
SCRIPT="${1:?usage: vm-e2e.sh <script-name-or-path> [--name NAME] [--timeout SEC] [--preserve-state] [--env KEY=VALUE]...}"
shift || true
NAME=""; TIMEOUT=120; PRESERVE=0; EXTRA_ENV=()
while [ $# -gt 0 ]; do
  case "$1" in
    --name) NAME="$2"; shift 2 ;;
    --timeout) TIMEOUT="$2"; shift 2 ;;
    --preserve-state) PRESERVE=1; shift ;;
    --env) EXTRA_ENV+=("$2"); shift 2 ;;
    *) echo "unknown arg $1"; exit 1 ;;
  esac
done
if [ -f "$SCRIPT" ]; then SCRIPT_FILE="$SCRIPT"; elif [ -f "$ROOT/tests/e2e/$SCRIPT" ]; then SCRIPT_FILE="$ROOT/tests/e2e/$SCRIPT"; else SCRIPT_FILE="$ROOT/tests/e2e/$SCRIPT.js"; fi
[ -f "$SCRIPT_FILE" ] || { echo "e2e script not found: $SCRIPT (looked at $SCRIPT_FILE)"; exit 1; }
if [ -z "$NAME" ]; then NAME="$(basename "$SCRIPT_FILE" .js)"; fi

if [ ! -f "$ROOT/dist/DarkMatter/DarkMatter.exe" ]; then echo 'dist/DarkMatter missing; run scripts/build.sh'; exit 1; fi

vm_kill_app || true
vm_ssh 'taskkill /IM DarkMatter.exe /F >nul 2>&1' || true

# Upload app zip once per run
TMPD="$(mktemp -d)"
cp -R "$ROOT/dist/DarkMatter" "$TMPD/DarkMatter"
(cd "$TMPD" && zip -qr "$TMPD/app.zip" DarkMatter)
vm_powershell 'New-Item -ItemType Directory -Force -Path $env:USERPROFILE\dmrun | Out-Null'
vm_scp_to "$TMPD/app.zip" "$WIN_HOME/dmrun/app.zip"
vm_powershell 'if (Test-Path $env:USERPROFILE\dmrun\app) { Remove-Item -Recurse -Force $env:USERPROFILE\dmrun\app -ErrorAction SilentlyContinue }; Expand-Archive -Path $env:USERPROFILE\dmrun\app.zip -DestinationPath $env:USERPROFILE\dmrun -Force; Remove-Item $env:USERPROFILE\dmrun\app.zip -Force; New-Item -ItemType Directory -Force -Path $env:USERPROFILE\dmrun\e2e,$env:USERPROFILE\dmrun\result | Out-Null'
# The zip contains DarkMatter\*, flatten if Expand-Archive created dmrun\DarkMatter\*
vm_powershell 'if ((Test-Path $env:USERPROFILE\dmrun\DarkMatter\DarkMatter.exe) -and -not (Test-Path $env:USERPROFILE\dmrun\app\DarkMatter.exe)) { Move-Item $env:USERPROFILE\dmrun\DarkMatter $env:USERPROFILE\dmrun\app; }; if (Test-Path $env:USERPROFILE\dmrun\DarkMatter) { Remove-Item -Recurse -Force $env:USERPROFILE\dmrun\DarkMatter -ErrorAction SilentlyContinue }'
rm -rf "$TMPD"

vm_scp_to "$SCRIPT_FILE" "$WIN_HOME/dmrun/e2e/$NAME.js"
RESULT_WIN="$WIN_HOME_BS\\dmrun\\result\\$NAME.json"
vm_powershell "Remove-Item -Force -ErrorAction SilentlyContinue '$RESULT_WIN'; Remove-Item -Force -ErrorAction SilentlyContinue '$RESULT_WIN.log'" >/dev/null 2>&1 || true
if [ "$PRESERVE" = "0" ]; then
  vm_powershell 'foreach ($d in @("state","ssh","secrets","result")) { $p = Join-Path $env:USERPROFILE ("dmrun\" + $d); if (Test-Path $p) { Remove-Item -Recurse -Force $p -ErrorAction SilentlyContinue } }; New-Item -ItemType Directory -Force -Path $env:USERPROFILE\dmrun\state,$env:USERPROFILE\dmrun\ssh,$env:USERPROFILE\dmrun\secrets,$env:USERPROFILE\dmrun\result | Out-Null'
else
  vm_powershell 'New-Item -ItemType Directory -Force -Path $env:USERPROFILE\dmrun\state,$env:USERPROFILE\dmrun\ssh,$env:USERPROFILE\dmrun\secrets,$env:USERPROFILE\dmrun\result | Out-Null'
fi

TMPD="$(mktemp -d)"
{
  printf '@echo off\r\n'
  printf 'set DM_STATE_DIR=%s\\dmrun\\state\r\n' "$WIN_HOME_BS"
  printf 'set DM_SSH_DIR=%s\\dmrun\\ssh\r\n' "$WIN_HOME_BS"
  printf 'set DM_SECRET_DIR=%s\\dmrun\\secrets\r\n' "$WIN_HOME_BS"
  printf 'set DM_E2E_SCRIPT=%s\\dmrun\\e2e\\%s.js\r\n' "$WIN_HOME_BS" "$NAME"
  printf 'set DM_E2E_OUT=%s\r\n' "$RESULT_WIN"
  printf 'set DM_E2E_QUIT=1\r\n'
  for kv in "${EXTRA_ENV[@]:-}"; do [ -n "$kv" ] || continue; printf 'set %s\r\n' "$kv"; done
  printf 'cd /d %s\\dmrun\\app\r\n' "$WIN_HOME_BS"
  printf '"%s\\dmrun\\app\\DarkMatter.exe"\r\n' "$WIN_HOME_BS"
} > "$TMPD/run.cmd"
vm_scp_to "$TMPD/run.cmd" "$WIN_HOME/dmrun/run.cmd"
rm -rf "$TMPD"

vm_powershell "schtasks /create /tn DarkMatterE2E /tr '$WIN_HOME_BS\\dmrun\\run.cmd' /sc once /st 00:00 /it /f | Out-Null; schtasks /run /tn DarkMatterE2E | Out-Null"
echo "started E2E '$NAME' on VM $(vm_ip); waiting up to ${TIMEOUT}s..."

DEADLINE=$(( $(date +%s) + TIMEOUT ))
FOUND=0
while [ "$(date +%s)" -lt "$DEADLINE" ]; do
  if vm_ssh "powershell -NoProfile -Command \"if (Test-Path '$RESULT_WIN') { Write-Output YES } else { Write-Output NO }\"" 2>/dev/null | tr -d '\r' | grep -q YES; then FOUND=1; break; fi
  sleep 2
done

mkdir -p "$ROOT/dist/e2e-results"
if [ "$FOUND" = "1" ]; then
  vm_scp_from "$WIN_HOME/dmrun/result/$NAME.json" "$ROOT/dist/e2e-results/$NAME.json" >/dev/null 2>&1 || true
  vm_scp_from "$WIN_HOME/dmrun/result/$NAME.json.log" "$ROOT/dist/e2e-results/$NAME.json.log" >/dev/null 2>&1 || true
  echo '===== result ====='
  cat "$ROOT/dist/e2e-results/$NAME.json" 2>/dev/null || true
  echo
  echo '===== log (tail) ====='
  tail -60 "$ROOT/dist/e2e-results/$NAME.json.log" 2>/dev/null || true
  if grep -q '"ok": true' "$ROOT/dist/e2e-results/$NAME.json" 2>/dev/null; then echo 'E2E PASS'; exit 0; else echo 'E2E FAIL'; exit 1; fi
else
  echo "E2E TIMEOUT after ${TIMEOUT}s; checking process and logs"
  vm_ssh 'tasklist /FI "IMAGENAME eq DarkMatter.exe" 2>&1 | findstr DarkMatter || echo no-DarkMatter-process' || true
  vm_ssh "powershell -NoProfile -Command \"if (Test-Path '$RESULT_WIN.log') { Get-Content -Tail 40 '$RESULT_WIN.log' }\"" 2>/dev/null | tail -40 || true
  vm_kill_app || true
  exit 1
fi
