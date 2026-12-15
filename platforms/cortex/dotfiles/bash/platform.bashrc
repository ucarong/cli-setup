# ==============================================================================
# platforms/cortex/dotfiles/bash/platform.bashrc
# Cortex-specific Bash overrides.
#
# Handles Android Cortex's long HOME path safely across Cortex updates
# (both legacy /home mount and newer user 'cortex' HOME layouts).
# ==============================================================================

# Normalize paths when /home refers to the exact same directory (same device &
# inode, covering both bind mounts and symlinks) as $HOME (safe if future Cortex
# changes HOME to /home/cortex).
if [[ -d /home ]] \
  && [[ "$HOME" != "/home" ]] \
  && [[ /home -ef "$HOME" ]]; then
  # When a new interactive shell (e.g., Zellij new tab/pane) inherits virtual
  # cwd /home/... while HOME is /data/user/0/.../home, Bash's PS1 \w cannot
  # shorten /home to ~. Normalize initial PWD back to $HOME/... cleanly.
  if [[ $- == *i* ]]; then
    case "$PWD" in
      /home)
        cd "$HOME" 2>/dev/null || true
        ;;
      /home/*)
        cd "${HOME}${PWD#/home}" 2>/dev/null || true
        ;;
    esac
  fi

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
