#!/usr/bin/env bash
# ==============================================================================
# lib/updater.sh - Upstream update checker & targeted upgrader for cli-setup
#
# Usage (via install.sh):
#   bash install.sh update              # Check all tools, show table, prompt & upgrade outdated
#   bash install.sh update --check      # Read-only check (no changes)
#   bash install.sh update -y           # Check and auto-upgrade outdated tools without prompt
#   bash install.sh update flutter      # Check & upgrade specific tool(s) only
# ==============================================================================

if [[ -n "${_CLI_SETUP_UPDATER_LOADED:-}" ]]; then
  return 0
fi
_CLI_SETUP_UPDATER_LOADED=1

_upd_export_paths() {
  local d
  for d in \
    "$HOME/.local/bin" \
    "$HOME/.cargo/bin" \
    "$HOME/.atuin/bin" \
    "$HOME/.opencode/bin" \
    "$HOME/development/flutter/bin" \
    "$HOME/Android/Sdk/cmdline-tools/latest/bin" \
    "$HOME/Android/Sdk/platform-tools"; do
    if [[ -d "$d" ]] && [[ ":$PATH:" != *":$d:"* ]]; then
      export PATH="$d:$PATH"
    fi
  done
}

_upd_strip_v() {
  local v="$1"
  v="${v#rust-v}"
  v="${v#v}"
  v="${v%% *}"
  printf '%s' "$v"
}

_upd_github_latest_tag() {
  local repo="$1"
  local tag=""

  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    tag="$(gh api "repos/${repo}/releases/latest" --jq '.tag_name' 2>/dev/null || true)"
  fi

  if [[ -z "$tag" ]] && command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    local -a headers=(-H "Accept: application/vnd.github+json")
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
      headers+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
    fi
    tag="$(curl -fsSL --connect-timeout 5 --max-time 12 "${headers[@]}" \
      "https://api.github.com/repos/${repo}/releases/latest" 2>/dev/null \
      | jq -r '.tag_name // empty' 2>/dev/null || true)"
  fi

  printf '%s' "$tag"
}

_upd_check_apt_pkg() {
  local pkg="$1"
  local installed candidate
  installed="$(dpkg-query -W -f='${Version}\n' "$pkg" 2>/dev/null || true)"
  if [[ -z "$installed" ]]; then
    printf 'missing|-|-\n'
    return 0
  fi

  candidate="$(apt-cache policy "$pkg" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')"
  if [[ -z "$candidate" || "$candidate" == "(none)" ]]; then
    printf 'unknown|%s|-\n' "$installed"
  elif [[ "$installed" == "$candidate" ]]; then
    printf 'ok|%s|%s\n' "$installed" "$candidate"
  else
    printf 'outdated|%s|%s\n' "$installed" "$candidate"
  fi
}

_upd_check_github_tool() {
  local bin_name="$1"
  local installed="$2"
  local repo="$3"

  if [[ -z "$installed" ]]; then
    printf 'missing|-|-\n'
    return 0
  fi

  local latest_raw latest
  latest_raw="$(_upd_github_latest_tag "$repo")"
  latest="$(_upd_strip_v "$latest_raw")"
  installed="$(_upd_strip_v "$installed")"

  if [[ -z "$latest" ]]; then
    printf 'unknown|%s|(check failed)\n' "$installed"
  elif [[ "$installed" == "$latest" ]]; then
    printf 'ok|%s|%s\n' "$installed" "$latest"
  else
    printf 'outdated|%s|%s\n' "$installed" "$latest"
  fi
}

_upd_check_flutter() {
  local fl_root="${FLUTTER_ROOT:-$HOME/development/flutter}"
  if [[ ! -x "$fl_root/bin/flutter" ]]; then
    printf 'missing|-|-\n'
    return 0
  fi

  local installed=""
  if [[ -f "$fl_root/bin/cache/flutter.version.json" ]] && command -v jq >/dev/null 2>&1; then
    installed="$(jq -r '.frameworkVersion // empty' "$fl_root/bin/cache/flutter.version.json" 2>/dev/null || true)"
  fi
  if [[ -z "$installed" && -f "$fl_root/version" ]]; then
    installed="$(tr -d '\r\n' < "$fl_root/version" 2>/dev/null || true)"
  fi
  if [[ -z "$installed" && -d "$fl_root/.git" ]]; then
    installed="$(git -C "$fl_root" describe --tags --abbrev=0 2>/dev/null || true)"
  fi
  if [[ -z "$installed" ]]; then
    installed="$("$fl_root/bin/flutter" --version --suppress-analytics 2>/dev/null | awk '/^Flutter / {print $2; exit}' || true)"
  fi
  installed="$(_upd_strip_v "$installed")"

  local latest=""
  if command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    latest="$(curl -fsSL --connect-timeout 5 --max-time 12 \
      "https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json" 2>/dev/null \
      | jq -r '.current_release.stable as $h | .releases[] | select(.hash == $h) | .version' 2>/dev/null \
      | sed -n '1p' || true)"
  fi
  latest="$(_upd_strip_v "$latest")"

  if [[ -z "$latest" ]]; then
    printf 'unknown|%s|(check failed)\n' "${installed:-?}"
  elif [[ "$installed" == "$latest" ]]; then
    printf 'ok|%s|%s\n' "$installed" "$latest"
  else
    printf 'outdated|%s|%s\n' "${installed:-?}" "$latest"
  fi
}

