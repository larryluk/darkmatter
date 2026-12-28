#!/usr/bin/env bash
# Shared helpers for the Windows 10 VMware Fusion test VM.
# Source this file; do not execute directly.
# 可按需覆盖的环境变量：DM_VMX（虚拟机 .vmx 路径）、DM_VM_USER（默认 dmuser）、DM_VM_KEY（SSH 私钥）、DM_VM_IP_OVERRIDE（直接指定 IP）。

DM_VMX="${DM_VMX:-$HOME/Virtual Machines.localized/Windows 10 x64.vmwarevm/Windows 10 x64.vmx}"
DM_VMRUN="/Applications/VMware Fusion.app/Contents/Library/vmrun"
DM_VM_KEY="${DM_VM_KEY:-$HOME/.ssh/vm_guest}"
DM_VM_USER="${DM_VM_USER:-dmuser}"
DM_VM_IP=""

vm_ip() {
  if [ -n "${DM_VM_IP_OVERRIDE:-}" ]; then echo "$DM_VM_IP_OVERRIDE"; return 0; fi
  if [ -z "$DM_VM_IP" ]; then
    local ip
    ip="$("$DM_VMRUN" -T fusion getGuestIPAddress "$DM_VMX" -wait 2>/dev/null | tail -1 | tr -d '\r')"
    if [ -z "$ip" ]; then echo "vm_ip: 无法获取虚拟机 IP，请设置 DM_VM_IP_OVERRIDE" >&2; return 1; fi
    DM_VM_IP="$ip"
  fi
  echo "$DM_VM_IP"
}

vm_ssh_opts() { echo "-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes -i $DM_VM_KEY"; }

vm_ssh() {
  local ip; ip="$(vm_ip)"
  ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes -i "$DM_VM_KEY" "$DM_VM_USER@$ip" "$@"
}

vm_powershell() {
  # Usage: vm_powershell '<powershell script text>'
  local script="\$ProgressPreference='SilentlyContinue'; \$ErrorActionPreference='Stop'; $1"
  local enc
  enc="$(printf '%s' "$script" | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\n')"
  vm_ssh "powershell -NoProfile -EncodedCommand $enc"
}

vm_scp_to() {
  # Usage: vm_scp_to <local> <windows-path-with-forward-slashes>
  local ip; ip="$(vm_ip)"
  scp -q -r -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes -i "$DM_VM_KEY" "$1" "$DM_VM_USER@$ip:$2"
}

vm_scp_from() {
  local ip; ip="$(vm_ip)"
  scp -q -r -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes -i "$DM_VM_KEY" "$DM_VM_USER@$ip:$1" "$2"
}

vm_kill_app() {
  vm_ssh 'taskkill /IM DarkMatter.exe /F >nul 2>&1' || true
}
