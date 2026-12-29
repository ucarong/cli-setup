#!/usr/bin/env bash
# ==============================================================================
# common/scripts/25-flutter.sh - Install Flutter SDK + Linux, Web & Android toolchains
#
# Official Guides:
#   - Flutter SDK  : https://docs.flutter.dev/install/manual
#   - Linux Desktop: https://docs.flutter.dev/platform-integration/linux/setup
#   - Web (Chrome) : https://docs.flutter.dev/platform-integration/web/setup
#   - Android SDK  : https://docs.flutter.dev/platform-integration/android/setup
# Official Method  :
#   - amd64: Official Flutter Linux stable .tar.xz -> ~/development/flutter,
#            Linux Desktop APT toolchain, official Google Chrome APT repo,
#            OpenJDK 21 + official Android SDK Command-line Tools -> ~/Android/Sdk
#   - arm64: Official 'git clone -b stable' -> ~/development/flutter to bootstrap
#            native linux-arm64 Dart SDK & engine artifacts, Linux Desktop APT
#            toolchain, and official Google Chrome APT repo (arm64)
#            (upstream Android SDK platform-tools/build-tools remain x86_64-only)
# Last Verified    : 2026-12-20 (Ubuntu 26.04.1 LTS amd64 / WSL arm64)
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

FLUTTER_ROOT="${FLUTTER_ROOT:-$HOME/development/flutter}"
FLUTTER_REPO_URL="${FLUTTER_REPO_URL:-https://github.com/flutter/flutter.git}"
FLUTTER_CHANNEL="${FLUTTER_CHANNEL:-stable}"
FLUTTER_RELEASES_JSON="https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json"
ANDROID_SDK_DIR="${ANDROID_HOME:-$HOME/Android/Sdk}"
ANDROID_REPO_XML="https://dl.google.com/android/repository/repository2-3.xml"

CHROME_KEYRING="/etc/apt/keyrings/google-chrome.gpg"
CHROME_REPO_LIST="/etc/apt/sources.list.d/google-chrome.list"
CHROME_KEY_URL="https://dl.google.com/linux/linux_signing_key.pub"

ensure_flutter_android_path() {
  export ANDROID_HOME="$ANDROID_SDK_DIR"
  export ANDROID_SDK_ROOT="$ANDROID_SDK_DIR"

  local d
  for d in \
    "$FLUTTER_ROOT/bin" \
    "$ANDROID_SDK_DIR/cmdline-tools/latest/bin" \
    "$ANDROID_SDK_DIR/platform-tools"; do
    if [[ -d "$d" ]] && [[ ":$PATH:" != *":$d:"* ]]; then
      export PATH="$d:$PATH"
    fi
  done
}

install_linux_and_jdk_deps() {
  command -v apt-get >/dev/null 2>&1 || return 0

  # Base Flutter deps + Linux Desktop official toolchain + OpenJDK 21 for Android SDK
  local -a wanted_pkgs=(
    zip
    libglu1-mesa
    mesa-utils
    clang
    cmake
    ninja-build
    pkg-config
    libgtk-3-dev
    liblzma-dev
    openjdk-21-jdk
  )
  local -a missing_pkgs=()
  local pkg
  for pkg in "${wanted_pkgs[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1 || [[ "$CLI_SETUP_FORCE" == "1" ]]; then
      missing_pkgs+=("$pkg")
    fi
  done

  if [[ "${#missing_pkgs[@]}" -gt 0 ]]; then
    log_info "Installing Flutter Linux Desktop & Android JDK prerequisites: ${missing_pkgs[*]}"
    apt_install "${missing_pkgs[@]}"
  else
    log_ok "Flutter Linux Desktop & JDK prerequisites already installed."
  fi
}

