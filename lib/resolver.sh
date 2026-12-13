#!/usr/bin/env bash
# ==============================================================================
# lib/resolver.sh - Common + Platform Override merge engine (.dtsi / .dts model)
#
# Resolves the final tool list and APT package list BEFORE running any install
# step. Supports four explicit platform policies:
#   - inherit  : use common script/config as-is (default)
#   - override : replace common script with a platform-specific script
#   - disable  : exclude an unsupported tool before installation
#   - append   : add a platform-only tool to the execution plan
# ==============================================================================

if [[ -n "${_CLI_SETUP_RESOLVER_LOADED:-}" ]]; then
  return 0
fi
_CLI_SETUP_RESOLVER_LOADED=1

# shellcheck source=lib/core.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/core.sh"

# Resolved outputs populated by resolve_plan <platform>
RESOLVED_TOOLS=()
DISABLED_TOOLS=()
OPTIONAL_TOOLS=()
RESOLVED_APT_PACKAGES=()

declare -A RESOLVED_TOOL_SCRIPT=()
declare -A RESOLVED_TOOL_POLICY=()
declare -A RESOLVED_TOOL_CHECK_CMD=()
declare -A RESOLVED_TOOL_VERSION_CMD=()

_contains_in_array() {
  local needle="$1"
  shift
  local item
  for item in "$@"; do
    if [[ "$item" == "$needle" ]]; then
      return 0
    fi
  done
  return 1
}

