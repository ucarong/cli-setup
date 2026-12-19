#!/usr/bin/env bash
# ==============================================================================
# platforms/wsl/scripts/70-wsl-network.sh - Configure WSL2 Mirrored Networking
#
# Official Guide : https://learn.microsoft.com/en-us/windows/wsl/networking#mirrored-mode-networking
# Official Method: Configure %USERPROFILE%\.wslconfig with:
#                    [wsl2]
#                    networkingMode=mirrored
#                    dnsTunneling=true
#                    autoProxy=true
#                    [experimental]
#                    hostAddressLoopback=true
# Last Verified  : 2026-12-20 (WSL2 Ubuntu 26.04.1 LTS arm64)
#
# Safely merges the managed keys into Windows %USERPROFILE%\.wslconfig while
# preserving any existing user settings (memory, processors, swap, etc.) and
# backing up the previous file before writing.
#
# Activation requires restarting WSL once from Windows PowerShell / CMD:
#   wsl --shutdown
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

resolve_wslconfig_path() {
  if [[ -n "${WSLCONFIG_PATH:-}" ]]; then
    printf '%s\n' "$WSLCONFIG_PATH"
    return 0
  fi

  local win_home=""
  local cmd_bin="" ps_bin=""
  cmd_bin="$(command -v cmd.exe 2>/dev/null || true)"
  [[ -z "$cmd_bin" && -x /mnt/c/Windows/System32/cmd.exe ]] && cmd_bin="/mnt/c/Windows/System32/cmd.exe"

  if [[ -n "$cmd_bin" ]] && command -v wslpath >/dev/null 2>&1; then
    local raw_profile=""
    raw_profile="$(
      cd /mnt/c 2>/dev/null || true
      "$cmd_bin" /c "echo %USERPROFILE%" </dev/null 2>/dev/null | tr -d '\r\n' || true
    )"
    if [[ -n "$raw_profile" && "$raw_profile" != "%USERPROFILE%" ]]; then
      win_home="$(wslpath -u "$raw_profile" 2>/dev/null || true)"
    fi
  fi

  if [[ -z "$win_home" ]]; then
    ps_bin="$(command -v powershell.exe 2>/dev/null || true)"
    [[ -z "$ps_bin" && -x /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe ]] \
      && ps_bin="/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
    if [[ -n "$ps_bin" ]] && command -v wslpath >/dev/null 2>&1; then
      local raw_ps=""
      raw_ps="$("$ps_bin" -NoProfile -NonInteractive -Command '[Environment]::GetFolderPath("UserProfile")' </dev/null 2>/dev/null | tr -d '\r\n' || true)"
      if [[ -n "$raw_ps" ]]; then
        win_home="$(wslpath -u "$raw_ps" 2>/dev/null || true)"
      fi
    fi
  fi

  if [[ -z "$win_home" || ! -d "$win_home" ]]; then
    return 1
  fi

  printf '%s/.wslconfig\n' "$win_home"
}

get_active_networking_mode() {
  local wslinfo_bin=""
  wslinfo_bin="$(command -v wslinfo 2>/dev/null || true)"
  [[ -z "$wslinfo_bin" && -x /usr/bin/wslinfo ]] && wslinfo_bin="/usr/bin/wslinfo"
  if [[ -n "$wslinfo_bin" ]]; then
    "$wslinfo_bin" --networking-mode 2>/dev/null | tr -d '\r\n' || true
  fi
}

