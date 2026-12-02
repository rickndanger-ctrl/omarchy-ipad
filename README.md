# Omarchy iPad Edition (v4) — Apple Metal GPU + TXM JIT

Run a full, GPU-accelerated **Omarchy (Arch Linux ARM64 + Hyprland + Quickshell)** desktop natively on iPadOS 27 using **UTM v5.0.9+**, **Apple Metal (`virtio-gpu-gl-pci`)**, **VirtIO audio/mic (`virtio-sound-pci` + PipeWire)**, **1.2 GiB `lz4` ZRAM**, **1-click Studio Cluster LLM dock launcher (`Qwen35B`)**, and **on-device TXM JIT** via **StikDebug 3.2.2 + LocalDevVPN** — no jailbreak and no tethered Mac required after setup.

![Omarchy iPad Edition v4 Desktop with Qwen35B dock launcher](assets/omarchy-ipad-v4-desktop.jpg)

![Omarchy iPad Edition v4 AI & Tools floating picker with Studio Cluster Qwen 35B](assets/omarchy-ipad-v4-agents.jpg)

![Omarchy running live on iPad with Apple Metal virtio-gpu-gl-pci](assets/ipad-live-metal.jpg)

---

## Verified Benchmarks

Measured on the ARM64 Omarchy guest image (`2560 MiB` RAM, `JITCacheSize = 128 MiB`, 4 vCPUs for v3/v4; `3072 MiB` / `256 MiB` for v2):

| Build / Backend | `systemd` Boot | `graphical.target` | Guest RAM / Swap | CPU / Crypto / Storage | Image & Features |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **UTM SE** (App Store, TCI Software) | — | — | — | `101%` CPU, `~60s` typing lag | Software rendering (or Sway fallback) |
| **UTM v5.0.9 JIT v1** (`virtio-gpu-pci`, `-cpu max`, 2 cores) | `22.48s` | `11.10s` | — | `627 ms` `hyprctl` RTT, `99%` iPad CPU | Baseline TCG JIT |
| **UTM v5.0.9 JIT v2** (Metal `virtio-gpu-gl-pci`, `pauth=off`, `virtualization=off`, 4 cores) | `17.41s` | `6.91s` | `813 MiB` | `30–51 ms` `hyprctl` RTT, `51%` iPad CPU | Apple Metal GPU acceleration |
| **Omarchy iPad Edition (v3)** (Metal + `virtio-sound-pci` + `--slim`, `2560 MiB` RAM) | `17.35s` | `6.99s` | `697 MiB` (`1.7 GiB` free) | Speakers + Mic + H.264 `.mp4` | 80 packages purged (`2.62 GiB` reclaimed) |
| **Omarchy iPad Edition (v4)** (`sve=off,sme=off,lpa2=off` + 4-queue `virtio-blk` + `lz4` ZRAM + `compress=lzo`) | **`17.43s`** | **`7.07s`** | **`1.2 GiB` `lz4` ZRAM** (`swappiness=100`, `1.43 GiB` avail) | **`+15%` Python CPU**, **`+23–37%` SHA256**, **`+52–57%` AES-128-CBC** | **`10.2 GiB` clean repacked image**, VirGL Chrome `--ignore-gpu-blocklist`, **1-click Local/Tailscale LLM dock button (`Qwen35B`)**, `0` Hyprland errors, `0` failed units |

---

## What's New in v4

