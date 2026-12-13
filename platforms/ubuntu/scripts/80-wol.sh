#!/usr/bin/env bash
# ==============================================================================
# platforms/ubuntu/scripts/80-wol.sh - Configure persistent Wake-on-LAN (WoL)
#
# Official Guide : https://netplan.readthedocs.io/en/latest/netplan-yaml/
# Official Method: Install ethtool + Netplan drop-in (/etc/netplan/90-cli-setup-wol.yaml)
#                  with `wakeonlan: true`, validated via `netplan generate`
# Last Verified  : 2026-12-13 (Ubuntu 26.04.1 LTS)
#
# Optional interface override:
#   WOL_IFACE=enp42s0 bash install.sh --only wol
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

NETPLAN_WOL_FILE="/etc/netplan/90-cli-setup-wol.yaml"

detect_wired_interface() {
  if [[ -n "${WOL_IFACE:-}" ]]; then
    printf '%s\n' "$WOL_IFACE"
    return 0
  fi

  # 1. Prefer connected wired ethernet reported by NetworkManager
  if command -v nmcli >/dev/null 2>&1; then
    local nm_iface
    nm_iface="$(nmcli -t -f DEVICE,TYPE,STATE dev status 2>/dev/null \
      | awk -F: '$2=="ethernet" && $3=="connected" {print $1; exit}' || true)"
    if [[ -n "$nm_iface" ]]; then
      printf '%s\n' "$nm_iface"
      return 0
    fi
  fi

  # 2. Fallback: scan /sys/class/net for physical wired NIC (exclude lo, wifi, virtual bridges)
  local dev base
  for dev in /sys/class/net/*; do
    base="$(basename "$dev")"
    case "$base" in
      lo|docker*|br-*|veth*|virbr*|tailscale*|wg*) continue ;;
    esac
    [[ -d "$dev/wireless" ]] && continue
    [[ -e "$dev/device" ]] || continue
    printf '%s\n' "$base"
    return 0
  done

  return 1
}

main() {
  # 1. Install ethtool (official WoL inspection/control utility)
  if command -v ethtool >/dev/null 2>&1 && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    log_ok "ethtool already installed: $(ethtool --version | sed -n '1p')"
  else
    apt_install ethtool
  fi

  # 2. Detect wired Ethernet interface
  local iface
  iface="$(detect_wired_interface || true)"
  [[ -n "$iface" ]] || die "Could not auto-detect wired Ethernet interface. Set WOL_IFACE=<iface> (e.g., WOL_IFACE=enp42s0)."
  [[ -d "/sys/class/net/$iface" ]] || die "Network interface not found: $iface"

  local mac_addr="unknown"
  if [[ -r "/sys/class/net/$iface/address" ]]; then
    mac_addr="$(cat "/sys/class/net/$iface/address")"
  fi
  log_info "Target wired interface: $iface (MAC: $mac_addr)"

  # 3. Inspect NIC Wake-on-LAN capability
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    local ethtool_out supports_line wake_line
    ethtool_out="$(run_as_root ethtool "$iface" 2>/dev/null || true)"
    supports_line="$(printf '%s\n' "$ethtool_out" | awk -F': ' '/Supports Wake-on:/ {print $2; exit}' || true)"
    wake_line="$(printf '%s\n' "$ethtool_out" | awk -F': ' '/^[[:space:]]*Wake-on:/ {print $2; exit}' || true)"

    if [[ -n "$supports_line" ]]; then
      log_info "NIC Supports Wake-on: $supports_line (current: ${wake_line:-unknown})"
      if [[ "$supports_line" != *g* ]]; then
        log_warn "NIC '$iface' does not advertise Magic Packet ('g') support. Check BIOS/UEFI WoL settings."
      fi
    fi
  fi

  # 4. Write official Netplan drop-in config for persistent WoL across reboots
  command -v netplan >/dev/null 2>&1 || die "netplan is required for persistent Ubuntu WoL configuration."

  # Match host's active Netplan renderer so drop-in does not accidentally switch NetworkManager -> networkd
  local renderer="networkd"
  if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager; then
    renderer="NetworkManager"
  fi
  log_info "Detected Netplan renderer: $renderer"

  local desired_yaml
  desired_yaml="$(cat <<EOF
# Managed by cli-setup (platforms/ubuntu/scripts/80-wol.sh)
# Official Netplan Wake-on-LAN configuration for wired interface '$iface'
network:
  version: 2
  renderer: ${renderer}
  ethernets:
    ${iface}:
      wakeonlan: true
EOF
)"

  local needs_apply=0
  if [[ -f "$NETPLAN_WOL_FILE" ]] && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    if printf '%s\n' "$desired_yaml" | run_as_root diff -q - "$NETPLAN_WOL_FILE" >/dev/null 2>&1; then
      log_ok "Netplan WoL config already up to date: $NETPLAN_WOL_FILE"
    else
      needs_apply=1
    fi
  else
    needs_apply=1
  fi

  if [[ "$needs_apply" == "1" ]]; then
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Would write $NETPLAN_WOL_FILE (mode 600) and run: netplan generate && netplan apply"
    else
      local tmp_yaml
      tmp_yaml="$(mktemp)"
      printf '%s\n' "$desired_yaml" > "$tmp_yaml"
      run_as_root install -m 600 "$tmp_yaml" "$NETPLAN_WOL_FILE"
      rm -f "$tmp_yaml"

      # Validate generated Netplan config BEFORE applying to avoid breaking network/SSH
      if ! run_as_root netplan generate; then
        run_as_root rm -f "$NETPLAN_WOL_FILE"
        die "netplan generate failed; rolled back $NETPLAN_WOL_FILE without changing live network."
      fi

      log_info "Applying Netplan WoL configuration..."
      run_as_root netplan apply
      log_ok "Installed & applied Netplan WoL config: $NETPLAN_WOL_FILE"
    fi
  fi

  # 5. Ensure Magic Packet ('g') is active immediately in the running kernel
  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    run_as_root ethtool -s "$iface" wol g || log_warn "ethtool -s $iface wol g returned non-zero."
    local final_wake
    final_wake="$(run_as_root ethtool "$iface" 2>/dev/null | awk -F': ' '/^[[:space:]]*Wake-on:/ {print $2; exit}' || true)"
    if [[ "$final_wake" == "g" ]]; then
      log_ok "Wake-on-LAN active on $iface (Wake-on: g, MAC: $mac_addr)"
    else
      log_warn "Wake-on status on $iface is '${final_wake:-unknown}' (expected 'g'). Check BIOS/driver settings."
    fi
    log_info "Tip: Also enable Wake-on-LAN / Power On by PCI-E in BIOS/UEFI and register MAC ($mac_addr) in your router."
  fi
}

main "$@"
