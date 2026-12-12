#!/usr/bin/env bash
# ==============================================================================
# common/scripts/65-atuin.sh - Install Atuin & generate Nushell init hook
#
# Installs latest stable 'atuin' from GitHub Releases (musl -> gnu) into
# ~/.local/bin/atuin and regenerates ~/.atuin/init.nu (Ctrl+R binding).
#
# Optional version pin:
#   ATUIN_VERSION=v18.6.1 bash install.sh --only atuin --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_atuin_release() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${ATUIN_VERSION:-}"

  asset_url="$(github_release_asset_url "atuinsh/atuin" "^atuin-.*${rust_arch}-unknown-linux-musl\\.tar\\.gz$" "$tag" 2>/dev/null || true)"
  if [[ -z "$asset_url" ]]; then
    asset_url="$(github_release_asset_url "atuinsh/atuin" "^atuin-.*${rust_arch}-unknown-linux-gnu\\.tar\\.gz$" "$tag")"
  fi

  log_info "Downloading Atuin ($rust_arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract atuin -> $HOME/.local/bin/atuin"
    return 0
  fi

  local tmp_dir archive bin_path
  tmp_dir="$(mktemp -d)"
  archive="$tmp_dir/atuin.tar.gz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    rm -rf "$tmp_dir"
    die "Failed to download Atuin archive: $asset_url"
  fi

  tar -xzf "$archive" -C "$tmp_dir"
  bin_path="$(find "$tmp_dir" -type f -name 'atuin' | sed -n '1p')"
  if [[ -z "$bin_path" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'atuin' binary inside downloaded archive."
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$bin_path" "$HOME/.local/bin/atuin"
  rm -rf "$tmp_dir"
  log_ok "Atuin installed: $("$HOME/.local/bin/atuin" --version | sed -n '1p')"
}

generate_atuin_hooks() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would generate $HOME/.atuin/init.nu"
    return 0
  fi

  mkdir -p "$HOME/.atuin"
  if command -v atuin >/dev/null 2>&1; then
    # Matches existing setup: bind Ctrl+R without overriding up-arrow
    atuin init nu --disable-up-arrow > "$HOME/.atuin/init.nu"
    log_ok "Generated Nushell hook: $HOME/.atuin/init.nu"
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

  if command -v atuin >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${ATUIN_VERSION:-}" ]]; then
    log_ok "atuin already installed: $(atuin --version | sed -n '1p') (use --upgrade to update)"
  else
    install_atuin_release
  fi

  deploy_atuin_config
  generate_atuin_hooks
}

main "$@"
