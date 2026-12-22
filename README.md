# Liquid WireGuard for macOS

> **Unofficial Community Fork & Modern Port**
>
> This repository is an independent fork of the official [WireGuard for Apple](https://git.zx2c4.com/wireguard-apple) client, ported to run natively on **macOS 27+** using **SwiftUI**, **Liquid Glass**, **Go 1.27**, and **Apple Silicon (`arm64`) only**.
>
> **Respect to the Original Authors**: We have deep respect for **Jason A. Donenfeld** and **WireGuard LLC** for creating WireGuard and the original Apple client. All core tunnel protocol logic, cryptography, and architecture originate from their work — this fork simply modernizes the macOS experience with Apple's Liquid Glass design language and an updated Go 1.27 backend.
>
> *This project is not affiliated with, sponsored by, or endorsed by WireGuard LLC. "WireGuard" and the "WireGuard" logo are registered trademarks of Jason A. Donenfeld.*

## Requirements

- **macOS 27.0 or later**
- **Apple Silicon Mac (`arm64`) only** — Intel (`x86_64`) Macs are **not supported**
- For building from source:
  - **Xcode** with the **macOS 27 SDK** (Swift 6.4+)
  - **Go 1.27+** (`brew install go`)
  - Optional: `swiftlint` (`brew install swiftlint`)

## What's Modernized in This Fork

- **Native macOS 27 SwiftUI + Liquid Glass UI**: Rebuilt the entire macOS AppKit UI in SwiftUI using `NavigationSplitView`, `GlassEffectContainer`, `.glassEffect(...)`, `.buttonStyle(.glass)` / `.glassProminent`, `.scrollEdgeEffectStyle(.soft, for: .all)`, and `.backgroundExtensionEffect()`.
- **Clean Split-View Workspace**:
  - Static sidebar with search filtering, inline activation switches, consistent interface address subtitles, right-click context menus, and trackpad swipe-to-delete.
  - Unified toolbar with leading Add/Import menu (`+`), centered selected tunnel title, and trailing Edit, View Log, and Export actions.
  - Full-width animated Activate / Deactivate button and always-visible live telemetry tiles (`Data received`, `Data sent`, `Latest handshake`) with placeholders when inactive.
- **Liquid Glass Menu Bar Popover**: Adaptive template menu bar icon with quick tunnel switches, routed networks readout, and instant access to logs, import, and tunnel management.
- **Modern Config Editor & Log Viewer**: Preserves the C-backed `.conf` syntax highlighter (`highlighter.c`), live public key derivation, Exclude Private IPs toggle, native Wi-Fi SSID On-Demand editor, drag-and-drop `.conf`/`.zip` import, and live ring-buffer log viewer.
- **Go 1.27 Backend**: Upgraded `Sources/WireGuardKitGo` to Go 1.27, rebased the Darwin `libc_mach_continuous_time` runtime patch onto Go 1.27, updated `golang.zx2c4.com/wireguard` and `golang.org/x/*` dependencies, and modernized `api-apple.go` for concurrency safety.

## Building from Source (Apple Silicon)

1. Clone this repository:

   ```bash
   git clone https://github.com/yan-ad/liquid-wireguard.git
   cd liquid-wireguard
   ```

2. Copy and configure your Apple Developer Team ID and bundle identifier:

   ```bash
   cp Sources/WireGuardApp/Config/Developer.xcconfig.template Sources/WireGuardApp/Config/Developer.xcconfig
   vim Sources/WireGuardApp/Config/Developer.xcconfig
   ```

3. Install Go 1.27+ (and optionally `swiftlint`):

   ```bash
   brew install go swiftlint
   ```

4. Open the Xcode project and build the `WireGuardmacOS` scheme targeting **Apple Silicon (`arm64`)**:

   ```bash
   open WireGuard.xcodeproj
   ```

## Automated Apple Silicon Releases

This repository includes [`.github/workflows/release.yml`](.github/workflows/release.yml) for building and publishing **Apple Silicon (`arm64`) only** `.dmg` and `.zip` distributions (Intel `x86_64` slices are explicitly excluded and rejected by CI verification).

- **Trigger a release**: Push a version tag such as `v2.0.0`, or trigger **Release (Apple Silicon macOS 27)** manually via the GitHub Actions tab.
- **Optional signing & notarization secrets**: Configure `APPLE_DEVELOPMENT_TEAM`, `APPLE_APP_ID_MACOS`, `APPLE_SIGNING_CERTIFICATE_P12`, `APPLE_SIGNING_CERTIFICATE_PASSWORD`, `APPLE_PROVISIONING_PROFILE_APP`, `APPLE_PROVISIONING_PROFILE_NETEXT`, `APPLE_NOTARY_APPLE_ID`, and `APPLE_NOTARY_PASSWORD` in repository secrets for signed and notarized releases.

## WireGuardKit Integration

1. Add this Swift package URL in Xcode:

   ```
   https://github.com/yan-ad/liquid-wireguard
   ```

2. `WireGuardKit` links against `wireguard-go-bridge` (`libwg-go.a`), which must be built via an External Build System target:
   - In Xcode, choose **File → New → Target → Other → External Build System**.
   - Name it `WireGuardGoBridgemacOS` with build tool `/usr/bin/make` and directory:

     ```
     ${BUILD_DIR%Build/*}SourcePackages/checkouts/liquid-wireguard/Sources/WireGuardKitGo
     ```

   - Set `SDKROOT` to `macosx` and `ARCHS` to `arm64`.
3. Add `WireGuardGoBridgemacOS` as a dependency of your Network Extension target, and link `WireGuardKit` in both your main app and Network Extension targets.

## License

This project is licensed under the **MIT License** — see [`LICENSE`](LICENSE) and [`COPYING`](COPYING) for full details and original WireGuard LLC copyright notices.
