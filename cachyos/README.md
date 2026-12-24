# CachyOS Desktop Edition → Niri / Umbriel / Hyprland + Noctalia / DMS

Use this folder if you installed the **CachyOS Desktop ISO** (KDE Plasma, GNOME, XFCE, etc.) and want to switch cleanly to your chosen compositor + shell without installing unwanted ones or breaking your login screen.

## Quick Start

After booting into your fresh CachyOS desktop:

```bash
cd ~/arch-niri-hypr-dux
chmod +x setup-compositors.sh cachyos/setup-cachyos.sh
./cachyos/setup-cachyos.sh
```

Or pass flags directly to skip the prompts:

```bash
./cachyos/setup-cachyos.sh --niri --noctalia       # Niri + Noctalia (recommended lean combo)
./cachyos/setup-cachyos.sh --umbriel --noctalia    # Umbriel + Noctalia (4 layouts, TOML config)
./cachyos/setup-cachyos.sh --niri --dms            # Niri + DMS (Material You + auto monitor profiles)
./cachyos/setup-cachyos.sh --hyprland --noctalia   # Hyprland + Noctalia
./cachyos/setup-cachyos.sh --both --noctalia       # Niri + Hyprland + Noctalia
./cachyos/setup-cachyos.sh --all --noctalia        # Niri + Umbriel + Hyprland + Noctalia
./cachyos/setup-cachyos.sh --niri --noctalia --vm  # Inside a QEMU/KVM VM
```

## How the Script Works (Step by Step)

1. **Asks which compositor** (`1) Niri`, `2) Umbriel`, `3) Hyprland`, `4) Both`, `5) All`) — installs **only** what you select and its matching portal (`xdg-desktop-portal-gnome` / `xdg-desktop-portal-umbriel` / `xdg-desktop-portal-hyprland`).
2. **Asks which shell** (`1) Noctalia`, `2) DMS`):
   - **Noctalia** — lightweight, clean, pairs naturally with `umbriel` & `luciole`.
   - **DMS** — Material You theming (`matugen`), visualizer (`cava`), built-in monitor auto-profiles.
3. **Updates CachyOS** (`pacman -Syu`) and installs your selected compositor + shell + `kitty` + cheatsheet **first** (uses `paru`/`yay` automatically if a package isn't in pacman repos).
4. **Optionally installs** `../pkglist.txt` / `../aurlist.txt` and sets up **Zsh + Oh My Zsh + Powerlevel10k** (with `zsh-syntax-highlighting` loaded last).
5. **Detects your existing Desktop Environment** (KDE Plasma, GNOME, XFCE, Cinnamon, MATE, LXQt, or Budgie) and asks:
   ```text
   What do you want to do?
     1) Keep existing DE alongside niri  (Recommended — test first!)
     2) Remove existing DE and replace it with niri
   ```
   - **Option 1 (Recommended):** keeps your old DE intact so you can test your new session from SDDM first.
   - **Option 2 (Replace):** installs & enables **SDDM** first (disabling `gdm` if removing GNOME), disables & purges **`baloo`** (KDE file indexer), lists every DE/bloat package to remove (`konsole`, `dolphin`, `kate`, `okular`, `gwenview`, `spectacle`, `elisa`, `haruna`, `ark`, `baloo`, `cachyos-kde-settings`, etc.), asks for final `y/N` confirmation, and runs safe `pacman -Rs` (never `-Rc`).
6. **Optionally strips extra CachyOS GUI bloat** (`cachyos-hello`, `cachyos-packageinstaller`, `baloo`, `baloo-widgets`, `octopi`, etc.) while keeping `cachyos-settings`, the CachyOS kernel, and `chwd` intact.
7. **Optionally runs `../dependencies.sh`** (`mpv`, `gtk3`, `webkit2gtk-4.1`, `luciole`, `neovim`).

## GPU Drivers on CachyOS
CachyOS ships `chwd`, which handles both modern NVIDIA and legacy pre-Turing GPUs (like Maxwell/Pascal `580xx` / MX150) automatically — so this script leaves driver management to CachyOS:

```bash
sudo chwd -a
```
