#!/usr/bin/env bash
# 01-tune-guest.sh — Idempotent guest tuning for Omarchy iPad Edition (v4) inside UTM
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIG_DIR="$REPO_ROOT/configs"

SLIM=0
WITH_AGENTS=0
HYPR_LUA_SRC="$CONFIG_DIR/hyprland.lua"
TARGET_USER="${SUDO_USER:-$USER}"

usage() {
  cat <<'EOF'
Usage: 01-tune-guest.sh [options]

Options:
  --slim                  Purge 80+ bare-metal/desktop packages (~2.62 GiB) while protecting Omarchy & audio deps
  --with-agents           Install npm + Claude Code, Codex CLI, Gemini CLI, and Gemini/Claude/ChatGPT web apps
  --hyprland-lua <path>   Path to hyprland.lua (default: ../configs/hyprland.lua)
  --user <username>       Target desktop user (default: $SUDO_USER or $USER)
  -h, --help              Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --slim)
      SLIM=1
      shift
      ;;
    --with-agents)
      WITH_AGENTS=1
      shift
      ;;
    --hyprland-lua)
      HYPR_LUA_SRC="${2:?Missing path after --hyprland-lua}"
      shift 2
      ;;
    --user)
      TARGET_USER="${2:?Missing username after --user}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$(id -u)" -eq 0 ]]; then
  SUDO=""
else
  SUDO="sudo"
fi

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
TARGET_UID="$(id -u "$TARGET_USER")"
if [[ -z "$TARGET_HOME" || ! -d "$TARGET_HOME" ]]; then
  echo "Error: could not resolve home directory for user '$TARGET_USER'" >&2
  exit 1
fi

run_as_user() {
  if [[ "$(id -un)" == "$TARGET_USER" ]]; then
    "$@"
  else
    sudo -u "$TARGET_USER" "$@"
  fi
}

echo "==> [1/10] Installing VM guest agents, zram-generator & PipeWire audio stack..."
PKGS=(spice-vdagent qemu-guest-agent tailscale pipewire pipewire-pulse wireplumber zram-generator)
if [[ "$WITH_AGENTS" -eq 1 ]]; then
  PKGS+=(npm)
fi
$SUDO pacman -Sy --noconfirm
$SUDO pacman -S --noconfirm --needed "${PKGS[@]}"
$SUDO pacman -D --asexplicit pipewire pipewire-pulse wireplumber >/dev/null 2>&1 || true

# Leave tailscaled disabled at boot (zero boot overhead; toggle via Option+A or menu)
$SUDO systemctl disable tailscaled.service >/dev/null 2>&1 || true

