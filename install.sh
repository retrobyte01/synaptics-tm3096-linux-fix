#!/usr/bin/env bash
# install.sh - Install PS/2 fallback fix, I2C PM udev rule, and touchpadlog
# for Synaptics TM3096-001 (DLL06AC:00 / SYN060C) touchpads on Linux.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODPROBE_SRC="$SCRIPT_DIR/config/synaptics-tm3096-ps2.conf"
UDEV_SRC="$SCRIPT_DIR/config/80-synaptics-tm3096-pm.rules"
LOG_TOOL_SRC="$SCRIPT_DIR/bin/touchpadlog"

MODPROBE_DST="/etc/modprobe.d/synaptics-tm3096-ps2.conf"
UDEV_DST="/etc/udev/rules.d/80-synaptics-tm3096-pm.rules"

INSTALL_PM_RULE=1
INSTALL_LOG_TOOL=1
SKIP_INITRAMFS=0
DRY_RUN=0
FORCE=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Installs:
  1. /etc/modprobe.d/synaptics-tm3096-ps2.conf  (blacklists i2c_hid_acpi & hid_rmi)
  2. /etc/udev/rules.d/80-synaptics-tm3096-pm.rules (keeps 808622C1:00 & i2c-DLL06AC:00 awake)
  3. touchpadlog diagnostic tool (in ~/.local/bin, or /usr/local/bin when run as root)
  4. Rebuilds initramfs for the detected distro/bootloader

Options:
  --no-pm-rule       Do not install the udev runtime PM rule
  --no-log-tool      Do not install the touchpadlog diagnostic script
  --skip-initramfs   Do not regenerate initramfs after installing configs
  --dry-run          Print what would be done without making changes
  -f, --force        Skip check for other devices sharing i2c_hid_acpi / hid-rmi
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-pm-rule) INSTALL_PM_RULE=0; shift ;;
    --no-log-tool) INSTALL_LOG_TOOL=0; shift ;;
    --skip-initramfs) SKIP_INITRAMFS=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -f|--force) FORCE=1; shift ;;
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

check_other_i2c_hid_devices() {
  local other=()
  local dev name
  for dev in /sys/bus/i2c/drivers/i2c_hid_acpi/i2c-* /sys/bus/hid/drivers/hid-rmi/*; do
    [[ -L "$dev" ]] || continue
    name="$(basename "$dev")"
    case "$name" in
      i2c-DLL06AC:*|0018:06CB:78F1.*|module) continue ;;
      *) other+=("$name") ;;
    esac
  done

  if [[ ${#other[@]} -gt 0 && "$FORCE" -eq 0 ]]; then
    echo "WARNING: Other devices are currently bound to i2c_hid_acpi or hid-rmi:" >&2
    printf '  - %s\n' "${other[@]}" >&2
    echo "Blacklisting i2c_hid_acpi/hid_rmi may affect them (e.g. a touchscreen)." >&2
    echo "Re-run with --force to proceed anyway." >&2
    exit 1
  fi
}

rebuild_initramfs() {
  if [[ "$SKIP_INITRAMFS" -eq 1 ]]; then
    echo "==> Skipping initramfs rebuild (--skip-initramfs)."
    return
  fi

  if command -v limine-mkinitcpio >/dev/null 2>&1; then
    echo "==> Detected Limine (Omarchy/Arch): rebuilding initramfs with limine-mkinitcpio..."
    run_root limine-mkinitcpio
  elif command -v mkinitcpio >/dev/null 2>&1; then
    echo "==> Detected Arch-based mkinitcpio: rebuilding initramfs..."
    run_root mkinitcpio -P
  elif command -v update-initramfs >/dev/null 2>&1; then
    echo "==> Detected Debian/Ubuntu initramfs-tools: rebuilding initramfs..."
    run_root update-initramfs -u
  elif command -v dracut >/dev/null 2>&1; then
    echo "==> Detected dracut (Fedora/RHEL/openSUSE/Void): rebuilding initramfs..."
    run_root dracut --force
  elif command -v mkinitrd >/dev/null 2>&1; then
    echo "==> Detected mkinitrd: rebuilding initramfs..."
    run_root mkinitrd
  else
    echo "WARNING: No supported initramfs tool found (limine-mkinitcpio, mkinitcpio, update-initramfs, dracut, mkinitrd)." >&2
    echo "Please regenerate your initramfs manually so /etc/modprobe.d changes apply during early boot." >&2
  fi
}

install_log_tool() {
  local target_dir target_path
  if [[ "$EUID" -eq 0 && -z "${SUDO_USER:-}" ]]; then
    target_dir="/usr/local/bin"
  elif [[ "$EUID" -eq 0 && -n "${SUDO_USER:-}" ]]; then
    local user_home
    user_home="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
    target_dir="${user_home:-/root}/.local/bin"
  else
    target_dir="$HOME/.local/bin"
  fi
  target_path="$target_dir/touchpadlog"

  echo "==> Installing touchpadlog to $target_path..."
  if [[ "$EUID" -eq 0 && -n "${SUDO_USER:-}" ]]; then
    run_cmd install -d -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$target_dir"
    run_cmd install -m 755 -o "$SUDO_USER" -g "$(id -gn "$SUDO_USER")" "$LOG_TOOL_SRC" "$target_path"
  else
    run_cmd install -d "$target_dir"
    run_cmd install -m 755 "$LOG_TOOL_SRC" "$target_path"
  fi

  case ":$PATH:" in
    *":$target_dir:"*) ;;
    *)
      echo "NOTE: $target_dir is not currently in your PATH."
      echo "Add this to your shell rc (e.g. ~/.bashrc):"
      echo "  export PATH=\"$target_dir:\$PATH\""
      ;;
  esac
}

echo "==> Synaptics TM3096-001 (DLL06AC:00 / SYN060C) Linux fix installer"
check_other_i2c_hid_devices

echo "==> Installing modprobe blacklist to $MODPROBE_DST..."
run_root install -m 644 "$MODPROBE_SRC" "$MODPROBE_DST"

if [[ "$INSTALL_PM_RULE" -eq 1 ]]; then
  echo "==> Installing udev runtime PM rule to $UDEV_DST..."
  run_root install -m 644 "$UDEV_SRC" "$UDEV_DST"
  if command -v udevadm >/dev/null 2>&1; then
    run_root udevadm control --reload-rules
    if [[ -e /sys/devices/pci0000:00/808622C1:00 ]]; then
      run_root udevadm trigger --subsystem-match=platform --sysname-match=808622C1:00
    fi
    if [[ -e /sys/bus/i2c/devices/i2c-DLL06AC:00 ]]; then
      run_root udevadm trigger --subsystem-match=i2c --sysname-match=i2c-DLL06AC:00
    fi
  fi
fi

if [[ "$INSTALL_LOG_TOOL" -eq 1 ]]; then
  install_log_tool
fi

rebuild_initramfs

echo ""
echo "Done! Reboot to apply the PS/2 (psmouse) driver mode."
echo "After rebooting, verify with:"
echo "  touchpadlog --working"
echo "Expected summary:"
echo "  serio1 driver       : psmouse"
echo "  I2C touchpad device : i2c-DLL06AC:00 driver=none"
echo "  Kernel error matches: 0"
