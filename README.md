# Omarchy on iPad (JIT v2 — Apple Metal GPU + TXM JIT)

Run a full, GPU-accelerated **Omarchy (Arch Linux ARM64 + Hyprland + Quickshell)** desktop natively on iPadOS 27 using **UTM v5.0.9+**, **Apple Metal (`virtio-gpu-gl-pci`)**, and **on-device TXM JIT** via **StikDebug 3.2.2 + LocalDevVPN** — no jailbreak and no tethered Mac required after setup.

![Omarchy running live on iPad with Apple Metal virtio-gpu-gl-pci](assets/ipad-live-metal.jpg)

![Omarchy Menu and Foot Terminal on iPad](assets/omarchy-ipad-menu.jpg)

---

## Verified Benchmarks

Measured on the same ARM64 Omarchy guest image (`3072 MiB` RAM, `JITCacheSize = 256 MiB` for JIT builds):

| Build / Backend | `systemd` Boot | `graphical.target` | `hyprctl version` RTT | Guest RAM Used | iPad CPU / UX |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **UTM SE** (App Store, TCI Software) | — | — | — | — | `101%` CPU, `~60s` typing lag (or Sway fallback) |
| **UTM v5.0.9 JIT v1** (`virtio-gpu-pci`, `-cpu max`, 2 cores) | `22.48s` | `11.10s` | `627 ms` | — | `99%` CPU |
| **UTM v5.0.9 JIT v2** (Apple Metal `virtio-gpu-gl-pci`, `pauth=off`, `virtualization=off`, 4 cores) | **`17.41s`** | **`6.91s`** | **`30–51 ms`** | **`813 MiB`** | **`51%` iPad CPU** (`0` thermal pressure), full Hyprland + Quickshell + AI CLIs |

---

## Critical Gotchas Solved

