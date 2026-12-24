# Try Noctalia (Isolated Umbriel + Noctalia Trial)

Test **Umbriel + Noctalia + Luciole** completely alongside your existing **Niri + DMS** session — zero mixed configs, zero risk to your current setup, and 100% removable in one command.

## Install

```bash
cd ~/arch-niri-hypr-dux
chmod +x try-noctalia/install.sh try-noctalia/uninstall.sh
./try-noctalia/install.sh
```

What it does:
- Installs only the missing Noctalia stack packages: **`umbriel`**, **`xdg-desktop-portal-umbriel`**, **`noctalia`**, and **`luciole`** (records *only* newly installed ones in `~/.local/state/noctalia-trial/installed-pkgs`).
- Creates separate configs in **`~/.config/umbriel/config.toml`** and **`~/.config/noctalia/`** (never touches `~/.config/niri/`, `~/.config/dms/`, or `~/.config/hypr/`).
- Shares your already-installed **Chrome**, **Firefox**, and **Telegram** with all your existing logins/tabs.
- Runs `umbriel config validate` automatically.

## How to Test
1. Log out of Niri (`Mod+Shift+E`).
2. On the SDDM login screen, pick **`Umbriel`** and log in.
3. Handy shortcuts inside the trial:
   - `Super + Space` → Noctalia app launcher (find Telegram, VS Code, etc.)
   - `Super + Return` → Terminal (`kitty`)
   - `Super + E` → `luciole` file manager
   - `Super + B` → Google Chrome (`Super + Shift + B` → Firefox)
   - `Super + L` / `Super + Shift + L` → Lock / Lock + suspend
   - `Super + V` → Clipboard history
   - `Super + Shift + F` → Toggle Noctalia top bar
   - `Super + T` → Toggle floating
   - `Print` / `Super + Shift + S` → Region screenshot (Noctalia)
   - `Super + Shift + E` → Log out back to SDDM (pick **`Niri`** to return)

## Remove Completely

Log back into **Niri** (or a TTY), then run:

```bash
~/arch-niri-hypr-dux/try-noctalia/uninstall.sh
```

It prints the exact packages and config folders that **this trial** created, asks for `y/N`, removes them via `sudo pacman -Rns`, and leaves Niri, DMS, Chrome, Firefox, Telegram, and any pre-installed packages (like `luciole`) untouched.