_upd_check_rust() {
  if ! command -v rustc >/dev/null 2>&1; then
    printf 'missing|-|-\n'
    return 0
  fi

  local installed
  installed="$(rustc --version 2>/dev/null | awk '{print $2}')"

  # 1. Try official 'rustup check' (strip ANSI codes, case-insensitive match)
  if command -v rustup >/dev/null 2>&1; then
    local check_out latest
    check_out="$(rustup check 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' || true)"
    if printf '%s\n' "$check_out" | grep -Eiq 'stable-.*update available'; then
      latest="$(printf '%s\n' "$check_out" | awk 'tolower($0) ~ /stable-.*update available/ {for (i=1; i<=NF; i++) if ($i=="->") {print $(i+1); exit}}')"
      printf 'outdated|%s|%s\n' "$installed" "${latest:-newer}"
      return 0
    elif printf '%s\n' "$check_out" | grep -Eiq 'stable-.*up to date'; then
      printf 'ok|%s|%s\n' "$installed" "$installed"
      return 0
    fi
  fi

  # 2. Fallback: official Rust stable channel manifest (same source rustup uses)
  if command -v curl >/dev/null 2>&1; then
    local latest=""
    latest="$(curl -fsSL --connect-timeout 5 --max-time 12 \
      "https://static.rust-lang.org/dist/channel-rust-stable.toml" 2>/dev/null \
      | awk '/^\[pkg\.rustc\]/{f=1;next} /^\[/{f=0} f && /^version[[:space:]]*=/{gsub(/"/,"",$3); print $3; exit}' || true)"
    if [[ -n "$latest" ]]; then
      if [[ "$installed" == "$latest" ]]; then
        printf 'ok|%s|%s\n' "$installed" "$latest"
      else
        printf 'outdated|%s|%s\n' "$installed" "$latest"
      fi
      return 0
    fi
  fi

  printf 'unknown|%s|(check failed)\n' "$installed"
}

