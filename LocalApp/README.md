# Liquid WireGuard — Standalone Local macOS App

A native **macOS 27 SwiftUI + Liquid Glass** WireGuard app paired with a local **Go 1.27 userspace tunnel daemon (`liquid-wg-daemon`)**. Builds and runs locally on Apple Silicon (`arm64`) with Command Line Tools + Go — **no Xcode.app and no Apple Developer account required**.

## Architecture

- **`Liquid WireGuard.app`** (`LocalApp/app/`): Native macOS 27 SwiftUI + Liquid Glass desktop window and menu bar app, `.conf` syntax-highlighted editor, `.conf`/`.zip` import & export, live telemetry (`rx_bytes`, `tx_bytes`, `last_handshake`), Wi-Fi/Ethernet On-Demand monitoring, and combined App + Daemon live log viewer.
- **`liquid-wg-daemon`** (`LocalApp/daemon/`): Go 1.27 userspace WireGuard engine (`golang.zx2c4.com/wireguard`) running as a macOS `LaunchDaemon` listening on `/var/run/liquid-wireguard/control.sock` (peer-credential restricted to `root` and your local UID). Handles `utun` creation, IPv4/IPv6 addressing, split default routes (`0.0.0.0/1` + `128.0.0.0/1`) with endpoint host bypass routes, and macOS `scutil` DNS override + clean restore on disconnect or shutdown.
- **Storage**: Tunnel configs are stored locally with `0600` permissions in `~/Library/Application Support/Liquid WireGuard/tunnels/`.

## Build & Install

```bash
# 1. Build daemon + SwiftUI app bundle -> LocalApp/dist/Liquid WireGuard.app
./LocalApp/scripts/build.sh

# 2. Install to /Applications and register the one-time LaunchDaemon helper
sudo ./LocalApp/scripts/install.sh

# 3. Launch
open "/Applications/Liquid WireGuard.app"
```

Alternatively, you can open `LocalApp/dist/Liquid WireGuard.app` directly and click **Install Helper Daemon** in the top banner to authorize installation via macOS's native admin prompt.

## Migrating From Official WireGuard.app

1. In `/Applications/WireGuard.app`, choose **File → Export Tunnels to Zip…** (or select your `.conf` files).
2. Drag and drop the `.zip` or `.conf` files directly onto the **Liquid WireGuard** window (or click **+ → Import tunnel(s) from file…**).
3. Disconnect any active tunnel in the old WireGuard app before activating it in **Liquid WireGuard**.

## Uninstall

```bash
sudo ./LocalApp/scripts/uninstall.sh
```
