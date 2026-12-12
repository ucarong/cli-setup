#!/usr/bin/env bash
# ==============================================================================
# common/scripts/60-zoxide.sh - Install Zoxide & generate Nushell init hook
#
# Installs latest stable 'zoxide' (musl static binary) from GitHub Releases
# into ~/.local/bin/zoxide and regenerates ~/.zoxide.nu for Nushell.
#
# Optional version pin:
#   ZOXIDE_VERSION=v0.9.8 bash install.sh --only zoxide --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_zoxide_release() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${ZOXIDE_VERSION:-}"

  asset_url="$(github_release_asset_url "ajeetdsouza/zoxide" "^zoxide-.*-${rust_arch}-unknown-linux-musl\\.tar\\.gz$" "$tag")"

  log_info "Downloading Zoxide ($rust_arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract zoxide -> $HOME/.local/bin/zoxide"
    return 0
  fi

  local tmp_dir archive bin_path
  tmp_dir="$(mktemp -d)"
  archive="$tmp_dir/zoxide.tar.gz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    rm -rf "$tmp_dir"
    die "Failed to download Zoxide archive: $asset_url"
  fi

  tar -xzf "$archive" -C "$tmp_dir"
  bin_path="$(find "$tmp_dir" -type f -name 'zoxide' | sed -n '1p')"
  if [[ -z "$bin_path" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'zoxide' binary inside downloaded archive."
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$bin_path" "$HOME/.local/bin/zoxide"
  rm -rf "$tmp_dir"
  log_ok "Zoxide installed: $("$HOME/.local/bin/zoxide" --version | sed -n '1p')"
}

generate_zoxide_hooks() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would generate $HOME/.zoxide.nu"
    return 0
  fi

  mkdir -p "$HOME/.local/share/zoxide"
  if command -v zoxide >/dev/null 2>&1; then
    zoxide init nushell > "$HOME/.zoxide.nu"
    log_ok "Generated Nushell hook: $HOME/.zoxide.nu"
  fi
}

main() {
  ensure_local_bin_in_path

  if command -v zoxide >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${ZOXIDE_VERSION:-}" ]]; then
    log_ok "zoxide already installed: $(zoxide --version | sed -n '1p') (use --upgrade to update)"
  elif [[ "${ZOXIDE_USE_APT:-0}" == "1" ]] && command -v apt-cache >/dev/null 2>&1 && apt-cache show zoxide >/dev/null 2>&1; then
    apt_install zoxide
  else
    install_zoxide_release
  fi

  generate_zoxide_hooks
}

main "$@"
