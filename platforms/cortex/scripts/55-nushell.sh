#!/usr/bin/env bash
# ==============================================================================
# platforms/cortex/scripts/55-nushell.sh - Install Nushell (dynamic glibc build)
#
# Official Guide : https://www.nushell.sh/book/installation.html#installing-from-pre-built-binaries
# Official Method: Official GitHub Releases pre-built 'aarch64-unknown-linux-gnu'
#                  archive (~/.local/bin/nu + official nu_plugin_* binaries)
# Last Verified  : 2026-12-14 (Cortex Ubuntu 26.04.1 LTS arm64)
#
# Why override on Cortex:
#   The Gemfury APT arm64 .deb package ships a statically linked (musl) binary
#   whose postinst fails on Cortex virtual paths (/usr/libexec/nushell/...) and
#   bypasses LD_PRELOAD (libcortex-hook.so). The official GitHub Release
#   'aarch64-unknown-linux-gnu' archive provides dynamically linked glibc
#   binaries that work cleanly with Cortex path translation.
#
# Optional version pin:
#   NUSHELL_VERSION=0.117.0 bash install.sh --only nushell --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

cleanup_static_nushell() {
  if command -v dpkg >/dev/null 2>&1 && dpkg -s nushell >/dev/null 2>&1; then
    log_warn "Removing statically linked APT nushell package on Cortex..."
    if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
      run_as_root env DEBIAN_FRONTEND=noninteractive apt-get purge -y nushell
    fi
  fi

  if [[ -f /etc/apt/sources.list.d/fury-nushell.list || -f /etc/apt/keyrings/fury-nushell.gpg ]]; then
    log_info "Cleaning up unused Nushell APT repository list on Cortex..."
    if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
      run_as_root rm -f /etc/apt/sources.list.d/fury-nushell.list /etc/apt/keyrings/fury-nushell.gpg
      _CLI_SETUP_APT_UPDATED=0
    fi
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    rm -f \
      "$HOME/.local/bin/nu_plugin_custom_values" \
      "$HOME/.local/bin/nu_plugin_example" \
      "$HOME/.local/bin/nu_plugin_stress_internals"
  fi
}

install_nushell_gnu_release() {
  local rust_arch tag asset_url
  rust_arch="$(detect_rust_arch)"
  tag="${NUSHELL_VERSION:-}"

  asset_url="$(github_release_asset_url "nushell/nushell" "^nu-.*-${rust_arch}-unknown-linux-gnu\\.tar\\.gz$" "$tag")"

  log_info "Downloading official Nushell dynamic archive ($rust_arch-unknown-linux-gnu) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract nu & nu_plugin_* -> $HOME/.local/bin"
    return 0
  fi

  local archive nu_bin
  _NU_TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "${_NU_TMP_DIR:-}"' EXIT
  archive="$_NU_TMP_DIR/nushell.tar.gz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    die "Failed to download Nushell archive: $asset_url"
  fi

  tar -xzf "$archive" -C "$_NU_TMP_DIR"
  nu_bin="$(find "$_NU_TMP_DIR" -type f -name 'nu' | sed -n '1p')"
  [[ -n "$nu_bin" ]] || die "Could not locate 'nu' binary inside Nushell archive."
  is_dynamic_binary "$nu_bin" || die "Downloaded 'nu' binary is not dynamically linked: $nu_bin"

  mkdir -p "$HOME/.local/bin"
  install -Dm755 "$nu_bin" "$HOME/.local/bin/nu"

  # Remove dev/test plugins if previously extracted
  rm -f \
    "$HOME/.local/bin/nu_plugin_custom_values" \
    "$HOME/.local/bin/nu_plugin_example" \
    "$HOME/.local/bin/nu_plugin_stress_internals"

  # Install the 5 official user plugins alongside nu (skipping dev/test plugins)
  local plugin_name plugin_bin
  for plugin_name in nu_plugin_formats nu_plugin_gstat nu_plugin_inc nu_plugin_polars nu_plugin_query; do
    plugin_bin="$(find "$_NU_TMP_DIR" -type f -name "$plugin_name" | sed -n '1p')"
    if [[ -n "$plugin_bin" ]]; then
      install -Dm755 "$plugin_bin" "$HOME/.local/bin/$plugin_name"
    fi
  done

  rm -rf "$_NU_TMP_DIR"
  _NU_TMP_DIR=""
  trap - EXIT

  log_ok "Nushell installed (dynamic): $("$HOME/.local/bin/nu" --version | sed -n '1p')"
  log_info "Note: Skipping automatic 'plugin add' on Cortex (nu-plugin stdio IPC conflicts with libcortex-hook.so)."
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
  cleanup_static_nushell

  local current_bin
  current_bin="$(type -P nu 2>/dev/null || true)"

  if [[ -n "$current_bin" ]] \
    && is_dynamic_binary "$current_bin" \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${NUSHELL_VERSION:-}" ]]; then
    log_ok "nu already installed (dynamic): $("$current_bin" --version | sed -n '1p') (use --upgrade to update)"
  else
    install_nushell_gnu_release
  fi

  deploy_nushell_config
}

main "$@"
