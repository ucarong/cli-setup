#!/usr/bin/env bash
# ==============================================================================
# lib/local_config.sh - Interactive local-only private config & API key setup
#
# Stores API keys, tokens, private URLs, and LAN host info strictly under local
# user paths (mode 600/700, NEVER committed to Git, NEVER passed via CLI args
# so nothing leaks into Bash/Nushell/Atuin history or install logs).
#
# Usage (via install.sh):
#   bash install.sh --add                 # List available targets & status
#   bash install.sh --add list            # Same as above
#   bash install.sh --add opencode        # Register OpenCode Go API key
#   bash install.sh --add zellij-ntfy     # Configure ntfy URL/token & Web URL
#   bash install.sh --add wol             # Register Wake-on-LAN host locally
# ==============================================================================

if [[ -n "${_CLI_SETUP_LOCAL_CONFIG_LOADED:-}" ]]; then
  return 0
fi
_CLI_SETUP_LOCAL_CONFIG_LOADED=1

_local_cfg_trim() {
  local val="$1"
  # Strip Windows CRLF and leading/trailing whitespace
  val="${val//$'\r'/}"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  printf '%s' "$val"
}

_local_cfg_require_tty() {
  if [[ ! -t 0 ]]; then
    die "--add requires an interactive terminal so sensitive values are not passed in shell history."
  fi
}

_local_cfg_read_env_value() {
  local file="$1"
  local key="$2"
  [[ -f "$file" ]] || return 0
  awk -F= -v k="$key" '
    $0 ~ /^[[:space:]]*#/ { next }
    $1 == k {
      sub(/^[^=]*=/, "")
      gsub(/\r$/, "")
      print
      exit
    }
  ' "$file"
}

local_cfg_list_targets() {
  local opencode_auth="$HOME/.config/agy-companion/auth/opencode-go.json"
  local ntfy_env="$HOME/.config/cli-setup/zellij-ntfy.env"
  local wol_hosts="$HOME/.config/cli-setup/wol-hosts.conf"

  local st_opencode="not configured"
  local st_ntfy="not configured"
  local st_wol="not configured"

  [[ -s "$opencode_auth" ]] && st_opencode="configured"
  [[ -s "$ntfy_env" ]] && st_ntfy="configured"
  if [[ -s "$wol_hosts" ]] && grep -Eqv '^[[:space:]]*(#|$)' "$wol_hosts" 2>/dev/null; then
    st_wol="configured"
  fi

  log_section "Local Private Config Targets (--add)"
  printf "  %-14s %-16s %s\n" "TARGET" "STATUS" "DESCRIPTION"
  printf "  %-14s %-16s %s\n" "--------------" "----------------" "----------------------------------------------"
  printf "  %-14s %-16s %s\n" "opencode" "$st_opencode" "OpenCode Go API key for agy-companion (hidden prompt)"
  printf "  %-14s %-16s %s\n" "zellij-ntfy" "$st_ntfy" "ntfy URL, token (hidden), and Zellij Web URL"
  printf "  %-14s %-16s %s\n" "wol" "$st_wol" "Wake-on-LAN host alias, MAC, and broadcast IP"
  printf "\n"
  printf "  Examples:\n"
  printf "    bash install.sh --add opencode\n"
  printf "    bash install.sh --add zellij-ntfy\n"
  printf "    bash install.sh --add wol\n"
}

