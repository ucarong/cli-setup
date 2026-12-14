#!/usr/bin/env bash
# ==============================================================================
# platforms/cortex/scripts/45-yazi.sh - Install Yazi (dynamic glibc source build)
#
# Official Guide : https://yazi-rs.github.io/docs/installation#build-from-source
# Official Method: Clone latest stable tag from sxyazi/yazi & run 'cargo xtask build'
#                  + official APT preview packages (ffmpeg, 7zip, poppler-utils,
#                  imagemagick, resvg)
# Last Verified  : 2026-12-14 (Cortex Ubuntu 26.04.1 LTS arm64)
#
# Why override on Cortex:
#   Both official GitHub Release binaries and the official Yazi APT .deb on
#   arm64 are statically linked (musl), which bypasses Cortex's LD_PRELOAD
#   (libcortex-hook.so) and breaks external openers/previewers and virtual paths.
#   Building from the latest stable source tag via 'cargo xtask build' produces
#   dynamically linked glibc binaries (~/.local/bin/yazi & ~/.local/bin/ya).
#
# Optional version pin:
#   YAZI_VERSION=v26.9.1 bash install.sh --only yazi --force
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

ensure_cargo_ready() {
  if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    . "$HOME/.cargo/env"
  fi
  ensure_local_bin_in_path
  command -v cargo >/dev/null 2>&1 || die "cargo is required to build dynamic Yazi on Cortex. Run 'bash install.sh --only rust' first."
  command -v git >/dev/null 2>&1 || apt_install git
}

cleanup_static_yazi() {
  # Remove static APT yazi package or leftover APT repo config if present
  if command -v dpkg >/dev/null 2>&1 && dpkg -s yazi >/dev/null 2>&1; then
    log_warn "Removing statically linked APT yazi package before installing dynamic build..."
    if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
      run_as_root env DEBIAN_FRONTEND=noninteractive apt-get remove -y yazi
    fi
  fi

  if [[ -f /etc/apt/sources.list.d/yazi.list ]]; then
    log_info "Cleaning up unused Yazi static APT repository list on Cortex..."
    if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
      run_as_root rm -f /etc/apt/sources.list.d/yazi.list /usr/share/keyrings/yazi-keyring.gpg
      _CLI_SETUP_APT_UPDATED=0
    fi
  fi

  local b
  for b in "$HOME/.local/bin/yazi" "$HOME/.local/bin/ya"; do
    if [[ -e "$b" ]] && ! is_dynamic_binary "$b"; then
      log_warn "Removing statically linked binary: $b"
      if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
        rm -f "$b"
      fi
    fi
  done
}

install_yazi_source() {
  local tag="${YAZI_VERSION:-}"
  if [[ -z "$tag" ]]; then
    tag="$(github_latest_release_tag "sxyazi/yazi")"
  elif [[ "$tag" != v* ]]; then
    tag="v${tag}"
  fi

  log_info "Building latest stable Yazi ($tag) from official source via 'cargo xtask build'..."
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would clone sxyazi/yazi ($tag), run 'cargo xtask build', and install yazi & ya -> $HOME/.local/bin"
    return 0
  fi

  local src_dir
  _YAZI_BUILD_TMP_DIR="$(mktemp -d)"
  src_dir="$_YAZI_BUILD_TMP_DIR/yazi"
  trap 'rm -rf "${_YAZI_BUILD_TMP_DIR:-}"' EXIT

  if ! git clone --depth 1 --branch "$tag" https://github.com/sxyazi/yazi.git "$src_dir"; then
    die "Failed to clone sxyazi/yazi tag '$tag'."
  fi

  (
    cd "$src_dir"
    cargo xtask build
  )

  local yazi_bin="$src_dir/target/release/yazi"
  local ya_bin="$src_dir/target/release/ya"
  [[ -x "$yazi_bin" && -x "$ya_bin" ]] || die "Expected built binaries at $yazi_bin and $ya_bin"

  is_dynamic_binary "$yazi_bin" || die "Built yazi binary is not dynamically linked: $yazi_bin"
  is_dynamic_binary "$ya_bin" || die "Built ya binary is not dynamically linked: $ya_bin"

  mkdir -p "$HOME/.local/bin"
  install -Dm755 "$yazi_bin" "$HOME/.local/bin/yazi"
  install -Dm755 "$ya_bin" "$HOME/.local/bin/ya"

  rm -rf "$_YAZI_BUILD_TMP_DIR"
  _YAZI_BUILD_TMP_DIR=""
  trap - EXIT

  log_ok "Yazi installed (dynamic): $(awk '/Version:/ {print "yazi " $2; exit}' <("$HOME/.local/bin/yazi" --version))"
}

install_yazi_preview_deps() {
  if ! command -v apt-get >/dev/null 2>&1; then
    return 0
  fi

  # Official Yazi optional preview dependencies (video, archive, PDF, image/font, SVG)
  local -a wanted_pkgs=(ffmpeg 7zip poppler-utils imagemagick resvg)
  local -a missing_pkgs=()
  local pkg
  for pkg in "${wanted_pkgs[@]}"; do
    if dpkg -s "$pkg" >/dev/null 2>&1 && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
      continue
    fi
    if apt-cache show "$pkg" >/dev/null 2>&1; then
      missing_pkgs+=("$pkg")
    else
      log_warn "Optional Yazi preview package not found in APT: $pkg (skipping)"
    fi
  done

  if [[ "${#missing_pkgs[@]}" -gt 0 ]]; then
    log_info "Installing official Yazi preview dependencies: ${missing_pkgs[*]}"
    apt_install "${missing_pkgs[@]}"
  else
    log_ok "Yazi preview dependencies already installed (ffmpeg, 7zip, poppler-utils, imagemagick, resvg)."
  fi
}

deploy_yazi_config() {
  local platform
  platform="$(detect_platform)"

  local f
  for f in yazi.toml keymap.toml theme.toml; do
    if [[ -e "$CLI_SETUP_ROOT/platforms/$platform/dotfiles/yazi/$f" ]] \
      || [[ -e "$CLI_SETUP_ROOT/common/dotfiles/yazi/$f" ]]; then
      deploy_layered_dotfile "yazi/$f" "$HOME/.config/yazi/$f" "$platform"
    fi
  done
}

main() {
  ensure_cargo_ready
  cleanup_static_yazi

  if [[ -x "$HOME/.local/bin/yazi" ]] \
    && [[ -x "$HOME/.local/bin/ya" ]] \
    && is_dynamic_binary "$HOME/.local/bin/yazi" \
    && is_dynamic_binary "$HOME/.local/bin/ya" \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]] \
    && [[ -z "${YAZI_VERSION:-}" ]]; then
    log_ok "yazi already installed (dynamic): $(awk '/Version:/ {print "yazi " $2; exit}' <("$HOME/.local/bin/yazi" --version)) (use --upgrade to update)"
  else
    install_yazi_source
  fi

  install_yazi_preview_deps
  deploy_yazi_config
}

main "$@"
