#!/usr/bin/env bash
# ==============================================================================
# common/scripts/60-zellij.sh - Install Zellij, config.kdl, and zellij-smart
#
# Official Guide : https://zellij.dev/documentation/installation
# Official Method: Official pre-built GitHub Release binary (same artifact as https://zellij.dev/launch)
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, zellij v0.46.1)
#
# Installs latest stable 'zellij' from official GitHub Releases into
# ~/.local/bin/zellij and deploys config.kdl + zellij-smart.
#
# Optional version pin:
#   ZELLIJ_VERSION=v0.46.1 bash install.sh --only zellij --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_zellij_binary() {
  local rust_arch tag sys asset_name asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${ZELLIJ_VERSION:-}"

  # Match official zellij.dev/launch libc detection (gnu on glibc/Ubuntu, musl on musl)
  if ldd --version 2>&1 | grep -qi musl; then
    sys="unknown-linux-musl"
  else
    sys="unknown-linux-gnu"
  fi

  asset_name="zellij-${rust_arch}-${sys}.tar.gz"
  if [[ -n "$tag" ]]; then
    asset_url="https://github.com/zellij-org/zellij/releases/download/${tag}/${asset_name}"
  else
    asset_url="https://github.com/zellij-org/zellij/releases/latest/download/${asset_name}"
  fi

  log_info "Downloading Zellij ($rust_arch / $sys) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract zellij -> $HOME/.local/bin/zellij"
    return 0
  fi

  local tmp_dir archive bin_path
  tmp_dir="$(mktemp -d)"
  archive="$tmp_dir/zellij.tar.gz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    # Fallback to musl static binary if gnu artifact fails
    if [[ "$sys" != "unknown-linux-musl" ]]; then
      local musl_name="zellij-${rust_arch}-unknown-linux-musl.tar.gz"
      local musl_url
      if [[ -n "$tag" ]]; then
        musl_url="https://github.com/zellij-org/zellij/releases/download/${tag}/${musl_name}"
      else
        musl_url="https://github.com/zellij-org/zellij/releases/latest/download/${musl_name}"
      fi
      log_warn "Primary download failed; retrying musl binary: $musl_url"
      if ! curl -fsSL "$musl_url" -o "$archive"; then
        rm -rf "$tmp_dir"
        die "Failed to download Zellij archive: $asset_url (and fallback $musl_url)"
      fi
    else
      rm -rf "$tmp_dir"
      die "Failed to download Zellij archive: $asset_url"
    fi
  fi

  tar -xzf "$archive" -C "$tmp_dir"
  bin_path="$(find "$tmp_dir" -type f -name 'zellij' | sed -n '1p')"
  if [[ -z "$bin_path" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'zellij' binary inside downloaded archive."
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$bin_path" "$HOME/.local/bin/zellij"
  rm -rf "$tmp_dir"
  log_ok "Zellij installed: $("$HOME/.local/bin/zellij" --version | sed -n '1p')"
}

deploy_zellij_files() {
  local platform
  platform="$(detect_platform)"

  deploy_layered_dotfile "zellij/config.kdl" "$HOME/.config/zellij/config.kdl" "$platform"

  # Ensure zellij-smart source is executable before linking to ~/.local/bin
  local helper_src="$CLI_SETUP_ROOT/platforms/$platform/dotfiles/zellij/zellij-smart"
  if [[ ! -f "$helper_src" ]]; then
    helper_src="$CLI_SETUP_ROOT/common/dotfiles/zellij/zellij-smart"
  fi
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    chmod +x "$helper_src"
  fi
  deploy_dotfile "$helper_src" "$HOME/.local/bin/zellij-smart"
}

main() {
  ensure_local_bin_in_path

  if command -v zellij >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${ZELLIJ_VERSION:-}" ]]; then
    log_ok "zellij already installed: $(zellij --version | sed -n '1p') (use --upgrade to update)"
  else
    install_zellij_binary
  fi

  deploy_zellij_files
}

main "$@"
