# ==============================================================================
# common/dotfiles/nushell/config.nu
# Managed by cli-setup - portable across Ubuntu, WSL, and Cortex.
# ==============================================================================

# Default editor (Helix)
$env.EDITOR = "hx"
$env.VISUAL = "hx"
$env.GIT_EDITOR = "hx"

# Editor for Nushell command-line buffer
$env.config.buffer_editor = "hx"

# Ensure user-local binaries are in PATH (portable across any $env.HOME)
for dir in [
    ($env.HOME | path join ".local" "bin")
    ($env.HOME | path join ".cargo" "bin")
    ($env.HOME | path join ".atuin" "bin")
] {
    if ($dir | path exists) and (not ($dir in $env.PATH)) {
        $env.PATH = ($env.PATH | prepend $dir)
    }
}

# Zoxide - shared database with Bash
$env._ZO_DATA_DIR = ($env.HOME | path join ".local" "share" "zoxide")
source ~/.zoxide.nu

# Atuin - Nushell history & Ctrl+R
source ~/.atuin/init.nu
