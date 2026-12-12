#!/usr/bin/env bash
# ==============================================================================
# common/scripts/20-rust.sh - Install Rust toolchain via official rustup
#
# Official Guide : https://www.rust-lang.org/tools/install
# Official Method: Official rustup installer (https://sh.rustup.rs) + build-essential
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, rustc 1.100.1)
#
# Optional toolchain pin:
#   RUST_TOOLCHAIN=1.85.0 bash install.sh --only rust --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

RUSTUP_INIT_URL="${RUSTUP_INIT_URL:-https://sh.rustup.rs}"

ensure_cargo_in_path() {
  if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    . "$HOME/.cargo/env"
  fi
  if [[ -d "$HOME/.cargo/bin" ]] && [[ ":$PATH:" != *":$HOME/.cargo/bin:"* ]]; then
    export PATH="$HOME/.cargo/bin:$PATH"
  fi
}

install_c_linker_if_needed() {
  if ! command -v apt-get >/dev/null 2>&1; then
    return 0
  fi

  if dpkg -s build-essential >/dev/null 2>&1 && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    log_ok "C linker prerequisite already installed (build-essential)."
  else
    log_info "Installing official C linker prerequisite for Ubuntu (build-essential)..."
    apt_install build-essential
  fi
}

main() {
  ensure_local_bin_in_path
  ensure_cargo_in_path

  # 1. Official Ubuntu prerequisite: C linker (cc via build-essential)
  install_c_linker_if_needed

  local toolchain="${RUST_TOOLCHAIN:-stable}"

  # 2. Official rustup installation or update
  if command -v rustup >/dev/null 2>&1 && command -v rustc >/dev/null 2>&1 && command -v cargo >/dev/null 2>&1; then
    if [[ "$CLI_SETUP_UPGRADE" == "1" || "$CLI_SETUP_FORCE" == "1" || -n "${RUST_TOOLCHAIN:-}" ]]; then
      log_info "Updating Rust toolchain ($toolchain) via official rustup..."
      if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
        log_info "[dry-run] Would run: rustup toolchain install $toolchain && rustup default $toolchain && rustup update"
      else
        rustup toolchain install "$toolchain"
        rustup default "$toolchain"
        rustup update
      fi
    else
      log_ok "Rust already installed: $(rustc --version | sed -n '1p') (use --upgrade to update)"
    fi
  else
    command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl
    log_info "Installing Rust ($toolchain) via official rustup installer ($RUSTUP_INIT_URL)..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] curl --proto '=https' --tlsv1.2 -sSf $RUSTUP_INIT_URL | sh -s -- -y --default-toolchain $toolchain"
      return 0
    fi

    curl --proto '=https' --tlsv1.2 -sSf "$RUSTUP_INIT_URL" \
      | sh -s -- -y --default-toolchain "$toolchain"

    ensure_cargo_in_path
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "Rust ready: $(rustc --version | sed -n '1p') / $(cargo --version | sed -n '1p')"
  fi
}

main "$@"
