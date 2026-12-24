#!/usr/bin/env bash
# Standalone Setup: Install & Configure BOTH (Niri + Dux Shell) and (Hyprland + Dux Shell)
# Optimized for Intel UHD 620 / NVIDIA Optimus, JetBrainsMono Nerd Font, eDP-1 (1366x768) + HDMI-A-1 (1920x1080)
set -euo pipefail

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

info "Installing Niri, Hyprland, Dux Modular Shell (dms), portals, fonts, and terminal..."
sudo pacman -S --noconfirm --needed \
  niri \
  hyprland \
  dux-shell \
  xwayland-satellite \
  xdg-desktop-portal-gtk \
  xdg-desktop-portal-gnome \
  xdg-desktop-portal-hyprland \
  matugen \
  cava \
  qt6-multimedia \
  qt6ct \
  wtype \
  kitty \
  polkit-gnome \
  grim \
  slurp \
  wl-clipboard \
  brightnessctl \
  ttf-jetbrains-mono-nerd

# Detect VM guest (QEMU/KVM)
IS_VM=0
BLUR_ENABLED="true"
if [[ "${1:-}" == "--vm" ]] || systemd-detect-virt --vm --quiet 2>/dev/null; then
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

if command -v dms &>/dev/null; then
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
cat > "$CHEATSHEET" <<'EOF'
====================================================================
   NIRI & HYPRLAND + DUX MODULAR SHELL (DMS) — QUICK CHEATSHEET
====================================================================

 [ESSENTIALS]
  Super + Enter          Open Kitty terminal
  Super + Space          Open Dux (DMS) App Launcher / Spotlight
  Super + L              Lock screen (DMS)
  Super + Shift + L      Lock screen and suspend (deep sleep)
  Super + V              Toggle clipboard history (DMS)
  Super + D              Toggle show desktop (empty workspace)
  Super + Q              Close active window
  Super + /  (or F1)     Show this cheatsheet
  Super + Shift + /      Show Niri built-in hotkey overlay (Niri only)
  Super + Shift + E      Logout / Return to SDDM (switch Niri <-> Hyprland)

 [NAVIGATION & WINDOWS]
  Super + Arrow / HJK    Focus window / column
  Super + Shift + Arrow  Move window / column
  Super + 1..5           Switch to workspace 1..5
  Super + Shift + 1..5   Move window to workspace 1..5
  Super + F              Maximize column (Niri) / Fullscreen (Hyprland)
  Super + Shift + F      Toggle top bar visibility (DMS)
  Super + R              Cycle column width 33% / 50% / 66% (Niri)
  Super + C              Center focused column (Niri)
  Super + T              Toggle floating window

 [SCREENSHOTS & MEDIA]
  Super+Shift+S / Print  Interactive area screenshot (Niri)
  Super+Ctrl+S / C+Print Screenshot entire screen
  Super+Alt+S / A+Print  Screenshot active window
  Volume / Brightness    Hardware media keys work automatically
====================================================================
EOF

# ------------------------------------------------------------------------------
# 1b. Show-desktop toggle helper (~/.config/niri/show-desktop.py)
# ------------------------------------------------------------------------------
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

# ------------------------------------------------------------------------------
# 2. Niri Configuration (~/.config/niri/config.kdl)
# ------------------------------------------------------------------------------
NIRI_CFG="${HOME}/.config/niri/config.kdl"
if [[ ! -f "$NIRI_CFG" ]]; then
  info "Creating optimized Niri + Dux Shell config at $NIRI_CFG..."
  cat > "$NIRI_CFG" <<'EOF'
// Niri + Dux Modular Shell (DMS) — Optimized Configuration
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

// Monitor layout is managed by DMS (see dms/outputs.kdl and ~/.config/dms/monitors.json)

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

spawn-at-startup "dms" "run"
spawn-at-startup "/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"

