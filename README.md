# synaptics-tm3096-linux-fix

Fixes intermittent dead/frozen **Synaptics TM3096-001** (`DLL06AC:00` / `06CB:78F1` / `SYN060C`) touchpads on Linux by forcing the stable **PS/2 (`psmouse`)** driver path, keeping the Intel DesignWare I2C controller (`808622C1:00`) awake via udev, and shipping the `touchpadlog` diagnostic script.

Works on **Omarchy**, **Arch Linux**, **Debian / Ubuntu / Mint / Pop!_OS**, **Fedora / RHEL / openSUSE**, and other Linux distros.

## Root Cause

The Synaptics TM3096-001 touchpad exposes two buses in ACPI:
- **I2C HID / RMI4** (`i2c-DLL06AC:00` via `808622C1:00` `i2c_designware` + `i2c_hid_acpi` + `hid_rmi`)
- **PS/2 fallback** (`serio1` via `i8042` + `psmouse` -> `SynPS/2 Synaptics TouchPad`)

At boot, whichever bus claims the touchpad wins:
- **When I2C wins:** `i2c_hid_acpi` + `hid_rmi` bind to `i2c-DLL06AC:00`, leaving `serio1` unbound. Shortly after boot, `i2c_designware 808622C1:00` floods the kernel log with `i2c_dw_handle_tx_abort: lost arbitration` and `controller timed out`, freezing the touchpad until reboot. Disabling runtime PM (`power/control=on`) on `808622C1:00` and `i2c-DLL06AC:00` alone did **not** stop the lockups (reproduced on both battery and AC power).
- **When PS/2 wins:** `psmouse` binds to `serio1` (`SynPS/2 Synaptics TouchPad`), stays stable across suspends and resumes, and produces zero `lost arbitration` / `controller timed out` errors.

Blacklisting `i2c_hid_acpi` and `hid_rmi` makes boot deterministic so the touchpad always uses `psmouse` on `serio1`.

## Quick Install

```bash
git clone https://github.com/retrobyte01/synaptics-tm3096-linux-fix.git
cd synaptics-tm3096-linux-fix
./install.sh
```

Then **reboot**.

### Installer Options

```text
./install.sh --dry-run         # Preview actions without making changes
./install.sh --no-pm-rule      # Skip installing the udev runtime PM rule
./install.sh --no-log-tool     # Skip installing touchpadlog
./install.sh --skip-initramfs  # Skip regenerating initramfs
./install.sh --force           # Proceed even if other devices use i2c_hid_acpi / hid-rmi
```

### What `install.sh` Does

1. Checks whether any other device on the system is bound to `i2c_hid_acpi` or `hid-rmi` and aborts with a warning unless `--force` is passed.
2. Installs [`config/synaptics-tm3096-ps2.conf`](config/synaptics-tm3096-ps2.conf) → `/etc/modprobe.d/synaptics-tm3096-ps2.conf` (`blacklist i2c_hid_acpi`, `blacklist hid_rmi`).
3. Installs [`config/80-synaptics-tm3096-pm.rules`](config/80-synaptics-tm3096-pm.rules) → `/etc/udev/rules.d/80-synaptics-tm3096-pm.rules` and reloads/triggers udev (`power/control=on` on `808622C1:00` and `i2c-DLL06AC:00`).
4. Installs [`bin/touchpadlog`](bin/touchpadlog) → `~/.local/bin/touchpadlog` (or `/usr/local/bin/touchpadlog` when run directly as root).
5. Automatically rebuilds the initramfs using the detected tool:

| Distro / Bootloader | Command used |
| --- | --- |
| Omarchy / Arch with Limine | `limine-mkinitcpio` |
| Arch / EndeavourOS / Manjaro / CachyOS | `mkinitcpio -P` |
| Debian / Ubuntu / Linux Mint / Pop!_OS | `update-initramfs -u` |
| Fedora / RHEL / openSUSE / Void | `dracut --force` |
| Legacy initrd | `mkinitrd` |

> Rebuilding the initramfs ensures `/etc/modprobe.d/synaptics-tm3096-ps2.conf` is applied during early boot before HID modules load.

## Verify After Reboot

Run:

```bash
touchpadlog --working
```

Expected summary:

```text
Input touchpad entries : 1
serio1 driver / PM     : psmouse (control=auto, status=unsupported)
I2C touchpad (i2c-DLL06AC:00): driver=none, ...
I2C controller (808622C1:00): driver=i2c_designware, pm=on/active
Kernel error matches   : 0
```

## Diagnostic Tool (`touchpadlog`)

`touchpadlog` is a one-shot diagnostic script (does **not** run in the background). It saves snapshots under `~/.local/state/touchpadlog/`.

```bash
touchpadlog                        # Save a failure snapshot
touchpadlog -m "after suspend"     # Attach a note
touchpadlog --working              # Save a working baseline
touchpadlog --diff                 # Diff latest fail log vs latest working baseline
touchpadlog --list                 # List saved logs
touchpadlog --latest               # Print the newest log
touchpadlog --watch                # Stream live kernel touchpad/I2C/PM logs (Ctrl+C to stop)
touchpadlog --sudo                 # Include root-only dmesg & devices_deferred
```

## Uninstall

To revert to default kernel driver selection (for example, to re-test I2C mode on a newer kernel):

```bash
./uninstall.sh
```

Pass `--remove-log-tool` to also delete `touchpadlog`, then **reboot**.

## License

[MIT](LICENSE)
