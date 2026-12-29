#!/usr/bin/env bash
# ==============================================================================
# platforms/wsl/scripts/85-agy-companion.sh - Install agy-companion & OpenCode Go
#                                             provider + agy-go wrapper + systemd
#
# Official Guide : https://github.com/Jacksunwei/agy-companion
# Official Method: Official prebuilt GitHub Release archive (.tar.gz) for Linux
#                  x64 & arm64 -> ~/.local/bin/agy-companion (no Node.js needed)
#                  + ~/.config/agy-companion/config.json (OpenCode Go provider)
#                  + ~/.gemini/antigravity-cli/opencode-go.json (isolated settings)
#                  + ~/.local/bin/agy-go (Bash & Nushell shared launcher)
#                  + systemd --user auto-start (127.0.0.1:24141)
# Last Verified  : 2026-12-29 (WSL2 Ubuntu 26.04.1 LTS arm64, agy-companion 1.1.0)
#
# Optional version pin:
#   AGY_COMPANION_VERSION=v1.1.0 bash install.sh --only agy-companion --force
#
# Local API key (NEVER committed to Git):
#   ~/.config/agy-companion/auth/opencode-go.json (mode 600)
#   or pass once: OPENCODE_API_KEY=... bash install.sh --only agy-companion
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

REPO="Jacksunwei/agy-companion"
BIN_PATH="$HOME/.local/bin/agy-companion"
CONFIG_DIR="$HOME/.config/agy-companion"
AUTH_DIR="$CONFIG_DIR/auth"
AUTH_FILE="$AUTH_DIR/opencode-go.json"
CONFIG_FILE="$CONFIG_DIR/config.json"
SERVICE_NAME="agy-companion.service"
SERVICE_DST="$HOME/.config/systemd/user/$SERVICE_NAME"
AGY_SETTINGS_DST="$HOME/.gemini/antigravity-cli/opencode-go.json"

install_agy_companion_binary() {
  local arch pattern tag asset_url
  arch="$(detect_arch)"
  case "$arch" in
    amd64) pattern='^agy-companion-.*-linux-(x64|amd64|x86_64)\.tar\.gz$' ;;
    arm64) pattern='^agy-companion-.*-linux-(arm64|aarch64)\.tar\.gz$' ;;
    *)     die "Unsupported architecture for agy-companion: $arch (supported: amd64, arm64)" ;;
  esac

  tag="${AGY_COMPANION_VERSION:-}"
  asset_url="$(github_release_asset_url "$REPO" "$pattern" "$tag")"

  log_info "Downloading official agy-companion ($arch) from: $asset_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract agy-companion -> $BIN_PATH"
    return 0
  fi

  local tmp_dir archive extracted_bin
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "${tmp_dir:-}"' EXIT
  archive="$tmp_dir/agy-companion.tar.gz"

  if ! curl -fsSL "$asset_url" -o "$archive"; then
    die "Failed to download agy-companion archive: $asset_url"
  fi

  tar -xzf "$archive" -C "$tmp_dir"
  extracted_bin="$(find "$tmp_dir" -type f -name 'agy-companion' | sed -n '1p')"
  [[ -n "$extracted_bin" ]] || die "Could not locate 'agy-companion' binary inside archive."

  # Stop running systemd service cleanly before replacing binary
  if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active --quiet "$SERVICE_NAME" 2>/dev/null; then
    systemctl --user stop "$SERVICE_NAME" 2>/dev/null || true
  fi

  mkdir -p "$HOME/.local/bin"
  install -m 755 "$extracted_bin" "$BIN_PATH"

  rm -rf "$tmp_dir"
  tmp_dir=""
  trap - EXIT

  log_ok "agy-companion installed: $("$BIN_PATH" --version | sed -n '1p')"
}

prepare_auth_dir() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would prepare $AUTH_DIR (mode 700)"
    return 0
  fi

  mkdir -p "$AUTH_DIR"
  chmod 700 "$CONFIG_DIR" "$AUTH_DIR"

  if [[ -n "${OPENCODE_API_KEY:-}" ]]; then
    local tmp_auth
    tmp_auth="$(mktemp)"
    jq -n --arg key "$OPENCODE_API_KEY" '{schema_version: 1, api_key: $key}' > "$tmp_auth"
    install -m 600 "$tmp_auth" "$AUTH_FILE"
    rm -f "$tmp_auth"
    log_ok "Wrote OpenCode Go API key to $AUTH_FILE (mode 600)"
  elif [[ -f "$AUTH_FILE" ]]; then
    chmod 600 "$AUTH_FILE"
    log_ok "Existing OpenCode Go auth file preserved: $AUTH_FILE"
  else
    log_info "Auth file not created yet: $AUTH_FILE (run: bash install.sh --add opencode)"
  fi
}

