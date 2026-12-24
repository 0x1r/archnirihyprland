#!/usr/bin/env bash
# Standalone Setup: Choose Compositor (Niri / Umbriel / Hyprland) AND Shell (Noctalia / DMS)
# Optimized for Intel UHD 620 / NVIDIA Optimus, JetBrainsMono Nerd Font, eDP-1 (1366x768) + HDMI-A-1 (1920x1080)
# Usage: ./setup-compositors.sh [--niri | --umbriel | --hyprland | --both | --all] [--noctalia | --dms] [--vm]
set -euo pipefail

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

INSTALL_NIRI=0
INSTALL_UMBRIEL=0
INSTALL_HYPR=0
COMP_CHOICE=""
SHELL_CHOICE=""
FORCE_VM=0

for arg in "$@"; do
  case "$arg" in
    --niri)     COMP_CHOICE="niri" ;;
    --umbriel)  COMP_CHOICE="umbriel" ;;
    --hyprland) COMP_CHOICE="hyprland" ;;
    --both)     COMP_CHOICE="both" ;;
    --all)      COMP_CHOICE="all" ;;
    --noctalia) SHELL_CHOICE="noctalia" ;;
    --dms)      SHELL_CHOICE="dms" ;;
    --vm)       FORCE_VM=1 ;;
    -h|--help)
      echo "Usage: $0 [--niri | --umbriel | --hyprland | --both | --all] [--noctalia | --dms] [--vm]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--niri | --umbriel | --hyprland | --both | --all] [--noctalia | --dms] [--vm]" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$COMP_CHOICE" ]]; then
  echo ""
  echo "Which compositor do you want to install?"
  echo "  1) Niri      (scrolling columns, mature)"
  echo "  2) Umbriel   (scrolling + dwindle + master + stacking, TOML config)"
  echo "  3) Hyprland  (dynamic dwindle tiling)"
  echo "  4) Both      (Niri + Hyprland)"
  echo "  5) All       (Niri + Umbriel + Hyprland)"
  read -rp "Choice [1/2/3/4/5, default 1]: " choice
  case "${choice:-1}" in
    1) COMP_CHOICE="niri" ;;
    2) COMP_CHOICE="umbriel" ;;
    3) COMP_CHOICE="hyprland" ;;
    4) COMP_CHOICE="both" ;;
    5) COMP_CHOICE="all" ;;
    *) echo "Invalid choice: $choice" >&2; exit 1 ;;
  esac
fi

if [[ -z "$SHELL_CHOICE" ]]; then
  echo ""
  echo "Which desktop shell do you want to pair with it?"
  echo "  1) Noctalia  (Recommended — lighter, cleaner, pairs with Luciole/Umbriel)"
  echo "  2) DMS       (Dux Modular Shell — Material You theming & built-in monitor profiles)"
  read -rp "Choice [1/2, default 1]: " s_choice
  case "${s_choice:-1}" in
    1) SHELL_CHOICE="noctalia" ;;
    2) SHELL_CHOICE="dms" ;;
    *) echo "Invalid choice: $s_choice" >&2; exit 1 ;;
  esac
fi

case "$COMP_CHOICE" in
  niri)     INSTALL_NIRI=1 ;;
  umbriel)  INSTALL_UMBRIEL=1 ;;
  hyprland) INSTALL_HYPR=1 ;;
  both)     INSTALL_NIRI=1; INSTALL_HYPR=1 ;;
  all)      INSTALL_NIRI=1; INSTALL_UMBRIEL=1; INSTALL_HYPR=1 ;;
esac

# Build package list for ONLY the selected compositor(s) and shell
BASE_PKGS=(
  xwayland-satellite
  xdg-desktop-portal-gtk
  kitty
  polkit-gnome
  grim
  slurp
  wl-clipboard
  brightnessctl
  ttf-jetbrains-mono-nerd
)

if [[ "$SHELL_CHOICE" == "noctalia" ]]; then
  BASE_PKGS+=(noctalia)
