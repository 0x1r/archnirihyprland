#!/usr/bin/env bash
# Phase 1: Adaptive, Zero-Bloat Arch Linux Base Installation (Run from Live ISO as root)
set -euo pipefail

TIMEZONE="${TIMEZONE:-Asia/Kolkata}"
LOCALE="${LOCALE:-en_US.UTF-8}"
KEYMAP="${KEYMAP:-us}"
SWAP_SIZE="${SWAP_SIZE:-8G}"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }

detect_cpu_ucode() {
  if grep -q "AuthenticAMD" /proc/cpuinfo; then
    echo "amd-ucode"
  elif grep -q "GenuineIntel" /proc/cpuinfo; then
    echo "intel-ucode"
  fi
}

part1() {
  [[ $EUID -eq 0 ]] || die "Run this script as root from the Arch Live ISO."
  [[ -d /sys/firmware/efi/efivars ]] || die "UEFI mode is required."

  clear
  info "Starting Adaptive Arch Linux Base Installation (Niri + Hyprland + Dux Shell)"
  lsblk -d -o NAME,SIZE,MODEL

  read -rp "Update Live ISO mirrorlist with reflector before installing? [y/N]: " reflect
  if [[ "${reflect,,}" == "y" ]]; then
    info "Updating mirrorlist..."
    reflector --latest 15 --protocol https --sort rate --save /etc/pacman.d/mirrorlist
  fi

  sed -i 's/^#Color/Color/' /etc/pacman.conf
  sed -i 's/^#ParallelDownloads = .*/ParallelDownloads = 15/' /etc/pacman.conf

  info "Syncing keyring and clock..."
  loadkeys "$KEYMAP"
  timedatectl set-ntp true
  pacman -Sy --noconfirm archlinux-keyring

  echo ""
  lsblk -d -o NAME,SIZE,TYPE,MODEL
  read -rp "Do you want to open cfdisk to partition a disk? [y/N]: " run_cfdisk
  if [[ "${run_cfdisk,,}" == "y" ]]; then
    read -rp "Enter WHOLE disk to partition (e.g., /dev/nvme0n1 or /dev/sda — NOT a partition): " drive
    [[ -b "$drive" ]] || die "Invalid block device: $drive"
    [[ "$(lsblk -no TYPE "$drive" | head -n1)" == "disk" ]] || die "$drive is a partition, not a whole disk! Pass e.g. /dev/sda instead."
    echo "Note: Create an EFI partition (if not dual-booting) and a Linux root partition."
    read -rp "Press Enter to open cfdisk on $drive..."
    cfdisk "$drive"
  fi

  clear
  lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
  echo ""
  read -rp "Enter Linux root partition (e.g., /dev/sda2 or /dev/nvme0n1p2): " root_part
  [[ -b "$root_part" ]] || die "Invalid partition: $root_part"

  read -rp "Did you create a NEW EFI partition to format? (Choose 'n' if reusing existing EFI like /dev/nvme0n1p2) [y/N]: " fmt_efi
  read -rp "Enter EFI partition (e.g., /dev/nvme0n1p2, or leave blank to skip): " efi_part
  if [[ -n "$efi_part" ]]; then
    [[ -b "$efi_part" ]] || die "Invalid EFI partition: $efi_part"
  fi

  info "Formatting root partition ($root_part) as ext4..."
  mkfs.ext4 -F "$root_part"

  if [[ -n "$efi_part" && "${fmt_efi,,}" == "y" ]]; then
    info "Formatting EFI partition ($efi_part) as FAT32..."
    mkfs.vfat -F 32 "$efi_part"
  fi

  info "Mounting partitions..."
  mount -o noatime "$root_part" /mnt
  if [[ -n "$efi_part" ]]; then
    mkdir -p /mnt/boot/efi
    mount "$efi_part" /mnt/boot/efi
  fi

  local ucode_pkg
  ucode_pkg="$(detect_cpu_ucode)"
  info "Installing base system via pacstrap (CPU microcode: ${ucode_pkg:-none})..."
  # shellcheck disable=SC2086
  pacstrap -K /mnt base base-devel linux linux-headers linux-firmware $ucode_pkg git vim networkmanager pciutils

  info "Generating /etc/fstab (with noatime on /)..."
  genfstab -U /mnt >> /mnt/etc/fstab
  sed -i 's/\srelatime/ noatime/g' /mnt/etc/fstab

  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  cp -r "$script_dir" /mnt/root/arch-niri-hypr-dux
  chmod +x /mnt/root/arch-niri-hypr-dux/*.sh

  info "Entering chroot for Phase 1 Part 2..."
  arch-chroot /mnt /root/arch-niri-hypr-dux/install.sh --chroot

  info "Base installation complete! Run 'umount -R /mnt && reboot'."
  info "After reboot, log in as your user and run: ~/arch-niri-hypr-dux/post-install.sh"
}

part2_chroot() {
  clear
  info "Configuring system inside chroot..."

  sed -i 's/^#Color/Color/' /etc/pacman.conf
  grep -q '^ILoveCandy' /etc/pacman.conf || sed -i '/^Color/a ILoveCandy' /etc/pacman.conf
  sed -i 's/^#ParallelDownloads = .*/ParallelDownloads = 15/' /etc/pacman.conf
  sed -i "s/^#MAKEFLAGS=.*/MAKEFLAGS=\"-j$(nproc)\"/" /etc/makepkg.conf

  ln -sf "/usr/share/zoneinfo/${TIMEZONE}" /etc/localtime
  hwclock --systohc
  sed -i "s/^#${LOCALE}/${LOCALE}/" /etc/locale.gen
  locale-gen
  echo "LANG=${LOCALE}" > /etc/locale.conf
  echo "KEYMAP=${KEYMAP}" > /etc/vconsole.conf

  read -rp "Enter hostname: " hostname
  [[ -n "$hostname" ]] || die "Hostname cannot be empty."
  echo "$hostname" > /etc/hostname
  cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${hostname}.localdomain ${hostname}
EOF

  info "Configuring ZRAM (zstd)..."
  pacman -S --noconfirm --needed zram-generator
  cat > /etc/systemd/zram-generator.conf <<EOF
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
EOF

  read -rp "Also create an ${SWAP_SIZE} disk swapfile (only needed for hibernation)? [y/N]: " use_swapfile
  if [[ "${use_swapfile,,}" == "y" ]]; then
    info "Creating ${SWAP_SIZE} swapfile..."
    mkswap -U clear --size "$SWAP_SIZE" --file /swapfile
    swapon /swapfile
    echo "/swapfile   none   swap   defaults   0 0" >> /etc/fstab
  fi

  # Auto-detect GPUs via lspci (and VM guest via systemd-detect-virt)
  local gpu_info has_intel=0 has_nvidia=0 has_nvidia_legacy=0 has_amd=0 is_vm=0
  if systemd-detect-virt --vm --quiet 2>/dev/null; then
    is_vm=1
  fi
  gpu_info="$(lspci | grep -iE 'vga|3d|display' || true)"
  if echo "$gpu_info" | grep -qi "intel"; then has_intel=1; fi
  if echo "$gpu_info" | grep -qi "nvidia"; then
    has_nvidia=1
    # Maxwell / Pascal / Volta (no GSP) are unsupported by nvidia-open (590+ / 620+)
    # and require the AUR nvidia-580xx-dkms branch, installed in post-install.sh.
    if echo "$gpu_info" | grep -qiE '\b(GM|GP|GV)[0-9]{3}|GeForce (MX[123][0-9]{2}|GTX (750|9[0-9]{2}|10[0-9]{2})|GT 1030)|Quadro [MP][0-9]|TITAN (X|Xp|V)\b'; then
      has_nvidia_legacy=1
    fi
  fi
  if echo "$gpu_info" | grep -qiE '\b(amd|ati|radeon)\b'; then has_amd=1; fi

  local gpu_pkgs=() mkinit_mods=()
  if [[ $is_vm -eq 1 ]]; then
    gpu_pkgs+=(mesa vulkan-virtio qemu-guest-agent spice-vdagent)
  fi
  if [[ $has_intel -eq 1 ]]; then
    gpu_pkgs+=(mesa vulkan-intel vulkan-icd-loader intel-media-driver libva-utils)
    mkinit_mods+=(i915)
  fi
  if [[ $has_amd -eq 1 ]]; then
    gpu_pkgs+=(mesa vulkan-radeon vulkan-icd-loader)
    mkinit_mods+=(amdgpu)
  fi
  if [[ $has_nvidia -eq 1 ]]; then
    if [[ $has_nvidia_legacy -eq 1 ]]; then
      gpu_pkgs+=(dkms)
      info "Pre-Turing NVIDIA GPU detected (no GSP); deferring nvidia-580xx-dkms to post-install.sh."
    else
      gpu_pkgs+=(nvidia-open nvidia-utils nvidia-settings)
      if [[ $has_intel -eq 1 || $has_amd -eq 1 ]]; then
        gpu_pkgs+=(nvidia-prime)
      fi
      mkinit_mods+=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)
    fi
  fi

  info "Detected — VM:${is_vm} Intel:${has_intel} AMD:${has_amd} NVIDIA:${has_nvidia} (legacy:${has_nvidia_legacy})"
  pacman -S --noconfirm --needed \
    grub efibootmgr os-prober mtools dosfstools ntfs-3g \
    pacman-contrib reflector rsync openssh avahi nss-mdns \
    bluez bluez-utils firewalld power-profiles-daemon acpid \
    pipewire pipewire-alsa pipewire-pulse pipewire-jack sof-firmware \
    "${gpu_pkgs[@]}"

  if [[ ${#mkinit_mods[@]} -gt 0 ]]; then
    sed -i "s/^MODULES=(.*)/MODULES=(${mkinit_mods[*]})/" /etc/mkinitcpio.conf
  fi
  mkinitcpio -P

  info "Installing GRUB bootloader..."
  sed -i 's/^#GRUB_DISABLE_OS_PROBER=false/GRUB_DISABLE_OS_PROBER=false/' /etc/default/grub
  if ! grep -q "GRUB_DISABLE_OS_PROBER=false" /etc/default/grub; then
    echo "GRUB_DISABLE_OS_PROBER=false" >> /etc/default/grub
  fi
  if [[ $has_nvidia -eq 1 && $has_nvidia_legacy -eq 0 ]]; then
    sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\(.*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 nvidia_drm.modeset=1 nvidia_drm.fbdev=1"/' /etc/default/grub
  fi

  if mountpoint -q /boot/efi; then
    grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=GRUB
    grub-mkconfig -o /boot/grub/grub.cfg
  else
    info "Skipping grub-install (/boot/efi is not mounted). Run grub-mkconfig on your main OS if dual-booting."
  fi

  info "Enabling system services..."
  systemctl enable \
    NetworkManager \
    systemd-timesyncd \
    bluetooth \
    sshd \
    avahi-daemon \
    power-profiles-daemon \
    firewalld \
    acpid \
    paccache.timer

  if [[ $is_vm -eq 1 ]]; then
    systemctl enable qemu-guest-agent
  fi

  info "Set root password:"
  passwd

  read -rp "Enter new username (lowercase): " username
  [[ "$username" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid username: $username"
  useradd -m -G wheel -s /bin/bash "$username"
  info "Set password for $username:"
  passwd "$username"

  echo "%wheel ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/99-archinstall-nopasswd
  chmod 440 /etc/sudoers.d/99-archinstall-nopasswd

  cp -r /root/arch-niri-hypr-dux "/home/${username}/arch-niri-hypr-dux"
  chown -R "${username}:${username}" "/home/${username}/arch-niri-hypr-dux"
}

if [[ "${1:-}" == "--chroot" ]]; then
  part2_chroot
else
  part1
fi
