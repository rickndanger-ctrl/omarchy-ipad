#!/usr/bin/env bash
# 02-package-utm.sh — Package a tuned QCOW2 disk + EFI vars into an Omarchy iPad Edition (v4) UTM bundle
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_PLIST="$(cd "$SCRIPT_DIR/.." && pwd)/configs/config.plist.template"

DISK_IN=""
EFI_IN=""
OUT_UTM=""
VM_NAME="Omarchy iPad Edition"
RAM_MB="2560"
CPUS="4"
JIT_MB="128"

usage() {
  cat <<'EOF'
Usage: 02-package-utm.sh --disk <input.qcow2> --efi <efi_vars.fd> --out <Omarchy-iPad.utm> [options]

Required:
  --disk <path>       Source qcow2 image
  --efi <path>        UEFI variable store (efi_vars.fd)
  --out <path>        Output .utm bundle path

Options:
  --name <string>     VM display name inside UTM (default: "Omarchy iPad Edition")
  --ram <MB>          Guest RAM in MiB (default: 2560 for 6 GB iPads; use 4096 on 8-16 GB M-series)
  --cpus <N>          Virtual CPU cores (default: 4)
  --jit-mb <MB>       TCG JIT code cache size in MiB (default: 128; split-WX uses 2x virtual size)
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --disk)
      DISK_IN="${2:?Missing path after --disk}"
      shift 2
      ;;
    --efi)
      EFI_IN="${2:?Missing path after --efi}"
      shift 2
      ;;
    --out)
      OUT_UTM="${2:?Missing path after --out}"
      shift 2
      ;;
    --name)
      VM_NAME="${2:?Missing value after --name}"
      shift 2
      ;;
    --ram)
      RAM_MB="${2:?Missing value after --ram}"
      shift 2
      ;;
    --cpus)
      CPUS="${2:?Missing value after --cpus}"
      shift 2
      ;;
    --jit-mb)
      JIT_MB="${2:?Missing value after --jit-mb}"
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

if [[ -z "$DISK_IN" || -z "$EFI_IN" || -z "$OUT_UTM" ]]; then
  usage >&2
  exit 1
fi

for req in qemu-img uuidgen plutil; do
  if ! command -v "$req" >/dev/null 2>&1; then
    echo "Error: required tool '$req' not found in PATH." >&2
    exit 1
  fi
done

if [[ ! -f "$DISK_IN" ]]; then
  echo "Error: disk image not found: $DISK_IN" >&2
  exit 1
fi

if [[ ! -f "$EFI_IN" ]]; then
  echo "Error: EFI vars file not found: $EFI_IN" >&2
  exit 1
fi

if [[ ! -f "$TEMPLATE_PLIST" ]]; then
  echo "Error: template plist not found: $TEMPLATE_PLIST" >&2
  exit 1
fi

if [[ -e "$OUT_UTM" ]]; then
  echo "Error: output path already exists (refusing to overwrite): $OUT_UTM" >&2
  exit 1
fi

mkdir -p "$OUT_UTM/Data"

echo "==> [1/4] Converting and compacting QCOW2 disk (cluster_size=65536, preallocation=off)..."
qemu-img convert -f qcow2 -O qcow2 -o cluster_size=65536,preallocation=off \
  "$DISK_IN" "$OUT_UTM/Data/omarchy.qcow2"

echo "==> [2/4] Verifying converted disk integrity..."
qemu-img check "$OUT_UTM/Data/omarchy.qcow2"

echo "==> [3/4] Copying UEFI variable store..."
cp "$EFI_IN" "$OUT_UTM/Data/efi_vars.fd"

echo "==> [4/4] Rendering and validating config.plist..."
VM_UUID="$(uuidgen)"
DRIVE_UUID="$(uuidgen)"
MAC_SUFFIX="$(openssl rand -hex 3 | sed 's/\(..\)\(..\)\(..\)/\1:\2:\3/' | tr '[:lower:]' '[:upper:]')"
MAC_ADDR="52:54:00:${MAC_SUFFIX}"

cp "$TEMPLATE_PLIST" "$OUT_UTM/config.plist"

PLIST_BUDDY="/usr/libexec/PlistBuddy"
"$PLIST_BUDDY" -c "Set :Drive:0:Identifier $DRIVE_UUID" "$OUT_UTM/config.plist"
"$PLIST_BUDDY" -c "Set :Information:Name $VM_NAME" "$OUT_UTM/config.plist"
"$PLIST_BUDDY" -c "Set :Information:UUID $VM_UUID" "$OUT_UTM/config.plist"
"$PLIST_BUDDY" -c "Set :Network:0:MacAddress $MAC_ADDR" "$OUT_UTM/config.plist"
"$PLIST_BUDDY" -c "Set :System:MemorySize $RAM_MB" "$OUT_UTM/config.plist"
"$PLIST_BUDDY" -c "Set :System:CPUCount $CPUS" "$OUT_UTM/config.plist"
"$PLIST_BUDDY" -c "Set :System:JITCacheSize $JIT_MB" "$OUT_UTM/config.plist"

plutil -lint "$OUT_UTM/config.plist"

echo ""
echo "Packaged UTM bundle successfully: $OUT_UTM"
echo "  VM Name:    $VM_NAME"
echo "  VM UUID:    $VM_UUID"
echo "  Drive UUID: $DRIVE_UUID"
echo "  MAC Addr:   $MAC_ADDR"
echo "  Hardware:   virtio-gpu-gl-pci | virtio-sound-pci | ${CPUS} vCPU | ${RAM_MB} MiB RAM | ${JIT_MB} MiB JIT cache"
