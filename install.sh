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
# shellcheck source=lib/local_config.sh
source "$CLI_SETUP_ROOT/lib/local_config.sh"
# shellcheck source=lib/updater.sh
source "$CLI_SETUP_ROOT/lib/updater.sh"

usage() {
  cat <<'EOF'
Usage: bash install.sh [COMMAND | OPTIONS]

Commands:
  update [tool...]    Check upstream versions for installed tools, show status
                      table, and upgrade only outdated tools
                      (options: --check for read-only, -y/--yes for auto-apply)

Options:
  --platform <name>   Override auto-detected platform (ubuntu | wsl | cortex)
  --only <tool>       Run only a single tool (e.g., --only gh, --only wol)
  --with <tool>       Include an optional platform tool (repeatable, e.g., --with wol)
  --add [target]      Securely add local-only secrets/config interactively
                      (no shell history; targets: list, opencode, zellij-ntfy, wol)
  --check-updates     Shorthand for: bash install.sh update --check
  --plan, --dry-run   Preview resolved Common + Platform plan without changes
  --upgrade           Re-run installers to upgrade tools to latest stable
  --force             Force reinstall even if already installed
  --skip-verify       Skip running verify.sh after installation
  -h, --help          Show this help message

Examples:
  bash install.sh --plan
  bash install.sh
  bash install.sh update
  bash install.sh update --check
  bash install.sh update flutter
  bash install.sh --add list
  bash install.sh --add opencode
  bash install.sh --only agy --upgrade
  bash install.sh --platform cortex --plan
EOF
}

print_next_steps() {
  local platform="$1"
  local log_file="$2"
  local only_tool="${3:-}"
  shift 3
  local -a executed_tools=("$@")
  local -a pending=()
  local -a notes=()

  # --- 1. Pending logins & local-only configurations (shown ONLY if not yet configured) ---
  if _contains_in_array "gh" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v gh >/dev/null 2>&1; then
    if command -v gh >/dev/null 2>&1 && ! gh auth status >/dev/null 2>&1; then
      pending+=("gh auth login                     # Authenticate GitHub CLI (avoids API rate limits)")
    fi
  fi

  if _contains_in_array "agy" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v agy >/dev/null 2>&1; then
    if [[ ! -d "$HOME/.gemini/antigravity-cli" ]]; then
      pending+=("agy                               # Complete first-time Antigravity CLI login")
    fi
  fi

  if _contains_in_array "codex" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v codex >/dev/null 2>&1; then
    if [[ ! -f "$HOME/.codex/auth.json" ]]; then
      pending+=("codex login                       # Authenticate Codex CLI (SSH: 'codex login --device-auth')")
    fi
  fi

  if _contains_in_array "claude" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v claude >/dev/null 2>&1; then
    if [[ ! -f "$HOME/.claude/.credentials.json" && ! -f "$HOME/.claude.json" ]]; then
      pending+=("claude                            # Launch Claude Code CLI and complete first-time login")
    fi
  fi

  if _contains_in_array "atuin" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v atuin >/dev/null 2>&1; then
    if [[ ! -f "$HOME/.local/share/atuin/session" && ! -f "$HOME/.local/share/atuin/key" ]]; then
      pending+=("atuin login -u <user> && atuin sync   # Sync shell history (optional: 'atuin import auto')")
    fi
  fi

  if [[ "$platform" == "ubuntu" && "$only_tool" == "korean-input" ]]; then
    pending+=("Log out & log back in once if Hangul key does not trigger immediately in desktop session")
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "wsl-network" ${executed_tools[@]+"${executed_tools[@]}"}; then
    local wsl_net_mode=""
    if command -v wslinfo >/dev/null 2>&1; then
      wsl_net_mode="$(wslinfo --networking-mode 2>/dev/null | tr -d '\r\n' || true)"
    fi
    if [[ "$wsl_net_mode" != "mirrored" ]]; then
      pending+=("wsl --shutdown                    # Run in Windows PowerShell once to activate mirrored networking")
    fi
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "zellij" ${executed_tools[@]+"${executed_tools[@]}"}; then
    local z_tokens=""
    if command -v zellij >/dev/null 2>&1; then
      z_tokens="$(zellij web --list-tokens 2>/dev/null || true)"
    fi
    if [[ -z "$z_tokens" ]] || printf '%s' "$z_tokens" | grep -qi 'no tokens'; then
      pending+=("zellij web --create-token         # Create Zellij Web login token (:8082)")
    fi
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "ntfy-server" ${executed_tools[@]+"${executed_tools[@]}"}; then
    if ! grep -Fq "NTFY_TOKEN=" "$HOME/.config/cli-setup/zellij-ntfy.env" 2>/dev/null; then
      pending+=("sudo ntfy user add --role=admin <user> && sudo ntfy token add <user>  # Create ntfy account & token (:2586)")
    fi
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "zellij-ntfy" ${executed_tools[@]+"${executed_tools[@]}"}; then
    if [[ ! -f "$HOME/.config/cli-setup/zellij-ntfy.env" ]] \
      || ! grep -Fq "NTFY_TOKEN=" "$HOME/.config/cli-setup/zellij-ntfy.env" 2>/dev/null; then
      pending+=("bash install.sh --add zellij-ntfy # Register ntfy URL/token & Zellij Web URL (hidden prompt)")
    fi
  fi

  if [[ "$platform" == "wsl" ]] \
    && _contains_in_array "wol" ${executed_tools[@]+"${executed_tools[@]}"}; then
    if [[ ! -f "$HOME/.config/cli-setup/wol-hosts.conf" ]] \
      || ! grep -Eqv '^[[:space:]]*(#|$)' "$HOME/.config/cli-setup/wol-hosts.conf" 2>/dev/null; then
      pending+=("bash install.sh --add wol         # Register a LAN PC (MAC/broadcast IP) locally without history")
    fi
  fi

  if _contains_in_array "opencode" ${executed_tools[@]+"${executed_tools[@]}"} \
    || command -v opencode >/dev/null 2>&1; then
    if [[ ! -f "$HOME/.local/share/opencode/auth.json" && ! -f "$HOME/.local/share/opencode/opencode.db" ]]; then
      pending+=("opencode auth login               # Authenticate OpenCode CLI (or: bash install.sh --add opencode)")
    fi
  fi

  # Compact contextual notes (only when explicitly installing network-facing modules)
  if [[ "$platform" == "wsl" ]]; then
    case "$only_tool" in
      ssh|zellij|ntfy-server)
        notes+=("Windows external access: allow TCP port in Hyper-V Firewall (New-NetFirewallHyperVRule) & enable WebSocket on reverse proxy.")
        ;;
    esac
  fi

  log_section "Next Steps"

  printf "  Pending Setup:\n"
  if [[ "${#pending[@]}" -eq 0 ]]; then
    printf "    %b[OK]%b All logins and local configs are already configured.\n" "${_C_GREEN}" "${_C_RESET}"
  else
    local idx=1
    local item
    for item in "${pending[@]}"; do
      printf "    %d. %s\n" "$idx" "$item"
      idx=$((idx + 1))
    done
  fi

  printf "\n  Quick Commands:\n"
  printf "    %-32s %s\n" "source ~/.bashrc" "Apply updated PATH & shell integration"
  printf "    %-32s %s\n" "bash install.sh update" "Check & upgrade outdated tools"
  printf "    %-32s %s\n" "bash install.sh --add list" "Manage local API keys / tokens / WoL hosts"
  if [[ "$only_tool" == "flutter" ]]; then
    printf "    %-32s %s\n" "flutter doctor" "Verify Flutter SDK, Web & Linux toolchains"
  fi

  if [[ "${#notes[@]}" -gt 0 ]]; then
    printf "\n  Notes:\n"
    local note
    for note in "${notes[@]}"; do
      printf "    - %s\n" "$note"
    done
  fi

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
  print_next_steps "$platform" "$log_file" "$only_tool" ${run_list[@]+"${run_list[@]}"}
}

