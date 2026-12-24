#!/usr/bin/env bash
# Disable, clean up, and remove QEMU/KVM, virt-manager, libvirt, and iptables rules
set -euo pipefail

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

IFACE="${IFACE:-$(ip route show default | awk '/default/ {print $5; exit}')}"
IFACE="${IFACE:-enp2s0f1}"

echo "==> Stopping/removing archlinux VM and default libvirt network..."
sudo virsh destroy archlinux 2>/dev/null || true
sudo virsh undefine archlinux --nvram --remove-all-storage 2>/dev/null || true
sudo virsh net-destroy default 2>/dev/null || true
sudo virsh net-autostart default --disable 2>/dev/null || true

echo "==> Removing iptables NAT/forwarding rules..."
sudo iptables -t nat -D POSTROUTING -s 192.168.122.0/24 ! -d 192.168.122.0/24 -j MASQUERADE 2>/dev/null || true
sudo iptables -D FORWARD -i virbr0 -o "$IFACE" -j ACCEPT 2>/dev/null || true
sudo iptables -D FORWARD -i "$IFACE" -o virbr0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
# Also clean up enp2s0f1 explicitly in case active interface changed
if [[ "$IFACE" != "enp2s0f1" ]]; then
  sudo iptables -D FORWARD -i virbr0 -o enp2s0f1 -j ACCEPT 2>/dev/null || true
  sudo iptables -D FORWARD -i enp2s0f1 -o virbr0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
fi

echo "==> Disabling libvirtd and sockets..."
sudo systemctl disable --now libvirtd libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket virtqemud.socket 2>/dev/null || true

echo "==> Removing virt-manager, QEMU, and libvirt packages..."
sudo pacman -Rns --noconfirm virt-manager qemu-desktop qemu-base libvirt dnsmasq edk2-ovmf vde2 2>/dev/null || true

orphans="$(pacman -Qdtq 2>/dev/null || true)"
if [[ -n "$orphans" ]]; then
  # shellcheck disable=SC2086
  sudo pacman -Rns --noconfirm $orphans 2>/dev/null || true
fi

sudo rm -rf /var/lib/libvirt/images/*
echo "==> QEMU/virt-manager fully cleaned up and removed."
