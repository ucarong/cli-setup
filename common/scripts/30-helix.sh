#!/usr/bin/env bash
# ==============================================================================
# common/scripts/30-helix.sh - Install Helix editor (hx) & runtime files
#
# Official Guide : https://docs.helix-editor.com/install.html#pre-built-binaries
# Official Method: Official Pre-built binary archive (.tar.xz) from GitHub Releases
#                  (~/.local/bin/hx + ~/.config/helix/runtime; unified amd64/arm64)
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, helix 25.07.1)
#
# Optional version pin:
#   HELIX_VERSION=25.07.1 bash install.sh --only helix --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_helix_release() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${HELIX_VERSION:-}"

  command -v xz >/dev/null 2>&1 || apt_install xz-utils

  asset_url="$(github_release_asset_url "helix-editor/helix" "^helix-.*-${rust_arch}-linux\\.tar\\.xz$" "$tag")"

  log_info "Downloading official Helix archive ($rust_arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract hx -> $HOME/.local/bin/hx and runtime -> $HOME/.config/helix/runtime"
    return 0
  fi

  local tmp_dir archive bin_path runtime_src
  tmp_dir="$(mktemp -d)"
  archive="$tmp_dir/helix.tar.xz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    rm -rf "$tmp_dir"
    die "Failed to download Helix archive: $asset_url"
  fi

  tar -xJf "$archive" -C "$tmp_dir"
  bin_path="$(find "$tmp_dir" -type f -name 'hx' | sed -n '1p')"
  runtime_src="$(find "$tmp_dir" -type d -name 'runtime' | sed -n '1p')"

  if [[ -z "$bin_path" || -z "$runtime_src" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'hx' binary or 'runtime' directory inside Helix archive."
  fi

  mkdir -p "$HOME/.local/bin" "$HOME/.config/helix"
  install -m 755 "$bin_path" "$HOME/.local/bin/hx"

  # Replace runtime cleanly to match the installed Helix version
  rm -rf "$HOME/.config/helix/runtime"
  cp -a "$runtime_src" "$HOME/.config/helix/runtime"

  rm -rf "$tmp_dir"
  log_ok "Helix installed: $("$HOME/.local/bin/hx" --version | sed -n '1p')"
}

deploy_helix_config() {
  local platform
  platform="$(detect_platform)"

  local f
  for f in config.toml languages.toml; do
    if [[ -e "$CLI_SETUP_ROOT/platforms/$platform/dotfiles/helix/$f" ]] \
      || [[ -e "$CLI_SETUP_ROOT/common/dotfiles/helix/$f" ]]; then
      deploy_layered_dotfile "helix/$f" "$HOME/.config/helix/$f" "$platform"
    fi
  done
}

main() {
  ensure_local_bin_in_path

  if command -v hx >/dev/null 2>&1 \
    && [[ -d "$HOME/.config/helix/runtime" ]] \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${HELIX_VERSION:-}" ]]; then
    log_ok "hx already installed: $(hx --version | sed -n '1p') (use --upgrade to update)"
  else
    install_helix_release
  fi

  deploy_helix_config
}

main "$@"
