#!/usr/bin/env bash
# ==============================================================================
# common/scripts/55-nushell.sh - Install Nushell (nu) & deploy configuration
#
# Official Guide : https://www.nushell.sh/book/installation.html
# Official Method: Official Debian/Ubuntu APT repository (https://apt.fury.io/nushell/)
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, nushell 0.117.0)
#
# Installs latest stable 'nushell' from the official Gemfury APT repository
# (supports amd64 and arm64) and links portable Nushell dotfiles.
#
# Optional version pin:
#   NUSHELL_VERSION=0.117.0 bash install.sh --only nushell --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

KEYRING_PATH="/etc/apt/keyrings/fury-nushell.gpg"
REPO_LIST_PATH="/etc/apt/sources.list.d/fury-nushell.list"
GPG_KEY_URL="https://apt.fury.io/nushell/gpg.key"
REPO_LINE="deb [signed-by=${KEYRING_PATH}] https://apt.fury.io/nushell/ /"

setup_nushell_apt_repo() {
  if ! command -v curl >/dev/null 2>&1 || ! command -v gpg >/dev/null 2>&1; then
    apt_install ca-certificates curl gnupg
  fi

  if [[ ! -f "$KEYRING_PATH" || "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Adding official Nushell APT GPG keyring..."
    run_as_root mkdir -p -m 755 /etc/apt/keyrings
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Download & dearmor Nushell GPG key to $KEYRING_PATH"
    else
      local tmp_gpg
      tmp_gpg="$(mktemp)"
      if curl -fsSL "$GPG_KEY_URL" | gpg --batch --yes --dearmor -o "$tmp_gpg"; then
        run_as_root install -m 644 "$tmp_gpg" "$KEYRING_PATH"
        rm -f "$tmp_gpg"
      else
        rm -f "$tmp_gpg"
        die "Failed to download or dearmor Nushell GPG key from $GPG_KEY_URL."
      fi
    fi
  fi

  if [[ ! -f "$REPO_LIST_PATH" ]] || ! grep -Fqx "$REPO_LINE" "$REPO_LIST_PATH" 2>/dev/null; then
    log_info "Configuring official Nushell APT repository..."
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

install_nushell_apt() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by common/scripts/55-nushell.sh"

  setup_nushell_apt_repo
  apt_update_once

  if [[ -n "${NUSHELL_VERSION:-}" ]]; then
    log_info "Installing pinned Nushell version: nushell=${NUSHELL_VERSION}*"
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades "nushell=${NUSHELL_VERSION}*"
  elif [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest stable Nushell (nushell)..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall nushell
  else
    log_info "Installing latest stable Nushell (nushell) from official APT repository..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y nushell
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "Nushell installed: $(nu --version | sed -n '1p')"
  fi
}

deploy_nushell_config() {
  local platform
  platform="$(detect_platform)"

  # Ensure Nushell parse-time source targets exist even before zoxide/atuin run
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    mkdir -p "$HOME/.config/nushell" "$HOME/.atuin"
    [[ -f "$HOME/.zoxide.nu" ]] || printf '# Generated placeholder until zoxide is initialized\n' > "$HOME/.zoxide.nu"
    [[ -f "$HOME/.atuin/init.nu" ]] || printf '# Generated placeholder until atuin is initialized\n' > "$HOME/.atuin/init.nu"
  fi

  deploy_layered_dotfile "nushell/config.nu" "$HOME/.config/nushell/config.nu" "$platform"
  deploy_layered_dotfile "nushell/env.nu" "$HOME/.config/nushell/env.nu" "$platform"
}

main() {
  ensure_local_bin_in_path

  if command -v nu >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${NUSHELL_VERSION:-}" ]]; then
    log_ok "nu already installed: $(nu --version | sed -n '1p') (use --upgrade to update)"
  else
    install_nushell_apt
  fi

  deploy_nushell_config
}

main "$@"
