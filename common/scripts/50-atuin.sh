#!/usr/bin/env bash
# ==============================================================================
# common/scripts/50-atuin.sh - Install Atuin & generate Nushell init hook
#
# Official Guide : https://docs.atuin.sh/cli/guide/installation/
# Official Method: Official Atuin release installer (atuin-installer.sh, invoked
#                  by https://setup.atuin.sh) installing to ~/.atuin/bin/atuin
#                  with shell hooks managed cleanly by cli-setup dotfiles
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, atuin 18.28.0)
#
# Optional version pin:
#   ATUIN_VERSION=v18.28.0 bash install.sh --only atuin --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

ensure_atuin_in_path() {
  if [[ -d "$HOME/.atuin/bin" ]] && [[ ":$PATH:" != *":$HOME/.atuin/bin:"* ]]; then
    export PATH="$HOME/.atuin/bin:$PATH"
  fi
}

install_atuin_official() {
  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

  local installer_url
  if [[ -n "${ATUIN_VERSION:-}" ]]; then
    installer_url="https://github.com/atuinsh/atuin/releases/download/${ATUIN_VERSION}/atuin-installer.sh"
  else
    installer_url="https://github.com/atuinsh/atuin/releases/latest/download/atuin-installer.sh"
  fi

  log_info "Installing latest stable Atuin via official installer ($installer_url)..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] ATUIN_NO_MODIFY_PATH=1 curl --proto '=https' --tlsv1.2 -LsSf $installer_url | sh"
    return 0
  fi

  # ATUIN_NO_MODIFY_PATH=1 prevents duplicating PATH/init lines already managed by cli-setup.bashrc & config.nu
  curl --proto '=https' --tlsv1.2 -LsSf "$installer_url" | ATUIN_NO_MODIFY_PATH=1 sh

  ensure_atuin_in_path
  log_ok "Atuin installed: $(atuin --version | sed -n '1p')"
}

generate_atuin_hooks() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would generate $HOME/.atuin/init.nu"
    return 0
  fi

  mkdir -p "$HOME/.atuin"
  if command -v atuin >/dev/null 2>&1; then
    # Match Bash behavior: bind both Ctrl+R and Up-arrow in Nushell.
    # Also ensure distinct keybinding names so Nushell 0.115+ deduplication
    # never drops Ctrl+R when both Ctrl+R and Up-arrow are enabled.
    local tmp_init
    tmp_init="$(mktemp)"
    atuin init nu | awk '
      /^[[:space:]]*name:[[:space:]]*"?atuin"?[[:space:]]*$/ {
        n++
        if (n == 1) { sub(/name:[[:space:]]*"?atuin"?/, "name: atuin_ctrl_r") }
        else if (n == 2) { sub(/name:[[:space:]]*"?atuin"?/, "name: atuin_up") }
      }
      { print }
    ' > "$tmp_init"
    mv "$tmp_init" "$HOME/.atuin/init.nu"
    log_ok "Generated Nushell hook: $HOME/.atuin/init.nu (Ctrl+R + Up-arrow)"
  fi
}

deploy_atuin_config() {
  local platform
  platform="$(detect_platform)"

  if [[ -e "$CLI_SETUP_ROOT/platforms/$platform/dotfiles/atuin/config.toml" ]] \
    || [[ -e "$CLI_SETUP_ROOT/common/dotfiles/atuin/config.toml" ]]; then
    deploy_layered_dotfile "atuin/config.toml" "$HOME/.config/atuin/config.toml" "$platform"
  fi
}

main() {
  ensure_local_bin_in_path
  ensure_atuin_in_path

  if command -v atuin >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${ATUIN_VERSION:-}" ]]; then
    log_ok "atuin already installed: $(atuin --version | sed -n '1p') (use --upgrade to update)"
  else
    install_atuin_official
  fi

  deploy_atuin_config
  generate_atuin_hooks
}

main "$@"
