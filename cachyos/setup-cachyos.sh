#!/usr/bin/env bash
# CachyOS Desktop Edition -> Niri / Umbriel / Hyprland + Noctalia / DMS Setup
# Usage: ./cachyos/setup-cachyos.sh [--niri | --umbriel | --hyprland | --both | --all] [--noctalia | --dms] [--vm]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }
warn() { echo -e "\033[1;33m[WARN]\033[0m $*"; }

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

COMP_CHOICE=""
SHELL_CHOICE=""
EXTRA_FLAGS=()

for arg in "$@"; do
  case "$arg" in
    --niri)     COMP_CHOICE="niri" ;;
    --umbriel)  COMP_CHOICE="umbriel" ;;
    --hyprland) COMP_CHOICE="hyprland" ;;
    --both)     COMP_CHOICE="both" ;;
    --all)      COMP_CHOICE="all" ;;
    --noctalia) SHELL_CHOICE="noctalia" ;;
    --dms)      SHELL_CHOICE="dms" ;;
    --vm)       EXTRA_FLAGS+=("--vm") ;;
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

# 1. Friendly CachyOS check
if grep -qi "cachyos" /etc/os-release 2>/dev/null; then
  info "Detected CachyOS."
else
  warn "This system does not report as CachyOS in /etc/os-release — continuing anyway."
fi

# 2. Pick compositor(s) & shell FIRST so only what you choose gets installed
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

# 3. Sync system & verify AUR helper (CachyOS ships paru or yay)
info "Updating CachyOS packages..."
sudo pacman -Syu --noconfirm

AUR_HELPER=""
if command -v paru &>/dev/null; then
  AUR_HELPER="paru"
elif command -v yay &>/dev/null; then
  AUR_HELPER="yay"
fi

# 4. Install selected compositor + shell + Kitty + cheatsheet FIRST
#    (We never remove an existing DE until your new session is safely installed.)
info "Installing ${COMP_CHOICE} + ${SHELL_CHOICE}..."
"${REPO_DIR}/setup-compositors.sh" "--${COMP_CHOICE}" "--${SHELL_CHOICE}" "${EXTRA_FLAGS[@]}"

# 5. Optional: Install common desktop apps from pkglist.txt / aurlist.txt
read -rp $'\nInstall extra apps from pkglist.txt and aurlist.txt (thunar, neovim, chrome, vscode, etc.)? [y/N]: ' install_apps
if [[ "${install_apps,,}" == "y" ]]; then
  read_pkglist() { grep -vE '^\s*(#|$)' "$1" | awk '{print $1}'; }
  mapfile -t repo_pkgs < <(read_pkglist "${REPO_DIR}/pkglist.txt")
  sudo pacman -S --noconfirm --needed "${repo_pkgs[@]}"

  if [[ -n "$AUR_HELPER" ]]; then
    mapfile -t aur_pkgs < <(read_pkglist "${REPO_DIR}/aurlist.txt")
    "$AUR_HELPER" -S --noconfirm --needed "${aur_pkgs[@]}"
  else
    warn "No AUR helper (paru/yay) found; skipping aurlist.txt."
  fi
fi

# 6. Optional: Zsh + Oh My Zsh + Powerlevel10k + plugins (correct load order)
read -rp $'\nConfigure Zsh + Oh My Zsh + Powerlevel10k + plugins? [y/N]: ' setup_zsh
if [[ "${setup_zsh,,}" == "y" ]]; then
  sudo pacman -S --noconfirm --needed zsh zsh-completions git curl
  if [[ ! -d "${HOME}/.oh-my-zsh" ]]; then
    RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
  fi
  ZSH_CUSTOM="${ZSH_CUSTOM:-${HOME}/.oh-my-zsh/custom}"
  [[ -d "${ZSH_CUSTOM}/plugins/zsh-autosuggestions" ]] || \
    git clone https://github.com/zsh-users/zsh-autosuggestions "${ZSH_CUSTOM}/plugins/zsh-autosuggestions"
  [[ -d "${ZSH_CUSTOM}/plugins/zsh-syntax-highlighting" ]] || \
    git clone https://github.com/zsh-users/zsh-syntax-highlighting.git "${ZSH_CUSTOM}/plugins/zsh-syntax-highlighting"
  [[ -d "${ZSH_CUSTOM}/themes/powerlevel10k" ]] || \
    git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "${ZSH_CUSTOM}/themes/powerlevel10k"

  if [[ -f "${HOME}/.zshrc" ]]; then
    sed -i 's/^ZSH_THEME=.*/ZSH_THEME="powerlevel10k\/powerlevel10k"/' "${HOME}/.zshrc"
    sed -i 's/^plugins=(.*)/plugins=(git archlinux zsh-autosuggestions zsh-syntax-highlighting)/' "${HOME}/.zshrc"
  fi
  if [[ "$SHELL" != "/bin/zsh" ]]; then
    chsh -s /bin/zsh "$USER"
  fi
