#!/usr/bin/env bash
# ==============================================================================
# install.sh - Main entrypoint for cli-setup
#
# Resolves Common + Platform Override configuration BEFORE installing anything,
# then runs each enabled modular installer idempotently with full run logging.
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CLI_SETUP_ROOT
export CLI_SETUP_RUN_TIMESTAMP="${CLI_SETUP_RUN_TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"

# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"
# shellcheck source=lib/resolver.sh
source "$CLI_SETUP_ROOT/lib/resolver.sh"

usage() {
  cat <<'EOF'
Usage: bash install.sh [OPTIONS]

Options:
  --platform <name>   Override auto-detected platform (ubuntu | wsl | cortex)
  --only <tool>       Run only a single tool (e.g., --only gh, --only wol)
  --with <tool>       Include an optional platform tool (repeatable, e.g., --with wol)
  --plan, --dry-run   Preview resolved Common + Platform plan without changes
  --upgrade           Re-run installers to upgrade tools to latest stable
  --force             Force reinstall even if already installed
  --skip-verify       Skip running verify.sh after installation
  -h, --help          Show this help message

Examples:
  bash install.sh --plan
  bash install.sh
  bash install.sh --with wol
  bash install.sh --only wol
  bash install.sh --only agy --upgrade
  bash install.sh --platform cortex --plan
EOF
}

print_next_steps() {
  local platform="$1"
  local log_file="$2"
  shift 2
  local -a executed_tools=("$@")
  local -a steps=()

  steps+=("source ~/.bashrc   # Apply updated PATH and shell integration to current shell")

  if _contains_in_array "gh" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v gh >/dev/null 2>&1; then
    if command -v gh >/dev/null 2>&1 && ! gh auth status >/dev/null 2>&1; then
      steps+=("gh auth login                         # Authenticate GitHub CLI (also avoids GitHub API rate limits)")
    fi
  fi

  if _contains_in_array "agy" ${executed_tools[@]+"${executed_tools[@]}"} \
    || { command -v agy >/dev/null 2>&1 && [[ ! -d "$HOME/.gemini/antigravity-cli" ]]; }; then
    steps+=("agy                                   # Launch Antigravity CLI and complete first-time login if needed")
  fi

  if _contains_in_array "codex" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v codex >/dev/null 2>&1; then
    if [[ ! -f "$HOME/.codex/auth.json" ]]; then
      steps+=("codex login                           # Authenticate OpenAI Codex CLI (SSH: 'codex login --device-auth')")
    fi
  fi

  if _contains_in_array "atuin" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v atuin >/dev/null 2>&1; then
    steps+=("atuin login -u <user> && atuin sync   # Sync history with Atuin server (optional: 'atuin import auto'; self-hosted: set sync_address in ~/.config/atuin/config.toml)")
  fi

  if _contains_in_array "flutter" ${executed_tools[@]+"${executed_tools[@]}"}; then
    steps+=("flutter doctor                        # Verify Flutter SDK, Android, Web (Chrome), and Linux toolchains")
  fi

  if [[ "$platform" == "ubuntu" ]] \
    && _contains_in_array "korean-input" ${executed_tools[@]+"${executed_tools[@]}"}; then
    steps+=("Log out & log back in (or reboot) once if Hangul key does not trigger immediately in desktop session")
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "ssh" ${executed_tools[@]+"${executed_tools[@]}"}; then
    steps+=("Allow your SSH TCP port in Windows Hyper-V Firewall (New-NetFirewallHyperVRule) & router port forwarding for external access")
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "wsl-network" ${executed_tools[@]+"${executed_tools[@]}"}; then
    local wsl_net_mode=""
    if command -v wslinfo >/dev/null 2>&1; then
      wsl_net_mode="$(wslinfo --networking-mode 2>/dev/null | tr -d '\r\n' || true)"
    fi
    if [[ "$wsl_net_mode" != "mirrored" ]]; then
      steps+=("wsl --shutdown                        # Run in Windows PowerShell/CMD once, then reopen WSL to activate mirrored networking")
    fi
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "zellij" ${executed_tools[@]+"${executed_tools[@]}"}; then
    steps+=("zellij web --create-token             # Create a login token for Zellij Web (:8082; allow TCP 8082 in Windows Hyper-V firewall & enable WebSocket on reverse proxy)")
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "ntfy-server" ${executed_tools[@]+"${executed_tools[@]}"}; then
    steps+=("sudo ntfy user add --role=admin <user> && sudo ntfy token add <user>  # Create self-hosted ntfy account/token (:2586; allow TCP 2586 in Hyper-V firewall & proxy WebSocket)")
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "zellij-ntfy" ${executed_tools[@]+"${executed_tools[@]}"}; then
    if [[ ! -f "$HOME/.config/cli-setup/zellij-ntfy.env" ]]; then
      steps+=("Create ~/.config/cli-setup/zellij-ntfy.env (NTFY_BASE_URL, NTFY_URL=http://127.0.0.1:2586/zellij, NTFY_TOKEN, ZELLIJ_WEB_URL) & restart zellij-ntfy.service")
    elif ! grep -Fq "NTFY_TOKEN=" "$HOME/.config/cli-setup/zellij-ntfy.env" 2>/dev/null; then
      steps+=("Switch ~/.config/cli-setup/zellij-ntfy.env to local ntfy (NTFY_URL=http://127.0.0.1:2586/zellij + NTFY_TOKEN + NTFY_BASE_URL) & restart zellij-ntfy.service for Markdown + two-way reply")
    fi
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "wol" ${executed_tools[@]+"${executed_tools[@]}"}; then
    if [[ ! -f "$HOME/.config/cli-setup/wol-hosts.conf" ]]; then
      steps+=("wol-wake --add <name> <mac> <broadcast_ip>  # Register a LAN PC locally (never committed to Git), then wake with: wol-wake <name>")
    fi
  fi

  log_section "Next Steps (Manual Follow-up)"
  local idx=1
  local item
  for item in "${steps[@]}"; do
    printf "  %d. %s\n" "$idx" "$item"
    idx=$((idx + 1))
  done

  if [[ -n "$log_file" ]]; then
    printf "\n  Log file : %s\n" "$log_file"
    printf "  Latest   : %s/logs/latest.log\n" "$CLI_SETUP_STATE_DIR"
  fi
}

