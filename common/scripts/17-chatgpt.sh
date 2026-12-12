#!/usr/bin/env bash
# ==============================================================================
# common/scripts/17-chatgpt.sh - Install official ChatGPT Desktop GUI
#
# Official Guide : https://chatgpt.com/download
# Official Method: Official OpenAI Linux .deb package (amd64 / arm64), which
#                  also registers OpenAI's signed APT repository for updates
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, chatgpt 26.1209.32027)
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

CHATGPT_DEB_BASE_URL="https://persistent.oaistatic.com/codex-app-prod/linux/deb/latest"

main() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by common/scripts/17-chatgpt.sh"
  command -v dpkg >/dev/null 2>&1 || die "dpkg is required by common/scripts/17-chatgpt.sh"

  if dpkg -s chatgpt >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "ChatGPT Desktop already installed: $(dpkg-query -W -f='chatgpt ${Version}\n' chatgpt)"
    return 0
  fi

  # If already installed and --upgrade (without --force), try native APT upgrade first
  if dpkg -s chatgpt >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_UPGRADE" == "1" ]] \
    && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    log_info "Upgrading ChatGPT Desktop via OpenAI APT repository..."
    apt_update_once
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --only-upgrade chatgpt
    if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
      log_ok "ChatGPT Desktop ready: $(dpkg-query -W -f='chatgpt ${Version}\n' chatgpt)"
    fi
    return 0
  fi

  local dpkg_arch download_url
  dpkg_arch="$(dpkg --print-architecture)"
  case "$dpkg_arch" in
    amd64|arm64) ;;
    *) die "Unsupported architecture for official ChatGPT Desktop .deb: $dpkg_arch" ;;
  esac

  download_url="${CHATGPT_DEB_BASE_URL}/chatgpt_${dpkg_arch}.deb"
  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl

  log_info "Downloading official ChatGPT Desktop .deb ($dpkg_arch) from: $download_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would download $download_url and install via apt-get"
    return 0
  fi

  local tmp_dir deb_path
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "${tmp_dir:-}"' EXIT
  chmod 755 "$tmp_dir"
  deb_path="$tmp_dir/chatgpt_${dpkg_arch}.deb"

  if ! curl -fsSL "$download_url" -o "$deb_path"; then
    die "Failed to download ChatGPT Desktop .deb: $download_url"
  fi
  chmod 644 "$deb_path"

  apt_update_once
  if [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall "$deb_path"
  else
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y "$deb_path"
  fi

  log_ok "ChatGPT Desktop installed: $(dpkg-query -W -f='chatgpt ${Version}\n' chatgpt 2>/dev/null || printf 'installed')"
}

main "$@"