else
  BASE_PKGS+=(dux-shell matugen cava qt6-multimedia qt6ct wtype)
fi

if [[ $INSTALL_NIRI -eq 1 ]]; then
  BASE_PKGS+=(niri xdg-desktop-portal-gnome)
fi
if [[ $INSTALL_UMBRIEL -eq 1 ]]; then
  BASE_PKGS+=(umbriel xdg-desktop-portal-umbriel)
fi
if [[ $INSTALL_HYPR -eq 1 ]]; then
  BASE_PKGS+=(hyprland xdg-desktop-portal-hyprland)
fi

# Install packages (supports CachyOS/AUR fallback if a package is not in pacman repos)
AUR_HELPER=""
if command -v paru &>/dev/null; then AUR_HELPER="paru"
elif command -v yay &>/dev/null; then AUR_HELPER="yay"
fi

PACMAN_PKGS=()
FALLBACK_PKGS=()
for pkg in "${BASE_PKGS[@]}"; do
  if pacman -Si "$pkg" &>/dev/null; then
    PACMAN_PKGS+=("$pkg")
  else
    FALLBACK_PKGS+=("$pkg")
  fi
done

info "Installing packages for compositor='${COMP_CHOICE}' shell='${SHELL_CHOICE}'..."
sudo pacman -S --noconfirm --needed "${PACMAN_PKGS[@]}"

