#!/usr/bin/env bash
# ==============================================================================
# lib/core.sh - Shared utilities for cli-setup
# Provides logging, platform/arch detection, root execution, dotfile backup,
# and installed-version state recording.
# ==============================================================================

if [[ -n "${_CLI_SETUP_CORE_LOADED:-}" ]]; then
  return 0
fi
_CLI_SETUP_CORE_LOADED=1

# Resolve repository root directory reliably
CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
CLI_SETUP_STATE_DIR="${CLI_SETUP_STATE_DIR:-$HOME/.local/state/cli-setup}"
CLI_SETUP_BACKUP_ROOT="${CLI_SETUP_BACKUP_ROOT:-$HOME/.cli-setup-backups}"
CLI_SETUP_DRY_RUN="${CLI_SETUP_DRY_RUN:-0}"
CLI_SETUP_FORCE="${CLI_SETUP_FORCE:-0}"
CLI_SETUP_UPGRADE="${CLI_SETUP_UPGRADE:-0}"

# --- Colors (disabled when not a TTY) ---
if [[ -t 1 ]]; then
  _C_RESET='\033[0m'
  _C_BOLD='\033[1m'
  _C_DIM='\033[2m'
  _C_RED='\033[31m'
  _C_GREEN='\033[32m'
  _C_YELLOW='\033[33m'
  _C_BLUE='\033[34m'
  _C_CYAN='\033[36m'
else
  _C_RESET=''
  _C_BOLD=''
  _C_DIM=''
  _C_RED=''
  _C_GREEN=''
  _C_YELLOW=''
  _C_BLUE=''
  _C_CYAN=''
fi

# --- Logging helpers ---
log_info() {
  printf "%b[INFO]%b %s\n" "$_C_BLUE" "$_C_RESET" "$*"
}

log_ok() {
  printf "%b[OK]%b   %s\n" "$_C_GREEN" "$_C_RESET" "$*"
}

log_warn() {
  printf "%b[WARN]%b %s\n" "$_C_YELLOW" "$_C_RESET" "$*" >&2
}

log_err() {
  printf "%b[ERR]%b  %s\n" "$_C_RED" "$_C_RESET" "$*" >&2
}

log_section() {
  printf "\n%b==> %s%b\n" "$_C_BOLD$_C_CYAN" "$*" "$_C_RESET"
}

die() {
  log_err "$*"
  exit 1
}

# --- Environment detection ---
detect_arch() {
  local raw_arch
  raw_arch="$(uname -m)"
  case "$raw_arch" in
    x86_64|amd64)   printf '%s\n' "amd64" ;;
    aarch64|arm64)  printf '%s\n' "arm64" ;;
    armv7l|armhf)   printf '%s\n' "armhf" ;;
    *)              printf '%s\n' "$raw_arch" ;;
  esac
}

detect_rust_arch() {
  local raw_arch
  raw_arch="$(uname -m)"
  case "$raw_arch" in
    x86_64|amd64)   printf '%s\n' "x86_64" ;;
    aarch64|arm64)  printf '%s\n' "aarch64" ;;
    *)              die "Unsupported architecture for Linux binaries: $raw_arch" ;;
  esac
}

detect_os_name() {
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    (
      . /etc/os-release
      printf '%s\n' "${PRETTY_NAME:-${NAME:-Linux}}"
    )
  else
    uname -s
  fi
}

detect_platform() {
  if [[ -n "${CLI_SETUP_PLATFORM:-}" ]]; then
    printf '%s\n' "$CLI_SETUP_PLATFORM"
    return 0
  fi

  # 1. Android Cortex Terminal environment
  if [[ -d "/data/user/0/org.cortex.terminal" ]] \
    || [[ -d "/data/data/org.cortex.terminal" ]] \
    || [[ "${HOME:-}" == *"org.cortex.terminal"* ]] \
    || [[ -n "${CORTEX_HOME:-}" ]] \
    || command -v cortex-backup >/dev/null 2>&1; then
    printf '%s\n' "cortex"
    return 0
  fi

  # 2. Windows Subsystem for Linux (WSL)
  if [[ -n "${WSL_DISTRO_NAME:-}" ]] \
    || [[ -n "${WSL_INTEROP:-}" ]] \
    || { [[ -r /proc/version ]] && grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null; }; then
    printf '%s\n' "wsl"
    return 0
  fi

  # 3. Default Linux / Ubuntu
  printf '%s\n' "ubuntu"
}

