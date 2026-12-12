#!/usr/bin/env bash
# ==============================================================================
# common/scripts/10-gh.sh - Install GitHub CLI (gh)
#
# Official Guide : https://github.com/cli/cli/blob/trunk/docs/install_linux.md
# Official Method: Official GitHub CLI APT repository (https://cli.github.com/packages)
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, gh 2.107.0)
#
# Installs latest stable 'gh' from the official GitHub CLI APT repository
# (supports amd64 and arm64 automatically via dpkg --print-architecture).
#
# Optional rollback/pinning:
#   GH_VERSION=2.65.0 bash install.sh --only gh --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

KEYRING_PATH="/etc/apt/keyrings/githubcli-archive-keyring.gpg"
REPO_LIST_PATH="/etc/apt/sources.list.d/github-cli.list"

setup_gh_apt_repo() {
  if ! command -v curl >/dev/null 2>&1 || ! command -v gpg >/dev/null 2>&1; then
    apt_install ca-certificates curl gnupg
  fi

  if [[ ! -f "$KEYRING_PATH" || "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Adding official GitHub CLI GPG keyring..."
    run_as_root mkdir -p -m 755 /etc/apt/keyrings
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Download GitHub CLI keyring to $KEYRING_PATH"
    else
      local tmp_key
      tmp_key="$(mktemp)"
      if curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "$tmp_key"; then
        run_as_root install -m 644 "$tmp_key" "$KEYRING_PATH"
        rm -f "$tmp_key"
      else
        rm -f "$tmp_key"
        die "Failed to download GitHub CLI GPG keyring."
      fi
    fi
  fi

  local dpkg_arch expected_line
  dpkg_arch="$(dpkg --print-architecture)"
  expected_line="deb [arch=${dpkg_arch} signed-by=${KEYRING_PATH}] https://cli.github.com/packages stable main"

  if [[ ! -f "$REPO_LIST_PATH" ]] || ! grep -Fqx "$expected_line" "$REPO_LIST_PATH" 2>/dev/null; then
    log_info "Configuring GitHub CLI APT repository ($dpkg_arch)..."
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
    # Force APT index refresh because we added/updated a source
    _CLI_SETUP_APT_UPDATED=0
  fi
}

main() {
  if command -v gh >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${GH_VERSION:-}" ]]; then
    log_ok "gh already installed: $(gh --version | sed -n '1p') (use --upgrade to update)"
    return 0
  fi

  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by common/scripts/10-gh.sh"

  setup_gh_apt_repo
  apt_update_once

  if [[ -n "${GH_VERSION:-}" ]]; then
    log_info "Installing pinned GitHub CLI version: gh=${GH_VERSION}*"
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades "gh=${GH_VERSION}*"
  elif [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest stable GitHub CLI (gh)..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall gh
  else
    log_info "Installing latest stable GitHub CLI (gh)..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y gh
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "gh installed: $(gh --version | sed -n '1p')"
  fi
}

main "$@"