_upd_check_one_tool() {
  local tool="$1"
  local platform="$2"
  local out_file="$3"

  _upd_export_paths
  local result=""

  case "$tool" in
    base)
      if command -v apt >/dev/null 2>&1; then
        local up_cnt
        up_cnt="$(apt list --upgradable 2>/dev/null | awk 'NR>1 && /\// {c++} END {print c+0}')"
        if [[ "$up_cnt" -gt 0 ]]; then
          result="outdated|${up_cnt} apt pkg(s)|apt upgrade"
        else
          result="ok|all apt pkgs|up to date"
        fi
      else
        result="local|configured|-"
      fi
      ;;
    gh)
      result="$(_upd_check_apt_pkg gh)"
      ;;
    agy)
      if command -v agy >/dev/null 2>&1; then
        local inst
        inst="$(agy --version 2>/dev/null | sed -n '1p')"
        result="self|${inst:-installed}|self-managed"
      else
        result="missing|-|-"
      fi
      ;;
    codex)
      local inst=""
      command -v codex >/dev/null 2>&1 && inst="$(codex --version 2>/dev/null | awk '{print $2}')"
      result="$(_upd_check_github_tool codex "$inst" "openai/codex")"
      ;;
    claude)
      if command -v claude >/dev/null 2>&1; then
        local inst="" latest=""
        inst="$(claude --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sed -n '1p' || true)"
        if command -v curl >/dev/null 2>&1; then
          latest="$(curl -fsSL --connect-timeout 5 --max-time 10 \
            "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases/latest" 2>/dev/null \
            | tr -d '\r\n' | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+$' || true)"
        fi
        if [[ -n "$latest" && -n "$inst" ]]; then
          if [[ "$inst" == "$latest" ]]; then
            result="ok|$inst|$latest"
          else
            result="outdated|$inst|$latest"
          fi
        else
          result="self|${inst:-installed}|self-managed"
        fi
      else
        result="missing|-|-"
      fi
      ;;
    chatgpt)
      result="$(_upd_check_apt_pkg chatgpt)"
      ;;
    rust)
      result="$(_upd_check_rust)"
      ;;
    flutter)
      result="$(_upd_check_flutter)"
      ;;
    helix)
      local inst=""
      command -v hx >/dev/null 2>&1 && inst="$(hx --version 2>/dev/null | awk '{print $2}')"
      result="$(_upd_check_github_tool hx "$inst" "helix-editor/helix")"
      ;;
    zoxide)
      local inst=""
      command -v zoxide >/dev/null 2>&1 && inst="$(zoxide --version 2>/dev/null | awk '{print $2}')"
      result="$(_upd_check_github_tool zoxide "$inst" "ajeetdsouza/zoxide")"
      ;;
    skim)
      if dpkg -s skim >/dev/null 2>&1; then
        result="$(_upd_check_apt_pkg skim)"
      else
        local inst=""
        command -v sk >/dev/null 2>&1 && inst="$(sk --version 2>/dev/null | awk '{print $2}')"
        result="$(_upd_check_github_tool sk "$inst" "skim-rs/skim")"
      fi
      ;;
    yazi)
      if dpkg -s yazi >/dev/null 2>&1; then
        result="$(_upd_check_apt_pkg yazi)"
      else
        local inst=""
        command -v yazi >/dev/null 2>&1 && inst="$(awk '/Version:/ {print $2; exit}' <(yazi --version 2>/dev/null || true))"
        result="$(_upd_check_github_tool yazi "$inst" "sxyazi/yazi")"
      fi
      ;;
    atuin)
      local inst=""
      command -v atuin >/dev/null 2>&1 && inst="$(atuin --version 2>/dev/null | awk '{print $2}')"
      result="$(_upd_check_github_tool atuin "$inst" "atuinsh/atuin")"
      ;;
    nushell)
      if dpkg -s nushell >/dev/null 2>&1; then
        result="$(_upd_check_apt_pkg nushell)"
      else
        local inst=""
        command -v nu >/dev/null 2>&1 && inst="$(nu --version 2>/dev/null | sed -n '1p')"
        result="$(_upd_check_github_tool nu "$inst" "nushell/nushell")"
      fi
      ;;
    zellij)
      local inst=""
      command -v zellij >/dev/null 2>&1 && inst="$(zellij --version 2>/dev/null | awk '{print $2}')"
      result="$(_upd_check_github_tool zellij "$inst" "zellij-org/zellij")"
      ;;
    ssh)
      result="$(_upd_check_apt_pkg openssh-server)"
      ;;
    ntfy-server)
      result="$(_upd_check_apt_pkg ntfy)"
      ;;
    zellij-ntfy)
      local inst="" repo_ver=""
      command -v zellij-ntfy >/dev/null 2>&1 && inst="$(zellij-ntfy --version 2>/dev/null | awk '{print $2}')"
      local cargo_toml="$CLI_SETUP_ROOT/platforms/wsl/tools/zellij-ntfy/Cargo.toml"
      if [[ -f "$cargo_toml" ]]; then
        repo_ver="$(awk -F'"' '/^version[[:space:]]*=/ {print $2; exit}' "$cargo_toml")"
      fi
      if [[ -z "$inst" ]]; then
        result="missing|-|${repo_ver:-local}"
      elif [[ -n "$repo_ver" && "$inst" != "$repo_ver" ]]; then
        result="outdated|$inst|$repo_ver"
      else
        result="ok|$inst|${repo_ver:-$inst}"
      fi
      ;;
    wol)
      if [[ "$platform" == "wsl" ]]; then
        result="$(_upd_check_apt_pkg wakeonlan)"
      else
        result="$(_upd_check_apt_pkg ethtool)"
      fi
      ;;
    opencode)
      local inst=""
      command -v opencode >/dev/null 2>&1 && inst="$(opencode --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sed -n '1p' || true)"
      result="$(_upd_check_github_tool opencode "$inst" "anomalyco/opencode")"
      ;;
    wsl-network|korean-input)
      result="local|configured|-"
      ;;
    *)
      result="local|-|- "
      ;;
  esac

  printf '%s\n' "$result" > "$out_file"
}

