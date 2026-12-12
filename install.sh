#!/usr/bin/env bash
# ==============================================================================
# install.sh - Main entrypoint for cli-setup
#
# Resolves Common + Platform Override configuration BEFORE installing anything,
# then runs each enabled modular installer idempotently.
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
  --only <tool>       Run only a single tool (e.g., --only gh, --only agy)
  --plan, --dry-run   Preview resolved Common + Platform plan without changes
  --upgrade           Re-run installers to upgrade tools to latest stable
  --force             Force reinstall even if already installed
  --skip-verify       Skip running verify.sh after installation
  -h, --help          Show this help message

Examples:
  bash install.sh --plan
  bash install.sh
  bash install.sh --only gh
  bash install.sh --only agy --upgrade
  bash install.sh --platform cortex --plan
EOF
}

main() {
  local platform_override=""
  local only_tool=""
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

  # 1. Merge Common + Platform Override BEFORE running any install step
  resolve_plan "$platform"
  print_resolved_plan "$platform"

  if [[ "$plan_only" == "1" ]]; then
    printf "\n"
    log_ok "Plan preview complete. No changes were made."
    exit 0
  fi

  # 2. Build final execution list (all resolved tools, or a single --only target)
  local -a run_list=()
  if [[ -n "$only_tool" ]]; then
    if _contains_in_array "$only_tool" ${DISABLED_TOOLS[@]+"${DISABLED_TOOLS[@]}"}; then
      die "Tool '$only_tool' is disabled on platform '$platform' (see platforms/$platform/profile.conf)."
    fi
    if ! _contains_in_array "$only_tool" ${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"}; then
      die "Unknown tool '$only_tool'. Run 'bash install.sh --plan' to list available tools."
    fi
    run_list+=("$only_tool")
  else
    run_list=(${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"})
  fi

  # Export merged APT package list for 00-base.sh
  export CLI_SETUP_APT_PACKAGES="${RESOLVED_APT_PACKAGES[*]:-}"

  # 3. Execute each resolved installer
  local tool script_path ver_cmd detected_ver
  for tool in ${run_list[@]+"${run_list[@]}"}; do
    script_path="${RESOLVED_TOOL_SCRIPT[$tool]:-}"
    [[ -f "$script_path" ]] || die "Installer script not found for '$tool': $script_path"

    log_section "Installing: $tool (policy: ${RESOLVED_TOOL_POLICY[$tool]})"
    bash "$script_path"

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
    if [[ -n "$only_tool" ]]; then
      bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform" --only "$only_tool"
    else
      bash "$CLI_SETUP_ROOT/verify.sh" --platform "$platform"
    fi
  fi

  printf "\n"
  log_ok "cli-setup completed for platform '$platform'."
}

main "$@"