if [[ "$SLIM" -eq 1 ]]; then
  echo "==> [2/10] Purging bare-metal / desktop bloat packages (--slim)..."
  CANDIDATES=(
    qemu-user-static-binfmt
    qemu-user-static
    libreoffice-fresh
    obsidian
    ufw-docker
    docker-compose
    docker-buildx
    docker
    containerd
    podman
    superwhisper-bin
    pi-coding-agent
    fcitx5-table-extra
    fcitx5-chinese-addons
    qt6-webengine
    libime
    system-config-printer
    cups
    cups-filters
    cups-pk-helper
    bolt
    bluez-tools
    bluez-utils
    bluez
  )

  SAFE_REMOVE=()
  SKIPPED=()
  for p in "${CANDIDATES[@]}"; do
    if ! pacman -Qi "$p" >/dev/null 2>&1; then
      SKIPPED+=("$p(not-installed)")
      continue
    fi
    req="$(pacman -Qi "$p" | awk -F: '/Required By/{print $2}' | xargs)"
    if [[ "$req" == "None" ]]; then
      SAFE_REMOVE+=("$p")
    else
      all_in_cand=1
      for r in $req; do
        found=0
        for c in "${CANDIDATES[@]}"; do
          [[ "$r" == "$c" ]] && found=1 && break
        done
        [[ "$found" -eq 0 ]] && all_in_cand=0 && break
      done
      if [[ "$all_in_cand" -eq 1 ]]; then
        SAFE_REMOVE+=("$p")
      else
        SKIPPED+=("$p(req-by:$req)")
      fi
    fi
  done

  echo "    Safe to remove: ${SAFE_REMOVE[*]:-none}"
  echo "    Skipped: ${SKIPPED[*]:-none}"
  if [[ "${#SAFE_REMOVE[@]}" -gt 0 ]]; then
    $SUDO pacman -Rns --noconfirm "${SAFE_REMOVE[@]}"
  fi

  # Ensure PipeWire PulseAudio replacement stays installed & explicit
  if ! pacman -Qi pipewire-pulse >/dev/null 2>&1; then
    $SUDO pacman -S --noconfirm --needed pipewire-pulse
    $SUDO pacman -D --asexplicit pipewire pipewire-pulse wireplumber >/dev/null 2>&1 || true
  fi

  ORPHANS="$(pacman -Qdtq || true)"
  if [[ -n "$ORPHANS" ]]; then
    PROTECTED_RE="^(wf-recorder|gpu-screen-recorder|ffmpeg|omacut|omaview|omawrite|omacalc|folio|spice-vdagent|qemu-guest-agent|tailscale|npm|nodejs|bluez-libs|google-chrome|hyprland|quickshell|pipewire|pipewire-pulse|wireplumber|zram-generator|grim|slurp|foot|claude|codex|gemini)$"
    SAFE_ORPHANS=()
    for o in $ORPHANS; do
      if ! echo "$o" | grep -qE "$PROTECTED_RE"; then
        SAFE_ORPHANS+=("$o")
      fi
    done
    if [[ "${#SAFE_ORPHANS[@]}" -gt 0 ]]; then
      echo "    Removing orphans: ${SAFE_ORPHANS[*]}"
      $SUDO pacman -Rns --noconfirm "${SAFE_ORPHANS[@]}" || true
    fi
  fi
else
  echo "==> [2/10] Skipping package purge (pass --slim to reclaim ~2.62 GiB)"
fi

if [[ "$WITH_AGENTS" -eq 1 ]]; then
  echo "==> [3/10] Installing AI CLIs & Desktop Gemini / Claude / ChatGPT web apps..."
  # npm 12+ blocks postinstall scripts by default; @anthropic-ai/claude-code requires --allow-scripts
  $SUDO npm install -g --allow-scripts=@anthropic-ai/claude-code @anthropic-ai/claude-code || echo "WARN: @anthropic-ai/claude-code install failed"
  $SUDO npm install -g @openai/codex || echo "WARN: @openai/codex install failed"
  $SUDO npm install -g @google/gemini-cli || echo "WARN: @google/gemini-cli install failed"

  APP_DIR="$TARGET_HOME/.local/share/applications"
  $SUDO mkdir -p "$APP_DIR"

  $SUDO tee "$APP_DIR/Gemini.desktop" >/dev/null <<'EOF'
[Desktop Entry]
Version=1.0
Name=Gemini
Exec=omarchy-launch-webapp https://gemini.google.com
StartupWMClass=chrome-gemini.google.com__-Default
Terminal=false
Type=Application
Icon=omarchy-agent
StartupNotify=true
EOF

  $SUDO tee "$APP_DIR/Claude.desktop" >/dev/null <<'EOF'
[Desktop Entry]
Version=1.0
Name=Claude
Exec=omarchy-launch-webapp https://claude.ai
StartupWMClass=chrome-claude.ai__-Default
Terminal=false
Type=Application
Icon=omarchy-agent-claude
StartupNotify=true
EOF

  $SUDO tee "$APP_DIR/ChatGPT.desktop" >/dev/null <<'EOF'
[Desktop Entry]
Version=1.0
Name=ChatGPT
Exec=omarchy-launch-webapp https://chatgpt.com
StartupWMClass=chrome-chatgpt.com__-Default
Terminal=false
Type=Application
Icon=chatgpt
StartupNotify=true
EOF

  $SUDO chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.local"
  run_as_user update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
else
  echo "==> [3/10] Skipping AI CLIs & web apps (pass --with-agents to install)"
fi

