#!/usr/bin/env bash
# ==============================================================================
# common/scripts/40-skim.sh - Install Skim fuzzy finder (sk)
#
# Official Guide : https://github.com/skim-rs/skim#debianubuntu
# Official Method: Official Skim APT repository (https://skim-rs.github.io/skim/apt)
#                  supporting amd64 and arm64
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, skim 5.9.0)
#
# Optional version pin:
#   SKIM_VERSION=5.9.0 bash install.sh --only skim --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

KEYRING_PATH="/etc/apt/keyrings/skim.asc"
REPO_LIST_PATH="/etc/apt/sources.list.d/skim.list"
KEYRING_URL="https://skim-rs.github.io/skim/apt/skim-archive-keyring.asc"
REPO_LINE="deb [signed-by=${KEYRING_PATH}] https://skim-rs.github.io/skim/apt ./"

setup_skim_apt_repo() {
  if ! command -v curl >/dev/null 2>&1; then
    apt_install ca-certificates curl
  fi

  if [[ ! -f "$KEYRING_PATH" || "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Adding official Skim APT signing key..."
    run_as_root mkdir -p -m 755 /etc/apt/keyrings
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Download Skim signing key to $KEYRING_PATH"
    else
      local tmp_key
      tmp_key="$(mktemp)"
      if curl -fsSL "$KEYRING_URL" -o "$tmp_key"; then
        run_as_root install -m 644 "$tmp_key" "$KEYRING_PATH"
        rm -f "$tmp_key"
      else
        rm -f "$tmp_key"
        die "Failed to download Skim signing key from $KEYRING_URL."
      fi
    fi
  fi

  if [[ ! -f "$REPO_LIST_PATH" ]] || ! grep -Fqx "$REPO_LINE" "$REPO_LIST_PATH" 2>/dev/null; then
    log_info "Configuring official Skim APT repository..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Write $REPO_LIST_PATH: $REPO_LINE"
    else
      local tmp_list
      tmp_list="$(mktemp)"
      printf '%s\n' "$REPO_LINE" > "$tmp_list"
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

install_skim_apt() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by common/scripts/40-skim.sh"

  setup_skim_apt_repo
  apt_update_once

  if [[ -n "${SKIM_VERSION:-}" ]]; then
    log_info "Installing pinned Skim version: skim=${SKIM_VERSION}*"
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades "skim=${SKIM_VERSION}*"
  elif [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest stable Skim (skim)..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall skim
  else
    log_info "Installing latest stable Skim (skim) from official APT repository..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y skim
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "Skim installed: $(sk --version | sed -n '1p')"
  fi
}

main() {
  ensure_local_bin_in_path

  if command -v sk >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${SKIM_VERSION:-}" ]]; then
    log_ok "sk already installed: $(sk --version | sed -n '1p') (use --upgrade to update)"
  else
    install_skim_apt
  fi
}

main "$@"