validate_platform() {
  local platform="$1"
  local profile_dir="$CLI_SETUP_ROOT/platforms/$platform"
  if [[ ! -d "$profile_dir" ]]; then
    die "Unsupported platform '$platform'. Expected directory: $profile_dir"
  fi
}

# --- Privilege & command execution ---
run_as_root() {
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] (root) $*"
    return 0
  fi

  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    die "Root privileges required for '$*', but neither running as root nor 'sudo' is available."
  fi
}

apt_update_once() {
  if [[ "${_CLI_SETUP_APT_UPDATED:-0}" == "1" ]]; then
    return 0
  fi
  log_info "Updating APT package index..."
  run_as_root apt-get update -qq
  _CLI_SETUP_APT_UPDATED=1
}

apt_install() {
  if [[ "$#" -eq 0 ]]; then
    return 0
  fi
  apt_update_once
  log_info "Installing APT packages: $*"
  run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
}

# --- PATH management (idempotent) ---
ensure_local_bin_in_path() {
  local local_bin="$HOME/.local/bin"
  if [[ "$CLI_SETUP_DRY_RUN" != "1" ]]; then
    mkdir -p "$local_bin"
  fi

  case ":$PATH:" in
    *":$local_bin:"*) ;;
    *) export PATH="$local_bin:$PATH" ;;
  esac

  local extra_bin
  for extra_bin in \
    "$HOME/.cargo/bin" \
    "$HOME/.atuin/bin" \
    "$HOME/.opencode/bin" \
    "$HOME/development/flutter/bin" \
    "$HOME/Android/Sdk/cmdline-tools/latest/bin" \
    "$HOME/Android/Sdk/platform-tools"; do
    if [[ -d "$extra_bin" ]] && [[ ":$PATH:" != *":$extra_bin:"* ]]; then
      export PATH="$extra_bin:$PATH"
    fi
  done

  local bashrc="$HOME/.bashrc"
  local marker="# cli-setup: local bin PATH"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Ensure $local_bin is configured in $bashrc"
    return 0
  fi

  touch "$bashrc"
  if ! grep -Fq "$marker" "$bashrc" 2>/dev/null; then
    {
      printf '\n%s\n' "$marker"
      printf 'if [ -d "$HOME/.local/bin" ] && [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then\n'
      printf '  export PATH="$HOME/.local/bin:$PATH"\n'
      printf 'fi\n'
    } >> "$bashrc"
    log_ok "Added ~/.local/bin PATH block to $bashrc"
  fi
}

ensure_bashrc_source_block() {
  local marker="$1"
  local target_expr="$2"
  local bashrc="$HOME/.bashrc"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Ensure $bashrc sources $target_expr"
    return 0
  fi

  touch "$bashrc"
  if ! grep -Fq "$marker" "$bashrc" 2>/dev/null; then
    {
      printf '\n%s\n' "$marker"
      printf 'if [ -f "%s" ]; then\n' "$target_expr"
      printf '  . "%s"\n' "$target_expr"
      printf 'fi\n'
    } >> "$bashrc"
    log_ok "Added source block ($marker) to $bashrc"
  fi
}

# --- GitHub Releases helper (latest stable or optional tag pin) ---
github_release_asset_url() {
  local repo="$1"
  local pattern="$2"
  local tag="${3:-}"

  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl >&2
  command -v jq >/dev/null 2>&1 || apt_install jq >&2

  local endpoint
  if [[ -n "$tag" ]]; then
    endpoint="repos/${repo}/releases/tags/${tag}"
  else
    endpoint="repos/${repo}/releases/latest"
  fi

  local api_json=""
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    api_json="$(gh api "$endpoint" 2>/dev/null || true)"
  fi

  if [[ -z "$api_json" ]]; then
    local url="https://api.github.com/${endpoint}"
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
      api_json="$(curl -fsSL \
        -H "Accept: application/vnd.github+json" \
        -H "Authorization: Bearer ${GITHUB_TOKEN}" \
        "$url")"
    else
      api_json="$(curl -fsSL -H "Accept: application/vnd.github+json" "$url")"
    fi
  fi

  local asset_url
  asset_url="$(printf '%s' "$api_json" | jq -r --arg re "$pattern" '
    [.assets[]? | select(.name | test($re)) | .browser_download_url] | first // empty
  ')"

  if [[ -z "$asset_url" ]]; then
    die "Could not find GitHub release asset in '$repo' (tag: ${tag:-latest}) matching /$pattern/"
  fi

  printf '%s\n' "$asset_url"
}

