#!/usr/bin/env bash
# ==============================================================================
# platforms/ubuntu/scripts/70-korean-input.sh
# Configure Korean input (ibus-hangul) on Ubuntu while keeping English system
# language (en_US.UTF-8) and English home directories (Desktop, Documents, etc.).
#
# Official Method: Ubuntu APT (ibus-hangul, fonts-noto-cjk, im-config) + GNOME gsettings
# Last Verified  : 2026-12-12 (Ubuntu 26.04.1 LTS, ibus-hangul 1.5.5-3)
# ==============================================================================

set -euo pipefail

CLI_SETUP_ROOT="${CLI_SETUP_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=lib/core.sh
source "$CLI_SETUP_ROOT/lib/core.sh"

_run_gsettings() {
  if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    gsettings "$@"
  elif command -v dbus-run-session >/dev/null 2>&1; then
    dbus-run-session -- gsettings "$@"
  else
    return 1
  fi
}

main() {
  # 1. Generate ko_KR.UTF-8 locale without changing default LANG (keeps English UI & home dirs)
  if grep -qiE '^ko_KR\.utf-?8$' <(locale -a 2>/dev/null || true) && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
    log_ok "Locale ko_KR.UTF-8 already generated (default LANG preserved)."
  else
    log_info "Generating ko_KR.UTF-8 locale (keeping default system LANG unchanged)..."
    if command -v locale-gen >/dev/null 2>&1; then
      run_as_root locale-gen ko_KR.UTF-8
      log_ok "Generated ko_KR.UTF-8 locale."
    else
      log_warn "locale-gen not found; skipping ko_KR.UTF-8 locale generation."
    fi
  fi

  # 2. Install ibus-hangul, Korean CJK fonts, and im-config
  local -a missing_pkgs=()
  local pkg
  for pkg in ibus-hangul fonts-noto-cjk im-config; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1 || [[ "$CLI_SETUP_FORCE" == "1" ]]; then
      missing_pkgs+=("$pkg")
    fi
  done

  if [[ "${#missing_pkgs[@]}" -gt 0 ]]; then
    apt_install "${missing_pkgs[@]}"
  else
    log_ok "Korean input packages already installed (ibus-hangul, fonts-noto-cjk, im-config)."
  fi

  # 3. Configure user input method framework to ibus (~/.xinputrc)
  if command -v im-config >/dev/null 2>&1; then
    if [[ -f "$HOME/.xinputrc" ]] && grep -Fq 'run_im ibus' "$HOME/.xinputrc" && [[ "$CLI_SETUP_FORCE" != "1" ]]; then
      log_ok "im-config already set to ibus (~/.xinputrc)."
    elif [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Would run: im-config -n ibus"
    else
      im-config -n ibus
      log_ok "Configured im-config to use ibus."
    fi
  else
    log_warn "im-config not found; skipping ~/.xinputrc configuration."
  fi

  # 4. Configure GNOME input sources & Hangul/Hanja key mapping (if GNOME schema exists)
  if command -v gsettings >/dev/null 2>&1 \
    && gsettings list-schemas 2>/dev/null | grep -Fqx "org.gnome.desktop.input-sources"; then
    local desired_sources="[('ibus', 'hangul')]"
    local desired_xkb="['korean:ralt_hangul', 'korean:rctrl_hanja']"

    if [[ "$CLI_SETUP_DRY_RUN" == "1" ]]; then
      log_info "[dry-run] Would set GNOME input-sources sources=$desired_sources"
      log_info "[dry-run] Would set GNOME input-sources xkb-options=$desired_xkb"
    else
      if _run_gsettings set org.gnome.desktop.input-sources sources "$desired_sources" \
        && _run_gsettings set org.gnome.desktop.input-sources xkb-options "$desired_xkb"; then
        log_ok "Configured GNOME input source: ibus-hangul (Right Alt=Hangul, Right Ctrl=Hanja)."
        if command -v ibus >/dev/null 2>&1; then
          ibus restart 2>/dev/null || true
        fi
      else
        log_warn "Could not update GNOME gsettings (no active D-Bus session). Run inside desktop session if needed."
      fi
    fi
  else
    log_info "GNOME desktop schema not found (headless server); skipping gsettings configuration."
  fi

  log_ok "Korean input setup complete (English home folders preserved)."
}

main "$@"