local_cfg_add_opencode() {
  _local_cfg_require_tty
  command -v jq >/dev/null 2>&1 || die "'jq' is required. Run: bash install.sh --only base"

  local config_dir="$HOME/.config/agy-companion"
  local auth_dir="$config_dir/auth"
  local auth_file="$auth_dir/opencode-go.json"

  log_section "Add OpenCode Go API Key (agy-companion)"
  log_info "Input is hidden and will NOT be saved in Bash/Nushell/Atuin history."
  if [[ -f "$auth_file" ]]; then
    log_info "Existing auth file detected: $auth_file (will be updated safely)"
  fi

  local api_key=""
  printf "OpenCode API Key: " >&2
  IFS= read -rs api_key
  printf "\n" >&2

  api_key="$(_local_cfg_trim "$api_key")"
  if [[ -z "$api_key" ]]; then
    die "Empty API key; aborted without making changes."
  fi

  mkdir -p "$auth_dir"
  chmod 700 "$config_dir" "$auth_dir"

  local tmp_file
  tmp_file="$(mktemp)"
  chmod 600 "$tmp_file"
  jq -n --arg key "$api_key" '{schema_version: 1, api_key: $key}' > "$tmp_file"
  unset api_key

  install -m 600 "$tmp_file" "$auth_file"
  rm -f "$tmp_file"
  log_ok "Saved OpenCode Go API key to $auth_file (mode 600)"

  if command -v systemctl >/dev/null 2>&1 \
    && systemctl --user list-unit-files agy-companion.service >/dev/null 2>&1; then
    if systemctl --user restart agy-companion.service 2>/dev/null; then
      local i ready=0
      for i in $(seq 1 20); do
        if curl -fsS http://127.0.0.1:24141/health >/dev/null 2>&1; then
          ready=1
          break
        fi
        sleep 0.5
      done
      if [[ "$ready" == "1" ]]; then
        log_ok "Restarted agy-companion.service (http://127.0.0.1:24141/health OK)"
      else
        log_warn "Restarted agy-companion.service, but /health did not respond yet."
      fi
    else
      log_warn "Could not restart agy-companion.service automatically."
    fi
  fi

  printf "\n"
  log_info "Verify with:"
  printf "  agy-companion doctor\n"
  printf "  agy-go\n"
}

local_cfg_add_zellij_ntfy() {
  _local_cfg_require_tty

  local env_dir="$HOME/.config/cli-setup"
  local env_file="$env_dir/zellij-ntfy.env"

  local cur_base cur_url cur_web cur_token
  cur_base="$(_local_cfg_read_env_value "$env_file" "NTFY_BASE_URL")"
  cur_url="$(_local_cfg_read_env_value "$env_file" "NTFY_URL")"
  cur_web="$(_local_cfg_read_env_value "$env_file" "ZELLIJ_WEB_URL")"
  cur_token="$(_local_cfg_read_env_value "$env_file" "NTFY_TOKEN")"
  [[ -n "$cur_url" ]] || cur_url="http://127.0.0.1:2586/zellij"

  log_section "Configure zellij-ntfy (Local Env)"
  log_info "Values are stored locally in $env_file (mode 600, never committed to Git)."
  log_info "Press Enter to keep the current value in brackets."

  local in_base="" in_url="" in_web="" in_token=""
  printf "NTFY_BASE_URL (e.g. https://ntfy.example.com) [%s]: " "$cur_base" >&2
  IFS= read -r in_base
  in_base="$(_local_cfg_trim "$in_base")"
  [[ -n "$in_base" ]] || in_base="$cur_base"
  in_base="${in_base%/}"

  printf "NTFY_URL [%s]: " "$cur_url" >&2
  IFS= read -r in_url
  in_url="$(_local_cfg_trim "$in_url")"
  [[ -n "$in_url" ]] || in_url="$cur_url"

  printf "ZELLIJ_WEB_URL (e.g. https://zellij.example.com) [%s]: " "$cur_web" >&2
  IFS= read -r in_web
  in_web="$(_local_cfg_trim "$in_web")"
  [[ -n "$in_web" ]] || in_web="$cur_web"
  in_web="${in_web%/}"

  if [[ -n "$cur_token" ]]; then
    printf "NTFY_TOKEN (hidden, Enter to keep existing): " >&2
  else
    printf "NTFY_TOKEN (hidden): " >&2
  fi
  IFS= read -rs in_token
  printf "\n" >&2
  in_token="$(_local_cfg_trim "$in_token")"
  [[ -n "$in_token" ]] || in_token="$cur_token"

  [[ -n "$in_url" ]] || die "NTFY_URL cannot be empty."

  mkdir -p "$env_dir"
  chmod 700 "$env_dir"

  local tmp_file
  tmp_file="$(mktemp)"
  chmod 600 "$tmp_file"
  {
    printf '# Local zellij-ntfy configuration (managed by cli-setup --add; NOT in Git)\n'
    [[ -n "$in_base" ]]  && printf 'NTFY_BASE_URL=%s\n' "$in_base"
    printf 'NTFY_URL=%s\n' "$in_url"
    [[ -n "$in_token" ]] && printf 'NTFY_TOKEN=%s\n' "$in_token"
    [[ -n "$in_web" ]]   && printf 'ZELLIJ_WEB_URL=%s\n' "$in_web"
  } > "$tmp_file"
  unset in_token cur_token

  install -m 600 "$tmp_file" "$env_file"
  rm -f "$tmp_file"
  log_ok "Saved zellij-ntfy configuration to $env_file (mode 600)"

  if command -v systemctl >/dev/null 2>&1 \
    && systemctl --user list-unit-files zellij-ntfy.service >/dev/null 2>&1; then
    if systemctl --user restart zellij-ntfy.service 2>/dev/null; then
      log_ok "Restarted zellij-ntfy.service"
    else
      log_warn "Could not restart zellij-ntfy.service automatically."
    fi
  fi
}