run_update_workflow() {
  local platform="$1"
  local check_only="$2"
  local auto_yes="$3"
  shift 3
  local -a requested_tools=("$@")

  resolve_plan "$platform"
  _upd_export_paths

  local -a check_list=()
  if [[ "${#requested_tools[@]}" -gt 0 ]]; then
    local t
    for t in "${requested_tools[@]}"; do
      if _contains_in_array "$t" ${DISABLED_TOOLS[@]+"${DISABLED_TOOLS[@]}"}; then
        die "Tool '$t' is disabled on platform '$platform'."
      fi
      if ! _contains_in_array "$t" ${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"} \
        && ! _contains_in_array "$t" ${OPTIONAL_TOOLS[@]+"${OPTIONAL_TOOLS[@]}"}; then
        die "Unknown tool '$t'. Run 'bash install.sh --plan' to see available tools."
      fi
      check_list+=("$t")
    done
  else
    check_list=(${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"})
  fi

  # Refresh APT package index once for accurate APT update detection
  if command -v apt-get >/dev/null 2>&1; then
    if [[ "$check_only" == "1" ]]; then
      if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
        apt-get update -qq 2>/dev/null || true
      elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo apt-get update -qq 2>/dev/null || true
      else
        log_info "Checking local APT cache (run 'bash install.sh update' to refresh APT index with sudo)."
      fi
    else
      if [[ "${EUID:-$(id -u)}" -ne 0 ]] && command -v sudo >/dev/null 2>&1; then
        log_info "Authenticating sudo to refresh APT package index..."
        sudo -v
      fi
      apt_update_once
    fi
  fi

  log_section "Checking for updates ($platform / $(detect_arch))"

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  trap 'rm -rf "${tmp_dir:-}"' RETURN

  local -a pids=()
  local tool
  for tool in "${check_list[@]}"; do
    _upd_check_one_tool "$tool" "$platform" "$tmp_dir/${tool}.res" &
    pids+=("$!")
  done
  local pid
  for pid in "${pids[@]}"; do
    wait "$pid" || true
  done

  printf "  %-15s %-22s %-22s %s\n" "TOOL" "INSTALLED" "LATEST" "STATUS"
  printf "  %-15s %-22s %-22s %s\n" "---------------" "----------------------" "----------------------" "----------------"

  local table_out=""
  table_out+="$(printf "  %-15s %-22s %-22s %s\n" "TOOL" "INSTALLED" "LATEST" "STATUS")"$'\n'
  table_out+="$(printf "  %-15s %-22s %-22s %s\n" "---------------" "----------------------" "----------------------" "----------------")"$'\n'

  local -a updatable_tools=()
  local line status inst latest label plain_status
  for tool in "${check_list[@]}"; do
    line="$(cat "$tmp_dir/${tool}.res" 2>/dev/null || printf 'unknown|-|-')"
    IFS='|' read -r status inst latest <<< "$line"

    case "$status" in
      ok)
        label="${_C_GREEN}up to date${_C_RESET}"
        plain_status="up to date"
        ;;
      outdated)
        label="${_C_YELLOW}update available${_C_RESET}"
        plain_status="update available"
        updatable_tools+=("$tool")
        ;;
      missing)
        label="${_C_YELLOW}not installed${_C_RESET}"
        plain_status="not installed"
        updatable_tools+=("$tool")
        ;;
      self)
        label="${_C_CYAN}self-managed${_C_RESET}"
        plain_status="self-managed"
        ;;
      local)
        label="${_C_CYAN}local config${_C_RESET}"
        plain_status="local config"
        ;;
      *)
        label="${_C_YELLOW}check manually${_C_RESET}"
        plain_status="check manually"
        ;;
    esac

    printf "  %-15s %-22s %-22s %b\n" "$tool" "${inst:--}" "${latest:--}" "$label"
    table_out+="$(printf "  %-15s %-22s %-22s %s\n" "$tool" "${inst:--}" "${latest:--}" "$plain_status")"$'\n'
  done

  # Save plain-text check report for inspection even when --check or cancelled
  local log_dir="$CLI_SETUP_STATE_DIR/logs"
  if mkdir -p "$log_dir" 2>/dev/null && [[ -w "$log_dir" ]]; then
    {
      printf "=== cli-setup update check ===\n"
      printf "Timestamp : %s\n" "$(date '+%Y-%m-%d %H:%M:%S %Z')"
      printf "Platform  : %s (%s)\n" "$platform" "$(detect_arch)"
      printf "Updatable : %s\n" "${updatable_tools[*]:-<none>}"
      printf "==============================\n\n"
      printf "%s" "$table_out"
    } > "$log_dir/update-check.log"
  fi

  printf "\n"
  if [[ "${#updatable_tools[@]}" -eq 0 ]]; then
    log_ok "All checked tools are already up to date!"
    if [[ "$check_only" == "0" ]]; then
      log_info "Tip: To force-refresh self-managed tools (e.g. agy), run: bash install.sh --only agy --upgrade"
    fi
    return 0
  fi

  log_info "Updatable (${#updatable_tools[@]}): ${updatable_tools[*]}"

  if [[ "$check_only" == "1" ]]; then
    log_info "Run 'bash install.sh update' to apply these updates (or 'bash install.sh update <tool>')."
    return 0
  fi

  if [[ "$auto_yes" != "1" ]]; then
    if [[ ! -t 0 ]]; then
      die "Non-interactive shell detected. Re-run with 'bash install.sh update --yes' to apply updates."
    fi
    local reply=""
    printf "Proceed with upgrading %d tool(s)? [Y/n] " "${#updatable_tools[@]}"
    IFS= read -r reply
    case "$reply" in
      ""|y|Y|yes|YES) ;;
      *)
        log_info "Update cancelled."
        return 0
        ;;
    esac
  fi

  # Run targeted upgrades with full logging + verify
  local log_dir="$CLI_SETUP_STATE_DIR/logs"
  mkdir -p "$log_dir"
  local log_file="$log_dir/install-${CLI_SETUP_RUN_TIMESTAMP}-update.log"
  ln -sfn "$log_file" "$log_dir/latest.log"
  export CLI_SETUP_LOG_FILE="$log_file"
  export CLI_SETUP_UPGRADE=1
  export CLI_SETUP_APT_PACKAGES="${RESOLVED_APT_PACKAGES[*]:-}"

  {
    printf "=== cli-setup update log ===\n"
    printf "Timestamp : %s\n" "$(date '+%Y-%m-%d %H:%M:%S %Z')"
    printf "Platform  : %s\n" "$platform"
    printf "Targets   : %s\n" "${updatable_tools[*]}"
    printf "Log file  : %s\n" "$log_file"
    printf "============================\n\n"
  } > "$log_file"

  set -o pipefail
  _run_targeted_upgrades "$platform" "$log_file" "${updatable_tools[@]}" 2>&1 | tee -a "$log_file"
}

