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
  --shells            Verify Bash and Nushell config loading, env, and PATH parity
  --markdown          Print a Markdown table suitable for docs/compatibility.md
  -h, --help          Show this help message
EOF
}

verify_shells_parity() {
  local platform="$1"
  local arch="$2"
  local rc=0

  log_section "Verifying Bash & Nushell Parity ($platform / $arch)"

  local -a cmds=(gh agy codex claude opencode rustc cargo flutter hx zoxide sk yazi atuin nu zellij zellij-smart)
  if [[ "$platform" == "wsl" ]]; then
    cmds+=(wol-wake zellij-ntfy)
  fi

  # 1. Bash interactive shell check
  log_info "Checking Bash (~/.bashrc + ~/.config/cli-setup/bashrc)..."
  local bash_out bash_err_rc=0
  bash_out="$(
    CLI_SETUP_NO_ZELLIJ=1 bash -ic '
      set -e
      printf "EDITOR=%s\nVISUAL=%s\nGIT_EDITOR=%s\nZO=%s\n" \
        "${EDITOR:-}" "${VISUAL:-}" "${GIT_EDITOR:-}" "${_ZO_DATA_DIR:-}"
      printf "LEAK_GEMINI=%s\nLEAK_OC=%s\n" \
        "${GEMINI_API_KEY:-unset}" "${OPENCODE_API_KEY:-unset}"
      printf "HOOK_ZOXIDE=%s\n" "$(type -t z 2>/dev/null || printf missing)"
      printf "HOOK_ATUIN=%s\n" "$(type -t __atuin_history 2>/dev/null || type -t _atuin_search 2>/dev/null || printf missing)"
      for c in "$@"; do
        printf "CMD:%s=%s\n" "$c" "$(command -v "$c" 2>/dev/null || printf MISSING)"
      done
    ' _ "${cmds[@]}" 2>&1
  )" || bash_err_rc=$?

  if [[ "$bash_err_rc" -ne 0 ]]; then
    log_err "Bash config check failed (exit $bash_err_rc):"
    printf "%s\n" "$bash_out"
    rc=1
  else
    local b_ed b_vis b_git b_zo b_lg b_lo b_hz b_ha
    b_ed="$(printf '%s\n' "$bash_out" | awk -F= '/^EDITOR=/{print $2; exit}')"
    b_vis="$(printf '%s\n' "$bash_out" | awk -F= '/^VISUAL=/{print $2; exit}')"
    b_git="$(printf '%s\n' "$bash_out" | awk -F= '/^GIT_EDITOR=/{print $2; exit}')"
    b_zo="$(printf '%s\n' "$bash_out" | awk -F= '/^ZO=/{print $2; exit}')"
    b_lg="$(printf '%s\n' "$bash_out" | awk -F= '/^LEAK_GEMINI=/{print $2; exit}')"
    b_lo="$(printf '%s\n' "$bash_out" | awk -F= '/^LEAK_OC=/{print $2; exit}')"
    b_hz="$(printf '%s\n' "$bash_out" | awk -F= '/^HOOK_ZOXIDE=/{print $2; exit}')"
    b_ha="$(printf '%s\n' "$bash_out" | awk -F= '/^HOOK_ATUIN=/{print $2; exit}')"

    if [[ "$b_ed" == "hx" && "$b_vis" == "hx" && "$b_git" == "hx" && "$b_zo" == "$HOME/.local/share/zoxide" ]]; then
      log_ok "Bash env OK (EDITOR=$b_ed, VISUAL=$b_vis, GIT_EDITOR=$b_git, _ZO_DATA_DIR=$b_zo)"
    else
      log_err "Bash env mismatch (EDITOR=$b_ed, VISUAL=$b_vis, GIT_EDITOR=$b_git, _ZO_DATA_DIR=$b_zo)"
      rc=1
    fi
    if [[ "$b_hz" == "function" && "$b_ha" == "function" ]]; then
      log_ok "Bash hooks OK (zoxide 'z'=function, atuin=function)"
    else
      log_err "Bash hooks missing (zoxide=$b_hz, atuin=$b_ha)"
      rc=1
    fi
    if [[ "$b_lg" == "unset" && "$b_lo" == "unset" ]]; then
      log_ok "Bash secret isolation OK (GEMINI_API_KEY=unset, OPENCODE_API_KEY=unset)"
    else
      log_warn "Bash has API key env set globally (GEMINI_API_KEY=$b_lg, OPENCODE_API_KEY=$b_lo)"
    fi
  fi

  # 2. Nushell full config check (env.nu + config.nu + ~/.zoxide.nu + ~/.atuin/init.nu)
  log_info "Checking Nushell (~/.config/nushell/config.nu + zoxide + atuin)..."
  if ! command -v nu >/dev/null 2>&1; then
    log_err "Nushell (nu) not found in PATH"
    return 1
  fi

  local nu_cmds_list
  nu_cmds_list="$(printf '"%s" ' "${cmds[@]}")"
  local nu_out nu_err_rc=0
  nu_out="$(
    nu \
      --env-config "$HOME/.config/nushell/env.nu" \
      --config "$HOME/.config/nushell/config.nu" \
      -c "
        print \$\"NU_VER=(version | get version)\"
        print \$\"EDITOR=(\$env.EDITOR? | default '')\"
        print \$\"VISUAL=(\$env.VISUAL? | default '')\"
        print \$\"GIT_EDITOR=(\$env.GIT_EDITOR? | default '')\"
        print \$\"BUF_EDITOR=(\$env.config.buffer_editor? | default '')\"
        print \$\"ZO=(\$env._ZO_DATA_DIR? | default '')\"
        print \$\"LEAK_GEMINI=(\$env.GEMINI_API_KEY? | default 'unset')\"
        print \$\"LEAK_OC=(\$env.OPENCODE_API_KEY? | default 'unset')\"
        let hz = if ((which z | length) > 0) { 'loaded' } else { 'missing' }
        let ha_r = if ((\$env.config.keybindings | where { |k| (\$k.name? | default '') =~ 'atuin' and (\$k.keycode? | default '') == 'char_r' } | length) > 0) { 'ok' } else { 'missing' }
        let ha_u = if ((\$env.config.keybindings | where { |k| (\$k.name? | default '') =~ 'atuin' and (\$k.keycode? | default '') == 'up' } | length) > 0) { 'ok' } else { 'missing' }
        print \$\"HOOK_ZOXIDE=(\$hz)\"
        print \$\"HOOK_ATUIN=ctrl_r:(\$ha_r),up:(\$ha_u)\"
        for c in [${nu_cmds_list}] {
          let p = (which \$c | get -o 0.path | default 'MISSING')
          print \$\"CMD:(\$c)=(\$p)\"
        }
      " 2>&1
  )" || nu_err_rc=$?

  if [[ "$nu_err_rc" -ne 0 ]]; then
    log_err "Nushell config check failed (exit $nu_err_rc):"
    printf "%s\n" "$nu_out"
    rc=1
  else
    local n_ver n_ed n_vis n_git n_buf n_zo n_lg n_lo n_hz n_ha
    n_ver="$(printf '%s\n' "$nu_out" | awk -F= '/^NU_VER=/{print $2; exit}')"
    n_ed="$(printf '%s\n' "$nu_out" | awk -F= '/^EDITOR=/{print $2; exit}')"
    n_vis="$(printf '%s\n' "$nu_out" | awk -F= '/^VISUAL=/{print $2; exit}')"
    n_git="$(printf '%s\n' "$nu_out" | awk -F= '/^GIT_EDITOR=/{print $2; exit}')"
    n_buf="$(printf '%s\n' "$nu_out" | awk -F= '/^BUF_EDITOR=/{print $2; exit}')"
    n_zo="$(printf '%s\n' "$nu_out" | awk -F= '/^ZO=/{print $2; exit}')"
    n_lg="$(printf '%s\n' "$nu_out" | awk -F= '/^LEAK_GEMINI=/{print $2; exit}')"
    n_lo="$(printf '%s\n' "$nu_out" | awk -F= '/^LEAK_OC=/{print $2; exit}')"
    n_hz="$(printf '%s\n' "$nu_out" | awk -F= '/^HOOK_ZOXIDE=/{print $2; exit}')"
    n_ha="$(printf '%s\n' "$nu_out" | awk -F= '/^HOOK_ATUIN=/{print $2; exit}')"

    if [[ "$n_ed" == "hx" && "$n_vis" == "hx" && "$n_git" == "hx" && "$n_buf" == "hx" && "$n_zo" == "$HOME/.local/share/zoxide" ]]; then
      log_ok "Nushell $n_ver env OK (EDITOR=$n_ed, VISUAL=$n_vis, GIT_EDITOR=$n_git, buffer_editor=$n_buf, _ZO_DATA_DIR=$n_zo)"
    else
      log_err "Nushell $n_ver env mismatch (EDITOR=$n_ed, VISUAL=$n_vis, GIT_EDITOR=$n_git, buffer_editor=$n_buf, _ZO_DATA_DIR=$n_zo)"
      rc=1
    fi
    if [[ "$n_hz" == "loaded" && "$n_ha" == "ctrl_r:ok,up:ok" ]]; then
      log_ok "Nushell $n_ver hooks OK (zoxide 'z'=loaded, atuin=$n_ha)"
    else
      log_err "Nushell $n_ver hooks mismatch (zoxide=$n_hz, atuin=$n_ha)"
      rc=1
    fi
    if [[ "$n_lg" == "unset" && "$n_lo" == "unset" ]]; then
      log_ok "Nushell secret isolation OK (GEMINI_API_KEY=unset, OPENCODE_API_KEY=unset)"
    else
      log_warn "Nushell has API key env set globally (GEMINI_API_KEY=$n_lg, OPENCODE_API_KEY=$n_lo)"
    fi
  fi

  # 3. Side-by-side command resolution parity table
  printf "\n  %-15s %-10s %-10s %s\n" "COMMAND" "BASH" "NUSHELL" "PARITY"
  printf "  %-15s %-10s %-10s %s\n" "---------------" "----------" "----------" "----------------"

  local c bp np b_st n_st par
  for c in "${cmds[@]}"; do
    bp="$(printf '%s\n' "$bash_out" | awk -F= -v k="CMD:$c" '$1==k {print $2; exit}')"
    np="$(printf '%s\n' "$nu_out" | awk -F= -v k="CMD:$c" '$1==k {print $2; exit}')"
    [[ -n "$bp" && "$bp" != "MISSING" ]] && b_st="OK" || b_st="MISSING"
    [[ -n "$np" && "$np" != "MISSING" ]] && n_st="OK" || n_st="MISSING"

    if [[ "$b_st" == "OK" && "$n_st" == "OK" && "$bp" == "$np" ]]; then
      par="${_C_GREEN}identical${_C_RESET}"
    elif [[ "$b_st" == "OK" && "$n_st" == "OK" ]]; then
      par="${_C_YELLOW}path differs ($bp vs $np)${_C_RESET}"
      rc=1
    else
      par="${_C_RED}mismatch (bash=$b_st, nu=$n_st)${_C_RESET}"
      rc=1
    fi
    printf "  %-15s %-10s %-10s %b\n" "$c" "$b_st" "$n_st" "$par"
  done

  printf "\n"
  if [[ "$rc" -eq 0 ]]; then
    log_ok "Bash and Nushell parity check PASSED!"
  else
    log_err "Bash and Nushell parity check FAILED."
  fi
  return "$rc"
}

main() {
  local platform_override=""
  local only_tool=""
  local with_tools_csv=""
  local markdown_mode=0
  local shells_mode=0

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
      --shells)
        shells_mode=1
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

  if [[ "$shells_mode" == "1" ]]; then
    verify_shells_parity "$platform" "$arch"
    exit $?
  fi

  # Remember caller's original PATH before adding user-local tool bins for checks
  local orig_path="$PATH"
  local _bin_dir
  for _bin_dir in \
    "$HOME/.local/bin" \
    "$HOME/.cargo/bin" \
    "$HOME/.atuin/bin" \
    "$HOME/.opencode/bin" \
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