- **TCG CPU & Block I/O Tuning:** Updates [`configs/config.plist.template`](configs/config.plist.template) `AdditionalArguments` to `-cpu max,pauth=off,sve=off,sme=off,lpa2=off` and `-global virtio-blk-pci.num-queues=4`, delivering **`+15%` Python CPU**, **`+23–37%` SHA256**, and **`+52–57%` AES-128-CBC** throughput in QEMU TCG while keeping multi-queue disk I/O snappy.
- **`1.2 GiB` `lz4` ZRAM + `compress=lzo` Btrfs:** Configures `/etc/systemd/zram-generator.conf` (`zram-size = ram / 2`, `compression-algorithm = lz4`), unmasks `dev-zram0.swap`, sets VM-tuned sysctls (`vm.swappiness=100`, `vm.page-cluster=0`, `vm.vfs_cache_pressure=50`, `vm.watermark_boost_factor=0`), and remounts Btrfs subvolumes with `compress=lzo,commit=120`.
- **1-Click Local / Tailscale LLM Dock Button (`Qwen35B`):** Pins `Qwen35B` right on the Quickshell dock ([`configs/shell-bar-dock.json`](configs/shell-bar-dock.json)), adds `Qwen 35B (Studio Cluster)` to the `iPad` submenu ([`configs/omarchy-menu.jsonc`](configs/omarchy-menu.jsonc)) and `[0]` in [`scripts/omarchy-ipad-agents`](scripts/omarchy-ipad-agents), backed by [`scripts/qwen-chat`](scripts/qwen-chat) reading `~/.config/omarchy-ipad/cluster-url` (e.g. `http://100.x.y.z:11434`).
- **VirGL Chrome `--ignore-gpu-blocklist` Flags:** Enhances [`configs/chrome-flags.conf`](configs/chrome-flags.conf) with `--ignore-gpu-blocklist`, `--process-per-site`, `--disable-smooth-scrolling`, and `--disable-features=BackForwardCache,Translate,MediaRouter` for lower memory churn and smoother rendering over Apple Metal VirGL.
- **Idle & Background Service Hygiene:** Disables idle `screensaver.py` when `idleTimersEnabled` is `false` in `shell.json`, masks `xdg-document-portal.service`, `plocate-updatedb.timer`, and `man-db.timer`, and compacts the repacked guest disk cleanly to **`10.2 GiB`**.

---

## Critical Gotchas Solved

