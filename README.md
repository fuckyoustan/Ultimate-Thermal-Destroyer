# Ultimate Thermal Destroyer

Magisk / KernelSU / APatch module with a WebUI for device-specific thermal controls and optional kernel/power tweaks.

## WebUI

Open the module's WebUI from your root manager. The interface includes:

- **Home:** device details, battery temperature, and an activity log.
- **Thermal:** scan and control detected thermal init services, matching HAL/config files, and thermal zones individually or by category.
- **Settings:** enable/disable the boot-time kernel and power tweak group and adjust supported WebUI preferences.

WebUI commands are handled by `service.sh webui`; no separate helper script is needed. Thermal service/HAL/config/zone controls are **not applied automatically at boot**. They only run when requested in the WebUI.

Scanning runs in a background worker and writes an atomically replaced cache at `.state/thermal.json`. Reopening the WebUI reads this cache immediately; use **Scan** to refresh it. The cache includes a timestamp, and actions automatically refresh it after they finish, so a rescan is not required on every visit. The scan limits the number of HAL/config files collected to keep the interface responsive.

HAL/config “Disable” uses a bind mount of an empty module file over a matching file; “Restore” unmounts it. Service controls use Android init start/stop. Zone control is offered only when that zone has a writable `mode` node. The zone row reports the kernel's raw `mode`, plus `ACTIVE`, `DISABLED` or `UNKNOWN`, rather than inferring a state from temperature. If every detected zone reports `disabled`, the WebUI shows a notice with the Enable All action. If a previous module version had disabled zones on boot, reboot once after updating before judging the initial zone state. Device vendors use different names and interfaces, so the scan cannot detect every implementation, and some kernels do not support restoring a change until reboot.

Kernel & Power Tweaks default to enabled and run after Android reports boot complete. They write only to specific existing nodes for power-supply limits, GPU/CPU performance, PPM and MediaTek TZCPU overrides. Availability and accepted values vary by device. Disabling the setting prevents applying this group on the next boot; it cannot reliably restore values already written to kernel nodes during the current boot.

## Important safety warning

This module can weaken or disable thermal throttling and other device protections. A phone may overheat, become unstable, suffer permanent damage, or present a battery/fire hazard. Do not use it unattended or while charging, keep a close eye on temperatures, and be prepared to reboot or uninstall the module. **Use at your own risk.**

The WebUI deliberately does not change battery sensor readings or blindly chmod every thermal sysfs node. Controls that the device does not expose are unavailable or may fail without changing anything.
