#!/usr/bin/env bash
# ==============================================================================
# common/scripts/15-agy.sh - Install Google Antigravity CLI (agy)
#
# Official Guide : https://antigravity.google/cli/install.sh
# Official Method: Official Antigravity CLI installer script + Ubuntu AppArmor
#                  unprivileged userns profile for built-in terminal sandbox
# Last Verified  : 2026-12-13 (Ubuntu 26.04.1 LTS, agy 1.5.30)
#
# Installs the official user-space binary (~/.local/bin/agy) without sudo,
# registers ~/.local/bin in PATH, and configures /etc/apparmor.d/agy on
# Ubuntu 24.04+/26.04+ hosts where AppArmor restricts unprivileged userns.
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

AGY_INSTALL_URL="${AGY_INSTALL_URL:-https://antigravity.google/cli/install.sh}"
APPARMOR_PROFILE_PATH="/etc/apparmor.d/agy"

configure_agy_apparmor_profile() {
  # Only needed on Linux hosts enforcing AppArmor unprivileged userns restriction (Ubuntu 24.04+/26.04+)
  if [[ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null || echo 0)" != "1" ]]; then
    return 0
  fi
  if ! command -v apparmor_parser >/dev/null 2>&1; then
    return 0
  fi

  local agy_cmd agy_bin
  agy_cmd="$(command -v agy 2>/dev/null || true)"
  [[ -n "$agy_cmd" ]] || return 0
  agy_bin="$(readlink -f "$agy_cmd" 2>/dev/null || printf '%s' "$agy_cmd")"

  local abi_line exec_rule=""
  if [[ -f /etc/apparmor.d/abi/5.0 ]]; then
    abi_line="abi <abi/5.0>,"
    exec_rule=$'\n  @{exec_path} mr,'
  elif [[ -f /etc/apparmor.d/abi/4.0 ]]; then
    abi_line="abi <abi/4.0>,"
  else
    log_warn "Unsupported AppArmor ABI for agy sandbox profile; skipping $APPARMOR_PROFILE_PATH."
    return 0
  fi

  local desired_profile
  desired_profile="$(cat <<EOF
# Managed by cli-setup (common/scripts/15-agy.sh)
# Allow Antigravity CLI (agy) to create unprivileged user namespaces
# for its built-in terminal sandbox.

${abi_line}
include <tunables/global>

profile agy ${agy_bin} flags=(unconfined) {
  userns,${exec_rule}

  include if exists <local/agy>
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
    log_info "[dry-run] Would write $APPARMOR_PROFILE_PATH for $agy_bin and load with apparmor_parser -r"
    return 0
  fi

  log_info "Configuring AppArmor userns profile for agy sandbox ($agy_bin)..."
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

  if command -v agy >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "agy already installed: $(agy --version 2>/dev/null | sed -n '1p' || printf 'installed') (use --upgrade to update)"
  else
    command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

    log_info "Installing latest stable Antigravity CLI (agy) from $AGY_INSTALL_URL..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] curl -fsSL $AGY_INSTALL_URL | bash"
    else
      curl -fsSL "$AGY_INSTALL_URL" | bash
      ensure_local_bin_in_path
      if command -v agy >/dev/null 2>&1; then
        log_ok "agy installed: $(agy --version 2>/dev/null | sed -n '1p' || printf 'installed')"
      else
        log_warn "agy installation finished, but 'agy' is not in PATH yet. Try: source ~/.bashrc"
      fi
    fi
  fi

  configure_agy_apparmor_profile
}

main "$@"
