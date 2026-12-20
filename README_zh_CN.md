<p align="center"><img src="ohos/AppScope/resources/base/media/mkclash_foreground.png" width="116" alt="MKClash"></p>

# MKClash

[English](README.md) · [版本下载](https://github.com/HanversionOvO/MKClash/releases) · [构建和真机记录](docs/MKClash.md)

MKClash 是适用于 HarmonyOS 7 手机、平板和二合一电脑的 Flutter 代理客户端，使用 Concord 内核，接入了鸿蒙系统 VPN、文件管理、通知、桌面卡片和多设备协同。

## 下载和使用

从 [GitHub Releases](https://github.com/HanversionOvO/MKClash/releases/latest) 下载 **ARM64 未签名 HAP**。目标 SDK 为 26.0.0。安装前需要使用适用的鸿蒙证书与授权文件完成签名。签名不同可能无法覆盖已有安装，请先备份配置。

应用不提供订阅或代理账号。打开「配置」，导入可信的本地文件、订阅链接或二维码。检查配置和代理模式后再启动服务。首次使用系统 VPN 时，请在设备上确认授权。

## 主要功能

- 可选本地代理或系统 VPN。按鸿蒙包名设置应用白名单、黑名单，配置 DNS，通过通知查看流量或断开 VPN。
- 从文件管理器打开 YAML，使用系统分享面板接收配置，支持扫码和 `mkclash://install-config` 链接导入。
- 桌面卡片显示运行状态和代理模式。二合一电脑支持状态栏菜单、关闭时隐藏窗口、Dock 动态图标和批量测速进度。
- 支持跨设备接续页面。查看其他设备的运行状态和代理模式需对端确认，接续后源端可继续运行。

手机碰一碰和跨设备接收位置感知需要兼容硬件。本版未包含可选的 Tailscale 子库。各项功能的验证范围请见[功能清单](docs/MKClash.md#系统分享卡片和多设备)。

## 从源码构建

已验证的开发环境为 Apple Silicon Mac、DevEco Studio、HarmonyOS SDK 26.0.1、Git、Python 3、rustup 和 DevEco CLI。初始化脚本会准备固定版本的 Flutter、插件及 Rust 交叉编译工具链，并给两个子模块应用鸿蒙适配补丁。

```bash
git clone https://github.com/HanversionOvO/MKClash.git
cd MKClash
./tool/ohos/bootstrap.sh
./tool/ohos/build.sh --release
```

正式构建使用 Flutter Release、`APP_ENV=stable` 和优化后的原生库，输出 `dist/MKClash-v1.0.0-HarmonyOS-arm64-unsigned.hap`。如需制作可部署的调试签名包，请参照[构建与签名说明](docs/MKClash.md#在本机重建)。

| 目录 | 内容 |
| --- | --- |
| [lib](lib) | Flutter 界面、状态、配置管理与平台通道 |
| [ohos](ohos) | 鸿蒙宿主、VPN 扩展、原生桥接与桌面卡片 |
| [tool/ohos](tool/ohos) | 工具链初始化、子模块补丁、构建与产物校验 |
| [docs](docs) | 移植调研、验证记录和使用限制 |
| [test](test) | 单元测试、组件测试与平台交互测试 |

## 许可证与致谢

本项目基于 [FlClash v0.9.6](https://github.com/concord-net/FlClash/tree/dc3f620159197a3bfeb99f6d70185266d314de42)，使用 [Concord](https://github.com/concord-net/concord) 和 [Prism UI](https://github.com/chen08209/prism_ui)。保留上游历史与许可证，按 [GNU GPL v3](LICENSE) 分发。第三方组件保留各自的版权声明。

[反馈问题](https://github.com/HanversionOvO/MKClash/issues)时，请先移除私钥、订阅链接、个人标识和连接记录。
