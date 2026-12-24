#!/usr/bin/env bash
# Extra / Missing Dependencies (Nuvio Desktop runtime libs, Luciole, and Neovim)
# Works on both Arch Linux and CachyOS.
set -euo pipefail

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }

[[ $EUID -ne 0 ]] || { echo "Run as your normal user (uses sudo)." >&2; exit 1; }

PACKAGES=(
  # --- Nuvio Desktop runtime dependencies ---
  mpv              # Media playback backend engine (provides libmpv)
  gtk3             # GTK3 UI toolkit integration for the app window
  webkit2gtk-4.1   # WebKit2GTK runtime for embedded web/HTML content

  # --- File manager & editor ---
  luciole          # Smooth native Wayland file manager (from Noctalia)
  neovim           # Terminal text editor (also listed in pkglist.txt)
)

AUR_HELPER=""
if command -v paru &>/dev/null; then AUR_HELPER="paru"
elif command -v yay &>/dev/null; then AUR_HELPER="yay"
fi

PACMAN_PKGS=()
FALLBACK_PKGS=()
for pkg in "${PACKAGES[@]}"; do
  if pacman -Si "$pkg" &>/dev/null; then
    PACMAN_PKGS+=("$pkg")
  else
    FALLBACK_PKGS+=("$pkg")
  fi
done

info "Installing Nuvio dependencies, Luciole, and Neovim..."
if [[ ${#PACMAN_PKGS[@]} -gt 0 ]]; then
  sudo pacman -S --noconfirm --needed "${PACMAN_PKGS[@]}"
fi

if [[ ${#FALLBACK_PKGS[@]} -gt 0 ]]; then
  if [[ -n "$AUR_HELPER" ]]; then
    info "Installing packages from AUR via ${AUR_HELPER}: ${FALLBACK_PKGS[*]}"
    "$AUR_HELPER" -S --noconfirm --needed "${FALLBACK_PKGS[@]}"
  else
    echo "WARNING: Not found in pacman repos (install manually from AUR): ${FALLBACK_PKGS[*]}" >&2
  fi
fi

info "Done! All extra dependencies are installed."