resolve_plan() {
  local platform="$1"
  validate_platform "$platform"

  RESOLVED_TOOLS=()
  DISABLED_TOOLS=()
  OPTIONAL_TOOLS=()
  RESOLVED_APT_PACKAGES=()
  RESOLVED_TOOL_SCRIPT=()
  RESOLVED_TOOL_POLICY=()
  RESOLVED_TOOL_CHECK_CMD=()
  RESOLVED_TOOL_VERSION_CMD=()

  local common_tools_file="$CLI_SETUP_ROOT/common/packages/tools.conf"
  local platform_profile="$CLI_SETUP_ROOT/platforms/$platform/profile.conf"

  [[ -f "$common_tools_file" ]] || die "Missing common tools manifest: $common_tools_file"

  # --- Phase 1: Load Common tool declarations (like .dtsi) ---
  # Format: <tool_id>|<script_rel_path>|<check_cmd>|<version_cmd>
  local ordered_tools=()
  local raw_line line tool_id script_rel check_cmd version_cmd
  while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
    line="$(trim_line "$raw_line")"
    [[ -z "$line" ]] && continue

    IFS='|' read -r tool_id script_rel check_cmd version_cmd <<< "$line"
    tool_id="$(trim_line "${tool_id:-}")"
    script_rel="$(trim_line "${script_rel:-}")"
    check_cmd="$(trim_line "${check_cmd:-}")"
    version_cmd="$(trim_line "${version_cmd:-}")"

    [[ -z "$tool_id" || -z "$script_rel" ]] && die "Invalid line in $common_tools_file: $raw_line"

    ordered_tools+=("$tool_id")
    RESOLVED_TOOL_SCRIPT["$tool_id"]="$CLI_SETUP_ROOT/$script_rel"
    RESOLVED_TOOL_POLICY["$tool_id"]="inherit"
    RESOLVED_TOOL_CHECK_CMD["$tool_id"]="$check_cmd"
    RESOLVED_TOOL_VERSION_CMD["$tool_id"]="$version_cmd"
  done < "$common_tools_file"

  # --- Phase 2: Merge Platform Overrides BEFORE execution (like .dts) ---
  # Format in platforms/<platform>/profile.conf:
  #   inherit  | <tool_id>
  #   disable  | <tool_id>
  #   override | <tool_id> | <script_rel_path> | [check_cmd] | [version_cmd]
  #   append   | <tool_id> | <script_rel_path> | <check_cmd> | <version_cmd>
  #   optional | <tool_id> | <script_rel_path> | <check_cmd> | <version_cmd>
  local -A disabled_map=()
  local -A optional_map=()
  if [[ -f "$platform_profile" ]]; then
    local policy p_tool p_script p_check p_ver
    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
      line="$(trim_line "$raw_line")"
      [[ -z "$line" ]] && continue

      IFS='|' read -r policy p_tool p_script p_check p_ver <<< "$line"
      policy="$(trim_line "${policy:-}")"
      p_tool="$(trim_line "${p_tool:-}")"
      p_script="$(trim_line "${p_script:-}")"
      p_check="$(trim_line "${p_check:-}")"
      p_ver="$(trim_line "${p_ver:-}")"

      case "$policy" in
        inherit)
          [[ -z "$p_tool" ]] && die "Invalid 'inherit' directive in $platform_profile"
          if ! _contains_in_array "$p_tool" ${ordered_tools[@]+"${ordered_tools[@]}"}; then
            die "Cannot inherit unknown tool '$p_tool' in $platform_profile (not found in common/packages/tools.conf)"
          fi
          disabled_map["$p_tool"]=0
          RESOLVED_TOOL_POLICY["$p_tool"]="inherit"
          ;;
        disable)
          [[ -z "$p_tool" ]] && die "Invalid 'disable' directive in $platform_profile"
          disabled_map["$p_tool"]=1
          RESOLVED_TOOL_POLICY["$p_tool"]="disable"
          ;;
        override)
          [[ -z "$p_tool" || -z "$p_script" ]] && die "Invalid 'override' directive in $platform_profile"
          disabled_map["$p_tool"]=0
          if ! _contains_in_array "$p_tool" ${ordered_tools[@]+"${ordered_tools[@]}"}; then
            ordered_tools+=("$p_tool")
          fi
          RESOLVED_TOOL_SCRIPT["$p_tool"]="$CLI_SETUP_ROOT/$p_script"
          RESOLVED_TOOL_POLICY["$p_tool"]="override"
          [[ -n "$p_check" ]] && RESOLVED_TOOL_CHECK_CMD["$p_tool"]="$p_check"
          [[ -n "$p_ver" ]] && RESOLVED_TOOL_VERSION_CMD["$p_tool"]="$p_ver"
          ;;
        append)
          [[ -z "$p_tool" || -z "$p_script" ]] && die "Invalid 'append' directive in $platform_profile"
          disabled_map["$p_tool"]=0
          optional_map["$p_tool"]=0
          if ! _contains_in_array "$p_tool" ${ordered_tools[@]+"${ordered_tools[@]}"}; then
            ordered_tools+=("$p_tool")
          fi
          RESOLVED_TOOL_SCRIPT["$p_tool"]="$CLI_SETUP_ROOT/$p_script"
          RESOLVED_TOOL_POLICY["$p_tool"]="append"
          RESOLVED_TOOL_CHECK_CMD["$p_tool"]="$p_check"
          RESOLVED_TOOL_VERSION_CMD["$p_tool"]="$p_ver"
          ;;
        optional)
          [[ -z "$p_tool" || -z "$p_script" ]] && die "Invalid 'optional' directive in $platform_profile"
          disabled_map["$p_tool"]=0
          optional_map["$p_tool"]=1
          if ! _contains_in_array "$p_tool" ${ordered_tools[@]+"${ordered_tools[@]}"}; then
            ordered_tools+=("$p_tool")
          fi
          RESOLVED_TOOL_SCRIPT["$p_tool"]="$CLI_SETUP_ROOT/$p_script"
          RESOLVED_TOOL_POLICY["$p_tool"]="optional"
          RESOLVED_TOOL_CHECK_CMD["$p_tool"]="$p_check"
          RESOLVED_TOOL_VERSION_CMD["$p_tool"]="$p_ver"
          ;;
        *)
          die "Unknown policy '$policy' in $platform_profile (expected: inherit|override|disable|append|optional)"
          ;;
      esac
    done < "$platform_profile"
  fi

  # Finalize enabled vs optional vs disabled tool lists in declaration order
  local t
  for t in ${ordered_tools[@]+"${ordered_tools[@]}"}; do
    if [[ "${disabled_map[$t]:-0}" == "1" ]]; then
      DISABLED_TOOLS+=("$t")
    elif [[ "${optional_map[$t]:-0}" == "1" ]]; then
      OPTIONAL_TOOLS+=("$t")
    else
      RESOLVED_TOOLS+=("$t")
    fi
  done

  # --- Phase 3: Merge APT base packages (common + platform overrides) ---
  resolve_apt_packages "$platform"
}