if [[ ${#FALLBACK_PKGS[@]} -gt 0 ]]; then
  if [[ -n "$AUR_HELPER" ]]; then
    info "Installing packages from AUR via ${AUR_HELPER}: ${FALLBACK_PKGS[*]}"
    "$AUR_HELPER" -S --noconfirm --needed "${FALLBACK_PKGS[@]}"
  else
    echo "WARNING: Not found in pacman repos (install manually from AUR): ${FALLBACK_PKGS[*]}" >&2
  fi
fi

# Shell-specific startup & IPC commands
if [[ "$SHELL_CHOICE" == "noctalia" ]]; then
  SHELL_LABEL="Noctalia"
  SHELL_START_KDL='spawn-at-startup "noctalia"'
  SHELL_START_TOML='"noctalia"'
  SHELL_START_HYPR='hl.exec_cmd("noctalia")'
  SHELL_LAUNCHER_KDL='spawn "noctalia" "msg" "panel-toggle" "launcher"'
  SHELL_CLIPBOARD_KDL='spawn "noctalia" "msg" "panel-toggle" "clipboard"'
  SHELL_LOCK_KDL='spawn "noctalia" "msg" "session" "lock"'
  SHELL_SUSPEND_KDL='spawn-sh "noctalia msg session lock && sleep 1 && systemctl suspend"'
  SHELL_BAR_KDL='spawn "noctalia" "msg" "bar-toggle"'
  SHELL_LAUNCHER_CMD='noctalia msg panel-toggle launcher'
  SHELL_CLIPBOARD_CMD='noctalia msg panel-toggle clipboard'
  SHELL_LOCK_CMD='noctalia msg session lock'
  SHELL_SUSPEND_CMD='noctalia msg session lock && sleep 1 && systemctl suspend'
  SHELL_BAR_CMD='noctalia msg bar-toggle'
else
  SHELL_LABEL="DMS"
  SHELL_START_KDL='spawn-at-startup "dms" "run"'
  SHELL_START_TOML='"dms run"'
  SHELL_START_HYPR='hl.exec_cmd("dms run")'
  SHELL_LAUNCHER_KDL='spawn "dms" "ipc" "call" "spotlight" "toggle"'
  SHELL_CLIPBOARD_KDL='spawn "dms" "ipc" "call" "clipboard" "toggle"'
  SHELL_LOCK_KDL='spawn "dms" "ipc" "call" "lock" "lock"'
  SHELL_SUSPEND_KDL='spawn-sh "dms ipc call lock lock && sleep 1 && systemctl suspend"'
  SHELL_BAR_KDL='spawn "dms" "ipc" "call" "bar" "toggle" "index" "0"'
  SHELL_LAUNCHER_CMD='dms ipc call spotlight toggle'
  SHELL_CLIPBOARD_CMD='dms ipc call clipboard toggle'
  SHELL_LOCK_CMD='dms ipc call lock lock'
  SHELL_SUSPEND_CMD='dms ipc call lock lock && sleep 1 && systemctl suspend'
  SHELL_BAR_CMD='dms ipc call bar toggle index 0'
fi

# Detect VM guest (QEMU/KVM)
IS_VM=0
BLUR_ENABLED="true"
if [[ $FORCE_VM -eq 1 ]] || systemd-detect-virt --vm --quiet 2>/dev/null; then
  IS_VM=1
  BLUR_ENABLED="false"
fi

# Detect Intel iGPU DRM card (0x8086) to prevent Optimus NVIDIA wake-up jitters on Hyprland
INTEL_CARD=""
for dev in /sys/class/drm/card[0-9]*/device/vendor; do
  if [[ -f "$dev" ]] && grep -q "0x8086" "$dev"; then
    card_name="$(basename "$(dirname "$(dirname "$dev")")")"
    INTEL_CARD="/dev/dri/${card_name}"
    break
  fi
done

if [[ "$SHELL_CHOICE" == "dms" ]] && command -v dms &>/dev/null; then
  info "Running dms setup..."
  dms setup || true
fi

# ------------------------------------------------------------------------------
# 0. Kitty Terminal Config (JetBrainsMono Nerd Font)
# ------------------------------------------------------------------------------
KITTY_CFG="${HOME}/.config/kitty/kitty.conf"
mkdir -p "$(dirname "$KITTY_CFG")"
if [[ ! -f "$KITTY_CFG" ]]; then
  info "Configuring Kitty with JetBrainsMono Nerd Font..."
  cat > "$KITTY_CFG" <<'EOF'
font_family      JetBrainsMono Nerd Font
bold_font        auto
italic_font      auto
bold_italic_font auto
font_size        20.0
confirm_os_window_close 0
window_padding_width 6
EOF
fi

# ------------------------------------------------------------------------------
# 1. Cheatsheet (~/.config/niri/cheatsheet.txt)
# ------------------------------------------------------------------------------
CHEATSHEET="${HOME}/.config/niri/cheatsheet.txt"
mkdir -p "$(dirname "$CHEATSHEET")"
cat > "$CHEATSHEET" <<EOF
====================================================================
   NIRI / UMBRIEL / HYPRLAND + ${SHELL_LABEL} — QUICK CHEATSHEET
====================================================================

 [ESSENTIALS]
  Super + Enter          Open Kitty terminal
  Super + Space          Open ${SHELL_LABEL} App Launcher
  Super + L              Lock screen (${SHELL_LABEL})
  Super + Shift + L      Lock screen and suspend (deep sleep)
  Super + V              Toggle clipboard history (${SHELL_LABEL})
  Super + D              Toggle show desktop (Niri empty workspace)
  Super + Q              Close active window
  Super + /  (or F1)     Show this cheatsheet
  Super + Shift + /      Show Niri built-in hotkey overlay (Niri only)
  Super + Shift + E      Logout / Return to SDDM

 [NAVIGATION & WINDOWS]
  Super + Arrow / HJK    Focus window / column
  Super + Shift + Arrow  Move window / column
  Super + 1..5           Switch to workspace 1..5
  Super + Shift + 1..5   Move window to workspace 1..5
  Super + F              Maximize column (Niri) / Fullscreen (Umbriel/Hyprland)
  Super + Shift + F      Toggle top bar visibility (${SHELL_LABEL})
  Super + R              Cycle column width 33% / 50% / 66%
  Super + C              Center focused column (Niri)
  Super + T              Toggle floating window

 [SCREENSHOTS & MEDIA]
  Super+Shift+S / Print  Interactive area screenshot
  Super+Ctrl+S / C+Print Screenshot entire screen
  Super+Alt+S / A+Print  Screenshot active window
  Volume / Brightness    Hardware media keys work automatically
====================================================================
EOF

# ------------------------------------------------------------------------------
# 2. Niri Configuration (~/.config/niri/config.kdl + show-desktop.py)
# ------------------------------------------------------------------------------
if [[ $INSTALL_NIRI -eq 1 ]]; then
  SHOW_DESKTOP="${HOME}/.config/niri/show-desktop.py"
  cat > "$SHOW_DESKTOP" <<'EOF'
#!/usr/bin/env python3
import json
import os
import subprocess
from pathlib import Path

STATE_FILE = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "niri-show-desktop"


def main() -> None:
    out = subprocess.check_output(["niri", "msg", "-j", "workspaces"], text=True)
    workspaces = json.loads(out)

    current = next((w for w in workspaces if w.get("is_focused")), None)
    if current is None:
        return

    same_output = [w for w in workspaces if w.get("output") == current.get("output")]
    empty_workspaces = [w for w in same_output if w.get("active_window_id") is None]

    # Currently showing a workspace with windows -> switch to empty workspace (desktop)
    if current.get("active_window_id") is not None:
        if not empty_workspaces:
            return
        target = max(empty_workspaces, key=lambda w: w["idx"])
        STATE_FILE.write_text(str(current["id"]))
        subprocess.run(
            ["niri", "msg", "action", "focus-workspace", str(target["idx"])],
            check=False,
        )
        return

    # Already on an empty workspace -> restore previously saved workspace if present
    if STATE_FILE.exists():
        saved_id = STATE_FILE.read_text().strip()
        STATE_FILE.unlink(missing_ok=True)
        prev = next(
            (w for w in same_output if str(w.get("id")) == saved_id),
            None,
        )
        if prev is not None and prev["id"] != current["id"]:
            subprocess.run(
                ["niri", "msg", "action", "focus-workspace", str(prev["idx"])],
                check=False,
            )
            return

    # Fallback if user navigated manually or saved workspace was closed
    subprocess.run(["niri", "msg", "action", "focus-workspace-previous"], check=False)


if __name__ == "__main__":
    main()
EOF
  chmod +x "$SHOW_DESKTOP"

  NIRI_CFG="${HOME}/.config/niri/config.kdl"
  if [[ ! -f "$NIRI_CFG" ]]; then
    info "Creating Niri + ${SHELL_LABEL} config at $NIRI_CFG..."
    {
      cat <<'EOF'
// Niri — Optimized Configuration
input {
    keyboard {
        xkb {
            layout "us"
        }
    }
    touchpad {
        tap
        natural-scroll
        dwt
    }
    focus-follows-mouse max-scroll-amount="0%"
}

EOF
      if [[ "$SHELL_CHOICE" == "dms" ]]; then
        echo '// Monitor layout is managed by DMS (see dms/outputs.kdl and ~/.config/dms/monitors.json)'
      else
        cat <<'EOF'
// Monitor layout (edit or manage via kanshi for automatic HDMI switching)
output "eDP-1" {
    mode "1366x768"
    scale 1
    position x=0 y=0
}

output "HDMI-A-1" {
    mode "1920x1080"
    scale 1
    position x=1366 y=0
}
EOF
      fi
      cat <<EOF

layout {
    gaps 8
    center-focused-column "never"
    preset-column-widths {
        proportion 0.33333
        proportion 0.5
        proportion 0.66667
    }
    default-column-width { proportion 0.5; }
    focus-ring {
        width 2
        active-color "#7aa2f7"
        inactive-color "#414868"
    }
}

animations {
    slowdown 0.85
}

prefer-no-csd
screenshot-path "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png"

window-rule {
    match app-id="^cheatsheet$"
    open-floating true
    default-column-width { proportion 0.6; }
}

${SHELL_START_KDL}
spawn-at-startup "/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"

binds {
    Mod+Return { spawn "kitty"; }
    Mod+Space  { ${SHELL_LAUNCHER_KDL}; }
    Mod+Slash  { spawn "kitty" "--class" "cheatsheet" "-e" "sh" "-c" "cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s"; }
    Mod+F1     { spawn "kitty" "--class" "cheatsheet" "-e" "sh" "-c" "cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s"; }
    Mod+Shift+Slash { show-hotkey-overlay; }

    Mod+Q       { close-window; }
    Mod+F       { maximize-column; }
    Mod+Shift+F { ${SHELL_BAR_KDL}; }
    Mod+R       { switch-preset-column-width; }
    Mod+C       { center-column; }
    Mod+T       { toggle-window-floating; }
    Mod+D       { spawn-sh "\$HOME/.config/niri/show-desktop.py"; }
    Mod+V       { ${SHELL_CLIPBOARD_KDL}; }
    Mod+L       { ${SHELL_LOCK_KDL}; }
    Mod+Shift+L { ${SHELL_SUSPEND_KDL}; }

    Mod+H     { focus-column-left; }
    Mod+J     { focus-window-down; }
    Mod+K     { focus-window-up; }
    Mod+Left  { focus-column-left; }
    Mod+Right { focus-column-right; }
    Mod+Down  { focus-window-down; }
    Mod+Up    { focus-window-up; }

    Mod+Shift+Left  { move-column-left; }
    Mod+Shift+Right { move-column-right; }
    Mod+Shift+Down  { move-window-down; }
    Mod+Shift+Up    { move-window-up; }

    Mod+1 { focus-workspace 1; }
    Mod+2 { focus-workspace 2; }
    Mod+3 { focus-workspace 3; }
    Mod+4 { focus-workspace 4; }
    Mod+5 { focus-workspace 5; }

    Mod+Shift+1 { move-column-to-workspace 1; }
    Mod+Shift+2 { move-column-to-workspace 2; }
    Mod+Shift+3 { move-column-to-workspace 3; }
    Mod+Shift+4 { move-column-to-workspace 4; }
    Mod+Shift+5 { move-column-to-workspace 5; }

    Print       { screenshot; }
    Ctrl+Print  { screenshot-screen; }
    Alt+Print   { screenshot-window; }
    Mod+Shift+S { screenshot; }
    Mod+Ctrl+S  { screenshot-screen; }
    Mod+Alt+S   { screenshot-window; }

    XF86AudioRaiseVolume allow-when-locked=true { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%+"; }
    XF86AudioLowerVolume allow-when-locked=true { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%-"; }
    XF86AudioMute        allow-when-locked=true { spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"; }
    XF86MonBrightnessUp   { spawn "brightnessctl" "set" "5%+"; }
    XF86MonBrightnessDown { spawn "brightnessctl" "set" "5%-"; }

    Mod+Shift+E { quit; }
}
EOF
      if [[ "$SHELL_CHOICE" == "dms" ]]; then
        echo ""
        echo "// DMS Include Configs"
        echo 'include "dms/outputs.kdl"'
      fi
    } > "$NIRI_CFG"

    if [[ "$SHELL_CHOICE" == "dms" ]]; then
      mkdir -p "${HOME}/.config/niri/dms"
      touch "${HOME}/.config/niri/dms/outputs.kdl"
    fi
  else
    info "Keeping existing $NIRI_CFG (cheatsheet saved at $CHEATSHEET)."
  fi
fi

# ------------------------------------------------------------------------------
# 3. Umbriel Configuration (~/.config/umbriel/config.toml)
# ------------------------------------------------------------------------------
if [[ $INSTALL_UMBRIEL -eq 1 ]]; then
  UMBRIEL_CFG="${HOME}/.config/umbriel/config.toml"
  mkdir -p "$(dirname "$UMBRIEL_CFG")"
  if [[ "$SHELL_CHOICE" == "noctalia" ]]; then
    UMB_SHOT_REGION="spawn noctalia msg screenshot-region"
    UMB_SHOT_OUTPUT="spawn noctalia msg screenshot-fullscreen"
    UMB_SHOT_ALL="spawn noctalia msg screenshot-fullscreen all"
  else
    UMB_SHOT_REGION='spawn sh -c '\''grim -g \"$(slurp)\" - | wl-copy'\'''
    UMB_SHOT_OUTPUT="spawn sh -c 'grim - | wl-copy'"
    UMB_SHOT_ALL="spawn sh -c 'grim - | wl-copy'"
  fi
  if [[ ! -f "$UMBRIEL_CFG" ]]; then
    info "Creating Umbriel + ${SHELL_LABEL} config at $UMBRIEL_CFG..."
    cat > "$UMBRIEL_CFG" <<EOF
# Umbriel + ${SHELL_LABEL} Configuration
[general]
autostart = [
    ${SHELL_START_TOML},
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
"Mod+Return"      = "spawn kitty"
"Mod+Space"       = "spawn ${SHELL_LAUNCHER_CMD}"
"Mod+Slash"       = "spawn kitty --class cheatsheet -e sh -c 'cat ~/.config/niri/cheatsheet.txt; echo; echo Press any key to close...; read -n 1 -s'"
"Mod+F1"          = "spawn kitty --class cheatsheet -e sh -c 'cat ~/.config/niri/cheatsheet.txt; echo; echo Press any key to close...; read -n 1 -s'"

"Mod+Q"           = "window-close"
"Mod+F"           = "window-toggle-fullscreen"
"Mod+Shift+F"     = "spawn ${SHELL_BAR_CMD}"
"Mod+T"           = "window-toggle-floating"
"Mod+V"           = "spawn ${SHELL_CLIPBOARD_CMD}"
"Mod+L"           = "spawn ${SHELL_LOCK_CMD}"
"Mod+Shift+L"     = "spawn ${SHELL_SUSPEND_CMD}"

"Mod+Left"        = "window-focus-left"
"Mod+Right"       = "window-focus-right"
"Mod+Up"          = "window-focus-up"
"Mod+Down"        = "window-focus-down"
"Mod+H"           = "window-focus-left"
"Mod+J"           = "window-focus-down"
"Mod+K"           = "window-focus-up"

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

"Print"           = "${UMB_SHOT_REGION}"
"Ctrl+Print"      = "${UMB_SHOT_OUTPUT}"
"Alt+Print"       = "${UMB_SHOT_ALL}"
"Mod+Shift+S"     = "${UMB_SHOT_REGION}"

"Mod+Shift+E"     = "session-quit"
EOF
    if command -v umbriel &>/dev/null; then
      umbriel config validate || echo "Note: check ~/.config/umbriel/config.toml with 'umbriel config validate'."
    fi
  else
    info "Keeping existing $UMBRIEL_CFG (cheatsheet saved at $CHEATSHEET)."
  fi
fi

# ------------------------------------------------------------------------------
# 4. Hyprland Configuration (~/.config/hypr/hyprland.lua — Hyprland 0.57+ Lua syntax)
# ------------------------------------------------------------------------------
if [[ $INSTALL_HYPR -eq 1 ]]; then
  HYPR_CFG="${HOME}/.config/hypr/hyprland.lua"
  mkdir -p "$(dirname "$HYPR_CFG")"
  if [[ ! -f "$HYPR_CFG" ]]; then
    info "Creating zero-jitter Hyprland + ${SHELL_LABEL} config at $HYPR_CFG..."
    {
      echo "-- Hyprland + ${SHELL_LABEL} Configuration (Hyprland 0.57+ Lua format)"
      cat <<'EOF'
hl.monitor({ output = "eDP-1",    mode = "1366x768",  position = "0x0",    scale = 1 })
hl.monitor({ output = "HDMI-A-1", mode = "1920x1080", position = "1366x0", scale = 1 })
hl.monitor({ output = "",         mode = "preferred", position = "auto",   scale = 1 })
EOF
      echo ""
      if [[ -n "$INTEL_CARD" && $IS_VM -eq 0 ]]; then
        echo "-- Pin Hyprland to Intel iGPU so NVIDIA dGPU stays asleep (prevents Optimus jitters)"
        echo "hl.env(\"AQ_DRM_DEVICES\", \"${INTEL_CARD}\")"
      fi
      cat <<EOF
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

hl.on("hyprland.start", function()
    ${SHELL_START_HYPR}
    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
end)

hl.config({
    input = {
        kb_layout = "us",
        follow_mouse = 1,
        touchpad = {
            natural_scroll = true,
            tap_to_click = true,
        },
    },
    general = {
        gaps_in = 4,
        gaps_out = 8,
        border_size = 2,
        col = {
            active_border = "rgba(7aa2f7ee)",
            inactive_border = "rgba(414868aa)",
        },
        layout = "dwindle",
    },
    decoration = {
        rounding = 8,
        shadow = { enabled = false },
        blur = {
            enabled = ${BLUR_ENABLED},
            size = 3,
            passes = 1,
            new_optimizations = true,
        },
    },
    animations = { enabled = true },
    misc = {
        disable_hyprland_logo = true,
    },
EOF
      if [[ $IS_VM -eq 1 ]]; then
        echo "    cursor = { no_hardware_cursors = true },"
      fi
      cat <<EOF
})

hl.curve("snappy", { type = "bezier", points = { {0.2, 0.9}, {0.2, 1.0} } })
hl.animation({ leaf = "windows",    enabled = true, speed = 3, bezier = "snappy", style = "slide" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 3, bezier = "snappy", style = "slide" })
hl.animation({ leaf = "fade",       enabled = true, speed = 2, bezier = "snappy" })

hl.window_rule({
    name   = "floating-cheatsheet",
    match  = { class = "^(cheatsheet)$" },
    float  = true,
    size   = "760 520",
    center = true,
})

local mainMod = "SUPER"

hl.bind(mainMod .. " + Return",    hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + Space",     hl.dsp.exec_cmd("${SHELL_LAUNCHER_CMD}"))
hl.bind(mainMod .. " + Slash",     hl.dsp.exec_cmd("kitty --class cheatsheet -e sh -c \"cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s\""))
hl.bind(mainMod .. " + F1",        hl.dsp.exec_cmd("kitty --class cheatsheet -e sh -c \"cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s\""))
hl.bind(mainMod .. " + Q",         hl.dsp.window.close())
hl.bind(mainMod .. " + F",         hl.dsp.window.fullscreen())
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.exec_cmd("${SHELL_BAR_CMD}"))
hl.bind(mainMod .. " + T",         hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + V",         hl.dsp.exec_cmd("${SHELL_CLIPBOARD_CMD}"))
hl.bind(mainMod .. " + L",         hl.dsp.exec_cmd("${SHELL_LOCK_CMD}"))
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.exec_cmd("${SHELL_SUSPEND_CMD}"))
hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exit())

hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

for i = 1, 5 do
    hl.bind(mainMod .. " + " .. i,         hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
end

hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+"),  { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),  { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set 5%+"),                      { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"),                      { locked = true, repeating = true })

hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })
EOF
    } > "$HYPR_CFG"
    if command -v Hyprland &>/dev/null; then
      Hyprland --verify-config -c "$HYPR_CFG" || echo "Note: check $HYPR_CFG with 'Hyprland --verify-config -c $HYPR_CFG'."
    fi
  else
    info "Keeping existing $HYPR_CFG (cheatsheet saved at $CHEATSHEET)."
  fi
fi

info "Setup complete! Log out and pick your installed session (${COMP_CHOICE} + ${SHELL_LABEL}) in your display manager."
info "Press Super + / (or Super + F1) anytime to open your commands cheatsheet!"
if [[ "$SHELL_CHOICE" == "noctalia" ]]; then
  info "Tip: Install 'kanshi' if you want automatic external HDMI <-> laptop screen switching with Noctalia."
fi