echo "==> [4/10] Configuring VirtIO I/O scheduler (none) & btrfs (compress=lzo,commit=120)..."
$SUDO mkdir -p /etc/udev/rules.d
$SUDO tee /etc/udev/rules.d/60-virtio-scheduler.rules >/dev/null <<'EOF'
ACTION=="add|change", KERNEL=="vd[a-z]", ATTR{queue/scheduler}="none"
EOF
$SUDO udevadm control --reload-rules || true
$SUDO udevadm trigger --subsystem-match=block || true

if [[ -f /etc/fstab ]]; then
  if [[ ! -f /etc/fstab.orig ]]; then
    $SUDO cp -a /etc/fstab /etc/fstab.orig
  fi
  $SUDO python3 - /etc/fstab <<'PYFSTAB'
import sys

fstab_path = sys.argv[1]
with open(fstab_path, "r", encoding="utf-8") as f:
    lines = f.readlines()

out = []
changed = False
for line in lines:
    stripped = line.strip()
    if not stripped or stripped.startswith("#"):
        out.append(line)
        continue
    parts = line.split()
    if len(parts) >= 4 and parts[2] == "btrfs":
        opts = [
            o for o in parts[3].split(",")
            if not o.startswith("compress=") and not o.startswith("commit=")
        ]
        opts.extend(["compress=lzo", "commit=120"])
        new_opts = ",".join(opts)
        if new_opts != parts[3]:
            parts[3] = new_opts
            changed = True
            line = "\t".join(parts) + "\n"
    out.append(line)

if changed:
    with open(fstab_path, "w", encoding="utf-8") as f:
        f.writelines(out)
PYFSTAB
  while read -r mp; do
    [[ -n "$mp" ]] && $SUDO mount -o remount,compress=lzo,commit=120 "$mp" >/dev/null 2>&1 || true
  done < <(findmnt -rn -t btrfs -o TARGET 2>/dev/null || true)
fi

echo "==> [5/10] Configuring lz4 ZRAM swap & VM sysctl parameters..."
$SUDO mkdir -p /etc/systemd
$SUDO tee /etc/systemd/zram-generator.conf >/dev/null <<'EOF'
[zram0]
zram-size = ram / 2
compression-algorithm = lz4
EOF
$SUDO systemctl unmask dev-zram0.swap systemd-zram-setup@zram0.service >/dev/null 2>&1 || true
$SUDO systemctl daemon-reload >/dev/null 2>&1 || true
$SUDO systemctl start systemd-zram-setup@zram0.service >/dev/null 2>&1 || true

$SUDO mkdir -p /etc/sysctl.d
$SUDO tee /etc/sysctl.d/99-ipad-vm.conf >/dev/null <<'EOF'
vm.swappiness=100
vm.page-cluster=0
vm.vfs_cache_pressure=50
vm.watermark_boost_factor=0
vm.dirty_writeback_centisecs=1500
vm.dirty_ratio=20
EOF

if [[ -f /etc/sysctl.d/zz-omarchy-low-memory.conf ]]; then
  $SUDO sed -i -E 's/^(vm\.(swappiness|page-cluster|vfs_cache_pressure|watermark_boost_factor)=)/# \1 (overridden by 99-ipad-vm.conf) /' /etc/sysctl.d/zz-omarchy-low-memory.conf
fi
if [[ -f /etc/sysctl.d/99-omarchy-sysctl.conf ]]; then
  $SUDO sed -i -E 's/^(vm\.(swappiness|page-cluster|vfs_cache_pressure|watermark_boost_factor|dirty_writeback_centisecs|dirty_ratio)=)/# \1 (overridden by 99-ipad-vm.conf) /' /etc/sysctl.d/99-omarchy-sysctl.conf
fi
$SUDO sysctl --system >/dev/null 2>&1 || true