fi

# 7. Ensure a display manager stays enabled before touching any existing DE
ensure_dm() {
  if ! systemctl is-enabled sddm &>/dev/null && \
     ! systemctl is-enabled gdm &>/dev/null && \
     ! systemctl is-enabled lightdm &>/dev/null && \
     ! systemctl is-enabled ly &>/dev/null && \
     ! systemctl is-enabled greetd &>/dev/null; then
    info "Enabling SDDM login manager..."
    sudo pacman -S --noconfirm --needed sddm
    sudo systemctl enable sddm
  fi
}

# 8. Detect existing desktop environments (from CachyOS Desktop Edition) & offer to keep or replace
declare -A DE_CHECKS=(
  ["KDE Plasma"]="plasma-desktop"
  ["GNOME"]="gnome-shell"
  ["XFCE"]="xfce4-session"
  ["Cinnamon"]="cinnamon"
  ["MATE"]="mate-session-manager"
  ["LXQt"]="lxqt-session"
  ["Budgie"]="budgie-desktop"
)

declare -A DE_PKGS=(
  ["KDE Plasma"]="plasma-meta plasma-desktop plasma-workspace kwin plasma-nm plasma-pa plasma-systemmonitor powerdevil breeze breeze-gtk discover systemsettings baloo baloo-widgets plasma-welcome plasma-browser-integration plasma-thunderbolt plasma-vault plasma-firewall krunner kscreen konsole dolphin ark kate kwrite spectacle gwenview okular elisa haruna kwalletmanager partitionmanager cachyos-kde-settings"
  ["GNOME"]="gnome gnome-shell gnome-control-center gnome-session gnome-terminal nautilus mutter"
  ["XFCE"]="xfce4 xfce4-goodies xfce4-session xfwm4 xfdesktop xfce4-panel xfce4-settings"
  ["Cinnamon"]="cinnamon cinnamon-translations nemo"
  ["MATE"]="mate mate-extra mate-session-manager marco"
  ["LXQt"]="lxqt lxqt-session"
  ["Budgie"]="budgie-desktop budgie-control-center"
)

DETECTED_DES=()
for de_name in "${!DE_CHECKS[@]}"; do
  if pacman -Qq "${DE_CHECKS[$de_name]}" &>/dev/null; then
    DETECTED_DES+=("$de_name")
  fi
done

