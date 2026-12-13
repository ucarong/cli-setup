#!/usr/bin/env bash
# ==============================================================================
# verify.sh - Post-install validation & version report for cli-setup
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CLI_SETUP_ROOT

# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"
# shellcheck source=lib/resolver.sh
source "$CLI_SETUP_ROOT/lib/resolver.sh"

usage() {
  cat <<'EOF'
Usage: bash verify.sh [OPTIONS]

Options:
  --platform <name>   Override auto-detected platform (ubuntu | wsl | cortex)
  --only <tool>       Verify only a single tool (including optional tools)
  --with <tools>      Also verify comma-separated optional tools (e.g., --with wol)
  --markdown          Print a Markdown table suitable for docs/compatibility.md
  -h, --help          Show this help message
EOF
}

main() {
  local platform_override=""
  local only_tool=""
  local with_tools_csv=""
  local markdown_mode=0

  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --platform)
        [[ "$#" -ge 2 ]] || die "--platform requires a value"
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
        [[ "$#" -ge 2 ]] || die "--with requires a tool name"
        with_tools_csv="${with_tools_csv:+$with_tools_csv,}$2"
        shift 2
        ;;
      --with=*)
        with_tools_csv="${with_tools_csv:+$with_tools_csv,}${1#*=}"
        shift
        ;;
      --markdown)
        markdown_mode=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown option: $1"
        ;;
    esac
  done

  if [[ -n "$platform_override" ]]; then
    export CLI_SETUP_PLATFORM="$platform_override"
  fi

  local platform arch
  platform="$(detect_platform)"
  arch="$(detect_arch)"

  # Remember caller's original PATH before adding user-local tool bins for checks
  local orig_path="$PATH"
  local _bin_dir
  for _bin_dir in \
    "$HOME/.local/bin" \
    "$HOME/.cargo/bin" \
    "$HOME/.atuin/bin" \
    "$HOME/development/flutter/bin" \
    "$HOME/Android/Sdk/cmdline-tools/latest/bin" \
    "$HOME/Android/Sdk/platform-tools"; do
    if [[ -d "$_bin_dir" ]] && [[ ":$PATH:" != *":$_bin_dir:"* ]]; then
      export PATH="$_bin_dir:$PATH"
    fi
  done

  resolve_plan "$platform"

  local -a check_list=()
  if [[ -n "$only_tool" ]]; then
    if ! _contains_in_array "$only_tool" ${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"} \
      && ! _contains_in_array "$only_tool" ${OPTIONAL_TOOLS[@]+"${OPTIONAL_TOOLS[@]}"}; then
      die "Tool '$only_tool' is not in the active or optional plan for '$platform'."
    fi
    check_list+=("$only_tool")
  else
    check_list=(${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"})
    if [[ -n "$with_tools_csv" ]]; then
      local -a extra_with=()
      local w
      IFS=',' read -r -a extra_with <<< "$with_tools_csv"
      for w in ${extra_with[@]+"${extra_with[@]}"}; do
        [[ -z "$w" ]] && continue
        if _contains_in_array "$w" ${OPTIONAL_TOOLS[@]+"${OPTIONAL_TOOLS[@]}"} \
          && ! _contains_in_array "$w" ${check_list[@]+"${check_list[@]}"}; then
          check_list+=("$w")
        fi
      done
    fi
  fi

  local passed=0
  local failed=0
  local skipped=0

  if [[ "$markdown_mode" == "1" ]]; then
    printf "### Verification Snapshot (%s)\n\n" "$(date +%Y-%m-%d)"
    printf -- "- **Platform**: \`%s\` (\`%s\`)\n" "$platform" "$arch"
    printf -- "- **OS**: %s\n\n" "$(detect_os_name)"
    printf "| Tool | Policy | Status | Version |\n"
    printf "| :--- | :--- | :--- | :--- |\n"
  else
    log_section "Verifying cli-setup ($platform / $arch)"
    printf "  OS   : %s\n" "$(detect_os_name)"
    printf "  Date : %s\n\n" "$(date '+%Y-%m-%d %H:%M:%S')"
  fi

  local tool check_cmd ver_cmd version status
  for tool in ${check_list[@]+"${check_list[@]}"}; do
    check_cmd="${RESOLVED_TOOL_CHECK_CMD[$tool]:-}"
    ver_cmd="${RESOLVED_TOOL_VERSION_CMD[$tool]:-}"
    version="-"

    if [[ -z "$check_cmd" ]]; then
      status="SKIP"
      skipped=$((skipped + 1))
    elif eval "$check_cmd" >/dev/null 2>&1; then
      status="OK"
      passed=$((passed + 1))
      if [[ -n "$ver_cmd" ]]; then
        version="$(eval "$ver_cmd" 2>/dev/null | sed -n '1p' || printf 'installed')"
      else
        version="installed"
      fi
    else
      status="FAIL"
      failed=$((failed + 1))
    fi

    if [[ "$markdown_mode" == "1" ]]; then
      printf "| \`%s\` | \`%s\` | %s | %s |\n" "$tool" "${RESOLVED_TOOL_POLICY[$tool]}" "$status" "$version"
    else
      case "$status" in
        OK)   log_ok   "$(printf '%-14s %s' "$tool" "$version")" ;;
        SKIP) log_info "$(printf '%-14s (no check command)' "$tool")" ;;
        FAIL) log_err  "$(printf '%-14s NOT FOUND (check: %s)' "$tool" "$check_cmd")" ;;
      esac
    fi
  done

  if [[ "$markdown_mode" == "0" ]]; then
    printf "\n"
    # Check caller's original PATH health for ~/.local/bin
    if [[ ":$orig_path:" == *":$HOME/.local/bin:"* ]]; then
      log_ok "PATH includes ~/.local/bin"
    else
      log_warn "PATH does not include ~/.local/bin (run: source ~/.bashrc)"
    fi

    printf "\n"
    log_info "Summary: $passed passed, $failed failed, $skipped skipped"
  fi

  if [[ "$failed" -gt 0 ]]; then
    exit 1
  fi
}

main "$@"
