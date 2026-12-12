#!/usr/bin/env bash
# ==============================================================================
# common/scripts/20-nushell.sh - Install Nushell (nu) & deploy configuration
#
# Installs latest stable 'nu' from GitHub Releases (x86_64 / aarch64 Linux)
# into ~/.local/bin/nu and links portable Nushell dotfiles.
#
# Optional version pin:
#   NUSHELL_VERSION=0.117.0 bash install.sh --only nushell --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_nushell_binary() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${NUSHELL_VERSION:-}"

  asset_url="$(github_release_asset_url "nushell/nushell" "^nu-.*-${rust_arch}-unknown-linux-gnu\\.tar\\.gz$" "$tag" 2>/dev/null || true)"
  if [[ -z "$asset_url" ]]; then
    asset_url="$(github_release_asset_url "nushell/nushell" "^nu-.*-${rust_arch}-unknown-linux-musl\\.tar\\.gz$" "$tag")"
  fi

  log_info "Downloading Nushell ($rust_arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract nu -> $HOME/.local/bin/nu"
    return 0
  fi

  local tmp_dir archive bin_path
  tmp_dir="$(mktemp -d)"
  archive="$tmp_dir/nushell.tar.gz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    rm -rf "$tmp_dir"
    die "Failed to download Nushell archive: $asset_url"
  fi

  tar -xzf "$archive" -C "$tmp_dir"
  bin_path="$(find "$tmp_dir" -type f -name 'nu' | sed -n '1p')"
  if [[ -z "$bin_path" ]]; then
    rm -rf "$tmp_dir"
    die "Could not locate 'nu' binary inside downloaded archive."
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$bin_path" "$HOME/.local/bin/nu"
  rm -rf "$tmp_dir"
  log_ok "Nushell installed: $("$HOME/.local/bin/nu" --version | sed -n '1p')"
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
    install_nushell_binary
  fi

  deploy_nushell_config
}

main "$@"