if [[ ${#DETECTED_DES[@]} -gt 0 ]]; then
  echo ""
  echo "===================================================================="
  echo " Existing desktop environment(s) detected: ${DETECTED_DES[*]}"
  echo "===================================================================="
  echo "What do you want to do?"
  echo "  1) Keep existing DE alongside ${COMP_CHOICE}  (Recommended — test first!)"
  echo "  2) Remove existing DE and replace it with ${COMP_CHOICE}"
  read -rp "Choice [1/2, default 1]: " de_choice

  if [[ "${de_choice:-1}" == "2" ]]; then
    # Guarantee SDDM is installed & enabled BEFORE removing any DE/DM
    sudo pacman -S --noconfirm --needed sddm
    if pacman -Qq gdm &>/dev/null; then
      sudo systemctl disable gdm 2>/dev/null || true
    fi
    sudo systemctl enable sddm

    REMOVE_LIST=()
    for de_name in "${DETECTED_DES[@]}"; do
      for pkg in ${DE_PKGS[$de_name]}; do
        if pacman -Qq "$pkg" &>/dev/null; then
          REMOVE_LIST+=("$pkg")
        fi
      done
    done
    # Remove GDM only if GNOME is being removed
    if [[ " ${DETECTED_DES[*]} " == *" GNOME "* ]] && pacman -Qq gdm &>/dev/null; then
      REMOVE_LIST+=("gdm")
    fi

    if [[ ${#REMOVE_LIST[@]} -gt 0 ]]; then
      echo ""
      echo "The following packages will be removed (SDDM, NetworkManager, PipeWire, and kitty are kept):"
      printf '  %s\n' "${REMOVE_LIST[@]}"
      echo ""
      warn "Tip: If you're currently logged into that DE, finish removing it or reboot right after."
      read -rp "Confirm removal? [y/N]: " confirm_rm
      if [[ "${confirm_rm,,}" == "y" ]]; then
        # Stop KDE Baloo background file indexer immediately if present
        if command -v balooctl6 &>/dev/null; then
          info "Disabling and purging Baloo file indexer..."
          balooctl6 suspend 2>/dev/null || true
          balooctl6 disable 2>/dev/null || true
          balooctl6 purge 2>/dev/null || true
        elif command -v balooctl &>/dev/null; then
          info "Disabling and purging Baloo file indexer..."
          balooctl suspend 2>/dev/null || true
          balooctl disable 2>/dev/null || true
          balooctl purge 2>/dev/null || true
        fi

        info "Removing old desktop environment packages..."
        # Use -R (or -Rs) without -c so shared libs / SDDM / DMS are never ripped out
        sudo pacman -Rs --noconfirm "${REMOVE_LIST[@]}" || {
          warn "Some packages are still needed by other apps — retrying with safe removal..."
          sudo pacman -R --noconfirm "${REMOVE_LIST[@]}" || warn "Could not remove all DE packages cleanly; check dependencies manually."
        }
        info "Old DE packages removed. SDDM is enabled so you can log straight into ${COMP_CHOICE}."
      else
        info "Cancelled DE removal — keeping existing DE."
      fi
    fi
  else
    ensure_dm
    info "Keeping existing DE (${DETECTED_DES[*]}) alongside ${COMP_CHOICE}."
  fi
else
  ensure_dm
fi

# 9. Optional: Strip extra CachyOS GUI bloat (keeps kernel, cachyos-settings, chwd, network, audio intact)
BLOAT_CANDIDATES=(
  cachyos-hello
  cachyos-packageinstaller
  baloo
  baloo-widgets
  btrfs-assistant
  snapper-support
  octopi
  pamac-aur
)
BLOAT_FOUND=()
for pkg in "${BLOAT_CANDIDATES[@]}"; do
  if pacman -Qq "$pkg" &>/dev/null; then
    BLOAT_FOUND+=("$pkg")
  fi
done
if [[ ${#BLOAT_FOUND[@]} -gt 0 ]]; then
  echo ""
  echo "Optional CachyOS/indexer bloat detected:"
  printf '  %s\n' "${BLOAT_FOUND[@]}"
  read -rp "Disable Baloo (if present) and remove these extra packages? [y/N]: " strip_bloat
  if [[ "${strip_bloat,,}" == "y" ]]; then
    if command -v balooctl6 &>/dev/null; then
      balooctl6 disable 2>/dev/null || true
      balooctl6 purge 2>/dev/null || true
    elif command -v balooctl &>/dev/null; then
      balooctl disable 2>/dev/null || true
      balooctl purge 2>/dev/null || true
    fi
    sudo pacman -Rs --noconfirm "${BLOAT_FOUND[@]}" || sudo pacman -R --noconfirm "${BLOAT_FOUND[@]}" || warn "Some packages could not be removed automatically."
  fi
fi

# 10. Optional: Install Nuvio dependencies, Luciole, and Neovim (dependencies.sh)
if [[ -x "${REPO_DIR}/dependencies.sh" ]]; then
  read -rp $'\nInstall extra dependencies from dependencies.sh (mpv, gtk3, webkit2gtk-4.1, luciole, neovim)? [y/N]: ' install_deps
  if [[ "${install_deps,,}" == "y" ]]; then
    "${REPO_DIR}/dependencies.sh"
  fi
fi

# 11. Helpful reminder for CachyOS hardware/GPU drivers (e.g. legacy NVIDIA 580xx on Pascal)
if command -v chwd &>/dev/null; then
  info "Note: CachyOS manages GPU drivers via 'chwd' (run 'sudo chwd -a' if you ever need to auto-detect/fix NVIDIA drivers)."
fi

info "CachyOS setup complete! Reboot or log out and select '${COMP_CHOICE}' in SDDM."
info "Press Super + / (or Super + F1) anytime to open your commands cheatsheet!"
