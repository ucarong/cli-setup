#!/usr/bin/env bash
# ==============================================================================
# common/scripts/65-ssh.sh - Install & configure OpenSSH Server (sshd)
#
# Official Guide : https://documentation.ubuntu.com/server/how-to/security/openssh-server/
# Official Method: Native Ubuntu APT (openssh-server) + /etc/ssh/sshd_config.d/
#                  drop-in validated with 'sshd -t' + systemd ssh.socket sync
# Last Verified  : 2026-12-20 (WSL2 Ubuntu 26.04.1 LTS arm64; PC Ubuntu unverified/optional)
#
# Custom port without committing secrets/ports to Git:
#   - Option 1: SSH_PORT=2222 bash install.sh --only ssh
#   - Option 2: Put SSH_PORT=<port> in ~/.config/cli-setup/ssh.env (mode 600)
#   - Option 3: Existing Port in /etc/ssh/sshd_config(.d) is automatically preserved
#   - Default : 22
#
# Note for Ubuntu 24.04+/26.04+:
#   Ubuntu uses systemd socket activation (ssh.socket + sshd-socket-generator).
#   Changing Port in sshd_config alone is ignored until 'systemctl daemon-reload'
#   and 'systemctl restart ssh.socket' are executed.
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

SSHD_DROPIN="/etc/ssh/sshd_config.d/90-cli-setup.conf"
SSH_ENV_FILE="$HOME/.config/cli-setup/ssh.env"

resolve_ssh_port() {
  # 1. Explicit environment variable
  if [[ -n "${SSH_PORT:-}" ]]; then
    printf '%s\n' "$SSH_PORT"
    return 0
  fi

  # 2. Local untracked env file (~/.config/cli-setup/ssh.env)
  if [[ -f "$SSH_ENV_FILE" ]]; then
    local env_port
    env_port="$(awk -F= '/^[[:space:]]*(export[[:space:]]+)?SSH_PORT=/ {
      sub(/^[^=]*=/, ""); gsub(/^[[:space:]"\047]+|[[:space:]"\047]+$/, ""); print; exit
    }' "$SSH_ENV_FILE" 2>/dev/null || true)"
    if [[ -n "$env_port" ]]; then
      printf '%s\n' "$env_port"
      return 0
    fi
  fi

  # 3. Preserve existing configured Port from drop-in or main sshd_config
  local cfg_file existing_port=""
  for cfg_file in "$SSHD_DROPIN" /etc/ssh/sshd_config; do
    if [[ -r "$cfg_file" ]]; then
      existing_port="$(awk '
        /^[[:space:]]*#/ { next }
        tolower($1) == "port" && $2 ~ /^[0-9]+$/ { print $2; exit }
      ' "$cfg_file" 2>/dev/null || true)"
      if [[ -n "$existing_port" ]]; then
        printf '%s\n' "$existing_port"
        return 0
      fi
    fi
  done

  # 4. Standard SSH port
  printf '22\n'
}

validate_port() {
  local port="$1"
  [[ "$port" =~ ^[0-9]+$ ]] && (( port >= 1 && port <= 65535 ))
}

is_ssh_service_active() {
  if ! command -v systemctl >/dev/null 2>&1; then
    pgrep -x sshd >/dev/null 2>&1
    return $?
  fi
  systemctl is-active --quiet ssh.socket 2>/dev/null \
    || systemctl is-active --quiet ssh.service 2>/dev/null
}

is_port_listening() {
  local port="$1"
  if command -v ss >/dev/null 2>&1; then
    ss -tlnH 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${port}$"
    return $?
  fi
  return 0
}

get_sshd_version() {
  local sshd_bin
  sshd_bin="$(command -v sshd 2>/dev/null || printf '/usr/sbin/sshd')"
  if [[ -x "$sshd_bin" ]]; then
    # sshd -V prints to stderr
    "$sshd_bin" -V 2>&1 | sed -n '1p' | awk -F',' '{print $1}'
  else
    printf 'openssh-server\n'
  fi
}

check_ssh() {
  local sshd_bin
  sshd_bin="$(command -v sshd 2>/dev/null || printf '/usr/sbin/sshd')"
  [[ -x "$sshd_bin" ]] || return 1
  is_ssh_service_active || return 1

  local port
  port="$(resolve_ssh_port)"
  is_port_listening "$port" || return 1
  return 0
}