# Read a key from an INI section (case-insensitive section & key, strips BOM/CR/comments)
ini_get_key() {
  local file="$1"
  local target_section="$2"
  local target_key="$3"

  [[ -f "$file" ]] || return 1

  awk -v sec="$target_section" -v key="$target_key" '
    BEGIN {
      sec_l = tolower(sec)
      key_l = tolower(key)
      cur_sec = ""
      found = 0
      val = ""
    }
    NR == 1 {
      sub(/^\xef\xbb\xbf/, "")
    }
    {
      sub(/\r$/, "")
      line = $0
      sub(/^[ \t]+/, "", line)
      if (line == "" || line ~ /^[#;]/) next
      if (line ~ /^\[[^]]+\][ \t]*$/) {
        s = line
        sub(/^\[/, "", s)
        sub(/\][ \t]*$/, "", s)
        cur_sec = tolower(s)
        next
      }
      if (cur_sec == sec_l && line ~ /=/) {
        eq = index(line, "=")
        k = substr(line, 1, eq - 1)
        v = substr(line, eq + 1)
        gsub(/^[ \t]+|[ \t]+$/, "", k)
        sub(/[ \t]*[#;].*$/, "", v)
        gsub(/^[ \t]+|[ \t]+$/, "", v)
        if (tolower(k) == key_l) {
          val = v
          found = 1
        }
      }
    }
    END {
      if (found) {
        print val
        exit 0
      }
      exit 1
    }
  ' "$file"
}

# Upsert a key=value into an INI section while preserving existing lines & comments
ini_upsert_key() {
  local in_file="$1"
  local out_file="$2"
  local target_section="$3"
  local target_key="$4"
  local target_val="$5"

  awk -v sec="$target_section" -v key="$target_key" -v val="$target_val" '
    function flush_pending() {
      if (in_sec && !written) {
        print key "=" val
        written = 1
      }
    }
    BEGIN {
      sec_l = tolower(sec)
      key_l = tolower(key)
      in_sec = 0
      seen_sec = 0
      written = 0
      line_count = 0
    }
    NR == 1 {
      sub(/^\xef\xbb\xbf/, "")
    }
    {
      sub(/\r$/, "")
      line_count++
      trimmed = $0
      sub(/^[ \t]+/, "", trimmed)

      if (trimmed ~ /^\[[^]]+\][ \t]*$/) {
        flush_pending()
        s = trimmed
        sub(/^\[/, "", s)
        sub(/\][ \t]*$/, "", s)
        if (tolower(s) == sec_l) {
          in_sec = 1
          seen_sec = 1
        } else {
          in_sec = 0
        }
        print $0
        next
      }

      if (in_sec && trimmed != "" && trimmed !~ /^[#;]/ && trimmed ~ /=/) {
        eq = index($0, "=")
        k = substr($0, 1, eq - 1)
        gsub(/^[ \t]+|[ \t]+$/, "", k)
        if (tolower(k) == key_l) {
          if (!written) {
            print key "=" val
            written = 1
          }
          next
        }
      }

      print $0
    }
    END {
      if (in_sec && !written) {
        print key "=" val
        written = 1
      } else if (!seen_sec) {
        if (line_count > 0) {
          print ""
        }
        print "[" sec "]"
        print key "=" val
      }
    }
  ' "$in_file" > "$out_file"
}

check_wslconfig() {
  local cfg
  cfg="$(resolve_wslconfig_path)" || return 1
  [[ -f "$cfg" ]] || return 1

  local net_mode dns_tunnel auto_proxy host_loopback
  net_mode="$(ini_get_key "$cfg" "wsl2" "networkingMode" 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"
  dns_tunnel="$(ini_get_key "$cfg" "wsl2" "dnsTunneling" 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"
  auto_proxy="$(ini_get_key "$cfg" "wsl2" "autoProxy" 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"
  host_loopback="$(ini_get_key "$cfg" "experimental" "hostAddressLoopback" 2>/dev/null | tr '[:upper:]' '[:lower:]' || true)"

  [[ "$net_mode" == "mirrored" ]] \
    && [[ "$dns_tunnel" == "true" ]] \
    && [[ "$auto_proxy" == "true" ]] \
    && [[ "$host_loopback" == "true" ]]
}

print_status() {
  local active_mode
  active_mode="$(get_active_networking_mode)"
  if check_wslconfig; then
    if [[ "$active_mode" == "mirrored" ]]; then
      printf 'mirrored (active)\n'
    elif [[ -n "$active_mode" ]]; then
      printf 'mirrored (configured; current=%s, run wsl --shutdown)\n' "$active_mode"
    else
      printf 'mirrored (configured)\n'
    fi
  else
    printf 'not configured (current=%s)\n' "${active_mode:-unknown}"
  fi
}

backup_wslconfig() {
  local target="$1"
  [[ -f "$target" ]] || return 0

  local timestamp backup_dest
  timestamp="${CLI_SETUP_RUN_TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"
  backup_dest="$CLI_SETUP_BACKUP_ROOT/$timestamp/wslconfig.bak"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would back up $target -> $backup_dest"
    return 0
  fi

  mkdir -p "$(dirname "$backup_dest")"
  cp -a "$target" "$backup_dest"
  log_info "Backed up existing .wslconfig: $target -> $backup_dest"
}

apply_wslconfig() {
  local cfg
  cfg="$(resolve_wslconfig_path)" \
    || die "Could not resolve Windows %USERPROFILE% from WSL (ensure WSL interop is enabled or set WSLCONFIG_PATH)."

  log_info "Target Windows WSL config: $cfg"

  local active_mode
  active_mode="$(get_active_networking_mode)"

  if check_wslconfig && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    log_ok "WSL mirrored networking already configured in $cfg ($(print_status))"
    if [[ -n "$active_mode" && "$active_mode" != "mirrored" ]]; then
      log_warn "Active WSL networking mode is still '$active_mode'. Run 'wsl --shutdown' in Windows PowerShell/CMD and reopen WSL to activate."
    fi
    return 0
  fi

  local tmp_dir work_a work_b
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "${tmp_dir:-}"' EXIT
  work_a="$tmp_dir/a.ini"
  work_b="$tmp_dir/b.ini"

  if [[ -f "$cfg" ]]; then
    cp "$cfg" "$work_a"
  else
    : > "$work_a"
  fi

  ini_upsert_key "$work_a" "$work_b" "wsl2" "networkingMode" "mirrored"
  ini_upsert_key "$work_b" "$work_a" "wsl2" "dnsTunneling" "true"
  ini_upsert_key "$work_a" "$work_b" "wsl2" "autoProxy" "true"
  ini_upsert_key "$work_b" "$work_a" "experimental" "hostAddressLoopback" "true"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would update $cfg with mirrored networking settings:"
    sed 's/^/  /' "$work_a"
    return 0
  fi

  backup_wslconfig "$cfg"
  # Write in-place to preserve Windows NTFS ACLs cleanly across DrvFs
  cat "$work_a" > "$cfg"

  log_ok "Updated $cfg for WSL2 mirrored networking (shared Windows IP & ports)."
  if [[ "$active_mode" == "mirrored" ]]; then
    log_info "Active WSL networking mode is 'mirrored'; run 'wsl --shutdown' in Windows PowerShell/CMD once to apply the newly added options (e.g. hostAddressLoopback)."
  else
    log_warn "Action required: run 'wsl --shutdown' in Windows PowerShell/CMD, then reopen WSL to activate mirrored mode."
  fi
}

main() {
  case "${1:-}" in
    --check)
      check_wslconfig
      ;;
    --status)
      print_status
      ;;
    "")
      apply_wslconfig
      ;;
    *)
      die "Usage: $0 [--check | --status]"
      ;;
  esac
}

main "$@"
