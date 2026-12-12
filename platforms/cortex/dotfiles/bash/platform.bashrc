# ==============================================================================
# platforms/cortex/dotfiles/bash/platform.bashrc
# Cortex-specific Bash overrides.
#
# Handles Android Cortex's long HOME path safely across Cortex updates
# (both legacy /home mount and newer user 'cortex' HOME layouts).
# ==============================================================================

# Normalize HOME -> /home when launching Nushell ONLY if /home resolves to the
# exact same directory as $HOME (safe if future Cortex changes HOME to /home/cortex).
if [[ -d /home ]] \
  && [[ "$HOME" != "/home" ]] \
  && [[ "$(readlink -f /home 2>/dev/null || true)" == "$(readlink -f "$HOME" 2>/dev/null || true)" ]]; then
  nu() (
    case "$PWD" in
      "$HOME")
        cd /home || return
        ;;
      "$HOME"/*)
        cd "/home${PWD#"$HOME"}" || return
        ;;
    esac

    export HOME=/home
    command nu "$@"
  )
fi
