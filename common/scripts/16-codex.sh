#!/usr/bin/env bash
# ==============================================================================
# common/scripts/16-codex.sh - Install OpenAI Codex CLI (codex)
#
# Official Guide : https://github.com/openai/codex#installing-and-running-codex-cli
# Official Method: Official standalone installer (https://chatgpt.com/codex/install.sh)
#                  into ~/.local/bin/codex (no Node.js required; amd64 & arm64)
#                  + Ubuntu AppArmor unprivileged userns profile for Linux sandbox
# Last Verified  : 2026-12-13 (Ubuntu 26.04.1 LTS, codex 0.177.3)
#
# Optional version pin:
#   CODEX_RELEASE=0.177.3 bash install.sh --only codex --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

CODEX_INSTALL_URL="${CODEX_INSTALL_URL:-https://chatgpt.com/codex/install.sh}"
APPARMOR_PROFILE_PATH="/etc/apparmor.d/codex"

configure_codex_apparmor_profile() {
  if [[ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null || echo 0)" != "1" ]]; then
    return 0
  fi
  if ! command -v apparmor_parser >/dev/null 2>&1; then
    return 0
  fi
  command -v codex >/dev/null 2>&1 || return 0

  local abi_line exec_rule=""
  if [[ -f /etc/apparmor.d/abi/5.0 ]]; then
    abi_line="abi <abi/5.0>,"
    exec_rule=$'\n  @{exec_path} mr,'
  elif [[ -f /etc/apparmor.d/abi/4.0 ]]; then
    abi_line="abi <abi/4.0>,"
  else
    log_warn "Unsupported AppArmor ABI for codex sandbox profile; skipping $APPARMOR_PROFILE_PATH."
    return 0
  fi

  local attach_path="${HOME}/{.local/bin/codex,.codex/packages/standalone/releases/*/bin/codex}"
  local desired_profile
  desired_profile="$(cat <<EOF
# Managed by cli-setup (common/scripts/16-codex.sh)
# Allow OpenAI Codex CLI (codex) to create unprivileged user namespaces
# for its built-in Linux sandbox.

${abi_line}
include <tunables/global>

profile codex ${attach_path} flags=(unconfined) {
  userns,${exec_rule}

  include if exists <local/codex>
}
EOF
)"

  if [[ -f "$APPARMOR_PROFILE_PATH" ]] && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    if printf '%s\n' "$desired_profile" | run_as_root diff -q - "$APPARMOR_PROFILE_PATH" >/dev/null 2>&1; then
      log_ok "AppArmor sandbox profile already up to date: $APPARMOR_PROFILE_PATH"
      return 0
    fi
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would write $APPARMOR_PROFILE_PATH for $attach_path and load with apparmor_parser -r"
    return 0
  fi

  log_info "Configuring AppArmor userns profile for codex sandbox..."
  local tmp_profile
  tmp_profile="$(mktemp)"
  printf '%s\n' "$desired_profile" > "$tmp_profile"
  run_as_root install -m 644 "$tmp_profile" "$APPARMOR_PROFILE_PATH"
  rm -f "$tmp_profile"

  if ! run_as_root apparmor_parser -r "$APPARMOR_PROFILE_PATH"; then
    run_as_root rm -f "$APPARMOR_PROFILE_PATH"
    die "apparmor_parser failed for $APPARMOR_PROFILE_PATH (rolled back)."
  fi
  log_ok "Loaded AppArmor sandbox profile: $APPARMOR_PROFILE_PATH"
}

main() {
  ensure_local_bin_in_path

  if command -v codex >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${CODEX_RELEASE:-}" ]]; then
    log_ok "codex already installed: $(codex --version 2>/dev/null | sed -n '1p' || printf 'installed') (use --upgrade to update)"
  else
    command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

    log_info "Installing latest stable OpenAI Codex CLI from $CODEX_INSTALL_URL..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] curl -fsSL $CODEX_INSTALL_URL | CODEX_NON_INTERACTIVE=true sh"
    else
      curl -fsSL "$CODEX_INSTALL_URL" | CODEX_NON_INTERACTIVE=true sh
      ensure_local_bin_in_path
      if command -v codex >/dev/null 2>&1; then
        log_ok "codex installed: $(codex --version 2>/dev/null | sed -n '1p' || printf 'installed')"
      else
        log_warn "codex installation finished, but 'codex' is not in PATH yet. Try: source ~/.bashrc"
      fi
    fi
  fi

  configure_codex_apparmor_profile
}

main "$@"