configure_opencode_go_provider() {
  command -v jq >/dev/null 2>&1 || apt_install jq

  local provider_patch
  provider_patch='{"providers":{"opencode_go":{"base_url":"https://opencode.ai/inference/go","enabled_models":["deepseek-v4.1-flash","glm-5.3"]}}}'

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would merge providers.opencode_go into $CONFIG_FILE (mode 600)"
    return 0
  fi

  mkdir -p "$CONFIG_DIR"
  chmod 700 "$CONFIG_DIR"

  local tmp_cfg
  tmp_cfg="$(mktemp)"
  if [[ -f "$CONFIG_FILE" && -s "$CONFIG_FILE" ]]; then
    if ! jq --argjson patch "$provider_patch" '. * $patch' "$CONFIG_FILE" > "$tmp_cfg"; then
      rm -f "$tmp_cfg"
      die "Existing $CONFIG_FILE is not valid JSON; please inspect or fix it first."
    fi
  else
    jq -n --argjson patch "$provider_patch" '$patch' > "$tmp_cfg"
  fi

  if [[ -f "$CONFIG_FILE" ]] && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && diff -q "$tmp_cfg" "$CONFIG_FILE" >/dev/null 2>&1; then
    chmod 600 "$CONFIG_FILE"
    rm -f "$tmp_cfg"
    log_ok "agy-companion config already up to date: $CONFIG_FILE"
    return 0
  fi

  if [[ -f "$CONFIG_FILE" ]]; then
    backup_existing_path "$CONFIG_FILE"
  fi
  install -m 600 "$tmp_cfg" "$CONFIG_FILE"
  rm -f "$tmp_cfg"
  log_ok "Updated $CONFIG_FILE with OpenCode Go provider (mode 600)"
}

deploy_companion_files() {
  deploy_dotfile \
    "$CLI_SETUP_ROOT/platforms/wsl/dotfiles/agy-companion/opencode-go.json" \
    "$AGY_SETTINGS_DST"

  local launcher_src="$CLI_SETUP_ROOT/platforms/wsl/dotfiles/agy-companion/agy-go"
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    chmod +x "$launcher_src"
  fi
  deploy_dotfile "$launcher_src" "$HOME/.local/bin/agy-go"

  deploy_dotfile \
    "$CLI_SETUP_ROOT/platforms/wsl/dotfiles/systemd/$SERVICE_NAME" \
    "$SERVICE_DST"
}

configure_systemd_user_service() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would enable & start $SERVICE_NAME via systemctl --user"
    return 0
  fi

  if ! command -v systemctl >/dev/null 2>&1; then
    log_warn "systemctl not found; start proxy manually with: agy-companion serve --port 24141"
    return 0
  fi

  if ! systemctl --user daemon-reload 2>/dev/null; then
    log_warn "systemd --user bus unavailable; enable later with: systemctl --user enable --now $SERVICE_NAME"
    return 0
  fi

  systemctl --user enable "$SERVICE_NAME" >/dev/null 2>&1 || true

  if command -v loginctl >/dev/null 2>&1; then
    run_as_root loginctl enable-linger "${USER:-$(id -un)}" >/dev/null 2>&1 || true
  fi

  if systemctl --user restart "$SERVICE_NAME" 2>/dev/null; then
    local i ready=0
    for i in $(seq 1 20); do
      if curl -fsS http://127.0.0.1:24141/health >/dev/null 2>&1; then
        ready=1
        break
      fi
      sleep 0.5
    done
    if [[ "$ready" == "1" ]]; then
      log_ok "Enabled & started $SERVICE_NAME (http://127.0.0.1:24141/health OK)"
    else
      log_warn "Started $SERVICE_NAME, but /health did not respond yet. Check: systemctl --user status $SERVICE_NAME"
    fi
  else
    log_warn "Enabled $SERVICE_NAME, but failed to start. Check: systemctl --user status $SERVICE_NAME"
  fi
}

main() {
  ensure_local_bin_in_path

  if [[ -x "$BIN_PATH" ]] \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${AGY_COMPANION_VERSION:-}" ]]; then
    log_ok "agy-companion already installed: $("$BIN_PATH" --version | sed -n '1p') (use --upgrade to update)"
  else
    install_agy_companion_binary
  fi

  prepare_auth_dir
  configure_opencode_go_provider
  deploy_companion_files
  configure_systemd_user_service
}

main "$@"