install_google_chrome() {
  if command -v google-chrome >/dev/null 2>&1 \
    && [[ "$CLI_SETUP_FORCE" != "1" ]] \
    && [[ "$CLI_SETUP_UPGRADE" != "1" ]]; then
    log_ok "Google Chrome already installed: $(google-chrome --version | sed -n '1p')"
    return 0
  fi

  local arch chrome_repo_line
  arch="$(detect_arch)"
  case "$arch" in
    amd64|arm64) ;;
    *)
      log_warn "Official Google Chrome APT package supports amd64/arm64 only (current arch: $arch); skipping Chrome."
      return 0
      ;;
  esac
  chrome_repo_line="deb [arch=${arch} signed-by=${CHROME_KEYRING}] https://dl.google.com/linux/chrome/deb/ stable main"

  command -v apt-get >/dev/null 2>&1 || return 0
  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl
  command -v gpg >/dev/null 2>&1 || apt_install gnupg

  if [[ ! -f "$CHROME_KEYRING" || "$CLI_SETUP_FORCE" == "1" ]]; then
    log_info "Adding official Google Chrome APT GPG keyring..."
    run_as_root mkdir -p -m 755 /etc/apt/keyrings
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Download & dearmor Google Chrome GPG key to $CHROME_KEYRING"
    else
      local tmp_gpg
      tmp_gpg="$(mktemp)"
      if curl -fsSL "$CHROME_KEY_URL" | gpg --batch --yes --dearmor -o "$tmp_gpg"; then
        run_as_root install -m 644 "$tmp_gpg" "$CHROME_KEYRING"
        rm -f "$tmp_gpg"
      else
        rm -f "$tmp_gpg"
        die "Failed to download or dearmor Google Chrome GPG key."
      fi
    fi
  fi

  if [[ ! -f "$CHROME_REPO_LIST" ]] || ! grep -Fqx "$chrome_repo_line" "$CHROME_REPO_LIST" 2>/dev/null; then
    log_info "Configuring official Google Chrome APT repository ($arch)..."
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Write $CHROME_REPO_LIST: $chrome_repo_line"
    else
      local tmp_list
      tmp_list="$(mktemp)"
      printf '%s\n' "$chrome_repo_line" > "$tmp_list"
      if run_as_root install -m 644 "$tmp_list" "$CHROME_REPO_LIST"; then
        rm -f "$tmp_list"
      else
        rm -f "$tmp_list"
        die "Failed to install $CHROME_REPO_LIST."
      fi
    fi
    _CLI_SETUP_APT_UPDATED=0
  fi

  apt_update_once
  log_info "Installing Google Chrome (for Flutter Web target)..."
  run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y google-chrome-stable

  if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
    log_ok "Google Chrome installed: $(google-chrome --version | sed -n '1p')"
  fi
}

install_flutter_sdk() {
  local arch
  arch="$(detect_arch)"
  if [[ "$arch" != "amd64" ]]; then
    die "Official Flutter Linux .tar.xz release targets x86_64/amd64 (detected: $arch)."
  fi

  if [[ -x "$FLUTTER_ROOT/bin/flutter" ]]; then
    ensure_flutter_android_path
    if [[ "$CLI_SETUP_UPGRADE" == "1" ]]; then
      log_info "Upgrading Flutter SDK via 'flutter upgrade'..."
      if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
        log_info "[dry-run] Would run: flutter upgrade"
      else
        "$FLUTTER_ROOT/bin/flutter" upgrade
      fi
      return 0
    elif [[ "$CLI_SETUP_FORCE" != "1" ]]; then
      log_ok "Flutter SDK already installed at $FLUTTER_ROOT"
      return 0
    fi
  fi

  command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl
  command -v jq >/dev/null 2>&1 || apt_install jq
  command -v xz >/dev/null 2>&1 || apt_install xz-utils

  log_info "Querying official Flutter Linux stable release metadata..."
  local meta base_url archive_rel flutter_ver download_url
  meta="$(curl -fsSL "$FLUTTER_RELEASES_JSON")"
  base_url="$(printf '%s' "$meta" | jq -r '.base_url')"
  archive_rel="$(printf '%s' "$meta" | jq -r '.current_release.stable as $h | .releases[] | select(.hash == $h) | .archive' | sed -n '1p')"
  flutter_ver="$(printf '%s' "$meta" | jq -r '.current_release.stable as $h | .releases[] | select(.hash == $h) | .version' | sed -n '1p')"

  [[ -n "$base_url" && -n "$archive_rel" ]] || die "Could not resolve latest stable Flutter release from $FLUTTER_RELEASES_JSON"
  download_url="${base_url}/${archive_rel}"

  log_info "Downloading official Flutter ${flutter_ver} from: $download_url"
  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would extract Flutter SDK -> $FLUTTER_ROOT"
    return 0
  fi

  local tmp_dir archive_file parent_dir
  tmp_dir="$(mktemp -d)"
  archive_file="$tmp_dir/flutter.tar.xz"
  parent_dir="$(dirname "$FLUTTER_ROOT")"

  if ! curl -fsSL "$download_url" -o "$archive_file"; then
    rm -rf "$tmp_dir"
    die "Failed to download Flutter SDK archive: $download_url"
  fi

  mkdir -p "$parent_dir"
  if [[ "$CLI_SETUP_FORCE" == "1" && -d "$FLUTTER_ROOT" ]]; then
    rm -rf "$FLUTTER_ROOT"
  fi

  log_info "Extracting Flutter SDK to $FLUTTER_ROOT..."
  tar -xJf "$archive_file" -C "$tmp_dir"
  if [[ ! -d "$tmp_dir/flutter" ]]; then
    rm -rf "$tmp_dir"
    die "Unexpected Flutter archive layout: missing 'flutter/' directory."
  fi

  mv "$tmp_dir/flutter" "$FLUTTER_ROOT"
  rm -rf "$tmp_dir"

  ensure_flutter_android_path
  # Warm up Flutter & Dart SDK cache once so subsequent --version calls are clean
  log_info "Initializing Flutter & Dart SDK cache..."
  "$FLUTTER_ROOT/bin/flutter" --version
  log_ok "Flutter SDK ready at $FLUTTER_ROOT"
}

