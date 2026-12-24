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

info "Installing Nuvio dependencies, Luciole, and Neovim..."
sudo pacman -S --noconfirm --needed "${PACKAGES[@]}"

info "Done! All extra dependencies are installed."