echo "==> [6/10] Masking unnecessary bare-metal / laptop services & background timers..."
MASK_UNITS=(
  plymouth-start.service
  plymouth-quit.service
  plymouth-quit-wait.service
  plymouth-read-write.service
  plymouth-halt.service
  plymouth-poweroff.service
  plymouth-reboot.service
  power-profiles-daemon.service
  upower.service
  bluetooth.service
  cups.service
  cups.socket
  docker.service
  docker.socket
  NetworkManager-wait-online.service
  ModemManager.service
  systemd-rfkill.service
  systemd-rfkill.socket
  plocate-updatedb.timer
  man-db.timer
)
for unit in "${MASK_UNITS[@]}"; do
  $SUDO systemctl mask "$unit" >/dev/null 2>&1 || true
done
$SUDO systemctl disable --now snapper-cleanup.timer snapper-timeline.timer plocate-updatedb.timer man-db.timer >/dev/null 2>&1 || true

echo "==> [7/10] Enabling socket-activated PipeWire + WirePlumber & masking xdg-document-portal..."
USER_SYS_DIR="$TARGET_HOME/.config/systemd/user"
for unit in pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service; do
  if [[ -L "$USER_SYS_DIR/$unit" ]]; then
    $SUDO rm -f "$USER_SYS_DIR/$unit"
  fi
done
$SUDO mkdir -p "$USER_SYS_DIR/sockets.target.wants" "$USER_SYS_DIR/pipewire.service.wants"
[[ -f /usr/lib/systemd/user/pipewire.socket ]] && $SUDO ln -sf /usr/lib/systemd/user/pipewire.socket "$USER_SYS_DIR/sockets.target.wants/pipewire.socket"
[[ -f /usr/lib/systemd/user/pipewire-pulse.socket ]] && $SUDO ln -sf /usr/lib/systemd/user/pipewire-pulse.socket "$USER_SYS_DIR/sockets.target.wants/pipewire-pulse.socket"
[[ -f /usr/lib/systemd/user/wireplumber.service ]] && $SUDO ln -sf /usr/lib/systemd/user/wireplumber.service "$USER_SYS_DIR/pipewire.service.wants/wireplumber.service"
$SUDO ln -sf /dev/null "$USER_SYS_DIR/xdg-document-portal.service"
$SUDO chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.config/systemd"

if [[ -S "/run/user/$TARGET_UID/bus" ]]; then
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user daemon-reload || true
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user mask xdg-document-portal.service >/dev/null 2>&1 || true
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user stop xdg-document-portal.service >/dev/null 2>&1 || true
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user unmask pipewire.socket pipewire.service pipewire-pulse.socket pipewire-pulse.service wireplumber.service >/dev/null 2>&1 || true
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user enable --now pipewire.socket pipewire-pulse.socket >/dev/null 2>&1 || true
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user enable wireplumber.service >/dev/null 2>&1 || true
  run_as_user env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" systemctl --user start pipewire.service wireplumber.service pipewire-pulse.service >/dev/null 2>&1 || true
fi

echo "==> [8/10] Installing iPad helper scripts & Qwen35B.desktop..."
for helper in omarchy-ipad-agents omarchy-ipad-record omarchy-ipad-qwen omarchy-ipad-qwen-runner qwen-chat; do
  if [[ -f "$SCRIPT_DIR/$helper" ]]; then
    $SUDO install -m 755 "$SCRIPT_DIR/$helper" "/usr/local/bin/$helper"
  else
    echo "WARN: $SCRIPT_DIR/$helper not found; skipping."
  fi
done

APP_DIR="$TARGET_HOME/.local/share/applications"
$SUDO mkdir -p "$APP_DIR" "$TARGET_HOME/.config/omarchy-ipad"
if [[ -f "$CONFIG_DIR/Qwen35B.desktop" ]]; then
  $SUDO install -m 644 "$CONFIG_DIR/Qwen35B.desktop" "$APP_DIR/Qwen35B.desktop"
  $SUDO chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.local" "$TARGET_HOME/.config/omarchy-ipad"
  run_as_user update-desktop-database "$APP_DIR" >/dev/null 2>&1 || true
fi