local_cfg_add_wol() {
  _local_cfg_require_tty
  ensure_local_bin_in_path

  local wol_bin=""
  if command -v wol-wake >/dev/null 2>&1; then
    wol_bin="$(type -P wol-wake)"
  elif [[ -x "$CLI_SETUP_ROOT/platforms/wsl/dotfiles/wol/wol-wake" ]]; then
    wol_bin="$CLI_SETUP_ROOT/platforms/wsl/dotfiles/wol/wol-wake"
  else
    die "wol-wake not found. Run: bash install.sh --only wol"
  fi

  log_section "Add Wake-on-LAN Host (Local Only)"
  log_info "MAC address and broadcast IP are stored locally (~/.config/cli-setup/wol-hosts.conf, mode 600)."

  local host_name="" host_mac="" host_bcast="" host_port=""
  printf "Host alias (e.g. ubuntu): " >&2
  IFS= read -r host_name
  host_name="$(_local_cfg_trim "$host_name")"
  [[ -n "$host_name" ]] || die "Host alias cannot be empty."

  printf "MAC address (xx:xx:xx:xx:xx:xx): " >&2
  IFS= read -r host_mac
  host_mac="$(_local_cfg_trim "$host_mac")"
  [[ -n "$host_mac" ]] || die "MAC address cannot be empty."

  printf "Broadcast IP [255.255.255.255]: " >&2
  IFS= read -r host_bcast
  host_bcast="$(_local_cfg_trim "$host_bcast")"
  [[ -n "$host_bcast" ]] || host_bcast="255.255.255.255"

  printf "UDP port [9]: " >&2
  IFS= read -r host_port
  host_port="$(_local_cfg_trim "$host_port")"
  [[ -n "$host_port" ]] || host_port="9"

  "$wol_bin" --add "$host_name" "$host_mac" "$host_bcast" "$host_port"
}

run_add_local_config() {
  local target="${1:-list}"
  case "$target" in
    list|-l|--list|"")
      local_cfg_list_targets
      ;;
    opencode|opencode-go|opencode-key|agy-companion)
      local_cfg_add_opencode
      ;;
    zellij-ntfy|ntfy)
      local_cfg_add_zellij_ntfy
      ;;
    wol|wol-wake)
      local_cfg_add_wol
      ;;
    *)
      die "Unknown --add target '$target'. Run 'bash install.sh --add list' to see supported targets."
      ;;
  esac
}
