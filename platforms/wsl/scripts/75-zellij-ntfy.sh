#!/usr/bin/env bash
# ==============================================================================
# platforms/wsl/scripts/75-zellij-ntfy.sh - Build & install Rust zellij-ntfy
#                                           notifier + systemd --user service
#
# Official Methods:
#   - Rust binary : cargo install --path platforms/wsl/tools/zellij-ntfy --root ~/.local
#   - Auto-start  : systemd --user unit (~/.config/systemd/user/zellij-ntfy.service)
#                   guarded by ConditionPathExists=%h/.config/cli-setup/zellij-ntfy.env
# Last Verified  : 2026-12-20 (WSL2 Ubuntu 26.04.1 LTS arm64, Zellij 0.46.1)
#
# Local secret/config file (NEVER committed to Git):
#   ~/.config/cli-setup/zellij-ntfy.env (mode 600)
#     NTFY_URL="https://ntfy.sh/zellij-<random>"
#     ZELLIJ_WEB_URL="https://zellij.example.com"   # optional click-to-open
#     NTFY_TOKEN=""                                 # optional auth token
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

CRATE_DIR="$CLI_SETUP_ROOT/platforms/wsl/tools/zellij-ntfy"
BIN_PATH="$HOME/.local/bin/zellij-ntfy"
SERVICE_NAME="zellij-ntfy.service"
SERVICE_DST="$HOME/.config/systemd/user/$SERVICE_NAME"
ENV_FILE="$HOME/.config/cli-setup/zellij-ntfy.env"

ensure_cargo_ready() {
  if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    . "$HOME/.cargo/env"
  fi
  ensure_local_bin_in_path
  command -v cargo >/dev/null 2>&1 || die "cargo is required to build zellij-ntfy. Run 'bash install.sh --only rust' first."
}

needs_build() {
  if [[ "$CLI_SETUP_FORCE" == "1" || "$CLI_SETUP_UPGRADE" == "1" ]]; then
    return 0
  fi
  if [[ ! -x "$BIN_PATH" ]]; then
    return 0
  fi
  if [[ "$CRATE_DIR/Cargo.toml" -nt "$BIN_PATH" || "$CRATE_DIR/src/main.rs" -nt "$BIN_PATH" ]]; then
    return 0
  fi
  return 1
}

build_and_install_binary() {
  if ! needs_build; then
    log_ok "zellij-ntfy already up to date: $("$BIN_PATH" --version | sed -n '1p')"
    return 0
  fi

  log_info "Building & installing zellij-ntfy (Rust) into $HOME/.local/bin..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would run: cargo install --path $CRATE_DIR --root $HOME/.local --force"
    return 0
  fi

  local tmp_target
  tmp_target="$(mktemp -d)"
  trap 'rm -rf "${tmp_target:-}"' EXIT

  CARGO_TARGET_DIR="$tmp_target" cargo install --path "$CRATE_DIR" --root "$HOME/.local" --force

  rm -rf "$tmp_target"
  tmp_target=""
  trap - EXIT

  ensure_local_bin_in_path
  log_ok "zellij-ntfy installed: $("$BIN_PATH" --version | sed -n '1p')"
}

configure_systemd_user_service() {
  deploy_dotfile \
    "$CLI_SETUP_ROOT/platforms/wsl/dotfiles/systemd/$SERVICE_NAME" \
    "$SERVICE_DST"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would enable $SERVICE_NAME via systemctl --user"
    return 0
  fi

  if ! command -v systemctl >/dev/null 2>&1; then
    log_warn "systemctl not found; skipping systemd --user service enable."
    return 0
  fi

  if ! systemctl --user daemon-reload 2>/dev/null; then
    log_warn "systemd --user bus unavailable; enable later with: systemctl --user enable --now $SERVICE_NAME"
    return 0
  fi

  systemctl --user enable "$SERVICE_NAME" >/dev/null 2>&1 || true

  # Enable systemd user lingering so zellij-ntfy stays alive across WSL sessions
  if command -v loginctl >/dev/null 2>&1; then
    run_as_root loginctl enable-linger "${USER:-$(id -un)}" >/dev/null 2>&1 || true
  fi

  if [[ -f "$ENV_FILE" ]]; then
    if systemctl --user restart "$SERVICE_NAME" 2>/dev/null; then
      log_ok "Enabled & started $SERVICE_NAME (using $ENV_FILE)"
    else
      log_warn "Enabled $SERVICE_NAME, but failed to start. Check: systemctl --user status $SERVICE_NAME"
    fi
  else
    log_ok "Enabled $SERVICE_NAME (will auto-start once $ENV_FILE is created)"
  fi
}

main() {
  ensure_cargo_ready
  build_and_install_binary
  configure_systemd_user_service
}

main "$@"