> [!IMPORTANT]
> 1. **`CFBundleDisplayName` MUST stay `"UTM"`** — StikDebug 3.2.2's `AutoScriptAssignments.swift` matches the app's display name (`"UTM"`) to auto-select `legacy.js` (which handles QEMU's `brk #0x69` TXM JIT trap). Renaming the display name falls back to `universal.js` (`brk #0xf00d`) and stalls QEMU in kernel mode.
> 2. **Pass `-cpu max,pauth=off` via `AdditionalArguments`** — Disables ARMv8.3 Pointer Authentication (`paca`/`pacg`) in TCG without relying on `CPUFlagsRemove` string-mangling quirks.
> 3. **Set `MachinePropertyOverride = "virtualization=off"`** — Prevents UTM from passing `virtualization=on` to QEMU 10.0.12's `virt` machine, eliminating EL2 nested-virtualization overhead under TCG.

See [docs/IPADOS-27-TXM-JIT.md](docs/IPADOS-27-TXM-JIT.md) for the `0x3a9540` `brk #0x69` disassembly and ExtensionKit details.

---

## Quick Start

### 1. Tune the ARM64 Omarchy Guest

Boot your ARM64 Omarchy/Arch VM on a Mac (e.g., via HVF or UTM), copy this repo into the guest, and run [`scripts/01-tune-guest.sh`](scripts/01-tune-guest.sh):

```bash
chmod +x scripts/01-tune-guest.sh
./scripts/01-tune-guest.sh --with-agents
sudo poweroff
```

What it configures idempotently:
- Installs `spice-vdagent`, `qemu-guest-agent`, and `tailscale` (leaves `tailscaled.service` disabled at boot).
- With `--with-agents`: installs `npm`, `@anthropic-ai/claude-code` (`--allow-scripts=@anthropic-ai/claude-code`), `@openai/codex`, and `@google/gemini-cli`.
- Sets VirtIO block scheduler to `none` (`/etc/udev/rules.d/60-virtio-scheduler.rules`).
- Applies VM memory/writeback sysctls (`/etc/sysctl.d/99-ipad-vm.conf`) and clears conflicting Omarchy low-memory overrides.
- Masks bare-metal/laptop units (`plymouth*`, `power-profiles-daemon`, `upower`, `bluetooth`, `cups`, `docker`, `NetworkManager-wait-online`, etc.).
- Installs [`configs/hyprland.lua`](configs/hyprland.lua) (`Virtual-1 preferred, auto, 1`, `debug.vfr = true`, `render.direct_scanout = 1`, `xwayland.enabled = false`, `cursor.hide_on_touch = true`, `no_hardware_cursors = true`, `spice-vdagent`, and Magic Keyboard bindings).
- Cleans `pacman`/`npm` caches and runs `fstrim -v /`.

---

### 2. Package the `.utm` Bundle

On macOS, compact the QCOW2 image and generate a validated Apple Metal `config.plist` from [`configs/config.plist.template`](configs/config.plist.template) using [`scripts/02-package-utm.sh`](scripts/02-package-utm.sh):

```bash
./scripts/02-package-utm.sh \
  --disk /path/to/omarchy-tuned.qcow2 \
  --efi /path/to/efi_vars.fd \
  --out ./Omarchy-iPad-JIT-v2.utm \
  --ram 2560 \
  --cpus 4 \
  --jit-mb 128
```
> **Memory sizing tip:** On 6 GB iPads (such as iPad A16), `2560 MiB` RAM + `128 MiB` JIT cache (`256 MiB` split-WX virtual) avoids iPadOS low-memory warnings while keeping ~1.7 GiB free inside Linux. On 8–16 GB M-series iPads, bump to `--ram 4096 --jit-mb 256`.

---

### 3. Sign & Install UTM v5.0.9+ and StikDebug 3.2.2

Requires Xcode, `xcodegen` (`brew install xcodegen`), an Apple Development certificate, and your iPad connected over USB/Wi-Fi (`xcrun devicectl list devices`):

```bash
export APPLE_TEAM_ID="YOUR_TEAM_ID"
export BUNDLE_PREFIX="com.example"
export SIGN_IDENTITY="YOUR_CERT_SHA1_OR_NAME"
export DEVICE_ID="YOUR_COREDEVICE_UUID"

./scripts/03-sign-and-install.sh \
  --team-id "$APPLE_TEAM_ID" \
  --bundle-prefix "$BUNDLE_PREFIX" \
  --cert "$SIGN_IDENTITY" \
  --device "$DEVICE_ID" \
  --utm-ipa /path/to/UTM-5.0.9.ipa \
  --stikdebug-ipa /path/to/StikDebug-3.2.2.ipa
```

Then AirDrop or import `Omarchy-iPad-JIT-v2.utm` into UTM on the iPad.

---

### 4. On-Device Pairing (`StikDebug 3.2.2` + `LocalDevVPN`)

1. Install **LocalDevVPN** from the iPadOS App Store and enable its local VPN profile.
2. Generate or import your iPad's pairing file into **StikDebug** (`Settings` -> `Pairing File` / on-device pairing flow over LocalDevVPN).
3. Verify StikDebug lists `UTM` and auto-assigns `legacy.js`.

---

### 5. One-Tap Apple Shortcuts Launcher & Live Snapshots

Create a single **Apple Shortcut** and add it to your iPadOS Home Screen:

1. **LocalDevVPN**: `Connect`
2. **StikDebug**: `Enable JIT` -> select `UTM`
3. **UTM**: `Start Virtual Machine` -> select `Omarchy iPad JIT v2`

Tip: Once booted to your Hyprland workspace, save a **UTM Live Snapshot** for instant resume without waiting for UEFI + systemd boot.

---

## Magic Keyboard Shortcuts & Pre-Installed AI CLIs

iPadOS intercepts `Cmd + Space` and `Cmd + Tab`, so [`configs/hyprland.lua`](configs/hyprland.lua) mirrors every `SUPER` binding onto `Option` (`ALT`) and remaps `Caps Lock -> Escape`:

| Shortcut | Action |
| :--- | :--- |
| `Option + Return` | Open terminal (`foot`) |
| `Option + Space` | Open Omarchy Menu |
| `Option + W` | Close focused window |
| `Option + F` | Toggle fullscreen |
| `Option + K` | Keybindings cheatsheet |
| `Option + 1..5` | Switch to workspace `1..5` |
| `Option + Shift + 1..5` | Move window to workspace `1..5` |
| `Caps Lock` | `Escape` |

When provisioned with `--with-agents`, the terminal ships with all three AI coding CLIs ready on `PATH`:
- `claude` (`@anthropic-ai/claude-code`)
- `codex` (`@openai/codex`)
- `gemini` (`@google/gemini-cli`)

---

## Repository Layout

```text
.
├── README.md
├── LICENSE
├── .gitignore
├── assets/
│   ├── ipad-live-metal.jpg
│   ├── omarchy-ipad-desktop.jpg
│   └── omarchy-ipad-menu.jpg
├── configs/
│   ├── config.plist.template
│   └── hyprland.lua
├── docs/
│   └── IPADOS-27-TXM-JIT.md
└── scripts/
    ├── 01-tune-guest.sh
    ├── 02-package-utm.sh
    └── 03-sign-and-install.sh
```