echo "==> [9/10] Installing Hyprland, menu, bar/dock, Chrome flags, screensaver guard & welcome cards..."
# 9a. Hyprland Lua config
if [[ -f "$HYPR_LUA_SRC" ]]; then
  HYPR_DIR="$TARGET_HOME/.config/hypr"
  $SUDO mkdir -p "$HYPR_DIR"
  if [[ -f "$HYPR_DIR/hyprland.lua" && ! -f "$HYPR_DIR/hyprland.lua.orig" ]]; then
    $SUDO cp -a "$HYPR_DIR/hyprland.lua" "$HYPR_DIR/hyprland.lua.orig"
  fi
  $SUDO cp "$HYPR_LUA_SRC" "$HYPR_DIR/hyprland.lua"
  $SUDO chown -R "$TARGET_USER:$TARGET_USER" "$HYPR_DIR"
else
  echo "WARN: $HYPR_LUA_SRC not found; skipping hyprland.lua install."
fi

# 9b. Custom iPad Omarchy menu extensions
if [[ -f "$CONFIG_DIR/omarchy-menu.jsonc" ]]; then
  EXT_DIR="$TARGET_HOME/.config/omarchy/extensions"
  $SUDO mkdir -p "$EXT_DIR"
  if [[ -f "$EXT_DIR/omarchy-menu.jsonc" && ! -f "$EXT_DIR/omarchy-menu.jsonc.orig" ]]; then
    $SUDO cp -a "$EXT_DIR/omarchy-menu.jsonc" "$EXT_DIR/omarchy-menu.jsonc.orig"
  fi
  $SUDO cp "$CONFIG_DIR/omarchy-menu.jsonc" "$EXT_DIR/omarchy-menu.jsonc"
fi

# 9c. Lean iPad top bar + curated dock in shell.json
SHELL_JSON="$TARGET_HOME/.config/omarchy/shell.json"
SHELL_SNIPPET="$CONFIG_DIR/shell-bar-dock.json"
if [[ -f "$SHELL_JSON" && -f "$SHELL_SNIPPET" ]]; then
  if [[ ! -f "${SHELL_JSON}.orig" ]]; then
    $SUDO cp -a "$SHELL_JSON" "${SHELL_JSON}.orig"
  fi
  $SUDO python3 - "$SHELL_JSON" "$SHELL_SNIPPET" <<'PYJSON'
import json, sys

shell_path, snippet_path = sys.argv[1], sys.argv[2]
with open(shell_path, "r") as f:
    cfg = json.load(f)
with open(snippet_path, "r") as f:
    snip = json.load(f)

cfg.setdefault("bar", {}).setdefault("layout", {})
cfg["bar"]["layout"]["centerEnd"] = snip["bar"]["layout"]["centerEnd"]
cfg["bar"]["layout"]["right"] = snip["bar"]["layout"]["right"]
cfg.setdefault("dock", {})
cfg["dock"]["pinned"] = snip["dock"]["pinned"]

with open(shell_path, "w") as f:
    json.dump(cfg, f, indent=2)
    f.write("\n")
PYJSON
fi

# 9d. Disable idle screensaver.py when idleTimersEnabled is false in shell.json
if [[ -f "$SHELL_JSON" ]]; then
  IDLE_DISABLED="$($SUDO python3 - "$SHELL_JSON" <<'PYIDLE'
import json, sys

def find_idle_timers(obj):
    if isinstance(obj, dict):
        if "idleTimersEnabled" in obj:
            return obj["idleTimersEnabled"]
        for v in obj.values():
            res = find_idle_timers(v)
            if res is not None:
                return res
    elif isinstance(obj, list):
        for v in obj:
            res = find_idle_timers(v)
            if res is not None:
                return res
    return None

try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        data = json.load(f)
    print("1" if find_idle_timers(data) is False else "0")
except Exception:
    print("0")
PYIDLE
)"
  if [[ "$IDLE_DISABLED" == "1" ]]; then
    pkill -f screensaver.py >/dev/null 2>&1 || true
    while IFS= read -r ss_path; do
      [[ -f "$ss_path" ]] || continue
      if [[ ! -f "${ss_path}.orig" ]]; then
        $SUDO cp -a "$ss_path" "${ss_path}.orig"
      fi
      $SUDO python3 - "$ss_path" "$SHELL_JSON" <<'PYPATCH'
import sys

