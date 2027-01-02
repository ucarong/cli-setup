#!/usr/bin/env bash
# ==============================================================================
# common/scripts/17-claude.sh - Install official Anthropic Claude Code CLI
#
# Official Guide : https://code.claude.com/docs/en/setup
# Official Method: Official native standalone installer
#                  (https://claude.ai/install.sh) -> ~/.local/bin/claude
#                  (no Node.js required; auto-detects amd64 & arm64)
# Last Verified  : 2027-01-01 (WSL2 Ubuntu 26.04.1 LTS arm64)
#
# Optional channel / version pin:
#   CLAUDE_VERSION=stable bash install.sh --only claude --force
#   CLAUDE_VERSION=2.x.x  bash install.sh --only claude --force
#
# Authentication (local-only, NEVER committed to Git):
#   claude   (stores credentials in ~/.claude/.credentials.json)
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

CLAUDE_INSTALL_URL="${CLAUDE_INSTALL_URL:-https://claude.ai/install.sh}"

install_claude_official() {
  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

  local target="${CLAUDE_VERSION:-}"

  if [[ "$CLI_SETUP_UPGRADE" == "1" && "$CLI_SETUP_FORCE" != "1" && -z "$target" ]] \
    && command -v claude >/dev/null 2>&1; then
    log_info "Updating Claude Code CLI via official 'claude update'..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] claude update"
      return 0
    fi
    if claude update; then
      log_ok "Claude Code CLI updated: $(claude --version 2>/dev/null | sed -n '1p')"
      return 0
    fi
    log_warn "'claude update' failed; falling back to official installer script..."
  fi

  log_info "Installing official Claude Code CLI from $CLAUDE_INSTALL_URL..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    if [[ -n "$target" ]]; then
      log_info "[dry-run] curl -fsSL $CLAUDE_INSTALL_URL | bash -s -- $target"
    else
      log_info "[dry-run] curl -fsSL $CLAUDE_INSTALL_URL | bash"
    fi
    return 0
  fi

  if [[ -n "$target" ]]; then
    curl -fsSL "$CLAUDE_INSTALL_URL" | bash -s -- "$target"
  else
    curl -fsSL "$CLAUDE_INSTALL_URL" | bash
  fi

  ensure_local_bin_in_path
  command -v claude >/dev/null 2>&1 \
    || die "Claude Code installer completed, but 'claude' was not found in PATH ($HOME/.local/bin)."

  log_ok "Claude Code CLI installed: $(claude --version 2>/dev/null | sed -n '1p')"
}

main() {
  ensure_local_bin_in_path

  if command -v claude >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${CLAUDE_VERSION:-}" ]]; then
    log_ok "claude already installed: $(claude --version 2>/dev/null | sed -n '1p') (use --upgrade to update)"
    return 0
  fi

  install_claude_official
}

main "$@"
