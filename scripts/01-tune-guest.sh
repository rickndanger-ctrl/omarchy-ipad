#!/usr/bin/env bash
# 01-tune-guest.sh — Idempotent guest tuning for Omarchy / Arch ARM64 inside iPad UTM JIT v2
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_HYPR_LUA="$(cd "$SCRIPT_DIR/.." && pwd)/configs/hyprland.lua"

WITH_AGENTS=0
HYPR_LUA_SRC="$DEFAULT_HYPR_LUA"
TARGET_USER="${SUDO_USER:-$USER}"

usage() {
  cat <<'EOF'
Usage: 01-tune-guest.sh [options]

Options:
  --with-agents           Install npm + Claude Code, Codex CLI, and Gemini CLI globally
  --hyprland-lua <path>   Path to hyprland.lua (default: ../configs/hyprland.lua)
  --user <username>       Target desktop user (default: $SUDO_USER or $USER)
  -h, --help              Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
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
if [[ -z "$TARGET_HOME" || ! -d "$TARGET_HOME" ]]; then
  echo "Error: could not resolve home directory for user '$TARGET_USER'" >&2
  exit 1
fi

echo "==> [1/7] Installing VM guest agents & utilities..."
PKGS=(spice-vdagent qemu-guest-agent tailscale)
if [[ "$WITH_AGENTS" -eq 1 ]]; then
  PKGS+=(npm)
fi
$SUDO pacman -Sy --noconfirm
$SUDO pacman -S --noconfirm --needed "${PKGS[@]}"

# Leave tailscaled disabled at boot (zero boot overhead; enable manually when needed)
$SUDO systemctl disable tailscaled.service >/dev/null 2>&1 || true

if [[ "$WITH_AGENTS" -eq 1 ]]; then
  echo "==> [2/7] Installing AI coding CLIs globally via npm..."
  # npm 12+ blocks postinstall scripts by default; @anthropic-ai/claude-code requires --allow-scripts
  $SUDO npm install -g --allow-scripts=@anthropic-ai/claude-code @anthropic-ai/claude-code || echo "WARN: @anthropic-ai/claude-code install failed"
  $SUDO npm install -g @openai/codex || echo "WARN: @openai/codex install failed"
  $SUDO npm install -g @google/gemini-cli || echo "WARN: @google/gemini-cli install failed"
else
  echo "==> [2/7] Skipping AI coding CLIs (pass --with-agents to install)"
fi

echo "==> [3/7] Configuring VirtIO I/O scheduler (none)..."
$SUDO mkdir -p /etc/udev/rules.d
$SUDO tee /etc/udev/rules.d/60-virtio-scheduler.rules >/dev/null <<'EOF'
ACTION=="add|change", KERNEL=="vd[a-z]", ATTR{queue/scheduler}="none"
EOF
$SUDO udevadm control --reload-rules || true
$SUDO udevadm trigger --subsystem-match=block || true

echo "==> [4/7] Configuring VM sysctl parameters..."
$SUDO mkdir -p /etc/sysctl.d
$SUDO tee /etc/sysctl.d/99-ipad-vm.conf >/dev/null <<'EOF'
vm.swappiness=10
vm.dirty_writeback_centisecs=1500
vm.dirty_ratio=20
EOF

# Comment out conflicting drop-ins that sort after or collide with 99-ipad-vm.conf
if [[ -f /etc/sysctl.d/zz-omarchy-low-memory.conf ]]; then
  $SUDO sed -i -E 's/^(vm\.swappiness=)/# \1 (overridden by 99-ipad-vm.conf) /' /etc/sysctl.d/zz-omarchy-low-memory.conf
fi
if [[ -f /etc/sysctl.d/99-omarchy-sysctl.conf ]]; then
  $SUDO sed -i -E 's/^(vm\.(swappiness|dirty_writeback_centisecs|dirty_ratio)=)/# \1 (overridden by 99-ipad-vm.conf) /' /etc/sysctl.d/99-omarchy-sysctl.conf
fi
$SUDO sysctl --system >/dev/null 2>&1 || true

echo "==> [5/7] Masking unnecessary bare-metal / laptop services..."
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
)
for unit in "${MASK_UNITS[@]}"; do
  $SUDO systemctl mask "$unit" >/dev/null 2>&1 || true
done
$SUDO systemctl disable --now snapper-cleanup.timer snapper-timeline.timer >/dev/null 2>&1 || true

echo "==> [6/7] Installing Hyprland iPad configuration..."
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

echo "==> [7/7] Cleaning caches and trimming free blocks..."
$SUDO pacman -Scc --noconfirm >/dev/null 2>&1 || true
if command -v npm >/dev/null 2>&1; then
  $SUDO npm cache clean --force >/dev/null 2>&1 || true
  $SUDO rm -rf "$TARGET_HOME/.npm"
fi
$SUDO fstrim -v / || true
sync

echo "Done. Reboot the VM to apply all kernel/systemd changes."