run_install_pipeline() {
  local platform="$1"
  local only_tool="$2"
  local with_tools_csv="$3"
  local skip_verify="$4"
  local log_file="$5"

  # 1. Merge Common + Platform Override BEFORE running any install step
  resolve_plan "$platform"
  print_resolved_plan "$platform"

  # 2. Build final execution list (all resolved tools + --with optionals, or a single --only target)
  local -a run_list=()
  local -a extra_with=()
  if [[ -n "$with_tools_csv" ]]; then
    IFS=',' read -r -a extra_with <<< "$with_tools_csv"
  fi

  if [[ -n "$only_tool" ]]; then
    if _contains_in_array "$only_tool" ${DISABLED_TOOLS[@]+"${DISABLED_TOOLS[@]}"}; then
      die "Tool '$only_tool' is disabled on platform '$platform' (see platforms/$platform/profile.conf)."
    fi
    if ! _contains_in_array "$only_tool" ${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"} \
      && ! _contains_in_array "$only_tool" ${OPTIONAL_TOOLS[@]+"${OPTIONAL_TOOLS[@]}"}; then
      die "Unknown tool '$only_tool'. Run 'bash install.sh --plan' to list available tools."
    fi
    run_list+=("$only_tool")
  else
    run_list=(${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"})
    local w
    for w in ${extra_with[@]+"${extra_with[@]}"}; do
      [[ -z "$w" ]] && continue
      if _contains_in_array "$w" ${DISABLED_TOOLS[@]+"${DISABLED_TOOLS[@]}"}; then
        die "Tool '$w' is disabled on platform '$platform' (see platforms/$platform/profile.conf)."
      fi
      if ! _contains_in_array "$w" ${OPTIONAL_TOOLS[@]+"${OPTIONAL_TOOLS[@]}"} \
        && ! _contains_in_array "$w" ${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"}; then
        die "Unknown optional tool '$w'. Run 'bash install.sh --plan' to list available tools."
      fi
      if ! _contains_in_array "$w" ${run_list[@]+"${run_list[@]}"}; then
        run_list+=("$w")
      fi
    done
  fi

  # Export merged APT package list for 00-base.sh
  export CLI_SETUP_APT_PACKAGES="${RESOLVED_APT_PACKAGES[*]:-}"

  # 3. Execute each resolved installer with step-level status tracking
  local tool script_path ver_cmd detected_ver rc
  for tool in ${run_list[@]+"${run_list[@]}"}; do
    script_path="${RESOLVED_TOOL_SCRIPT[$tool]:-}"
    [[ -f "$script_path" ]] || die "Installer script not found for '$tool': $script_path"

    log_section "Installing: $tool (policy: ${RESOLVED_TOOL_POLICY[$tool]})"
    log_info "[STEP START] tool=$tool script=${script_path#"$CLI_SETUP_ROOT/"} time=$(date '+%Y-%m-%d %H:%M:%S')"

    rc=0
    bash "$script_path" || rc=$?
    if [[ "$rc" -ne 0 ]]; then
      log_err "[STEP FAIL] tool=$tool script=${script_path#"$CLI_SETUP_ROOT/"} exit_code=$rc"
      log_err "Inspect full log at: $log_file"
      return "$rc"
    fi
    log_ok "[STEP OK] tool=$tool"

    # Record installed version if version command is declared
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

  # 4. Run post-install verification
  if [[ "$skip_verify" == "0" ]]; then
    printf "\n"
    rc=0
    if [[ -n "$only_tool" ]]; then
      bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform" --only "$only_tool" || rc=$?
    elif [[ -n "$with_tools_csv" ]]; then
      bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform" --with "$with_tools_csv" || rc=$?
    else
      bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform" || rc=$?
    fi
    if [[ "$rc" -ne 0 ]]; then
      log_err "[VERIFY FAIL] verify.sh exited with code $rc"
      log_err "Inspect full log at: $log_file"
      return "$rc"
    fi
  fi

  printf "\n"
  log_ok "cli-setup completed for platform '$platform'."
  print_next_steps "$platform" "$log_file" ${run_list[@]+"${run_list[@]}"}
}

main() {
  local orig_args="$*"
  local platform_override=""
  local only_tool=""
  local -a with_tools=()
  local plan_only=0
  local skip_verify=0

  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --platform)
        [[ "$#" -ge 2 ]] || die "--platform requires a value (ubuntu | wsl | cortex)"
        platform_override="$2"
        shift 2
        ;;
      --platform=*)
        platform_override="${1#*=}"
        shift
        ;;
      --only)
        [[ "$#" -ge 2 ]] || die "--only requires a tool name"
        only_tool="$2"
        shift 2
        ;;
      --only=*)
        only_tool="${1#*=}"
        shift
        ;;
      --with)
        [[ "$#" -ge 2 ]] || die "--with requires a tool name (e.g., --with wol)"
        with_tools+=("$2")
        shift 2
        ;;
      --with=*)
        with_tools+=("${1#*=}")
        shift
        ;;
      --plan|--dry-run)
        plan_only=1
        export CLI_SETUP_DRY_RUN=1
        shift
        ;;
      --upgrade)
        export CLI_SETUP_UPGRADE=1
        shift
        ;;
      --force)
        export CLI_SETUP_FORCE=1
        shift
        ;;
      --skip-verify)
        skip_verify=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown option: $1 (use --help for usage)"
        ;;
    esac
  done

  if [[ -n "$platform_override" ]]; then
    export CLI_SETUP_PLATFORM="$platform_override"
  fi

  local platform
  platform="$(detect_platform)"
  export CLI_SETUP_PLATFORM="$platform"

  if [[ "$plan_only" == "1" ]]; then
    resolve_plan "$platform"
    print_resolved_plan "$platform"
    printf "\n"
    log_ok "Plan preview complete. No changes were made."
    exit 0
  fi

  # Authenticate sudo once up front and keep it alive during long downloads
  _CLI_SETUP_SUDO_KEEPALIVE_PID=""
  if [[ "${EUID:-$(id -u)}" -ne 0 ]] && command -v sudo >/dev/null 2>&1; then
    log_info "Authenticating sudo once for this session..."
    sudo -v
    (
      while true; do
        sleep 50
        sudo -n true 2>/dev/null || exit 0
      done
    ) </dev/null >/dev/null 2>&1 &
    _CLI_SETUP_SUDO_KEEPALIVE_PID=$!
    trap '[[ -n "${_CLI_SETUP_SUDO_KEEPALIVE_PID:-}" ]] && kill "$_CLI_SETUP_SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT
  fi

  local log_dir="$CLI_SETUP_STATE_DIR/logs"
  mkdir -p "$log_dir"
  local log_suffix=""
  if [[ -n "$only_tool" ]]; then
    log_suffix="-${only_tool}"
  fi
  local log_file="$log_dir/install-${CLI_SETUP_RUN_TIMESTAMP}${log_suffix}.log"
  ln -sfn "$log_file" "$log_dir/latest.log"
  export CLI_SETUP_LOG_FILE="$log_file"

  {
    printf "=== cli-setup run log ===\n"
    printf "Timestamp : %s\n" "$(date '+%Y-%m-%d %H:%M:%S %Z')"
    printf "Platform  : %s\n" "$platform"
    printf "Args      : %s\n" "${orig_args:-<none>}"
    printf "Log file  : %s\n" "$log_file"
    printf "=========================\n"
  } > "$log_file"

  local with_tools_csv=""
  if [[ "${#with_tools[@]}" -gt 0 ]]; then
    local IFS=','
    with_tools_csv="${with_tools[*]}"
  fi

  run_install_pipeline "$platform" "$only_tool" "$with_tools_csv" "$skip_verify" "$log_file" 2>&1 | tee -a "$log_file"
}

main "$@"