resolve_apt_packages() {
  local platform="$1"
  RESOLVED_APT_PACKAGES=()

  local common_apt="$CLI_SETUP_ROOT/common/packages/apt-base.txt"
  local platform_apt="$CLI_SETUP_ROOT/platforms/$platform/packages.conf"
  local -a pkgs=()
  local -A removed=()

  local raw_line line
  if [[ -f "$common_apt" ]]; then
    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
      line="$(trim_line "$raw_line")"
      [[ -z "$line" ]] && continue
      pkgs+=("$line")
    done < "$common_apt"
  fi

  if [[ -f "$platform_apt" ]]; then
    local op pkg
    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
      line="$(trim_line "$raw_line")"
      [[ -z "$line" ]] && continue
      op="${line:0:1}"
      pkg="$(trim_line "${line:1}")"
      case "$op" in
        +)
          if [[ -n "$pkg" ]]; then
            pkgs+=("$pkg")
            removed["$pkg"]=0
          fi
          ;;
        -)
          if [[ -n "$pkg" ]]; then
            removed["$pkg"]=1
          fi
          ;;
        *)
          pkgs+=("$line")
          ;;
      esac
    done < "$platform_apt"
  fi

  local p
  for p in ${pkgs[@]+"${pkgs[@]}"}; do
    if [[ "${removed[$p]:-0}" == "1" ]]; then
      continue
    fi
    if ! _contains_in_array "$p" ${RESOLVED_APT_PACKAGES[@]+"${RESOLVED_APT_PACKAGES[@]}"}; then
      RESOLVED_APT_PACKAGES+=("$p")
    fi
  done
}

print_resolved_plan() {
  local platform="$1"
  local arch
  arch="$(detect_arch)"

  log_section "Resolved Installation Plan"
  printf "  Platform : %s\n" "$platform"
  printf "  OS       : %s\n" "$(detect_os_name)"
  printf "  Arch     : %s\n" "$arch"
  printf "  Repo     : %s\n" "$CLI_SETUP_ROOT"
  printf "\n"

  printf "  %-16s %-10s %s\n" "TOOL" "POLICY" "SCRIPT"
  printf "  %-16s %-10s %s\n" "----------------" "----------" "----------------------------------------"
  local t script_rel
  for t in ${RESOLVED_TOOLS[@]+"${RESOLVED_TOOLS[@]}"}; do
    script_rel="${RESOLVED_TOOL_SCRIPT[$t]#"$CLI_SETUP_ROOT/"}"
    printf "  %-16s %-10s %s\n" "$t" "${RESOLVED_TOOL_POLICY[$t]}" "$script_rel"
  done

  if [[ "${#OPTIONAL_TOOLS[@]}" -gt 0 ]]; then
    printf "\n  Optional on '%s' (enable via --with <tool> or --only <tool>): %s\n" "$platform" "${OPTIONAL_TOOLS[*]}"
  fi

  if [[ "${#DISABLED_TOOLS[@]}" -gt 0 ]]; then
    printf "\n  Disabled on '%s': %s\n" "$platform" "${DISABLED_TOOLS[*]}"
  fi

  if [[ "${#RESOLVED_APT_PACKAGES[@]}" -gt 0 ]]; then
    printf "\n  Base APT packages (%d): %s\n" "${#RESOLVED_APT_PACKAGES[@]}" "${RESOLVED_APT_PACKAGES[*]}"
  fi
}
