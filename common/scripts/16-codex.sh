#!/usr/bin/env bash
# ==============================================================================
# common/scripts/16-codex.sh - Install OpenAI Codex CLI (codex)
#
# Official Guide : https://github.com/openai/codex#installing-and-running-codex-cli
# Official Method: Official standalone installer (https://chatgpt.com/codex/install.sh)
#                  into ~/.local/bin/codex (no Node.js required; amd64 & arm64)
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, codex 0.177.3)
#
# Optional version pin:
#   CODEX_RELEASE=0.177.3 bash install.sh --only codex --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

CODEX_INSTALL_URL="${CODEX_INSTALL_URL:-https://chatgpt.com/codex/install.sh}"

main() {
  ensure_local_bin_in_path

  if command -v codex >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${CODEX_RELEASE:-}" ]]; then
    log_ok "codex already installed: $(codex --version 2>/dev/null | sed -n '1p' || printf 'installed') (use --upgrade to update)"
    return 0
  fi

  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

  log_info "Installing latest stable OpenAI Codex CLI from $CODEX_INSTALL_URL..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] curl -fsSL $CODEX_INSTALL_URL | CODEX_NON_INTERACTIVE=true sh"
    return 0
  fi

  curl -fsSL "$CODEX_INSTALL_URL" | CODEX_NON_INTERACTIVE=true sh

  ensure_local_bin_in_path
  if command -v codex >/dev/null 2>&1; then
    log_ok "codex installed: $(codex --version 2>/dev/null | sed -n '1p' || printf 'installed')"
  else
    log_warn "codex installation finished, but 'codex' is not in PATH yet. Try: source ~/.bashrc"
  fi
}

main "$@"
