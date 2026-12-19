#!/usr/bin/env bash
# ==============================================================================
# platforms/wsl/scripts/72-ntfy-server.sh - Install & configure self-hosted ntfy
#                                           server on WSL2 (:2586, deny-all auth)
#
# Official Guide : https://docs.ntfy.sh/install/#debianubuntu
# Official Method: Official ntfy APT repository (https://archive.ntfy.sh/apt)
#                  supporting amd64 & arm64 + /etc/ntfy/server.yml + systemd
# Last Verified  : 2026-12-20 (WSL2 Ubuntu 26.04.1 LTS arm64)
#
# Security defaults:
#   - listen-http: ":2586" (for local 127.0.0.1 + trusted NAS reverse proxy)
#   - behind-proxy: true
#   - auth-default-access: "deny-all" + enable-login: true
#   - Android uses native instant delivery (WebSocket), so no upstream-base-url
#     is set (zero traffic to public ntfy.sh).
#
# Optional base-url override (NEVER hardcode personal domain in Git):
#   Set NTFY_BASE_URL="https://ntfy.example.com" in ~/.config/cli-setup/zellij-ntfy.env
#   or pass NTFY_BASE_URL=... bash install.sh --only ntfy-server
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

KEYRING_PATH="/etc/apt/keyrings/ntfy.gpg"
REPO_LIST_PATH="/etc/apt/sources.list.d/ntfy.list"
KEYRING_URL="https://archive.ntfy.sh/apt/keyring.gpg"
SERVER_YML="/etc/ntfy/server.yml"
ENV_FILE="$HOME/.config/cli-setup/zellij-ntfy.env"
NTFY_LISTEN_PORT="${NTFY_LISTEN_PORT:-2586}"

