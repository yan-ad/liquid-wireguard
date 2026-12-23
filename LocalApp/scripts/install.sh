#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run with sudo: sudo $0" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SRC_APP="${LOCAL_DIR}/dist/Liquid WireGuard.app"
DST_APP="/Applications/Liquid WireGuard.app"
DAEMON_DST="/Library/PrivilegedHelperTools/liquid-wg-daemon"
PLIST_DST="/Library/LaunchDaemons/com.liquidwireguard.daemon.plist"
SOCKET_PATH="/var/run/liquid-wireguard/control.sock"
LABEL="com.liquidwireguard.daemon"

if [ ! -d "${SRC_APP}" ]; then
  echo "error: ${SRC_APP} not found. Run ./LocalApp/scripts/build.sh first." >&2
  exit 1
fi

TARGET_UID="${SUDO_UID:-}"
TARGET_GID="${SUDO_GID:-}"
if [ -z "${TARGET_UID}" ]; then
  CONSOLE_USER="$(stat -f '%Su' /dev/console)"
  TARGET_UID="$(id -u "${CONSOLE_USER}")"
  TARGET_GID="$(id -g "${CONSOLE_USER}")"
fi

echo "==> Installing Liquid WireGuard.app to ${DST_APP}..."
rm -rf "${DST_APP}"
cp -R "${SRC_APP}" "${DST_APP}"
chown -R "${TARGET_UID}:${TARGET_GID}" "${DST_APP}"

echo "==> Installing privileged tunnel daemon to ${DAEMON_DST}..."
mkdir -p /Library/PrivilegedHelperTools /var/run/liquid-wireguard
cp -f "${SRC_APP}/Contents/Helpers/liquid-wg-daemon" "${DAEMON_DST}"
chown root:wheel "${DAEMON_DST}"
chmod 755 "${DAEMON_DST}"

echo "==> Installing LaunchDaemon ${PLIST_DST} (authorized UID=${TARGET_UID}, GID=${TARGET_GID})..."
cat > "${PLIST_DST}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${LABEL}</string>
	<key>ProgramArguments</key>
	<array>
		<string>${DAEMON_DST}</string>
		<string>-socket</string>
		<string>${SOCKET_PATH}</string>
		<string>-uid</string>
		<string>${TARGET_UID}</string>
		<string>-gid</string>
		<string>${TARGET_GID}</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>StandardOutPath</key>
	<string>/var/log/liquid-wireguard.log</string>
	<key>StandardErrorPath</key>
	<string>/var/log/liquid-wireguard.log</string>
</dict>
</plist>
EOF
chown root:wheel "${PLIST_DST}"
chmod 644 "${PLIST_DST}"

echo "==> Starting LaunchDaemon..."
launchctl bootout system "${PLIST_DST}" >/dev/null 2>&1 || true
launchctl bootstrap system "${PLIST_DST}"
launchctl kickstart -k "system/${LABEL}"

sleep 0.5
if [ -S "${SOCKET_PATH}" ]; then
  echo "==> Daemon is healthy:"
  curl -sS --unix-socket "${SOCKET_PATH}" http://localhost/v1/health
  echo ""
else
  echo "warning: socket ${SOCKET_PATH} not ready yet; check /var/log/liquid-wireguard.log" >&2
fi

echo "==> Done! Launch Liquid WireGuard from /Applications/Liquid WireGuard.app"