_run_targeted_upgrades() {
  local platform="$1"
  local log_file="$2"
  shift 2
  local -a targets=("$@")

  local tool script_path ver_cmd detected_ver rc
  for tool in "${targets[@]}"; do
    script_path="${RESOLVED_TOOL_SCRIPT[$tool]:-}"
    [[ -f "$script_path" ]] || die "Installer script not found for '$tool': $script_path"

    log_section "Upgrading: $tool (policy: ${RESOLVED_TOOL_POLICY[$tool]})"
    log_info "[STEP START] tool=$tool script=${script_path#"$CLI_SETUP_ROOT/"} time=$(date '+%Y-%m-%d %H:%M:%S')"

    rc=0
    bash "$script_path" || rc=$?
    if [[ "$rc" -ne 0 ]]; then
      log_err "[STEP FAIL] tool=$tool script=${script_path#"$CLI_SETUP_ROOT/"} exit_code=$rc"
      log_err "Inspect full log at: $log_file"
      return "$rc"
    fi
    log_ok "[STEP OK] tool=$tool"

    ver_cmd="${RESOLVED_TOOL_VERSION_CMD[$tool]:-}"
    if [[ -n "$ver_cmd" ]]; then
      ensure_local_bin_in_path
      detected_ver="$(eval "$ver_cmd" 2>/dev/null | sed -n '1p' || true)"
      if [[ -n "$detected_ver" ]]; then
        record_installed_version "$tool" "$detected_ver" "$platform"
        log_ok "Recorded version for $tool: $detected_ver"
      fi
    fi
  done

  printf "\n"
  rc=0
  if [[ "${#targets[@]}" -eq 1 ]]; then
    bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform" --only "${targets[0]}" || rc=$?
  else
    bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform" || rc=$?
  fi
  if [[ "$rc" -ne 0 ]]; then
    log_err "[VERIFY FAIL] verify.sh exited with code $rc"
    return "$rc"
  fi

  printf "\n"
  log_ok "Updated ${#targets[@]} tool(s) on platform '$platform'."
  printf "  Log file : %s\n" "$log_file"
  printf "  Latest   : %s/logs/latest.log\n" "$CLI_SETUP_STATE_DIR"
}
