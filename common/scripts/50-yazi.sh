#!/usr/bin/env bash
# ==============================================================================
# common/scripts/50-yazi.sh - Install Yazi terminal file manager (yazi & ya)
#
# Installs latest stable 'yazi' + 'ya' from GitHub Releases (musl -> gnu),
# with optional APT mode (YAZI_USE_APT=1) on distributions like Ubuntu 26.04.
#
# Optional version pin:
#   YAZI_VERSION=v25.5.31 bash install.sh --only yazi --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_yazi_release() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${YAZI_VERSION:-}"

  command -v unzip >/dev/null 2>&1 || apt_install unzip

  asset_url="$(github_release_asset_url "sxyazi/yazi" "^yazi-.*${rust_arch}-unknown-linux-musl\\.zip$" "$tag" 2>/dev/null || true)"
  if [[ -z "$asset_url" ]]; then
    asset_url="$(github_release_asset_url "sxyazi/yazi" "^yazi-.*${rust_arch}-unknown-linux-gnu\\.zip$" "$tag")"
  fi

  log_info "Downloading Yazi ($rust_arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract yazi & ya -> $HOME/.local/bin/"
    return 0
  fi

  local tmp_dir archive yazi_bin ya_bin
  tmp_dir="$(mktemp -d)"
  archive="$tmp_dir/yazi.zip"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    rm -rf "$tmp_dir"
    die "Failed to download Yazi archive: $asset_url"
  fi

  unzip -q "$archive" -d "$tmp_dir"
  yazi_bin="$(find "$tmp_dir" -type f -name 'yazi' | sed -n '1p')"
  ya_bin="$(find "$tmp_dir" -type f -name 'ya' | sed -n '1p')"

  if [[ -z "$yazi_bin" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'yazi' binary inside downloaded archive."
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$yazi_bin" "$HOME/.local/bin/yazi"
  if [[ -n "$ya_bin" ]]; then
    install -m 755 "$ya_bin" "$HOME/.local/bin/ya"
  fi

  rm -rf "$tmp_dir"
  log_ok "Yazi installed: $("$HOME/.local/bin/yazi" --version | sed -n '1p')"
}

deploy_yazi_config() {
  local platform
  platform="$(detect_platform)"

  local f
  for f in yazi.toml keymap.toml theme.toml; do
    if [[ -e "$CLI_SETUP_ROOT/platforms/$platform/dotfiles/yazi/$f" ]] \
      || [[ -e "$CLI_SETUP_ROOT/common/dotfiles/yazi/$f" ]]; then
      deploy_layered_dotfile "yazi/$f" "$HOME/.config/yazi/$f" "$platform"
    fi
  done
}

main() {
  ensure_local_bin_in_path

  if command -v yazi >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${YAZI_VERSION:-}" ]]; then
    log_ok "yazi already installed: $(yazi --version | sed -n '1p') (use --upgrade to update)"
  elif [[ "${YAZI_USE_APT:-0}" == "1" ]] && command -v apt-cache >/dev/null 2>&1 && apt-cache show yazi >/dev/null 2>&1; then
    apt_install yazi
  else
    install_yazi_release
  fi

  deploy_yazi_config
}

main "$@"
