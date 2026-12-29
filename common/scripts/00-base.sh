#!/usr/bin/env bash
# ==============================================================================
# common/scripts/00-base.sh - Base directories, APT packages, and Bash integration
#
# Official Method: Native Ubuntu/Debian APT packages + user-local dotfiles
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS)
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"
# shellcheck source=lib/resolver.sh
source "$CLI_SETUP_ROOT/lib/resolver.sh"

main() {
  local platform
  platform="$(detect_platform)"

  log_info "Preparing standard user directories..."
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    mkdir -p "$HOME/.local/bin" "$HOME/.config/cli-setup" "$CLI_SETUP_STATE_DIR"
  fi
  ensure_local_bin_in_path

  # Use pre-resolved APT package list from install.sh, or resolve standalone
  local -a pkgs=()
  if [[ -n "${CLI_SETUP_APT_PACKAGES:-}" ]]; then
    read -r -a pkgs <<< "$CLI_SETUP_APT_PACKAGES"
  else
    resolve_apt_packages "$platform"
    pkgs=(${RESOLVED_APT_PACKAGES[@]+"${RESOLVED_APT_PACKAGES[@]}"})
  fi

  if [[ "${#pkgs[@]}" -gt 0 ]]; then
    if command -v apt-get >/dev/null 2>&1; then
      apt_install "${pkgs[@]}"
      if [[ "$CLI_SETUP_UPGRADE" == "1" ]]; then
        log_info "Upgrading available APT packages..."
        run_as_root env DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
          -o Dpkg::Options::="--force-confdef" \
          -o Dpkg::Options::="--force-confold"
      fi
    else
      log_warn "apt-get not found; skipping APT package installation."
    fi
  fi

  # Debian/Ubuntu installs fd-find as 'fdfind'; expose 'fd' in ~/.local/bin if missing
  if command -v fdfind >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
    local fdfind_bin
    fdfind_bin="$(command -v fdfind)"
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Would link $HOME/.local/bin/fd -> $fdfind_bin"
    else
      ln -sf "$fdfind_bin" "$HOME/.local/bin/fd"
      log_ok "Linked fd -> $fdfind_bin"
    fi
  fi

  # Deploy managed Bash integration (common + optional platform override)
  deploy_dotfile \
    "$CLI_SETUP_ROOT/common/dotfiles/bash/cli-setup.bashrc" \
    "$HOME/.config/cli-setup/bashrc"

  local platform_bashrc="$CLI_SETUP_ROOT/platforms/$platform/dotfiles/bash/platform.bashrc"
  if [[ -f "$platform_bashrc" ]]; then
    deploy_dotfile "$platform_bashrc" "$HOME/.config/cli-setup/platform.bashrc"
  fi

  ensure_bashrc_source_block "# cli-setup: shell integration" '$HOME/.config/cli-setup/bashrc'

  log_ok "Base environment ready."
}

main "$@"
