#!/usr/bin/env bash
# Isolated Trial Installer: Umbriel + Noctalia (+ Luciole) alongside your existing Niri + DMS session.
#
# - Does NOT touch ~/.config/niri/, ~/.config/dms/, ~/.config/hypr/, or DMS packages.
# - Shares your existing apps (Google Chrome, Firefox, Telegram) with their current logins/profiles.
# - Tracks ONLY newly installed packages in ~/.local/state/noctalia-trial/ so uninstall.sh
#   removes everything cleanly without touching anything you already had installed.
#
# Usage: ./try-noctalia/install.sh
set -euo pipefail

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }
warn() { echo -e "\n\033[1;33m[WARN]\033[0m $*"; }

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

STATE_DIR="${HOME}/.local/state/noctalia-trial"
PKG_MANIFEST="${STATE_DIR}/installed-pkgs"
DIR_MANIFEST="${STATE_DIR}/created-dirs"
mkdir -p "$STATE_DIR"

# Pure Noctalia / Umbriel stack (no Niri, no Hyprland, no DMS)
DESIRED_PKGS=(
  umbriel
  xdg-desktop-portal-umbriel
  noctalia
  kanshi
  luciole
)

# Record ONLY packages that were NOT already installed before running this script
NEW_PKGS=()
for pkg in "${DESIRED_PKGS[@]}"; do
  if ! pacman -Qq "$pkg" &>/dev/null; then
    NEW_PKGS+=("$pkg")
  fi
done

if [[ ${#NEW_PKGS[@]} -gt 0 ]]; then
  info "Installing Noctalia trial packages: ${NEW_PKGS[*]}"
  sudo pacman -S --noconfirm --needed "${NEW_PKGS[@]}"
  printf '%s\n' "${NEW_PKGS[@]}" > "$PKG_MANIFEST"
else
  info "All Noctalia/Umbriel packages are already installed."
  : > "$PKG_MANIFEST"
fi

# Note: Umbriel & Noctalia use their own separate config folders (~/.config/umbriel, ~/.config/noctalia)
# so ~/.config/niri and ~/.config/dms are NEVER touched or mixed.
UMBRIEL_DIR="${HOME}/.config/umbriel"
NOCTALIA_DIR="${HOME}/.config/noctalia"
KANSHI_DIR="${HOME}/.config/kanshi"
UMBRIEL_CFG="${UMBRIEL_DIR}/config.toml"
KANSHI_CFG="${KANSHI_DIR}/config"

: > "$DIR_MANIFEST"
if [[ ! -d "$NOCTALIA_DIR" ]]; then
  mkdir -p "$NOCTALIA_DIR"
  echo "$NOCTALIA_DIR" >> "$DIR_MANIFEST"
fi

if [[ ! -f "$KANSHI_CFG" ]]; then
  if [[ ! -d "$KANSHI_DIR" ]]; then
    mkdir -p "$KANSHI_DIR"
    echo "$KANSHI_DIR" >> "$DIR_MANIFEST"
  fi
  info "Writing kanshi monitor auto-switch config to $KANSHI_CFG..."
  cat > "$KANSHI_CFG" <<'EOF'
profile docked {
    output HDMI-A-1 enable mode 1920x1080@74.973Hz position 0,0 scale 1
    output eDP-1 disable
}

profile undocked {
    output eDP-1 enable mode 1366x768@60.003Hz position 0,0 scale 1
}
EOF
fi

if [[ ! -f "$UMBRIEL_CFG" ]]; then
  if [[ ! -d "$UMBRIEL_DIR" ]]; then
    mkdir -p "$UMBRIEL_DIR"
    echo "$UMBRIEL_DIR" >> "$DIR_MANIFEST"
  fi
  info "Writing isolated Umbriel + Noctalia config to $UMBRIEL_CFG..."
  cat > "$UMBRIEL_CFG" <<'EOF'
# Isolated Noctalia Trial Config (Umbriel + Noctalia)
# Managed by arch-niri-hypr-dux/try-noctalia/install.sh

[general]
autostart = [
    "noctalia",
    "kanshi",
    "/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"
]
mod_key = "Super"
xwayland = true

[layout]
mode = "scrolling"
extent_presets = [0.333, 0.5, 0.667]

[layout.scrolling]
default_extent_fraction = 0.5

[keybinds]
# Terminal, file manager (Luciole), launcher
"Mod+Return"      = "spawn kitty"
"Mod+E"           = "spawn luciole"
"Mod+Space"       = "spawn noctalia msg panel-toggle launcher"

# Shared apps (uses your existing Chrome, Firefox, Telegram profiles)
"Mod+B"           = "spawn google-chrome-stable"
"Mod+Shift+B"     = "spawn firefox"

# Windows & Noctalia shell controls
"Mod+Q"           = "window-close"
"Mod+F"           = "window-toggle-fullscreen"
"Mod+Shift+F"     = "spawn noctalia msg bar-toggle"
"Mod+T"           = "window-toggle-floating"
"Mod+V"           = "spawn noctalia msg panel-toggle clipboard"
"Mod+L"           = "spawn noctalia msg session lock"
"Mod+Shift+L"     = "spawn noctalia msg session lock && sleep 1 && systemctl suspend"

# Focus navigation
"Mod+Left"        = "window-focus-left"
"Mod+Right"       = "window-focus-right"
"Mod+Up"          = "window-focus-up"
"Mod+Down"        = "window-focus-down"
"Mod+H"           = "window-focus-left"
"Mod+J"           = "window-focus-down"
"Mod+K"           = "window-focus-up"

# Workspaces 1..5
"Mod+1"           = "workspace-switch --index 1"
"Mod+2"           = "workspace-switch --index 2"
"Mod+3"           = "workspace-switch --index 3"
"Mod+4"           = "workspace-switch --index 4"
"Mod+5"           = "workspace-switch --index 5"
"Mod+Shift+1"     = "window-move-to-workspace --index 1"
"Mod+Shift+2"     = "window-move-to-workspace --index 2"
"Mod+Shift+3"     = "window-move-to-workspace --index 3"
"Mod+Shift+4"     = "window-move-to-workspace --index 4"
"Mod+Shift+5"     = "window-move-to-workspace --index 5"

# Screenshots (via Noctalia)
"Print"           = "spawn noctalia msg screenshot-region"
"Ctrl+Print"      = "spawn noctalia msg screenshot-fullscreen"
"Alt+Print"       = "spawn noctalia msg screenshot-fullscreen all"
"Mod+Shift+S"     = "spawn noctalia msg screenshot-region"

# Exit back to SDDM (pick Niri anytime to return)
"Mod+Shift+E"     = "session-quit"
EOF

  if command -v umbriel &>/dev/null; then
    info "Validating Umbriel config..."
    umbriel config validate || warn "umbriel config validate reported an issue — inspect $UMBRIEL_CFG before logging in."
  fi
else
  warn "$UMBRIEL_CFG already exists — leaving it untouched."
fi

info "Noctalia trial installed cleanly!"
echo "  - Your existing Niri + DMS session was NOT touched."
echo "  - Log out (Mod+Shift+E) and select 'Umbriel' in SDDM to try Noctalia."
echo "  - Chrome (Mod+B), Firefox (Mod+Shift+B), and Telegram (from launcher) work with your existing logins."
echo "  - To completely remove this trial anytime (from Niri or a TTY), run:"
echo "      ${HOME}/arch-niri-hypr-dux/try-noctalia/uninstall.sh"
