<p align="center"><img src="ohos/AppScope/resources/base/media/mkclash_foreground.png" width="116" alt="MKClash"></p>

# MKClash

[简体中文](README_zh_CN.md) · [Releases](https://github.com/HanversionOvO/MKClash/releases) · [Build and device notes](docs/MKClash.md)

MKClash is a Flutter proxy client for HarmonyOS 7 phones, tablets and 2-in-1 computers. It uses the Concord core and integrates with the system VPN, file manager, notifications, home screen and desktop.

## Get the app

Download the **unsigned ARM64 HAP** from [GitHub Releases](https://github.com/HanversionOvO/MKClash/releases/latest). It targets HarmonyOS SDK 26.0.0. Sign it with a suitable HarmonyOS certificate and provisioning profile before installation. A differently signed package may not update an existing installation. Back up your configuration first.

The app contains no subscription or proxy account. Use **Profiles** to open a local configuration, scan a QR code or import a subscription you trust. Check your selected profile and mode before connecting. The first system VPN connection requires approval on the device.

## Features

- Local proxy and system VPN modes, application allow and exclude lists, DNS settings and a traffic notification with a disconnect action.
- File associations for YAML, system sharing, QR import, and the `mkclash://install-config` link scheme.
- Home screen widgets with status and navigation shortcuts. On 2-in-1 devices the status bar menu remains available when the window is hidden. Batch latency tests show progress in the Dock.
- Page continuation and one-time, consent-based status requests between trusted devices. Continuation leaves the source connection in place.

Phone-to-phone tap interaction and location-aware file reception require compatible hardware. See the [device coverage and limitations](docs/MKClash.md#系统分享卡片和多设备) before relying on them. The optional Tailscale component is not included in the HarmonyOS build.

## Build

The tested host is macOS on Apple Silicon with DevEco Studio, HarmonyOS SDK 26.0.1, Git, Python 3, rustup and DevEco CLI. The bootstrap script downloads pinned Flutter and plugin sources, prepares the HarmonyOS Rust target and applies the patches in [tool/ohos](tool/ohos).

```bash
git clone https://github.com/HanversionOvO/MKClash.git
cd MKClash
./tool/ohos/bootstrap.sh
./tool/ohos/build.sh --release
```

The result is `dist/MKClash-v1.0.0-HarmonyOS-arm64-unsigned.hap`. The release command selects Flutter Release, `APP_ENV=stable`, unsigned packaging and optimized native libraries. For a signed debug build, follow the [device deployment guide](docs/MKClash.md#在本机重建).

| Path | Contents |
| --- | --- |
| [lib](lib) | Flutter UI, state, profile management and platform channels |
| [ohos](ohos) | HarmonyOS application, VPN extension, native bridge and widget |
| [tool/ohos](tool/ohos) | Toolchain setup, upstream patches, build and package validation |
| [docs](docs) | Porting research, device verification and limitations |
| [test](test) | Flutter unit, widget and integration boundary tests |

## License and attribution

MKClash is derived from [FlClash v0.9.6](https://github.com/concord-net/FlClash/tree/dc3f620159197a3bfeb99f6d70185266d314de42) and uses [Concord](https://github.com/concord-net/concord) and [Prism UI](https://github.com/chen08209/prism_ui). The original history and license are retained. MKClash is distributed under the [GNU GPL v3](LICENSE). Third-party components retain their own notices.

Please remove private keys, subscription URLs, personal identifiers and connection logs before [reporting an issue](https://github.com/HanversionOvO/MKClash/issues).
