# ==============================================================================
# common/dotfiles/bash/cli-setup.bashrc
# Managed by cli-setup (sourced from ~/.bashrc).
# Uses $HOME dynamically so it stays portable across Ubuntu, WSL, and Cortex.
# ==============================================================================

# Ensure Cargo environment & user-local binaries are in PATH
if [ -f "$HOME/.cargo/env" ]; then
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
fi

# Android SDK environment (when installed)
if [ -d "$HOME/Android/Sdk" ]; then
  export ANDROID_HOME="$HOME/Android/Sdk"
  export ANDROID_SDK_ROOT="$HOME/Android/Sdk"
fi

for _cli_bin in \
  "$HOME/.local/bin" \
  "$HOME/.cargo/bin" \
  "$HOME/.atuin/bin" \
  "$HOME/.opencode/bin" \
  "$HOME/development/flutter/bin" \
  "$HOME/Android/Sdk/cmdline-tools/latest/bin" \
  "$HOME/Android/Sdk/platform-tools"; do
  if [ -d "$_cli_bin" ] && [[ ":$PATH:" != *":$_cli_bin:"* ]]; then
    export PATH="$_cli_bin:$PATH"
  fi
done
unset _cli_bin

# Default editor (Helix)
export EDITOR="hx"
export VISUAL="hx"
export GIT_EDITOR="hx"

# Load platform-specific Bash overrides (e.g., Cortex HOME normalization)
if [ -f "$HOME/.config/cli-setup/platform.bashrc" ]; then
  # shellcheck disable=SC1091
  . "$HOME/.config/cli-setup/platform.bashrc"
fi

# Zoxide - shared database with Nushell
export _ZO_DATA_DIR="$HOME/.local/share/zoxide"
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init bash)"
fi

# Atuin - Bash history & Ctrl+R
if command -v atuin >/dev/null 2>&1; then
  eval "$(atuin init bash)"
fi

# Zellij smart auto-start
# Set CLI_SETUP_NO_ZELLIJ=1 or CORTEX_NO_ZELLIJ=1 to launch plain bash.
if [[ $- == *i* ]] \
  && [[ -t 0 && -t 1 ]] \
  && [[ -z "${ZELLIJ:-}" ]] \
  && [[ -z "${CLI_SETUP_NO_ZELLIJ:-}" ]] \
  && [[ -z "${CORTEX_NO_ZELLIJ:-}" ]] \
  && [[ -z "${SSH_CONNECTION:-}" ]] \
  && command -v zellij >/dev/null 2>&1 \
  && command -v zellij-smart >/dev/null 2>&1; then
  zellij-smart
fi
