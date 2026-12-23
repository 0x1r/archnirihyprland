#!/usr/bin/env bash
# Optional Virtualization Setup (QEMU/KVM + virt-manager)
set -euo pipefail

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

echo "==> Installing QEMU/KVM and virt-manager..."
sudo pacman -S --noconfirm --needed \
  virt-manager \
  qemu-desktop \
  edk2-ovmf \
  dnsmasq \
  bridge-utils \
  iptables-nft

echo "==> Enabling libvirtd and adding $USER to libvirt group..."
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt "$USER"

echo "==> Done! Log out and back in for group changes to take effect."