github_latest_release_tag() {
  local repo="$1"

  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl >&2
  command -v jq >/dev/null 2>&1 || apt_install jq >&2

  local endpoint="repos/${repo}/releases/latest"
  local api_json=""
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    api_json="$(gh api "$endpoint" 2>/dev/null || true)"
  fi

  if [[ -z "$api_json" ]]; then
    local url="https://api.github.com/${endpoint}"
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
      api_json="$(curl -fsSL \
        -H "Accept: application/vnd.github+json" \
        -H "Authorization: Bearer ${GITHUB_TOKEN}" \
        "$url")"
    else
      api_json="$(curl -fsSL -H "Accept: application/vnd.github+json" "$url")"
    fi
  fi

  local tag_name
  tag_name="$(printf '%s' "$api_json" | jq -r '.tag_name // empty')"
  if [[ -z "$tag_name" ]]; then
    die "Could not resolve latest release tag for '$repo'"
  fi

  printf '%s\n' "$tag_name"
}

# Check whether an ELF binary is dynamically linked (required for Cortex LD_PRELOAD hooks)
is_dynamic_binary() {
  local bin_path="$1"
  [[ -n "$bin_path" && -e "$bin_path" ]] || return 1
  ldd "$bin_path" >/dev/null 2>&1
}

# --- Safe dotfile deployment with automatic backup ---
backup_existing_path() {
  local target="$1"
  if [[ ! -e "$target" && ! -L "$target" ]]; then
    return 0
  fi

  local timestamp
  timestamp="${CLI_SETUP_RUN_TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"
  local rel_path="${target#"$HOME/"}"
  local backup_dest="$CLI_SETUP_BACKUP_ROOT/$timestamp/$rel_path"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would back up $target -> $backup_dest"
    return 0
  fi

  mkdir -p "$(dirname "$backup_dest")"
  cp -a "$target" "$backup_dest"
  log_info "Backed up existing file: $target -> $backup_dest"
}

deploy_dotfile() {
  local src="$1"
  local dst="$2"

  if [[ ! -e "$src" ]]; then
    die "Dotfile source does not exist: $src"
  fi

  # Skip if destination is already a symlink to the exact same source
  # Using -ef handles bind-mounted paths (e.g., Cortex /home vs $HOME) cleanly
  if [[ -L "$dst" ]] && { [[ "$dst" -ef "$src" ]] || [[ "$(readlink -f "$dst" 2>/dev/null || true)" == "$(readlink -f "$src" 2>/dev/null || true)" ]]; }; then
    log_ok "Dotfile already linked: $dst -> $src"
    return 0
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would link $dst -> $src"
    return 0
  fi

  backup_existing_path "$dst"
  mkdir -p "$(dirname "$dst")"
  rm -rf "$dst"
  ln -s "$src" "$dst"
  log_ok "Linked dotfile: $dst -> $src"
}

# Resolve platform-override dotfile first, falling back to common dotfile
deploy_layered_dotfile() {
  local rel_path="$1"
  local dst="$2"
  local platform="${3:-$(detect_platform)}"

  local platform_src="$CLI_SETUP_ROOT/platforms/$platform/dotfiles/$rel_path"
  local common_src="$CLI_SETUP_ROOT/common/dotfiles/$rel_path"

  if [[ -e "$platform_src" ]]; then
    deploy_dotfile "$platform_src" "$dst"
  elif [[ -e "$common_src" ]]; then
    deploy_dotfile "$common_src" "$dst"
  else
    die "Layered dotfile not found in platform ($platform) or common: $rel_path"
  fi
}

# --- Installed version recording ---
record_installed_version() {
  local tool="$1"
  local version="$2"
  local platform="${3:-$(detect_platform)}"

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    return 0
  fi

  mkdir -p "$CLI_SETUP_STATE_DIR"
  local record_file="$CLI_SETUP_STATE_DIR/installed-versions.tsv"
  local now
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  if [[ ! -f "$record_file" ]]; then
    printf 'timestamp\tplatform\tarch\ttool\tversion\n' > "$record_file"
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$now" "$platform" "$(detect_arch)" "$tool" "$version" >> "$record_file"
}

# --- String trimming helper ---
trim_line() {
  local s="$1"
  # Strip CR for CRLF safety
  s="${s%$'\r'}"
  # Strip inline comments
  s="${s%%#*}"
  # Trim leading/trailing whitespace
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}
