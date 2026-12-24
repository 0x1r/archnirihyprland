#!/usr/bin/env bash
# Phase 2: Full Post-Install (Niri + Hyprland + Dux Shell, Apps, AUR, Zsh & Extra HDD)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUDO_DROPIN="/etc/sudoers.d/99-archinstall-nopasswd"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }

cleanup_sudoers() {
  if [[ -f "$SUDO_DROPIN" ]]; then
    info "Restoring standard sudo password prompt..."
    sudo rm -f "$SUDO_DROPIN"
  fi
}

trap cleanup_sudoers EXIT

[[ $EUID -ne 0 ]] || die "Do not run post-install.sh as root. Run as your normal user."

read_pkglist() {
  grep -vE '^\s*(#|$)' "$1" | awk '{print $1}'
}

# 1. Sync clock and update packages
info "Syncing clock and updating packages..."
sudo timedatectl set-ntp true
sudo pacman -Syu --noconfirm

# 2. Install Niri, Hyprland, and Dux Modular Shell (DMS) + configs
"${SCRIPT_DIR}/setup-compositors.sh"

IS_VM=0
if [[ "${1:-}" == "--vm" ]] || systemd-detect-virt --vm --quiet 2>/dev/null; then
  IS_VM=1
fi

# 3. Install official repository apps & SDDM
info "Installing official repository packages..."
if [[ $IS_VM -eq 1 ]]; then
  info "VM detected: installing minimal set (Firefox + essentials)..."
  sudo pacman -S --noconfirm --needed \
    sddm thunar thunar-archive-plugin file-roller xdg-user-dirs xdg-utils \
    firefox zsh zsh-completions neovim fastfetch htop bash-completion \
    terminus-font ttf-fantasque-nerd
else
  mapfile -t repo_pkgs < <(read_pkglist "${SCRIPT_DIR}/pkglist.txt")
  sudo pacman -S --noconfirm --needed "${repo_pkgs[@]}"
fi

# 4. Install yay (AUR helper)
if ! command -v yay &>/dev/null; then
  info "Installing yay-bin from AUR..."
  tmpdir="$(mktemp -d)"
  git clone https://aur.archlinux.org/yay-bin.git "${tmpdir}/yay-bin"
  (cd "${tmpdir}/yay-bin" && makepkg -si --noconfirm)
  rm -rf "$tmpdir"
fi

# 5. Install AUR packages
info "Installing AUR packages..."
if [[ $IS_VM -eq 1 ]]; then
  info "VM detected: installing only Chrome, Telegram, and fonts..."
  yay -S --noconfirm --needed \
    google-chrome telegram-desktop-bin \
    ttf-meslo-nerd-font-powerlevel10k ttf-joypixels
  rm -rf "${HOME}/.cache/yay/"*
else
  mapfile -t aur_pkgs < <(read_pkglist "${SCRIPT_DIR}/aurlist.txt")
  yay -S --noconfirm --needed "${aur_pkgs[@]}"
fi

# 6. Enable SDDM (lets you switch between Niri and Hyprland at login)
info "Enabling SDDM..."
sudo systemctl enable sddm

# 7. Zsh, Oh My Zsh, Plugins & Powerlevel10k
info "Configuring Zsh and Oh My Zsh..."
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
  sed -i 's/^plugins=(.*)/plugins=(git archlinux zsh-syntax-highlighting zsh-autosuggestions)/' "${HOME}/.zshrc"
fi

if [[ "$SHELL" != "/bin/zsh" ]]; then
  chsh -s /bin/zsh "$USER"
fi

# 8. Optional: Configure extra/external hard disk in /etc/fstab (read/write + nofail)
read -rp "Configure an extra/external hard disk in /etc/fstab (read/write, nofail)? [y/N]: " add_hdd
if [[ "${add_hdd,,}" == "y" ]]; then
  lsblk -f
  read -rp "Enter partition (e.g., /dev/sdb1) or UUID: " hdd_input
  if [[ -b "$hdd_input" ]]; then
    hdd_uuid="$(blkid -s UUID -o value "$hdd_input")"
    hdd_fstype="$(blkid -s TYPE -o value "$hdd_input")"
  else
    hdd_uuid="$hdd_input"
    read -rp "Enter filesystem type (ext4/ntfs/exfat) [ext4]: " hdd_fstype
    hdd_fstype="${hdd_fstype:-ext4}"
  fi

  if [[ -n "$hdd_uuid" ]]; then
    read -rp "Enter mount point [/mnt/hdd]: " hdd_mount
    hdd_mount="${hdd_mount:-/mnt/hdd}"
    sudo mkdir -p "$hdd_mount"

    case "$hdd_fstype" in
      ntfs|ntfs3)
        fstab_line="UUID=${hdd_uuid}  ${hdd_mount}  ntfs3  defaults,noatime,nofail,x-systemd.device-timeout=10,uid=$(id -u),gid=$(id -g)  0 0"
        ;;
      exfat|vfat)
        fstab_line="UUID=${hdd_uuid}  ${hdd_mount}  ${hdd_fstype}  defaults,noatime,nofail,x-systemd.device-timeout=10,uid=$(id -u),gid=$(id -g)  0 0"
        ;;
      *)
        fstab_line="UUID=${hdd_uuid}  ${hdd_mount}  ${hdd_fstype}  defaults,noatime,nofail,x-systemd.device-timeout=10  0 2"
        ;;
    esac

    if ! grep -q "$hdd_uuid" /etc/fstab; then
      echo "$fstab_line" | sudo tee -a /etc/fstab >/dev/null
    fi
    sudo mount -a || true
    if [[ "$hdd_fstype" == "ext4" ]]; then
      sudo chown "${USER}:${USER}" "$hdd_mount"
    fi
    info "Configured ${hdd_mount} in /etc/fstab."
  else
    echo "Skipping fstab: could not determine UUID."
  fi
fi

info "Post-installation complete!"
echo "Reboot (or run 'sudo systemctl start sddm') and pick Niri or Hyprland in SDDM."
echo "Optional: Run '${SCRIPT_DIR}/install-vm.sh' if you want QEMU/KVM + virt-manager."
