#!/usr/bin/env bash
# ==============================================================================
# common/scripts/15-agy.sh - Install Google Antigravity CLI (agy)
#
# Official Guide : https://antigravity.google/cli/install.sh
# Official Method: Official Antigravity CLI installer script
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, agy 1.5.30)
#
# Installs the official user-space binary (~/.local/bin/agy) without sudo
# and ensures ~/.local/bin is registered in PATH.
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

AGY_INSTALL_URL="${AGY_INSTALL_URL:-https://antigravity.google/cli/install.sh}"

main() {
  ensure_local_bin_in_path

  if command -v agy >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "agy already installed: $(agy --version 2>/dev/null | sed -n '1p' || printf 'installed') (use --upgrade to update)"
    return 0
  fi

  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

  log_info "Installing latest stable Antigravity CLI (agy) from $AGY_INSTALL_URL..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] curl -fsSL $AGY_INSTALL_URL | bash"
    return 0
  fi

  curl -fsSL "$AGY_INSTALL_URL" | bash

  ensure_local_bin_in_path
  if command -v agy >/dev/null 2>&1; then
    log_ok "agy installed: $(agy --version 2>/dev/null | sed -n '1p' || printf 'installed')"
  else
    log_warn "agy installation finished, but 'agy' is not in PATH yet. Try: source ~/.bashrc"
  fi
}

main "$@"
