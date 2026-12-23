#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run with sudo: sudo $0" >&2
  exit 1
fi

PLIST_DST="/Library/LaunchDaemons/com.liquidwireguard.daemon.plist"
DAEMON_DST="/Library/PrivilegedHelperTools/liquid-wg-daemon"
DST_APP="/Applications/Liquid WireGuard.app"

echo "==> Stopping and removing LaunchDaemon..."
launchctl bootout system "${PLIST_DST}" >/dev/null 2>&1 || true
rm -f "${PLIST_DST}" "${DAEMON_DST}"
rm -rf /var/run/liquid-wireguard

echo "==> Removing ${DST_APP}..."
rm -rf "${DST_APP}"

echo "==> Uninstalled Liquid WireGuard local app and helper daemon."
echo "Note: Saved tunnel configs remain in ~/Library/Application Support/Liquid WireGuard/tunnels/"