print_status() {
  local ver port mode="inactive"
  ver="$(get_sshd_version)"
  port="$(resolve_ssh_port)"

  if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet ssh.socket 2>/dev/null; then
      mode="ssh.socket"
    elif systemctl is-active --quiet ssh.service 2>/dev/null; then
      mode="ssh.service"
    fi
  elif pgrep -x sshd >/dev/null 2>&1; then
    mode="sshd"
  fi

  if is_port_listening "$port"; then
    printf '%s (port %s, %s)\n' "$ver" "$port" "$mode"
  else
    printf '%s (port %s NOT listening; %s)\n' "$ver" "$port" "$mode"
  fi
}

install_openssh_server() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by common/scripts/65-ssh.sh"

  if dpkg -s openssh-server >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "openssh-server already installed: $(get_sshd_version)"
    return 0
  fi

  apt_update_once
  if [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest openssh-server..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall openssh-server
  else
    log_info "Installing latest openssh-server via APT..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server
  fi
}

prepare_user_ssh_dir() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would ensure $HOME/.ssh (700) and $HOME/.ssh/authorized_keys (600)"
    return 0
  fi
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  if [[ ! -f "$HOME/.ssh/authorized_keys" ]]; then
    touch "$HOME/.ssh/authorized_keys"
    chmod 600 "$HOME/.ssh/authorized_keys"
  fi
}

configure_sshd() {
  local port
  port="$(resolve_ssh_port)"
  validate_port "$port" || die "Invalid SSH_PORT: '$port' (expected 1-65535)"

  local desired_conf
  desired_conf="$(cat <<EOF
# Managed by cli-setup (common/scripts/65-ssh.sh)
# Custom port can be set locally via SSH_PORT=<port> or ~/.config/cli-setup/ssh.env
Port ${port}
PubkeyAuthentication yes
EOF
)"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would write $SSHD_DROPIN (Port ${port}), validate with 'sshd -t', and reload systemd ssh.socket/ssh.service"
    return 0
  fi

  run_as_root mkdir -p /etc/ssh/sshd_config.d /run/sshd

  local config_changed=0
  if [[ -f "$SSHD_DROPIN" ]] && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    if printf '%s\n' "$desired_conf" | run_as_root diff -q - "$SSHD_DROPIN" >/dev/null 2>&1; then
      log_ok "sshd drop-in already up to date: $SSHD_DROPIN (Port ${port})"
    else
      config_changed=1
    fi
  else
    config_changed=1
  fi

  if [[ "$config_changed" == "1" ]]; then
    local tmp_conf
    tmp_conf="$(mktemp)"
    printf '%s\n' "$desired_conf" > "$tmp_conf"
    run_as_root install -m 644 "$tmp_conf" "$SSHD_DROPIN"
    rm -f "$tmp_conf"

    local sshd_bin
    sshd_bin="$(command -v sshd 2>/dev/null || printf '/usr/sbin/sshd')"
    if ! run_as_root "$sshd_bin" -t; then
      run_as_root rm -f "$SSHD_DROPIN"
      die "sshd -t validation failed; rolled back $SSHD_DROPIN."
    fi
    log_ok "Configured & validated $SSHD_DROPIN (Port ${port})"
  fi

  # Sync Ubuntu 24.04+/26.04+ ssh.socket (sshd-socket-generator) or ssh.service
  if command -v systemctl >/dev/null 2>&1; then
    run_as_root systemctl daemon-reload

    if systemctl list-unit-files ssh.socket >/dev/null 2>&1 \
      && systemctl is-enabled --quiet ssh.socket 2>/dev/null; then
      if [[ "$config_changed" == "1" ]] || ! is_port_listening "$port"; then
        log_info "Syncing systemd ssh.socket to listen on port ${port}..."
        run_as_root systemctl restart ssh.socket
      fi
      # Also reload ssh.service if already running
      if systemctl is-active --quiet ssh.service 2>/dev/null; then
        run_as_root systemctl reload-or-restart ssh.service || true
      fi
    else
      run_as_root systemctl enable ssh.service >/dev/null 2>&1 || true
      if [[ "$config_changed" == "1" ]] || ! systemctl is-active --quiet ssh.service 2>/dev/null || ! is_port_listening "$port"; then
        run_as_root systemctl restart ssh.service
      fi
    fi
  else
    log_warn "systemctl not found; start sshd manually."
  fi

  if is_port_listening "$port"; then
    log_ok "OpenSSH server is listening on port ${port} ($(print_status))"
  else
    die "OpenSSH server started, but port ${port} is not listening. Inspect: ss -tlnp && sudo systemctl status ssh.socket ssh.service"
  fi
}

main() {
  case "${1:-}" in
    --check)
      check_ssh
      ;;
    --status)
      print_status
      ;;
    "")
      install_openssh_server
      prepare_user_ssh_dir
      configure_sshd
      ;;
    *)
      die "Usage: $0 [--check | --status]"
      ;;
  esac
}

main "$@"
