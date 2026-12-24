#!/usr/bin/env bash
# Enable and configure QEMU/KVM + virt-manager + libvirt networking
set -euo pipefail

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

IFACE="${IFACE:-$(ip route show default | awk '/default/ {print $5; exit}')}"
IFACE="${IFACE:-enp2s0f1}"

echo "==> Installing QEMU/KVM, virt-manager, and networking tools..."
sudo pacman -S --noconfirm --needed \
  virt-manager \
  qemu-desktop \
  libvirt \
  edk2-ovmf \
  dnsmasq \
  bridge-utils \
  iptables-nft

echo "==> Enabling and starting libvirtd..."
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt "$USER"

echo "==> Starting and enabling autostart for libvirt default network..."
sudo virsh net-autostart default || true
sudo virsh net-start default 2>/dev/null || true

echo "==> Adding iptables NAT/forwarding rules for virbr0 <-> ${IFACE}..."
sudo iptables -t nat -C POSTROUTING -s 192.168.122.0/24 ! -d 192.168.122.0/24 -j MASQUERADE 2>/dev/null || \
  sudo iptables -t nat -A POSTROUTING -s 192.168.122.0/24 ! -d 192.168.122.0/24 -j MASQUERADE

sudo iptables -C FORWARD -i virbr0 -o "$IFACE" -j ACCEPT 2>/dev/null || \
  sudo iptables -I FORWARD -i virbr0 -o "$IFACE" -j ACCEPT

sudo iptables -C FORWARD -i "$IFACE" -o virbr0 -m state --state RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || \
  sudo iptables -I FORWARD -i "$IFACE" -o virbr0 -m state --state RELATED,ESTABLISHED -j ACCEPT

echo "==> Verifying..."
sudo virsh net-list --all
systemctl status libvirtd --no-pager | grep Active || true
echo "==> Done! Launch with: GDK_BACKEND=x11 virt-manager"
