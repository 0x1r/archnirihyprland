# Arch Linux: Niri + Dux Modular Shell & Hyprland + Dux Modular Shell

A clean, zero-bloat Arch setup that installs **both** **Niri + Dux Modular Shell (`dux-shell` / `dms`)** and **Hyprland + Dux Modular Shell (`dux-shell` / `dms`)** so you can switch between them at the SDDM login screen and compare them yourself.

## Option A: Try on Your Current Arch System Right Now
If you already have Arch installed and want to pick your compositor (**Niri**, **Umbriel**, **Hyprland**, **Both**, or **All**) and shell (**Noctalia** or **DMS**):
```sh
chmod +x setup-compositors.sh
./setup-compositors.sh                  # Interactive prompts for compositor & shell
./setup-compositors.sh --niri --noctalia # Or pass flags directly
```
Then log out and select your chosen session in SDDM.

## Option C: CachyOS Desktop Edition
If you installed the **CachyOS Desktop ISO** (KDE Plasma, GNOME, XFCE, etc.), use [`cachyos/setup-cachyos.sh`](cachyos/setup-cachyos.sh) — see [`cachyos/README.md`](cachyos/README.md). It lets you pick **Niri / Umbriel / Hyprland** and **Noctalia / DMS**, leaves GPU drivers to CachyOS `chwd`, and asks whether to **keep or safely remove** your existing desktop environment after installing your new session.

## Option B: Fresh Arch Install (Two Phases)
1. **Live ISO (`install.sh`):**
   * Auto-detects CPU microcode (`intel-ucode` / `amd-ucode`) and GPUs (`i915` / `amdgpu` / `nvidia` — installs `nvidia-open` for Turing+ and defers pre-Turing Maxwell/Pascal/Volta GPUs to `nvidia-580xx-dkms` from AUR in `post-install.sh`).
   * Configures ZRAM (`zstd`), `noatime`, `Color` + `ILoveCandy` + `ParallelDownloads = 15`, `MAKEFLAGS="-j$(nproc)"`, `paccache.timer`, and `power-profiles-daemon`.
   * Leaves `fstrim` and `reflector` manual (no background timers) and avoids `multilib` bloat.
2. **First Boot (`post-install.sh`):**
   * Runs `setup-compositors.sh`, installs `pkglist.txt` + `yay-bin` + `aurlist.txt`, enables `sddm`, sets up Zsh/Oh My Zsh/Powerlevel10k, and optionally adds your extra HDD to `/etc/fstab` (`nofail,x-systemd.device-timeout=10`).

---

## Testing in `virt-manager` (QEMU/KVM VM)
Both `install.sh` and `setup-compositors.sh` **automatically detect** when running inside a QEMU/KVM VM (or pass `--vm` to `setup-compositors.sh`):
* Installs `mesa`, `vulkan-virtio`, `qemu-guest-agent`, and `spice-vdagent` (and enables `qemu-guest-agent`).
* Sets `cursor { no_hardware_cursors = true }` in `hyprland.conf` so the mouse cursor doesn't disappear in `virt-manager`.

**Recommended `virt-manager` VM settings:**
* **Firmware:** UEFI (`OVMF_CODE.secboot.fd` or `OVMF_CODE.fd`)
* **Video:** `Virtio` with **3D acceleration** checked
* **Display Spice:** Listen type `None`, **OpenGL** checked (select your Intel UHD 620 render node)

---

## Anti-Jitter Optimizations Included
* **Hyprland `AQ_DRM_DEVICES`:** Automatically detects your Intel iGPU (`/dev/dri/cardX`) and pins Hyprland to it so your NVIDIA MX150 stays asleep and doesn't cause Optimus wake-up stutters.
* **Lightweight Blur:** Hyprland blur is set to `passes = 1`, `size = 3` (with `shadow` off and `vfr = true`) so Intel UHD 620 stays locked at smooth frame times.
* **Niri:** Uses `slowdown 0.85` and `prefer-no-csd` for snappy horizontal scrolling.

## Default Keybinds (Both Niri & Hyprland)
* `Super + Enter`: Open `kitty` terminal
* `Super + Space`: Toggle Dux Modular Shell (`dms`) spotlight/launcher
* `Super + L` / `Super + Shift + L`: Lock screen / lock and suspend (Niri)
* `Super + V`: Toggle clipboard history (Niri)
* `Super + D`: Toggle show desktop / empty workspace (Niri)
* `Super + T`: Toggle floating window (Niri)
* `Super + Q`: Close active window
* `Super + F`: Maximize / Fullscreen
* `Super + Arrow Keys`: Focus window / column
* `Super + 1..5`: Switch workspace
* `Super + Shift + S` (or `Print`): Interactive area screenshot (Niri)
* `Super + Shift + E`: Exit session (return to SDDM to try the other compositor)
