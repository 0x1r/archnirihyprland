#!/usr/bin/env bash
# Completely removes everything installed/created by try-noctalia/install.sh.
# Leaves Niri, DMS, Chrome, Firefox, Telegram, and pre-installed packages untouched.
#
# Usage: ./try-noctalia/uninstall.sh
set -euo pipefail

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }
warn() { echo -e "\n\033[1;33m[WARN]\033[0m $*"; }

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

# Safety: don't uninstall Umbriel while actively logged into it
if [[ "${XDG_CURRENT_DESKTOP:-}" == *umbriel* ]] || pgrep -x umbriel >/dev/null 2>&1; then
  warn "You appear to be inside a running Umbriel session."
  echo "Log out, switch back to 'Niri' in SDDM (or a TTY), and re-run this script." >&2
  exit 1
fi

STATE_DIR="${HOME}/.local/state/noctalia-trial"
PKG_MANIFEST="${STATE_DIR}/installed-pkgs"
DIR_MANIFEST="${STATE_DIR}/created-dirs"

PKGS_TO_REMOVE=()
if [[ -f "$PKG_MANIFEST" ]]; then
  while IFS= read -r pkg; do
    [[ -n "$pkg" ]] && pacman -Qq "$pkg" &>/dev/null && PKGS_TO_REMOVE+=("$pkg")
  done < "$PKG_MANIFEST"
fi

DIRS_TO_REMOVE=()
if [[ -f "$DIR_MANIFEST" ]]; then
  while IFS= read -r dir; do
    [[ -n "$dir" && -d "$dir" ]] && DIRS_TO_REMOVE+=("$dir")
  done < "$DIR_MANIFEST"
fi

echo ""
echo "===================================================================="
echo " Noctalia Trial Removal Plan"
echo "===================================================================="
if [[ ${#PKGS_TO_REMOVE[@]} -gt 0 ]]; then
  echo "Packages to remove (installed by try-noctalia only):"
  printf '  - %s\n' "${PKGS_TO_REMOVE[@]}"
else
  echo "Packages to remove: (none recorded)"
fi
if [[ ${#DIRS_TO_REMOVE[@]} -gt 0 ]]; then
  echo "Config directories to remove:"
  printf '  - %s\n' "${DIRS_TO_REMOVE[@]}"
else
  echo "Config directories to remove: (none recorded)"
fi
echo ""
echo "Kept untouched: Niri, DMS, Chrome, Firefox, Telegram, Kitty, and any pre-installed apps."
echo ""
read -rp "Proceed with complete removal? [y/N]: " confirm
if [[ "${confirm,,}" != "y" ]]; then
  info "Cancelled — nothing was removed."
  exit 0
fi

if [[ ${#PKGS_TO_REMOVE[@]} -gt 0 ]]; then
  info "Removing trial packages..."
  sudo pacman -Rns --noconfirm "${PKGS_TO_REMOVE[@]}"
fi

if [[ ${#DIRS_TO_REMOVE[@]} -gt 0 ]]; then
  info "Removing trial config directories..."
  for dir in "${DIRS_TO_REMOVE[@]}"; do
    rm -rf "$dir"
  done
fi

rm -rf "$STATE_DIR"

info "Noctalia trial completely removed! Your Niri + DMS session is untouched."
