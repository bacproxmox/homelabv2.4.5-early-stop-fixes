#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../utils/env-loader.sh"
source "$SCRIPT_DIR/../utils/logging.sh"
start_log "create-proxmox-users"
require_root
load_all_env

create_linux_user() {
  local user="$1" pass="$2" uid="$3" gid="$4" shell="$5"
  if ! getent group "$user" >/dev/null; then
    groupadd -g "$gid" "$user" 2>/tmp/groupadd-${user}.err || {
      echo "⚠️ Grup $user gid=$gid ile oluşturulamadı; varsayılan gid ile deneniyor."
      cat /tmp/groupadd-${user}.err 2>/dev/null || true
      groupadd "$user" 2>/dev/null || true
    }
  fi
  if ! id "$user" >/dev/null 2>&1; then
    useradd -m -u "$uid" -g "$user" -s "$shell" "$user" 2>/tmp/useradd-${user}.err || {
      echo "❌ Linux user oluşturulamadı: $user"
      cat /tmp/useradd-${user}.err 2>/dev/null || true
      return 1
    }
  else
    echo "✅ Linux user zaten mevcut: $user"
  fi
  echo "$user:$pass" | chpasswd
}

ensure_pve_user() {
  local user="$1" pass="$2" role="$3" pve_user="${user}@pam"
  # pveum user list can be unreliable across fresh/re-run states; make add idempotent by accepting "already exists".
  if pveum user add "$pve_user" 2>/tmp/pveum-user-add-${user}.err; then
    echo "✅ Proxmox user oluşturuldu: $pve_user"
  else
    if grep -Eiq 'already exists|user .* exists' /tmp/pveum-user-add-${user}.err 2>/dev/null; then
      echo "✅ Proxmox user zaten mevcut: $pve_user"
    elif pveum user list 2>/dev/null | awk '{print $1}' | grep -qx "$pve_user"; then
      echo "✅ Proxmox user listede mevcut: $pve_user"
    else
      echo "❌ Proxmox user oluşturulamadı: $pve_user"
      cat /tmp/pveum-user-add-${user}.err 2>/dev/null || true
      return 1
    fi
  fi
  echo "$user:$pass" | chpasswd
  pveum acl modify / -user "$pve_user" -role "$role"
}

echo "👥 Linux + Proxmox kullanıcıları hazırlanıyor..."
create_linux_user "$MEDIA_USER" "$MEDIA_PASS" "$MEDIA_UID" "$MEDIA_GID" "/usr/sbin/nologin"
create_linux_user "$BACMASTER_USER" "$BACMASTER_PASS" "$BACMASTER_UID" "$BACMASTER_GID" "/bin/bash"
create_linux_user "$TULUMBA_USER" "$TULUMBA_PASS" "$TULUMBA_UID" "$TULUMBA_GID" "/bin/bash"
create_linux_user "$BACKUP_USER" "$BACKUP_PASS" "$BACKUP_UID" "$BACKUP_GID" "/bin/bash"
usermod -aG sudo "$BACMASTER_USER"
usermod -aG sudo "$TULUMBA_USER"

ensure_pve_user "$BACMASTER_USER" "$BACMASTER_PASS" "Administrator"
ensure_pve_user "$TULUMBA_USER" "$TULUMBA_PASS" "PVEAdmin"

echo "✅ Proxmox users tamam."