install_android_sdk() {
  local sdkmanager_bin="$ANDROID_SDK_DIR/cmdline-tools/latest/bin/sdkmanager"

  if [[ ! -x "$sdkmanager_bin" || "$CLI_SETUP_FORCE" == "1" ]]; then
    command -v curl >/dev/null 2>&1 || apt_install ca-certificates curl
    command -v unzip >/dev/null 2>&1 || apt_install unzip

    log_info "Resolving latest official Android SDK Command-line Tools..."
    local latest_zip download_url
    latest_zip="$(curl -fsSL "$ANDROID_REPO_XML" | grep -oE 'commandlinetools-linux-[0-9]+_latest\.zip' | sort -V | tail -n 1)"
    [[ -n "$latest_zip" ]] || die "Could not resolve latest Android cmdline-tools from $ANDROID_REPO_XML"
    download_url="https://dl.google.com/android/repository/${latest_zip}"

    log_info "Downloading Android cmdline-tools from: $download_url"
    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Would extract Android cmdline-tools -> $ANDROID_SDK_DIR/cmdline-tools/latest"
      return 0
    fi

    local tmp_dir zip_file
    tmp_dir="$(mktemp -d)"
    zip_file="$tmp_dir/cmdline-tools.zip"

    if ! curl -fsSL "$download_url" -o "$zip_file"; then
      rm -rf "$tmp_dir"
      die "Failed to download Android cmdline-tools: $download_url"
    fi

    unzip -q "$zip_file" -d "$tmp_dir"
    if [[ ! -d "$tmp_dir/cmdline-tools" ]]; then
      rm -rf "$tmp_dir"
      die "Unexpected Android cmdline-tools archive layout."
    fi

    mkdir -p "$ANDROID_SDK_DIR/cmdline-tools"
    rm -rf "$ANDROID_SDK_DIR/cmdline-tools/latest"
    mv "$tmp_dir/cmdline-tools" "$ANDROID_SDK_DIR/cmdline-tools/latest"
    rm -rf "$tmp_dir"
    log_ok "Installed Android cmdline-tools -> $ANDROID_SDK_DIR/cmdline-tools/latest"
  else
    log_ok "Android cmdline-tools already installed at $ANDROID_SDK_DIR/cmdline-tools/latest"
  fi

  ensure_flutter_android_path

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    log_info "[dry-run] Would install Android platform-tools, latest platform & build-tools via sdkmanager"
    return 0
  fi

  # Skip heavy sdkmanager package install if already present and not upgrading/forcing
  local has_platform_tools=0 has_platform=0 has_build_tools=0
  [[ -x "$ANDROID_SDK_DIR/platform-tools/adb" ]] && has_platform_tools=1
  [[ -d "$ANDROID_SDK_DIR/platforms" ]] && find "$ANDROID_SDK_DIR/platforms" -mindepth 1 -maxdepth 1 -type d | grep -q . && has_platform=1
  [[ -d "$ANDROID_SDK_DIR/build-tools" ]] && find "$ANDROID_SDK_DIR/build-tools" -mindepth 1 -maxdepth 1 -type d | grep -q . && has_build_tools=1

  if [[ "$has_platform_tools" == "1" && "$has_platform" == "1" && "$has_build_tools" == "1" \
    && "$CLI_SETUP_UPGRADE" != "1" && "$CLI_SETUP_FORCE" != "1" ]]; then
    log_ok "Android SDK components (platform-tools, platforms, build-tools) already installed."
  else
    log_info "Accepting Android SDK licenses..."
    { yes || true; } | "$sdkmanager_bin" --sdk_root="$ANDROID_SDK_DIR" --licenses >/dev/null 2>&1 || true

    log_info "Querying latest stable Android SDK platform & build-tools..."
    local sdk_list latest_platform latest_build_tools
    sdk_list="$("$sdkmanager_bin" --sdk_root="$ANDROID_SDK_DIR" --list 2>/dev/null || true)"
    latest_platform="$(printf '%s\n' "$sdk_list" | awk '{print $1}' | grep -E '^platforms[/;]android-[0-9]+$' | sort -V | tail -n 1 | tr '/' ';' || true)"
    latest_build_tools="$(printf '%s\n' "$sdk_list" | awk '{print $1}' | grep -E '^build-tools[/;][0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 | tr '/' ';' || true)"

    local -a sdk_pkgs=("platform-tools")
    [[ -n "$latest_platform" ]] && sdk_pkgs+=("$latest_platform")
    [[ -n "$latest_build_tools" ]] && sdk_pkgs+=("$latest_build_tools")

    log_info "Installing Android SDK packages: ${sdk_pkgs[*]}"
    { yes || true; } | "$sdkmanager_bin" --sdk_root="$ANDROID_SDK_DIR" "${sdk_pkgs[@]}"
    log_ok "Android SDK packages installed: ${sdk_pkgs[*]}"
  fi

  # Point Flutter to Android SDK and ensure licenses are accepted for flutter doctor
  if [[ -x "$FLUTTER_ROOT/bin/flutter" ]]; then
    "$FLUTTER_ROOT/bin/flutter" config --android-sdk "$ANDROID_SDK_DIR" --enable-linux-desktop --enable-web >/dev/null
    { yes || true; } | "$FLUTTER_ROOT/bin/flutter" doctor --android-licenses >/dev/null 2>&1 || true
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

install_flutter_sdk_arm64() {
  if [[ -x "$FLUTTER_ROOT/bin/flutter" && -d "$FLUTTER_ROOT/.git" ]]; then
    ensure_flutter_android_path
    if [[ "$CLI_SETUP_UPGRADE" == "1" || "$CLI_SETUP_FORCE" == "1" ]]; then
      log_info "Upgrading Flutter SDK ($FLUTTER_CHANNEL) via 'flutter upgrade'..."
      if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
        log_info "[dry-run] Would run: flutter channel $FLUTTER_CHANNEL && flutter upgrade"
        return 0
      fi
      local cur_branch
      cur_branch="$(git -C "$FLUTTER_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
      if [[ "$cur_branch" != "$FLUTTER_CHANNEL" ]]; then
        "$FLUTTER_ROOT/bin/flutter" channel "$FLUTTER_CHANNEL"
      fi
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
    ensure_flutter_android_path
  fi

  if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
    return 0
  fi

  log_info "Bootstrapping official Linux ARM64 Dart SDK & Flutter tool..."
  "$FLUTTER_ROOT/bin/flutter" --version
  "$FLUTTER_ROOT/bin/flutter" config --enable-linux-desktop --enable-web >/dev/null
  log_info "Note: Official Android SDK platform-tools/build-tools remain x86_64-only upstream and are skipped on Linux arm64."
  log_ok "Flutter SDK ready (linux-arm64): $("$FLUTTER_ROOT/bin/flutter" --version | sed -n '1p')"
}

main() {
  ensure_local_bin_in_path
  ensure_flutter_android_path

  local arch
  arch="$(detect_arch)"

  case "$arch" in
    amd64)
      # 1. Linux Desktop & JDK prerequisites
      install_linux_and_jdk_deps

      # 2. Google Chrome for Flutter Web target
      install_google_chrome

      # 3. Official Flutter SDK (~/development/flutter)
      install_flutter_sdk

      # 4. Official Android SDK Command-line Tools & packages (~/Android/Sdk)
      install_android_sdk

      if [[ "$CLI_SETUP_DRY_RUN" == "0" ]]; then
        log_ok "Flutter environment ready: $("$FLUTTER_ROOT/bin/flutter" --version | sed -n '1p')"
      fi
      ;;
    arm64)
      # 1. Linux Desktop ARM64 prerequisites
      install_linux_arm64_deps

      # 2. Google Chrome (official Linux arm64 APT) for Flutter Web target
      install_google_chrome

      # 3. Official Flutter SDK via stable branch (bootstraps native linux-arm64 Dart SDK)
      install_flutter_sdk_arm64
      ;;
    *)
      die "Unsupported architecture for Flutter Linux setup: $arch (supported: amd64, arm64)"
      ;;
  esac
}

main "$@"
