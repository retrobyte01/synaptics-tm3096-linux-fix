#!/usr/bin/env bash
# uninstall.sh - Remove Synaptics TM3096-001 PS/2 fix and udev PM rule

set -euo pipefail

MODPROBE_DST="/etc/modprobe.d/synaptics-tm3096-ps2.conf"
UDEV_DST="/etc/udev/rules.d/80-synaptics-tm3096-pm.rules"

REMOVE_LOG_TOOL=0
SKIP_INITRAMFS=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [OPTIONS]

Removes /etc/modprobe.d/synaptics-tm3096-ps2.conf and
/etc/udev/rules.d/80-synaptics-tm3096-pm.rules, reloads udev, and rebuilds
the initramfs so I2C HID mode is restored on the next reboot.

Options:
  --remove-log-tool  Also remove touchpadlog from ~/.local/bin and /usr/local/bin
  --skip-initramfs   Do not regenerate initramfs after removing configs
  --dry-run          Print what would be done without making changes
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --remove-log-tool) REMOVE_LOG_TOOL=1; shift ;;
    --skip-initramfs) SKIP_INITRAMFS=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

SUDO=""
if [[ "$EUID" -ne 0 ]]; then
  SUDO="sudo"
fi

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] $*"
  else
    "$@"
  fi
}

run_root() {
  if [[ -n "$SUDO" ]]; then
    run_cmd "$SUDO" "$@"
  else
    run_cmd "$@"
  fi
}

if [[ -f "$MODPROBE_DST" ]]; then
  echo "==> Removing $MODPROBE_DST..."
  run_root rm -f "$MODPROBE_DST"
fi

if [[ -f "$UDEV_DST" ]]; then
  echo "==> Removing $UDEV_DST..."
  run_root rm -f "$UDEV_DST"
  if command -v udevadm >/dev/null 2>&1; then
    run_root udevadm control --reload-rules
  fi
fi

if [[ "$REMOVE_LOG_TOOL" -eq 1 ]]; then
  for p in "$HOME/.local/bin/touchpadlog" "/usr/local/bin/touchpadlog"; do
    if [[ -f "$p" ]]; then
      echo "==> Removing $p..."
      if [[ "$p" == /usr/local/bin/* ]]; then
        run_root rm -f "$p"
      else
        run_cmd rm -f "$p"
      fi
    fi
  done
fi

if [[ "$SKIP_INITRAMFS" -eq 0 ]]; then
  if command -v limine-mkinitcpio >/dev/null 2>&1; then
    run_root limine-mkinitcpio
  elif command -v mkinitcpio >/dev/null 2>&1; then
    run_root mkinitcpio -P
  elif command -v update-initramfs >/dev/null 2>&1; then
    run_root update-initramfs -u
  elif command -v dracut >/dev/null 2>&1; then
    run_root dracut --force
  elif command -v mkinitrd >/dev/null 2>&1; then
    run_root mkinitrd
  else
    echo "WARNING: No supported initramfs tool found. Please rebuild initramfs manually." >&2
  fi
fi

echo "Done! Reboot to restore default kernel driver selection."
