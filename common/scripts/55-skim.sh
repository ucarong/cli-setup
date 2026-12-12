#!/usr/bin/env bash
# ==============================================================================
# common/scripts/55-skim.sh - Install Skim fuzzy finder (sk)
#
# Installs latest stable 'sk' from GitHub Releases (musl -> gnu), with optional
# APT mode (SKIM_USE_APT=1) on distributions that package skim.
#
# Optional version pin:
#   SKIM_VERSION=v0.16.0 bash install.sh --only skim --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_skim_release() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${SKIM_VERSION:-}"

  command -v xz >/dev/null 2>&1 || apt_install xz-utils

  asset_url="$(github_release_asset_url "skim-rs/skim" "^skim-.*${rust_arch}-unknown-linux-musl\\.(tar\\.(xz|gz)|tgz)$" "$tag" 2>/dev/null || true)"
  if [[ -z "$asset_url" ]]; then
    asset_url="$(github_release_asset_url "skim-rs/skim" "^skim-.*${rust_arch}-unknown-linux-gnu\\.(tar\\.(xz|gz)|tgz)$" "$tag")"
  fi

  log_info "Downloading Skim ($rust_arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract sk -> $HOME/.local/bin/sk"
    return 0
  fi

  local tmp_dir archive bin_path
  tmp_dir="$(mktemp -d)"

  case "$asset_url" in
    *.tar.xz) archive="$tmp_dir/skim.tar.xz" ;;
    *.tgz)    archive="$tmp_dir/skim.tgz" ;;
    *)        archive="$tmp_dir/skim.tar.gz" ;;
  esac

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    rm -rf "$tmp_dir"
    die "Failed to download Skim archive: $asset_url"
  fi

  tar -xf "$archive" -C "$tmp_dir"
  bin_path="$(find "$tmp_dir" -type f -name 'sk' | sed -n '1p')"
  if [[ -z "$bin_path" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'sk' binary inside downloaded archive."
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$bin_path" "$HOME/.local/bin/sk"
  rm -rf "$tmp_dir"
  log_ok "Skim installed: $("$HOME/.local/bin/sk" --version | sed -n '1p')"
}

main() {
  ensure_local_bin_in_path

  if command -v sk >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${SKIM_VERSION:-}" ]]; then
    log_ok "sk already installed: $(sk --version | sed -n '1p') (use --upgrade to update)"
  elif [[ "${SKIM_USE_APT:-0}" == "1" ]] && command -v apt-cache >/dev/null 2>&1 && apt-cache show skim >/dev/null 2>&1; then
    apt_install skim
  else
    install_skim_release
  fi
}

main "$@"
