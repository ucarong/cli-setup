#!/usr/bin/env bash
# ==============================================================================
# platforms/wsl/scripts/80-wol.sh - Install Wake-on-LAN sender (wakeonlan + wol-wake)
#
# Official Method: Native Ubuntu APT 'wakeonlan' (UDP Magic Packet sender, no root
#                  required; works natively on WSL2 Mirrored Networking) + local
#                  ~/.local/bin/wol-wake helper using untracked
#                  ~/.config/cli-setup/wol-hosts.conf (never committed to Git)
# Last Verified  : 2026-12-25 (WSL2 Ubuntu 26.04.1 LTS arm64)
#
# Register a remote host locally (NEVER commit MAC/IP to Git):
#   wol-wake --add ubuntu <MAC> <SUBNET_BROADCAST_IP>
#   wol-wake ubuntu
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

install_wakeonlan_apt() {
  command -v apt-get >/dev/null 2>&1 || die "apt-get is required by platforms/wsl/scripts/80-wol.sh"

  if dpkg -s wakeonlan >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "wakeonlan already installed: $(dpkg-query -W -f='wakeonlan ${Version}\n' wakeonlan)"
    return 0
  fi

  apt_update_once
  if [[ "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Force reinstalling latest wakeonlan via APT..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --reinstall wakeonlan
  else
    log_info "Installing wakeonlan via APT..."
    run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y wakeonlan
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "wakeonlan installed: $(dpkg-query -W -f='wakeonlan ${Version}\n' wakeonlan)"
  fi
}

deploy_wol_helper() {
  local helper_src="$CLI_SETUP_ROOT/platforms/wsl/dotfiles/wol/wol-wake"
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    chmod +x "$helper_src"
  fi
  deploy_dotfile "$helper_src" "$HOME/.local/bin/wol-wake"
}

main() {
  ensure_local_bin_in_path
  install_wakeonlan_apt
  deploy_wol_helper
  log_ok "WSL Wake-on-LAN sender ready (use: wol-wake --add <name> <mac> <broadcast_ip>)."
}

main "$@"
