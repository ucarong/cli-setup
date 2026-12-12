#!/usr/bin/env bash
# ==============================================================================
# common/scripts/35-zoxide.sh - Install Zoxide & generate Nushell init hook
#
# Official Guide : https://github.com/ajeetdsouza/zoxide#installation
# Official Method: Official install script (https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh)
#                  into ~/.local/bin/zoxide (Ubuntu APT zoxide is outdated)
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, zoxide 0.11.0)
#
# Placed before 45-yazi.sh so Yazi uses the latest official Zoxide.
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

ZOXIDE_INSTALL_URL="${ZOXIDE_INSTALL_URL:-https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh}"

install_zoxide_official() {
  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

  log_info "Installing latest stable Zoxide via official installer ($ZOXIDE_INSTALL_URL)..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] curl -sSfL $ZOXIDE_INSTALL_URL | sh"
    return 0
  fi

  curl -sSfL "$ZOXIDE_INSTALL_URL" | sh
  ensure_local_bin_in_path
  log_ok "Zoxide installed: $("$HOME/.local/bin/zoxide" --version | sed -n '1p')"
}

generate_zoxide_hooks() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would generate $HOME/.zoxide.nu"
    return 0
  fi

  mkdir -p "$HOME/.local/share/zoxide"
  local zoxide_bin="$HOME/.local/bin/zoxide"
  if [[ ! -x "$zoxide_bin" ]]; then
    zoxide_bin="$(command -v zoxide || true)"
  fi

  if [[ -n "$zoxide_bin" ]]; then
    "$zoxide_bin" init nushell > "$HOME/.zoxide.nu"
    log_ok "Generated Nushell hook: $HOME/.zoxide.nu"
  fi
}

main() {
  ensure_local_bin_in_path

  # Check ~/.local/bin/zoxide explicitly so an outdated /usr/bin/zoxide does not block installation
  if [[ -x "$HOME/.local/bin/zoxide" ]] \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "zoxide already installed: $("$HOME/.local/bin/zoxide" --version | sed -n '1p') (use --upgrade to update)"
  else
    install_zoxide_official
  fi

  generate_zoxide_hooks
}

main "$@"
