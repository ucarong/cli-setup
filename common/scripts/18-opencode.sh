#!/usr/bin/env bash
# ==============================================================================
# common/scripts/18-opencode.sh - Install official OpenCode CLI (v2)
#
# Official Guide : https://opencode.ai/docs/
# Official Repo  : https://github.com/anomalyco/opencode
# Official Method: Official standalone v2 installer script
#                  (https://opencode.ai/v2/install) with --no-modify-path
#                  installing into ~/.opencode/bin/opencode (amd64 & arm64)
# Last Verified  : 2026-12-29 (WSL2 Ubuntu 26.04.1 LTS arm64)
#
# Optional version pin:
#   OPENCODE_VERSION=2.x.x bash install.sh --only opencode --force
#
# Authentication (local-only, NEVER committed to Git):
#   opencode auth login   (or launch 'opencode' and run '/connect')
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

OPENCODE_INSTALL_URL="${OPENCODE_INSTALL_URL:-https://opencode.ai/v2/install}"

ensure_opencode_in_path() {
  if [[ -d "$HOME/.opencode/bin" ]] && [[ ":$PATH:" != *":$HOME/.opencode/bin:"* ]]; then
    export PATH="$HOME/.opencode/bin:$PATH"
  fi
}

install_opencode_official() {
  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl
  command -v tar >/dev/null 2>&1 || apt_install tar

  local -a installer_args=(--no-modify-path)
  if [[ -n "${OPENCODE_VERSION:-}" ]]; then
    installer_args+=(--version "${OPENCODE_VERSION#v}")
  fi

  log_info "Installing official OpenCode CLI from $OPENCODE_INSTALL_URL..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] curl -fsSL $OPENCODE_INSTALL_URL | bash -s -- ${installer_args[*]}"
    return 0
  fi

  curl -fsSL "$OPENCODE_INSTALL_URL" | bash -s -- "${installer_args[@]}"

  ensure_opencode_in_path
  command -v opencode >/dev/null 2>&1 \
    || die "OpenCode installer completed, but 'opencode' was not found in PATH ($HOME/.opencode/bin)."

  log_ok "OpenCode CLI installed: $(opencode --version 2>/dev/null | sed -n '1p')"
}

main() {
  ensure_local_bin_in_path
  ensure_opencode_in_path

  if command -v opencode >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${OPENCODE_VERSION:-}" ]]; then
    log_ok "opencode already installed: $(opencode --version 2>/dev/null | sed -n '1p') (use --upgrade to update)"
    return 0
  fi

  install_opencode_official
}

main "$@"