ss_path, shell_path = sys.argv[1], sys.argv[2]
marker = "# OMARCHY_IPAD_IDLE_GUARD"
with open(ss_path, "r", encoding="utf-8") as f:
    src = f.read()

if marker in src:
    sys.exit(0)

guard = f"""{marker}
import json as _oip_json, os as _oip_os, sys as _oip_sys
def _oip_idle_timers_disabled(_obj):
    if isinstance(_obj, dict):
        if "idleTimersEnabled" in _obj:
            return _obj["idleTimersEnabled"] is False
        return any(_oip_idle_timers_disabled(v) for v in _obj.values())
    if isinstance(_obj, list):
        return any(_oip_idle_timers_disabled(v) for v in _obj)
    return False
try:
    _oip_cfg_path = _oip_os.path.expanduser("~/.config/omarchy/shell.json")
    if not _oip_os.path.exists(_oip_cfg_path):
        _oip_cfg_path = {shell_path!r}
    with open(_oip_cfg_path, "r", encoding="utf-8") as _oip_f:
        if _oip_idle_timers_disabled(_oip_json.load(_oip_f)):
            _oip_sys.exit(0)
except Exception:
    pass
"""

lines = src.splitlines(keepends=True)
insert_at = 1 if lines and lines[0].startswith("#!") else 0
new_src = "".join(lines[:insert_at]) + guard + "".join(lines[insert_at:])
with open(ss_path, "w", encoding="utf-8") as f:
    f.write(new_src)
PYPATCH
    done < <(find /usr/share/omarchy /usr/lib/omarchy "$TARGET_HOME/.config/omarchy" -name "screensaver.py" 2>/dev/null || true)
  fi
fi

# 9e. Low-RAM VirGL flags for Chrome & Chromium web apps
if [[ -f "$CONFIG_DIR/chrome-flags.conf" ]]; then
  $SUDO cp "$CONFIG_DIR/chrome-flags.conf" "$TARGET_HOME/.config/chrome-flags.conf"
  $SUDO cp "$CONFIG_DIR/chrome-flags.conf" "$TARGET_HOME/.config/chromium-flags.conf"
fi

# 9f. Omarchy iPad Edition welcome cards in notifications/live.json
LIVE_JSON="$TARGET_HOME/.local/state/omarchy/notifications/live.json"
if [[ -f "$LIVE_JSON" ]]; then
  $SUDO python3 - "$LIVE_JSON" <<'PYNOTIF'
import json, sys

p = sys.argv[1]
with open(p, "r") as f:
    items = json.load(f)

if isinstance(items, list):
    if len(items) >= 1 and isinstance(items[0], dict):
        items[0]["summary"] = "Omarchy iPad Edition"
        items[0]["body"] = "Option + Space for Menu \u00b7 Option + Return for Terminal\nOption + A for AI Agents \u00b7 Option + R to Record Screen"
    if len(items) >= 2 and isinstance(items[1], dict):
        items[1]["summary"] = "AI Agents Ready"
        items[1]["body"] = "Qwen 35B, Claude Code, Codex, and Gemini CLI are ready.\nPress Option + A or click Qwen 35B in the dock."
        items[1]["execArgv"] = "[\"foot\",\"--app-id=omarchy-ipad-float\",\"-e\",\"/usr/local/bin/omarchy-ipad-agents\"]"
    with open(p, "w") as f:
        json.dump(items, f, separators=(",", ":"))
PYNOTIF
fi

$SUDO chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.config" "$TARGET_HOME/.local"

echo "==> [10/10] Cleaning caches and trimming free blocks..."
$SUDO pacman -Scc --noconfirm >/dev/null 2>&1 || true
if command -v npm >/dev/null 2>&1; then
  $SUDO npm cache clean --force >/dev/null 2>&1 || true
  $SUDO rm -rf "$TARGET_HOME/.npm"
fi
$SUDO rm -rf "$TARGET_HOME/.cache/thumbnails/"* "$TARGET_HOME/.bash_history" "$TARGET_HOME/.zsh_history" 2>/dev/null || true
$SUDO fstrim -v / || true
sync

echo "Done. Reboot the VM to apply all kernel/systemd changes."