main() {
  local orig_args="$*"
  local platform_override=""
  local only_tool=""
  local add_mode=0
  local add_target=""
  local update_mode=0
  local update_check_only=0
  local update_auto_yes=0
  local -a update_targets=()
  local -a with_tools=()
  local plan_only=0
  local skip_verify=0

  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      update|--update)
        update_mode=1
        shift
        ;;
      --check-updates)
        update_mode=1
        update_check_only=1
        shift
        ;;
      --check)
        update_check_only=1
        shift
        ;;
      -y|--yes)
        update_auto_yes=1
        shift
        ;;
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
      --add)
        add_mode=1
        if [[ "$#" -ge 2 && "$2" != -* ]]; then
          add_target="$2"
          shift 2
        else
          add_target="list"
          shift
        fi
        ;;
      --add=*)
        add_mode=1
        add_target="${1#*=}"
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
        if [[ "$update_mode" == "1" && "$1" != -* ]]; then
          update_targets+=("$1")
          shift
        else
          die "Unknown option: $1 (use --help for usage)"
        fi
        ;;
    esac
  done

  if [[ "$add_mode" == "1" ]]; then
    run_add_local_config "$add_target"
    exit 0
  fi

  if [[ -n "$platform_override" ]]; then
    export CLI_SETUP_PLATFORM="$platform_override"
  fi

  local platform
  platform="$(detect_platform)"
  export CLI_SETUP_PLATFORM="$platform"

  if [[ "$update_mode" == "1" ]]; then
    if [[ -n "$only_tool" ]]; then
      update_targets+=("$only_tool")
    fi
    run_update_workflow "$platform" "$update_check_only" "$update_auto_yes" ${update_targets[@]+"${update_targets[@]}"}
    exit 0
  fi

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
