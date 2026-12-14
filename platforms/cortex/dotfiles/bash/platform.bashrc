# ==============================================================================
# platforms/cortex/dotfiles/bash/platform.bashrc
# Cortex-specific Bash overrides.
#
# Handles Android Cortex's long HOME path safely across Cortex updates
# (both legacy /home mount and newer user 'cortex' HOME layouts).
# ==============================================================================

# Normalize HOME -> /home when launching Nushell ONLY if /home refers to the
# exact same directory (same device & inode, covering both bind mounts and symlinks)
# as $HOME (safe if future Cortex changes HOME to /home/cortex).
if [[ -d /home ]] \
  && [[ "$HOME" != "/home" ]] \
  && [[ /home -ef "$HOME" ]]; then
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
