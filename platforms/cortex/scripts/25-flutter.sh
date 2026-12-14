#!/usr/bin/env bash
# ==============================================================================
# platforms/cortex/scripts/25-flutter.sh - Install Flutter SDK (Linux ARM64)
#
# Official Guides:
#   - Flutter SDK  : https://docs.flutter.dev/install/manual
#   - Linux Desktop: https://docs.flutter.dev/platform-integration/linux/setup
# Official Method  : Clone official 'stable' channel (git clone -b stable) into
#                    ~/development/flutter so Flutter bootstraps the official
#                    linux-arm64 Dart SDK & engine artifacts + Linux build deps
# Last Verified    : 2026-12-14 (Cortex Ubuntu 26.04.1 LTS arm64)
#
# Why override on Cortex:
#   Official releases_linux.json pre-built .tar.xz bundles, Google Chrome APT,
#   and Android SDK build-tools (aapt2/adb) are x86_64-only. On Linux ARM64,
#   cloning the official Flutter 'stable' branch lets Flutter download native
#   linux-arm64 Dart SDK and Linux ARM64 artifacts (supporting flutter/dart CLI,
#   analyze, test, build linux, and build web).
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

FLUTTER_ROOT="${FLUTTER_ROOT:-$HOME/development/flutter}"
FLUTTER_REPO_URL="${FLUTTER_REPO_URL:-https://github.com/flutter/flutter.git}"
FLUTTER_CHANNEL="${FLUTTER_CHANNEL:-stable}"

ensure_flutter_in_path() {
  if [[ -d "$FLUTTER_ROOT/bin" ]] && [[ ":$PATH:" != *":$FLUTTER_ROOT/bin:"* ]]; then
    export PATH="$FLUTTER_ROOT/bin:$PATH"
  fi
}

install_linux_arm64_deps() {
  command -v apt-get >/dev/null 2>&1 || return 0

  # Official Flutter Linux prerequisites + Linux desktop ARM64 build toolchain
  local -a wanted_pkgs=(
    curl
    git
    unzip
    xz-utils
    zip
    libglu1-mesa
    mesa-utils
    clang
    cmake
    ninja-build
    pkg-config
    libgtk-3-dev
    liblzma-dev
  )
  local -a missing_pkgs=()
  local pkg
  for pkg in "${wanted_pkgs[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1 || [[ "$CLI_SETUP_FORCE" == "1" ]]; then
      missing_pkgs+=("$pkg")
    fi
  done

  if [[ "${#missing_pkgs[@]}" -gt 0 ]]; then
    log_info "Installing Flutter Linux ARM64 prerequisites: ${missing_pkgs[*]}"
    apt_install "${missing_pkgs[@]}"
  else
    log_ok "Flutter Linux ARM64 prerequisites already installed."
  fi
}

install_flutter_arm64_sdk() {
  local dart_elf="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"

  if [[ -x "$FLUTTER_ROOT/bin/flutter" && -d "$FLUTTER_ROOT/.git" ]]; then
    ensure_flutter_in_path
    if [[ "$CLI_SETUP_UPGRADE" == "1" || "$CLI_SETUP_FORCE" == "1" ]]; then
      log_info "Upgrading Flutter SDK ($FLUTTER_CHANNEL) via 'flutter upgrade'..."
      if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
        log_info "[dry-run] Would run: flutter channel $FLUTTER_CHANNEL && flutter upgrade"
        return 0
      fi
      "$FLUTTER_ROOT/bin/flutter" channel "$FLUTTER_CHANNEL"
      "$FLUTTER_ROOT/bin/flutter" upgrade
    else
      log_ok "Flutter SDK already installed at $FLUTTER_ROOT (use --upgrade to update)"
    fi
  else
    log_info "Cloning official Flutter SDK (branch: $FLUTTER_CHANNEL) into $FLUTTER_ROOT..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Would run: git clone -b $FLUTTER_CHANNEL $FLUTTER_REPO_URL $FLUTTER_ROOT"
      return 0
    fi

    mkdir -p "$(dirname "$FLUTTER_ROOT")"
    if [[ -d "$FLUTTER_ROOT" ]]; then
      if [[ "$CLI_SETUP_FORCE" == "1" ]]; then
        rm -rf "$FLUTTER_ROOT"
      else
        die "Existing non-git directory at $FLUTTER_ROOT. Re-run with --force to replace it."
      fi
    fi

    git clone -b "$FLUTTER_CHANNEL" "$FLUTTER_REPO_URL" "$FLUTTER_ROOT"
    ensure_flutter_in_path
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    return 0
  fi

  log_info "Bootstrapping official Linux ARM64 Dart SDK & Flutter tool..."
  "$FLUTTER_ROOT/bin/flutter" --version

  [[ -x "$dart_elf" ]] || die "Expected bootstrapped Dart ELF binary at $dart_elf"
  is_dynamic_binary "$dart_elf" || die "Bootstrapped Dart binary is not dynamically linked: $dart_elf"

  "$FLUTTER_ROOT/bin/flutter" config --enable-linux-desktop --enable-web >/dev/null
  log_ok "Flutter SDK ready (dynamic linux-arm64): $("$FLUTTER_ROOT/bin/flutter" --version | sed -n '1p')"
}

main() {
  ensure_local_bin_in_path
  ensure_flutter_in_path

  install_linux_arm64_deps
  install_flutter_arm64_sdk
}

main "$@"