> [!IMPORTANT]
> 1. **`CFBundleDisplayName` MUST stay `"UTM"`** — StikDebug 3.2.2's `AutoScriptAssignments.swift` matches the app's display name (`"UTM"`) to auto-select `legacy.js` (which handles QEMU's `brk #0x69` TXM JIT trap). Renaming the display name falls back to `universal.js` (`brk #0xf00d`) and stalls QEMU in kernel mode.
> 2. **Pass `-cpu max,pauth=off,sve=off,sme=off,lpa2=off` via `AdditionalArguments`** — Disables ARMv8.3 Pointer Authentication (`pauth`), `sve`, `sme`, and `lpa2` in TCG without relying on `CPUFlagsRemove` string-mangling quirks.
> 3. **Set `MachinePropertyOverride = "virtualization=off"`** — Prevents UTM from passing `virtualization=on` to QEMU 10.0.12's `virt` machine, eliminating EL2 nested-virtualization overhead under TCG.
> 4. **Keep `tailscaled` disabled at boot** — Avoids boot overhead and UI blocking; [`scripts/omarchy-ipad-agents`](scripts/omarchy-ipad-agents), [`scripts/omarchy-ipad-qwen-runner`](scripts/omarchy-ipad-qwen-runner), and [`configs/omarchy-menu.jsonc`](configs/omarchy-menu.jsonc) guard `tailscale status` with `systemctl is-active --quiet tailscaled` and `timeout 0.5`.

See [docs/IPADOS-27-TXM-JIT.md](docs/IPADOS-27-TXM-JIT.md) for the `0x3a9540` `brk #0x69` disassembly and ExtensionKit details.

---

## Quick Start

### 1. Tune the ARM64 Omarchy Guest

Boot your ARM64 Omarchy/Arch VM on a Mac (e.g., via HVF or UTM), copy this repo into the guest, and run [`scripts/01-tune-guest.sh`](scripts/01-tune-guest.sh):

```bash
chmod +x scripts/*.sh scripts/omarchy-ipad-* scripts/qwen-chat
./scripts/01-tune-guest.sh --slim --with-agents
sudo poweroff
```

What it configures idempotently:
- Installs `spice-vdagent`, `qemu-guest-agent`, `tailscale` (disabled at boot), `pipewire`, `pipewire-pulse`, `wireplumber` (marked `--asexplicit`), and `zram-generator`.
- With `--slim`: purges 80 bare-metal/desktop packages (`~2.62 GiB` reclaimed) while protecting `omarchy-dev`, `try-omarchy`, `pipewire-pulse`, media apps, and recording tools.
- With `--with-agents`: installs `npm`, `@anthropic-ai/claude-code` (`--allow-scripts=@anthropic-ai/claude-code`), `@openai/codex`, and `@google/gemini-cli`, plus signed-out `Gemini.desktop`, `Claude.desktop`, and `ChatGPT.desktop` web app launchers.
- Configures `1.2 GiB` `lz4` ZRAM (`/etc/systemd/zram-generator.conf` + unmasked `dev-zram0.swap`), VM sysctls (`vm.swappiness=100`, `vm.page-cluster=0`, `vm.vfs_cache_pressure=50`, `vm.watermark_boost_factor=0`), VirtIO block scheduler (`none`), and Btrfs `compress=lzo,commit=120`.
- Masks unnecessary bare-metal units plus `plocate-updatedb.timer`, `man-db.timer`, and user `xdg-document-portal.service`, and disables idle `screensaver.py` when `idleTimersEnabled` is `false`.
- Enables socket-activated PipeWire + WirePlumber (`pipewire.socket`, `pipewire-pulse.socket`, `wireplumber.service`) for `virtio-sound-pci`.
- Installs [`scripts/omarchy-ipad-agents`](scripts/omarchy-ipad-agents), [`scripts/omarchy-ipad-record`](scripts/omarchy-ipad-record), [`scripts/omarchy-ipad-qwen`](scripts/omarchy-ipad-qwen), [`scripts/omarchy-ipad-qwen-runner`](scripts/omarchy-ipad-qwen-runner), and [`scripts/qwen-chat`](scripts/qwen-chat) to `/usr/local/bin/`, plus [`configs/Qwen35B.desktop`](configs/Qwen35B.desktop).
- Installs [`configs/hyprland.lua`](configs/hyprland.lua), [`configs/omarchy-menu.jsonc`](configs/omarchy-menu.jsonc), [`configs/shell-bar-dock.json`](configs/shell-bar-dock.json) (into `~/.config/omarchy/shell.json`), [`configs/chrome-flags.conf`](configs/chrome-flags.conf), and `Omarchy iPad Edition` welcome cards.
- Cleans `pacman`/`npm` caches and runs `fstrim -v /`.

---

### 2. Package the `.utm` Bundle

On macOS, compact the QCOW2 image (repacking cleanly to `~10.2 GiB`) and generate a validated Apple Metal + `virtio-sound-pci` `config.plist` from [`configs/config.plist.template`](configs/config.plist.template) using [`scripts/02-package-utm.sh`](scripts/02-package-utm.sh):

```bash
./scripts/02-package-utm.sh \
  --disk /path/to/omarchy-tuned.qcow2 \
  --efi /path/to/efi_vars.fd \
  --out ./Omarchy-iPad-Edition-v4.utm \
  --ram 2560 \
  --cpus 4 \
  --jit-mb 128
```
> **Memory sizing tip:** On 6 GB iPads (such as iPad A16), `2560 MiB` RAM + `1.2 GiB` `lz4` ZRAM + `128 MiB` JIT cache (`256 MiB` split-WX virtual) avoids iPadOS low-memory warnings while keeping `~1.43 GiB` RAM + `1.2 GiB` ZRAM available inside Linux. On 8–16 GB M-series iPads, bump to `--ram 4096 --jit-mb 256`.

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

Then AirDrop or import `Omarchy-iPad-Edition-v4.utm` into UTM on the iPad.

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
3. **UTM**: `Start Virtual Machine` -> select `Omarchy iPad Edition`

Once booted to your Hyprland workspace (and signed into your preferred accounts), save a **UTM Live Snapshot** for ~2-second instant resumes without waiting for UEFI + systemd boot.

---

## Apple Magic Keyboard Shortcuts

iPadOS intercepts `Cmd + Space` and `Cmd + Tab`, so [`configs/hyprland.lua`](configs/hyprland.lua) exposes every binding on `Option` (`ALT`) (mirrored on `SUPER`) and remaps `Caps Lock -> Escape`:

| Shortcut | Action |
| :--- | :--- |
| `Option + Space` | Open Omarchy Menu (includes custom `iPad` submenu) |
| `Option + Return` | Open terminal (`foot`) |
| `Option + A` | Open floating **AI Agents & Tools** picker (`omarchy-ipad-agents`) |
| `Option + B` | Open browser (`omarchy-launch-browser`) |
| `Option + R` | Toggle fullscreen screen recording (`omarchy-ipad-record`) |
| `Option + S` | Capture screenshot (`omarchy-capture-screenshot`) |
| `Option + W` | Close focused window |
| `Option + F` | Toggle fullscreen |
| `Option + K` | Keybindings cheatsheet |
| `Option + Arrow` (`←` `→` `↑` `↓`) | Focus window in direction |
| `Option + Shift + Arrow` | Move window in direction |
| `Option + 1..5` | Switch to workspace `1..5` |
| `Option + Shift + 1..5` | Move window to workspace `1..5` |
| `Caps Lock` | `Escape` |

---

## Studio Cluster Qwen 35B + Desktop & CLI Agents

- **1-Click Studio Cluster Chat (`Qwen35B`):** Click the **Qwen 35B** icon in the dock, choose `iPad -> Qwen 35B (Studio Cluster)` in the Omarchy menu, or press `Option + A` -> `[0]`. It connects to any OpenAI-compatible server (`llama-server`, `ollama`, `vllm`, `mlx_lm.server`) over your LAN or Tailscale tailnet.
- **Zero-Hardcoded-IP Config:** On first launch (or manually), save your endpoint URL to `~/.config/omarchy-ipad/cluster-url`, for example:

  ```bash
  mkdir -p ~/.config/omarchy-ipad
  echo "http://100.x.y.z:11434" > ~/.config/omarchy-ipad/cluster-url
  ```

- **Terminal CLIs on `PATH`:** `gemini` (`@google/gemini-cli`), `claude` (`@anthropic-ai/claude-code`), `codex` (`@openai/codex`).
- **Desktop Web Apps:** Signed-out `.desktop` launchers for **Desktop Gemini** (`https://gemini.google.com`), **Desktop Claude** (`https://claude.ai`), and **Desktop ChatGPT** (`https://chatgpt.com`), launched via `omarchy-launch-webapp` with VirGL Chrome flags ([`configs/chrome-flags.conf`](configs/chrome-flags.conf)).
- **Unified Picker (`Option + A`):** Launches `omarchy-ipad-agents` (`[0]` Qwen 35B Studio Cluster, `[1]` Gemini CLI, `[2]` Claude Code, `[3]` Codex CLI, `[4]` Desktop Gemini, `[5]` Desktop Claude, `[6]` Desktop ChatGPT, `[7]` Tailscale, `[8]` New Shell, `[q]` Close).
- **Local-Only Sign-In + Snapshot Tip:** All web apps, CLIs, and cluster configs ship **unconfigured / signed out**—your credentials and private IPs never enter the `.utm` template. Sign in or set `~/.config/omarchy-ipad/cluster-url` directly on your iPad, then save a **UTM Live Snapshot** so future launches resume straight into your authenticated session in ~2 seconds.

---

## Hardware Capabilities: Speakers, Mic, Screen Recording vs. Camera

- **iPad Speakers & Microphone (Supported):** Enabled via `virtio-sound-pci` + PipeWire (`VirtIO SoundCard` / `VirtIO PCM 0`). Both playback and microphone input are available inside the guest.
- **Screen Recording (Supported):** `Option + R` (or `iPad -> Toggle Screen Recording`) runs [`scripts/omarchy-ipad-record`](scripts/omarchy-ipad-record) (`omarchy-capture-screenrecording --fullscreen`). On VirGL/Apple Metal guests where `gpu-screen-recorder` rejects non-desktop GPUs, Omarchy automatically falls back to `wf-recorder` (`libx264` CPU H.264) and writes `.mp4` recordings to `~/Videos/`.
- **iPad Camera (Not Supported):** The physical iPad front/rear cameras are **not** passed through to the Linux guest—UTM on iPadOS does not expose iPadOS `AVCaptureDevice` hardware as a virtual webcam (`virtio-video` / USB camera passthrough is unavailable).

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
│   ├── omarchy-ipad-menu.jpg
│   ├── omarchy-ipad-v3-agents.jpg
│   ├── omarchy-ipad-v3-desktop.jpg
│   ├── omarchy-ipad-v3-menu.jpg
│   ├── omarchy-ipad-v4-agents.jpg
│   └── omarchy-ipad-v4-desktop.jpg
├── configs/
│   ├── Qwen35B.desktop
│   ├── chrome-flags.conf
│   ├── config.plist.template
│   ├── hyprland.lua
│   ├── omarchy-menu.jsonc
│   └── shell-bar-dock.json
├── docs/
│   └── IPADOS-27-TXM-JIT.md
└── scripts/
    ├── 01-tune-guest.sh
    ├── 02-package-utm.sh
    ├── 03-sign-and-install.sh
    ├── omarchy-ipad-agents
    ├── omarchy-ipad-qwen
    ├── omarchy-ipad-qwen-runner
    ├── omarchy-ipad-record
    └── qwen-chat
```