binds {
    Mod+Return { spawn "kitty"; }
    Mod+Space  { spawn "dms" "ipc" "call" "spotlight" "toggle"; }
    Mod+Slash  { spawn "kitty" "--class" "cheatsheet" "-e" "sh" "-c" "cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s"; }
    Mod+F1     { spawn "kitty" "--class" "cheatsheet" "-e" "sh" "-c" "cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s"; }
    Mod+Shift+Slash { show-hotkey-overlay; }

    Mod+Q      { close-window; }
    Mod+F      { maximize-column; }
    Mod+Shift+F { spawn "dms" "ipc" "call" "bar" "toggle" "index" "0"; }
    Mod+R      { switch-preset-column-width; }
    Mod+C      { center-column; }
    Mod+T       { toggle-window-floating; }
    Mod+D       { spawn-sh "$HOME/.config/niri/show-desktop.py"; }
    Mod+V       { spawn "dms" "ipc" "call" "clipboard" "toggle"; }
    Mod+L       { spawn "dms" "ipc" "call" "lock" "lock"; }
    Mod+Shift+L { spawn-sh "dms ipc call lock lock && sleep 1 && systemctl suspend"; }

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

// DMS Include Configs
include "dms/outputs.kdl"
EOF
  mkdir -p "${HOME}/.config/niri/dms"
  touch "${HOME}/.config/niri/dms/outputs.kdl"
else
  info "Keeping existing $NIRI_CFG (cheatsheet saved at $CHEATSHEET)."
fi

# ------------------------------------------------------------------------------
# 3. Hyprland Configuration (~/.config/hypr/hyprland.conf)
# ------------------------------------------------------------------------------
HYPR_CFG="${HOME}/.config/hypr/hyprland.conf"
mkdir -p "$(dirname "$HYPR_CFG")"
if [[ ! -f "$HYPR_CFG" ]]; then
  info "Creating zero-jitter Hyprland + Dux Shell config at $HYPR_CFG..."
  {
    echo "# Hyprland + Dux Modular Shell (DMS) Configuration"
    echo "monitor=eDP-1,1366x768,0x0,1"
    echo "monitor=HDMI-A-1,1920x1080,1366x0,1"
    echo "monitor=,preferred,auto,1"
    echo ""
    if [[ -n "$INTEL_CARD" && $IS_VM -eq 0 ]]; then
      echo "# Pin Hyprland to Intel iGPU so NVIDIA dGPU stays asleep (prevents Optimus jitters)"
      echo "env = AQ_DRM_DEVICES,${INTEL_CARD}"
    fi
    if [[ $IS_VM -eq 1 ]]; then
      echo "# VM Guest optimization (prevents invisible cursor in virt-manager)"
      echo "cursor {"
      echo "    no_hardware_cursors = true"
      echo "}"
    fi
    cat <<'EOF'
env = XCURSOR_SIZE,24
env = QT_QPA_PLATFORMTHEME,qt6ct

exec-once = dms run
exec-once = /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1

input {
    kb_layout = us
    follow_mouse = 1
    touchpad {
        natural_scroll = true
        tap-to-click = true
    }
}

general {
    gaps_in = 4
    gaps_out = 8
    border_size = 2
    col.active_border = rgba(7aa2f7ee)
    col.inactive_border = rgba(414868aa)
    layout = dwindle
}

decoration {
    rounding = 8
    blur {
EOF
    echo "        enabled = ${BLUR_ENABLED}"
    cat <<'EOF'
        size = 3
        passes = 1
        new_optimizations = true
    }
    shadow {
        enabled = false
    }
}

animations {
    enabled = true
    bezier = snappy, 0.2, 0.9, 0.2, 1.0
    animation = windows, 1, 3, snappy, slide
    animation = workspaces, 1, 3, snappy, slide
    animation = fade, 1, 2, snappy
}

misc {
    vfr = true
    disable_hyprland_logo = true
}

windowrulev2 = float, class:^(cheatsheet)$
windowrulev2 = size 760 520, class:^(cheatsheet)$
windowrulev2 = center, class:^(cheatsheet)$

$mainMod = SUPER

bind = $mainMod, Return, exec, kitty
bind = $mainMod, Space, exec, dms ipc call spotlight toggle
bind = $mainMod, Slash, exec, kitty --class cheatsheet -e sh -c "cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s"
bind = $mainMod, F1, exec, kitty --class cheatsheet -e sh -c "cat ~/.config/niri/cheatsheet.txt; echo; echo 'Press any key to close...'; read -n 1 -s"
bind = $mainMod, Q, killactive,
bind = $mainMod, F, fullscreen,
bind = $mainMod, V, togglefloating,
bind = $mainMod SHIFT, E, exit,

bind = $mainMod, left, movefocus, l
bind = $mainMod, right, movefocus, r
bind = $mainMod, up, movefocus, u
bind = $mainMod, down, movefocus, d

bind = $mainMod, 1, workspace, 1
bind = $mainMod, 2, workspace, 2
bind = $mainMod, 3, workspace, 3
bind = $mainMod, 4, workspace, 4
bind = $mainMod, 5, workspace, 5

bind = $mainMod SHIFT, 1, movetoworkspace, 1
bind = $mainMod SHIFT, 2, movetoworkspace, 2
bind = $mainMod SHIFT, 3, movetoworkspace, 3
bind = $mainMod SHIFT, 4, movetoworkspace, 4
bind = $mainMod SHIFT, 5, movetoworkspace, 5

bindel = , XF86AudioRaiseVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+
bindel = , XF86AudioLowerVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
bindl = , XF86AudioMute, exec, wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
bindel = , XF86MonBrightnessUp, exec, brightnessctl set 5%+
bindel = , XF86MonBrightnessDown, exec, brightnessctl set 5%-

bindm = $mainMod, mouse:272, movewindow
bindm = $mainMod, mouse:273, resizewindow
EOF
  } > "$HYPR_CFG"
else
  info "Keeping existing $HYPR_CFG (cheatsheet saved at $CHEATSHEET)."
fi

info "Setup complete! Log out and pick either 'Niri' or 'Hyprland' in your display manager."
info "Press Super + / (or Super + F1) anytime to open your commands cheatsheet!"
