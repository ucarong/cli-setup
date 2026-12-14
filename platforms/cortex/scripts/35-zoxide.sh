#!/usr/bin/env bash
# ==============================================================================
# platforms/cortex/scripts/35-zoxide.sh - Install Zoxide (dynamic glibc build)
#
# Official Guide : https://github.com/ajeetdsouza/zoxide#installation
# Official Method: cargo install zoxide --locked (dynamic aarch64-unknown-linux-gnu)
# Last Verified  : 2026-12-14 (Cortex Ubuntu 26.04.1 LTS arm64)
#
# Why override on Cortex:
#   The official pre-built ARM64 release is statically linked (musl), which
#   bypasses Cortex's LD_PRELOAD (libcortex-hook.so) and fails on virtual paths
#   such as /home. Building via Cargo produces a dynamically linked glibc binary
#   that works cleanly across Bash and Nushell on Cortex.
#
# Optional version pin:
#   ZOXIDE_VERSION=0.11.0 bash install.sh --only zoxide --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

ensure_cargo_ready() {
  if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    . "$HOME/.cargo/env"
  fi
  ensure_local_bin_in_path
  command -v cargo >/dev/null 2>&1 || die "cargo is required to build dynamic zoxide on Cortex. Run 'bash install.sh --only rust' first."
}

cleanup_static_zoxide() {
  if [[ -e "$HOME/.local/bin/zoxide" ]] && ! is_dynamic_binary "$HOME/.local/bin/zoxide"; then
    log_warn "Removing statically linked zoxide that shadows dynamic binary: $HOME/.local/bin/zoxide"
    if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
      rm -f "$HOME/.local/bin/zoxide"
    fi
  fi
}

install_zoxide_cargo() {
  local -a args=(install zoxide --locked)
  if [[ -n "${ZOXIDE_VERSION:-}" ]]; then
    args+=(--version "$ZOXIDE_VERSION")
  fi
  if [[ "$CLI_SETUP_FORCE" == "1" || "$CLI_SETUP_UPGRADE" == "1" || -n "${ZOXIDE_VERSION:-}" ]]; then
    args+=(--force)
  fi

  log_info "Building dynamically linked Zoxide via official Cargo method: cargo ${args[*]}"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would run: cargo ${args[*]}"
    return 0
  fi

  cargo "${args[@]}"
  ensure_cargo_ready

  local zoxide_bin="$HOME/.cargo/bin/zoxide"
  [[ -x "$zoxide_bin" ]] || die "Expected built zoxide binary at $zoxide_bin"
  is_dynamic_binary "$zoxide_bin" || die "Built zoxide binary is not dynamically linked: $zoxide_bin"

  log_ok "Zoxide installed (dynamic): $("$zoxide_bin" --version | sed -n '1p')"
}

generate_zoxide_hooks() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would generate $HOME/.zoxide.nu"
    return 0
  fi

  mkdir -p "$HOME/.local/share/zoxide"
  local zoxide_bin
  zoxide_bin="$(command -v zoxide || true)"
  if [[ -n "$zoxide_bin" ]]; then
    "$zoxide_bin" init nushell > "$HOME/.zoxide.nu"
    log_ok "Generated Nushell hook: $HOME/.zoxide.nu"
  fi
}

main() {
  ensure_cargo_ready
  cleanup_static_zoxide

  local current_bin
  current_bin="$(command -v zoxide 2>/dev/null || true)"

  if [[ -n "$current_bin" ]] \
    && is_dynamic_binary "$current_bin" \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${ZOXIDE_VERSION:-}" ]]; then
    log_ok "zoxide already installed (dynamic): $("$current_bin" --version | sed -n '1p') (use --upgrade to update)"
  else
    install_zoxide_cargo
  fi

  generate_zoxide_hooks
}

main "$@"