setup_ntfy_apt_repo() {
  if ! command -v curl >/dev/null 2>&1; then
    apt_install ca-certificates curl
  fi

  if [[ ! -f "$KEYRING_PATH" || "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Adding official ntfy APT GPG keyring..."
    run_as_root mkdir -p -m 755 /etc/apt/keyrings
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Download ntfy keyring to $KEYRING_PATH"
    else
      local tmp_key
      tmp_key="$(mktemp)"
      if curl -fsSL "$KEYRING_URL" -o "$tmp_key"; then
        run_as_root install -m 644 "$tmp_key" "$KEYRING_PATH"
        rm -f "$tmp_key"
      else
        rm -f "$tmp_key"
        die "Failed to download ntfy GPG keyring from $KEYRING_URL."
      fi
    fi
  fi

  local dpkg_arch expected_line
  dpkg_arch="$(dpkg --print-architecture)"
  expected_line="deb [arch=${dpkg_arch} signed-by=${KEYRING_PATH}] https://archive.ntfy.sh/apt stable main"

  if [[ ! -f "$REPO_LIST_PATH" ]] || ! grep -Fqx "$expected_line" "$REPO_LIST_PATH" 2>/dev/null; then
    log_info "Configuring official ntfy APT repository ($dpkg_arch)..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Write $REPO_LIST_PATH: $expected_line"
    else
      local tmp_list
      tmp_list="$(mktemp)"
      printf '%s\n' "$expected_line" > "$tmp_list"
      if run_as_root install -m 644 "$tmp_list" "$REPO_LIST_PATH"; then
        rm -f "$tmp_list"
      else
        rm -f "$tmp_list"
        die "Failed to install $REPO_LIST_PATH."
      fi
    fi
    _CLI_SETUP_APT_UPDATED=0
  fi
}

install_ntfy_apt() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by platforms/wsl/scripts/72-ntfy-server.sh"

  setup_ntfy_apt_repo
  apt_update_once

  if [[ -n "${NTFY_VERSION:-}" ]]; then
    log_info "Installing pinned ntfy version: ntfy=${NTFY_VERSION}*"
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades "ntfy=${NTFY_VERSION}*"
  elif [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest stable ntfy server..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall ntfy
  else
    log_info "Installing latest stable ntfy server from official APT repository..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y ntfy
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "ntfy installed: $(ntfy --version 2>/dev/null | sed -n '1p' || printf 'installed')"
  fi
}

resolve_base_url() {
  # 1. Explicit environment variable
  if [[ -n "${NTFY_BASE_URL:-}" ]]; then
    printf '%s\n' "${NTFY_BASE_URL%/}"
    return 0
  fi

  # 2. Local env file (~/.config/cli-setup/zellij-ntfy.env)
  if [[ -f "$ENV_FILE" ]]; then
    local env_val
    env_val="$(awk -F= '/^[[:space:]]*(export[[:space:]]+)?NTFY_BASE_URL=/ {
      sub(/^[^=]*=/, ""); gsub(/^[[:space:]"\047]+|[[:space:]"\047]+$/, ""); print; exit
    }' "$ENV_FILE" 2>/dev/null || true)"
    if [[ -n "$env_val" ]]; then
      printf '%s\n' "${env_val%/}"
      return 0
    fi
  fi

  # 3. Preserve existing non-default base-url already written in /etc/ntfy/server.yml
  if [[ -r "$SERVER_YML" ]]; then
    local cur_val
    cur_val="$(awk '/^[[:space:]]*base-url:[[:space:]]*/ {
      sub(/^[[:space:]]*base-url:[[:space:]]*/, ""); sub(/[[:space:]]*#.*/, "");
      gsub(/^[[:space:]"\047]+|[[:space:]"\047]+$/, ""); print; exit
    }' "$SERVER_YML" 2>/dev/null || true)"
    if [[ -n "$cur_val" ]]; then
      printf '%s\n' "${cur_val%/}"
      return 0
    fi
  fi

  # 4. Safe local default until reverse-proxy domain is configured
  printf 'http://127.0.0.1:%s\n' "$NTFY_LISTEN_PORT"
}

configure_ntfy_server() {
  local base_url
  base_url="$(resolve_base_url)"

  local desired_yml
  desired_yml="$(cat <<EOF
# Managed by cli-setup (platforms/wsl/scripts/72-ntfy-server.sh)
# Self-hosted ntfy server for WSL2 (behind a trusted TLS-terminating reverse proxy).
# To set your reverse-proxy domain without editing Git files, add
# NTFY_BASE_URL="https://ntfy.example.com" to ~/.config/cli-setup/zellij-ntfy.env
# and re-run: bash install.sh --only ntfy-server

base-url: "${base_url}"
listen-http: ":${NTFY_LISTEN_PORT}"
behind-proxy: true

# Persistent cache & strict authentication (Android uses direct WebSocket instant delivery)
cache-file: "/var/cache/ntfy/cache.db"
cache-duration: "24h"
auth-file: "/var/lib/ntfy/user.db"
auth-default-access: "deny-all"
enable-login: true
EOF
)"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would write $SERVER_YML (base-url=${base_url}, listen-http=:${NTFY_LISTEN_PORT}, auth=deny-all)"
    log_info "[dry-run] Would enable & start ntfy.service via systemd"
    return 0
  fi

  # Ensure persistent data/cache directories exist with ntfy ownership
  run_as_root mkdir -p /etc/ntfy /var/lib/ntfy /var/cache/ntfy
  if id ntfy >/dev/null 2>&1; then
    run_as_root chown -R ntfy:ntfy /var/lib/ntfy /var/cache/ntfy
  fi

  local config_changed=0
  if [[ -f "$SERVER_YML" ]] && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    if printf '%s\n' "$desired_yml" | run_as_root diff -q - "$SERVER_YML" >/dev/null 2>&1; then
      log_ok "ntfy server config already up to date: $SERVER_YML (base-url=${base_url})"
    else
      config_changed=1
    fi
  else
    config_changed=1
  fi

  if [[ "$config_changed" == "1" ]]; then
    if [[ -f "$SERVER_YML" ]]; then
      local backup_ts backup_file
      backup_ts="${CLI_SETUP_RUN_TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"
      backup_file="$CLI_SETUP_BACKUP_ROOT/$backup_ts/etc-ntfy-server.yml"
      mkdir -p "$(dirname "$backup_file")"
      run_as_root cp -a "$SERVER_YML" "$backup_file" 2>/dev/null || true
    fi

    local tmp_yml
    tmp_yml="$(mktemp)"
    printf '%s\n' "$desired_yml" > "$tmp_yml"
    run_as_root install -m 644 "$tmp_yml" "$SERVER_YML"
    rm -f "$tmp_yml"
    log_ok "Configured $SERVER_YML (base-url=${base_url}, listen=:${NTFY_LISTEN_PORT}, auth=deny-all)"
  fi

  if command -v systemctl >/dev/null 2>&1; then
    run_as_root systemctl enable ntfy >/dev/null 2>&1 || true
    if [[ "$config_changed" == "1" ]] || ! systemctl is-active --quiet ntfy; then
      run_as_root systemctl restart ntfy
      log_ok "Started ntfy.service on :${NTFY_LISTEN_PORT}"
    else
      log_ok "ntfy.service already active on :${NTFY_LISTEN_PORT}"
    fi
  else
    log_warn "systemctl not found; start ntfy manually with: sudo ntfy serve"
  fi
}

main() {
  if command -v ntfy >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${NTFY_VERSION:-}" ]]; then
    log_ok "ntfy already installed: $(ntfy --version 2>/dev/null | sed -n '1p' || printf 'installed') (use --upgrade to update)"
  else
    install_ntfy_apt
  fi

  configure_ntfy_server
}

main "$@"
