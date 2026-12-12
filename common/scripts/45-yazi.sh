#!/usr/bin/env bash
# ==============================================================================
# common/scripts/45-yazi.sh - Install Yazi terminal file manager (yazi & ya)
#
# Official Guide : https://yazi-rs.github.io/docs/installation#apt
# Official Method: Official Yazi APT repository (https://yazi-rs.github.io/builds/)
#                  supporting amd64 and arm64
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, yazi 26.9.1)
#
# Optional version pin:
#   YAZI_VERSION=26.9.1 bash install.sh --only yazi --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

KEYRING_PATH="/usr/share/keyrings/yazi-keyring.gpg"
REPO_LIST_PATH="/etc/apt/sources.list.d/yazi.list"
KEYRING_URL="https://yazi-rs.github.io/builds/yazi-keyring.gpg"
REPO_LINE="deb [signed-by=${KEYRING_PATH}] https://yazi-rs.github.io/builds/ stable main"

setup_yazi_apt_repo() {
  if ! command -v curl >/dev/null 2>&1; then
    apt_install ca-certificates curl
  fi

  if [[ ! -f "$KEYRING_PATH" || "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Adding official Yazi APT GPG keyring..."
    run_as_root mkdir -p -m 755 /usr/share/keyrings
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Download Yazi keyring to $KEYRING_PATH"
    else
      local tmp_key
      tmp_key="$(mktemp)"
      if curl -fsSL "$KEYRING_URL" -o "$tmp_key"; then
        run_as_root install -m 644 "$tmp_key" "$KEYRING_PATH"
        rm -f "$tmp_key"
      else
        rm -f "$tmp_key"
        die "Failed to download Yazi GPG keyring from $KEYRING_URL."
      fi
    fi
  fi

  if [[ ! -f "$REPO_LIST_PATH" ]] || ! grep -Fqx "$REPO_LINE" "$REPO_LIST_PATH" 2>/dev/null; then
    log_info "Configuring official Yazi APT repository..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Write $REPO_LIST_PATH: $REPO_LINE"
    else
      local tmp_list
      tmp_list="$(mktemp)"
      printf '%s\n' "$REPO_LINE" > "$tmp_list"
      if run_as_root install -m 644 "$tmp_list" "$REPO_LIST_PATH"; then
        rm -f "$tmp_list"
      else
        rm -f "$tmp_list"
        die "Failed to install $REPO_LIST_PATH."
      fi
    fi
    _CLI_SETUP_APT_UPDATED=0
  fi
}

install_yazi_apt() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by common/scripts/45-yazi.sh"

  setup_yazi_apt_repo
  apt_update_once

  if [[ -n "${YAZI_VERSION:-}" ]]; then
    log_info "Installing pinned Yazi version: yazi=${YAZI_VERSION}*"
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends --allow-downgrades "yazi=${YAZI_VERSION}*"
  elif [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest stable Yazi (yazi)..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends --reinstall yazi
  else
    log_info "Installing latest stable Yazi (yazi) from official APT repository..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends yazi
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "Yazi installed: $(awk '/Version:/ {print "yazi " $2; exit}' <(yazi --version))"
  fi
}

install_yazi_preview_deps() {
  if ! command -v apt-get >/dev/null 2>&1; then
    return 0
  fi

  # Official Yazi optional preview dependencies (video, archive, PDF, image/font, SVG)
  local -a wanted_pkgs=(ffmpeg 7zip poppler-utils imagemagick resvg)
  local -a missing_pkgs=()
  local pkg
  for pkg in "${wanted_pkgs[@]}"; do
    if dpkg -s "$pkg" >/dev/null 2>&1 && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
      continue
    fi
    if apt-cache show "$pkg" >/dev/null 2>&1; then
      missing_pkgs+=("$pkg")
    else
      log_warn "Optional Yazi preview package not found in APT: $pkg (skipping)"
    fi
  done

  if [[ "${#missing_pkgs[@]}" -gt 0 ]]; then
    log_info "Installing official Yazi preview dependencies: ${missing_pkgs[*]}"
    apt_install "${missing_pkgs[@]}"
  else
    log_ok "Yazi preview dependencies already installed (ffmpeg, 7zip, poppler-utils, imagemagick, resvg)."
  fi
}

deploy_yazi_config() {
  local platform
  platform="$(detect_platform)"

  local f
  for f in yazi.toml keymap.toml theme.toml; do
    if [[ -e "$CLI_SETUP_ROOT/platforms/$platform/dotfiles/yazi/$f" ]] \
      || [[ -e "$CLI_SETUP_ROOT/common/dotfiles/yazi/$f" ]]; then
      deploy_layered_dotfile "yazi/$f" "$HOME/.config/yazi/$f" "$platform"
    fi
  done
}

main() {
  ensure_local_bin_in_path

  if command -v yazi >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${YAZI_VERSION:-}" ]]; then
    log_ok "yazi already installed: $(awk '/Version:/ {print "yazi " $2; exit}' <(yazi --version)) (use --upgrade to update)"
  else
    install_yazi_apt
  fi

  install_yazi_preview_deps
  deploy_yazi_config
}

main "$@"
