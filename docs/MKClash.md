# MKClash 1.0.0 · HarmonyOS 7

基于上游 FlClash v0.9.6（dc3f620），Flutter 页面与 Riverpod、Drift 继续使用原工程。应用标识为 `com.mikannqaq.mkclash`，设备清单含 `phone`、`tablet`、`2in1`，本次原生库为 ARM64。保留 Dart 包名 `fl_clash`，与上游兼容。桌面、Flutter 应用标题和七种语言的应用文案均使用 MKClash。原项目链接、原作者署名、既有 WebDAV 目录和协议标识保持兼容。

## 版本与更新

当前发行包的 `versionName` 为 `1.0.0`，`versionCode` 为 `2026122001`。应用启动时通过 HarmonyOS Bundle Manager 读取已安装包信息，Flutter 通过 PackageInfo 显示版本和构建号，并使用系统版本与 GitHub 标签比较。鸿蒙端忽略其他平台构建时注入的 RELEASE_TAG。

- 用 `tool/ohos/build.sh` 打包时，以 `ohos/AppScope/app.json5` 为准。脚本显式传给 Flutter 并核对成品清单。每次发布增大 versionCode。直接运行 Flutter 命令会用 pubspec.yaml 改写清单，手动打包时请同步修改版本或传入对应的 `--build-name` 和 `--build-number`。
- 「工具 → 关于」提供[项目主页](https://github.com/HanversionOvO/MKClash)、[发布页](https://github.com/HanversionOvO/MKClash/releases)和[问题反馈](https://github.com/HanversionOvO/MKClash/issues)。贡献者展示 [MikannQAQ（@HanversionOvO）](https://github.com/HanversionOvO)，头像随应用打包。
- 自动与手动检查共用公开的 GitHub Releases API。发布正式版可用 `v1.0.1`，预览版可用 `v1.1.0-beta.1`。正式渠道排除预发布，预览渠道包含两者。跳过草稿与无法解析的标签，无需桌面安装器或校验文件。检测到更新后由用户确认打开对应发布页，不自动安装。
- 仓库仍为私有或网络不可达时，手动检查提示无法读取公开列表。公开但没有匹配版本时会明确告知。未在应用中保存 GitHub 令牌。

## Deep Link

启动应用可用 `mkclash://open`。从浏览器或其他应用请求添加配置时，使用 `mkclash://install-config?url=...`，把订阅地址整体做一次 URL 编码。兼容 `clash`、`clashmeta`、`flclash` 的同名入口。链接只会弹出确认框，用户确认后才开始导入。

```text
mkclash://install-config?url=https%3A%2F%2Fexample.com%2Fmkclash-demo.yaml%3Fdemo%3D1%26lang%3Dzh
```

上面的地址仅用于查看确认框。网页中可以这样构造链接，避免原订阅中的参数被截断。

```js
const href = 'mkclash://install-config?url=' + encodeURIComponent(subscriptionUrl);
```

系统按自定义 URI scheme 匹配应用。安装了其他支持相同 scheme 的客户端时可能显示应用选择框，优先使用 `mkclash`。这不涉及 HTTPS 域名绑定。鸿蒙的 `onCreate` 和 `onNewWant` 将链接交给 LinkChannel，Flutter 初始化后再按序处理。已在 MatePad 通过系统隐式 Want 验证冷启动、后台唤起、连续两条链接和无效地址。测试时取消全部示例导入，没有下载或写入配置。

## 冷启动

系统启动页结束至 Flutter 第一帧之间，FlutterPage 的默认占位为空。现在通过其 `splashScreenView` 显示同一前景和深蓝背景，首帧到达时由 Flutter 宿主移除。MatePad 调试包录屏对比中，旧版有约 1.8 秒白屏，1.0.0 的两次冷启动录像分别为 463 和 486 帧，均未检测到白屏。启动图到首页约为 2.8–2.9 秒，非发布包性能基准。

## 品牌资源

采用 [拼色 SVG](../assets_source/images/icon/mkclash/emblem/duotone/MKClash-duotone.svg)，底色为 `#182D5C`，前景为 `#8AB4FF` 和 `#33E2C0`。鸿蒙桌面与通知使用 `ohos/AppScope/resources/base/media/mkclash.json` 指向的两张 1024 × 1024 PNG。启动页使用同一份前景和深蓝背景。Flutter「关于」使用 `assets/images/icon.png`。上游的跨平台图标生成器仍依赖上游原图，不适合直接覆盖本分支的拼色图标。

已在 MatePad 上核对桌面、通知、免责声明和「关于」页。构建脚本检查 HAP 的分层图标、启动资源及 Flutter 图标。1.0.0 全量 Flutter 回归通过 6862 项，macOS 上按照测试标注跳过 1 项窗口标题栏测试。

## 已验证的范围

- 2026-12-19 在 HUAWEI MatePad 11.5 S（HarmonyOS 7.0.0.130）通过 DevEco CLI 配置调试签名、安装并启动。修复后的 `devecocli run --module entry --skip-build` 报告 `Smoke: PASS`。确认声明后日志出现 `MKClash: Concord session ready`，实机显示 Flutter 主界面和侧边栏。
- 2026-12-20 在同一台平板使用已有配置，通过原 Flutter 按钮启动并获得系统 VPN 授权。在浏览器请求 example.com 的短测时段，系统网卡双向有数据，Concord 统计为 603 个入站包、26 次 DNS 接管、29 个 TCP 接受连接、157 个 UDP 包。统计覆盖该时段的全部流量，不能归因于某一条浏览器请求。断开后系统不再列出 vpn-tun，测试没有修改订阅或节点选择。
- 2026-12-20 使用 MatePad 自带浏览器访问 [Google 首页](https://www.google.com/)。旧版在 Flutter 退到后台约一分钟后刷新一直等待，切回前台才恢复收发。将转发移到系统 VPN 扩展后，连续后台 74 秒刷新中文首页，网卡接收包从 195 增至 312，发送包从 162 增至 269。随后新开英文首页，后台 124 秒再次刷新成功。返回仪表盘时仍显示运行中。停止时该会话统计为 846 个入站包、10 次 DNS 接管、10 个 TCP 接受连接和 51 个 UDP 包。该结果验证浏览器和隧道同时工作，未验证特定节点或出口地址。
- 旧版有两处原生故障。VpnObserver 释放时崩溃，改为每进程只保留一个监听器。FDSAN 报告系统销毁 VPN 时重复关闭已被复用的文件描述符，改由 VpnConnection.destroy() 管理系统原件，Concord 仅接收独立副本。
- 最终包经 `tool/ohos/build.sh` 完成原生库构建、包内检查、签名与平板覆盖安装，DevEco CLI 启动检查通过。扩展日志确认默认网络监听已注册。后台 83 秒后再次刷新 Google 中文首页，3 秒内 vpn-tun 收包从 185 增至 288，发包从 189 增至 271。断开时本轮 Concord 统计为 279 个入站包、8 次 DNS 接管、6 个 TCP 接受连接、37 个 UDP 包。随后连续执行三轮启停，最终包共四轮。每次断开后 vpn-tun 均消失，界面进程保持不变，VPN 扩展退出，系统未新增该应用的崩溃记录。测试标签页已关闭。
- Dart 静态分析通过，654 项 Flutter 回归和 36 项 Rust IPC 测试通过。9 个 ArkTS 文件检查无错误，仍有 322 条警告，包含 SDK 异常处理和 Flutter 依赖警告。授权拒绝、异步取消及旧会话撤销通知使用模拟平台通道验证。
- 通知版已通过签名、覆盖安装和启动检查，实机已显示通知授权框。「工具 → 常规 → VPN 通知设置」可以打开系统通知管理页。用户在平板授权后，访问 Google 首页时，系统通知显示上行 4.1 KB/s、下行 55.0 KB/s，随后恢复为 0 B/s。这是测试时段的速率采样。点正文可返回 MKClash。分别通过通知按钮、仪表盘断开，均确认通知消失、扩展退出并移除 vpn-tun。运行中隐藏和恢复停止按钮，通知 ID 和扩展进程保持不变。手动划掉后的更新抑制、熄屏暂停采样通过模拟测试，未在平板上单独验证。
- 系统文件选择页、扫码页均能打开并取消返回。没有选取用户文件、导入扫码内容或向用户目录写入导出文件。读写和取消路径用模拟平台通道验证。
- [移植调研](flclash-harmonyos7.md)、[初次 Flutter 打包实验](flutter-ohos-build.md)和[初次内核实验](concord-ohos-build.md)是实施前的记录。本页描述当前工程的状态。

## 2in1 窗口与状态栏

在 HUAWEI MateBook Pro 上，原生窗口跟随「工具 → 主题」中的自动、浅色和深色设置。Flutter 通过 `com.mikannqaq.mkclash/window` 同步当前主题和菜单。手机和平板不注册桌面菜单，也不拦截窗口关闭。

- 左键点击 MK 图标可唤回窗口。悬停显示服务状态和模式，运行时开启「网速统计」还会显示上行、下行速率。鸿蒙原生图标没有 macOS 的常驻文字区域。
- 右键菜单提供显示、启动或暂停、网速统计、单色图标、代理模式、代理组和节点、测试全部延迟、自动运行、复制环境变量。运行时还可切换 VPN。「自动运行」控制打开应用时是否启动代理。
- 勾选「单色图标」时，图标始终使用系统深浅色。取消勾选后，仅在代理运行且未挂起时显示 MK 拼色，停止后恢复单色。安全模式保持单色。这个偏好不随启停改变。
- 系统最多允许应用提供 20 个一级菜单项，每个组最多 20 个子项。超出时保留已选节点和进入完整代理页的入口。系统在末尾另加「退出」。
- 「工具 → 常规 → 退出时最小化」开启且图标注册成功时，点右上角关闭会调用 `hideAbility()`，Dock 中的运行项消失，窗口和进程仍保留。左键图标调用 `showAbility()`。关闭开关后点窗口关闭，或在右键菜单中选「退出」，都会结束应用。
- 已在真机验证主题切换、图标切换、二级菜单、从隐藏状态进入代理页、关闭与恢复、完整退出。设备上的 VPN 路由与后台速率仍需单独验证。

## 剪贴板

Flutter 的鸿蒙插件在粘贴时申请 `ohos.permission.READ_PASTEBOARD`，复制使用系统写入接口。清单只为使用中的 EntryAbility 声明读取权限。已在 MateBook 的导入表单验证 Ctrl+C、Ctrl+X、Ctrl+V，未提交表单。若系统询问权限，由用户选择是否允许。

调试签名需包含相同的 ACL。旧签名缺失时，在 `ohos/` 运行 `devecocli signature generate --product default --force` 后重新打包。发布前单独申请并核对发布签名的 ACL。

## 系统分享、卡片和多设备

下面是当前调试包的实现与验证范围。[扩展调研](harmonyos7-capabilities.md)记录了此前的方案和官方接口依据。

| 能力 | 使用入口 | 验证情况 |
|---|---|---|
| 系统分享 | 在浏览器、文件管理器的分享面板选择 MKClash，或在已有非自定义配置的「更多 → 分享配置文件」打开系统面板 | MateBook 实测接收单个 YAML，另用测试链接验证脱敏导入确认。发送端会先提示文件可能包含凭据，未对外发送真实配置 |
| 文件关联 | 对 .yaml 或 .yml 使用「打开方式 → MKClash」 | MateBook 文件管理器的 YAML 样例进入导入确认页。未修改默认应用，未写入样例 |
| 按应用分流 | 「工具 → 访问控制」中选择白名单或黑名单，输入鸿蒙包名，点右上角保存 | MatePad 用系统浏览器白名单创建 VPN，收到数据后断开并恢复原设置。未做名单内外两种流量的逐应用对照 |
| 桌面服务卡片 | 长按应用图标，选择「卡片」。点主体进入仪表盘，两个按钮分别打开配置和代理 | MatePad 已添加 2×2，验证两个按钮及模式变化刷新。另提供 2×4。显示最近上报的状态和时间，异常终止后可能保留旧值 |
| Dock 动态图标 | 2in1 快捷栏 | MateBook 本地代理启停后在拼色和灰色之间切换。与顶部状态栏的「单色图标」偏好独立 |
| Dock 进度条 | 在 MateBook 上启动批量延迟测试 | 实测系统进度更新，队列清空时自动移除 |
| 跨设备分享位置感知 | 支持华为分享轻碰接收的平板或电脑，可接收匹配的文件。在确认页附带系统提供的屏幕触碰坐标 | 已接收位置接口，未用手机实测。无坐标时保留普通导入流程 |
| 手机碰一碰 | 支持的手机在「工具 → 多设备协同」选择手机碰一碰并确认，两机顶端轻碰 | 使用 Service Collaboration Kit 交换一次运行状态和代理模式。已打入调试包，尚需两部兼容手机验证 |
| 多设备协同 | 双端安装应用，登录同一华为账号，开启系统接续及所需无线连接。从另一端的接续图标进入 | MateBook 的代理页已接续至 MatePad，源端应用保留。只恢复仪表盘、配置、代理三个主页面，不传输订阅或接管 VPN |
| 跨设备状态查看 | 「工具 → 多设备协同 → 查找可信设备」，选中设备并在对端确认 | MateBook 向 MatePad 发起查询并收到状态和模式。一次性只读会话，45 秒超时，不保留设备连接记录 |

访问控制复用原有的本机配置字段。鸿蒙普通应用无法依靠企业管理接口列出所有已安装应用，目前采用手动填写包名，允许用逗号分隔多项。白名单必须非空且最多 256 项，黑名单最多 255 项，额外保留一项排除 MKClash 自身。两种名单单独保存，每次只提交一种。修改运行中的 VPN 时会提示重新应用。

系统文件接收要求来源提供读取授权。单次接收一个非空的 YAML 或文本配置文件，上限 16 MiB。导入前需要用户确认，最终仍经 Flutter 配置校验。不要向不受信任的接收方发送含凭据的配置文件。

调试签名已包含 `READ_PASTEBOARD` 和 `KNOCK_COLLABORATION`。发布前应单独申请并核对这两项 ACL。设备发现需要用户授予 `DISTRIBUTED_DATASYNC`，仅在主动查找可信设备时请求。对端首次使用可先进入协同页授权。普通设备发现与状态查看不依赖手机碰一碰。

## 使用方式与边界

1. 在「配置」点右上角加号。「文件」使用鸿蒙文档选择器，「二维码」使用 Scan Kit 系统扫码页，可从相册选择。文档经应用缓存中转，订阅和分享链接仍由上游代码解析校验。
2. 仪表盘的 VPN 开关决定启用系统隧道还是仅运行本地代理。点击电源按钮才发起连接，首次需要用户同意系统 VPN 提示。连接中切换 VPN 选项会重新应用网络设置。停止使用时再次点电源按钮，并确认系统 VPN 图标消失。
3. 当前版本将本应用排除在系统 VPN 路由外以免出站回环。网卡 MTU 限于 1280–1500。长期熄屏和进程恢复尚待完成。手机和 2in1 的 VPN 路由、IPv6 单栈、跨网络切换尚未实测，不能据此承诺所有地址族都被接管。
4. 本地代理模式通过 FFI 在主进程运行。启用系统 VPN 后，扩展持有网卡，在自己的进程中运行 Concord。Flutter 在初始化完成后切换到扩展的 JSON-RPC 会话，重订阅状态、节点和流量。断开后恢复本地会话。界面退到后台时扩展可以继续转发。若界面进程被终止，两端的控制连接断开后扩展会停止。
5. 扩展通过 Network Kit 监听系统默认网络。网络标识变化或网络丢失后重新可用时，通知内核重置旧连接和 DNS 缓存。无线调试依赖当前 Wi-Fi，本轮未主动切网。

## VPN 通知

- 连接成功后才申请通知授权。拒绝或关闭通知不会断开 VPN。可从「工具 → 常规 → VPN 通知设置」重新打开系统授权。仅运行本地代理时不发 VPN 通知。
- 通知标题为“VPN 已连接”。亮屏时扩展每两秒读取上下行累计字节数，算出速率，只在显示内容改变时更新。启用「仅统计代理流量」后使用代理计数。通知省略订阅名、节点和 IP，关闭跨设备分发。
- 点通知可返回 MKClash。开启「通知栏显示停止按钮」后，点通知展开「断开 VPN」。系统可能需要再次点击通知正文才返回应用。停止操作由当前会话的 VPN 扩展处理。
- 使用 [Notification Kit 普通本地通知](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/notification-with-wantagent)，支持用户划掉。更新使用同一 ID 和 `updateOnly`，断开时清理该条通知，不清空应用其他消息。

## 在本机重建

以下命令已在 Apple Silicon macOS 环境开发。需要 DevEco Studio、HarmonyOS SDK 26.0.1、Git、Python 3、rustup、DevEco CLI 和网络连接。非默认 DevEco Studio 路径可通过 `STUDIO` 指向其 Contents 目录。以下命令在工程根目录运行。

### 未签名 Release

```bash
./tool/ohos/bootstrap.sh
./tool/ohos/build.sh --release
```

脚本使用 Flutter 的 `--release --dart-define=APP_ENV=stable --no-codesign` 和 Cargo 的 `--release`。成品在 `dist/MKClash-v1.0.0-HarmonyOS-arm64-unsigned.hap`。脚本检查包名、版本、架构、AOT 产物、权限、图标、卡片、VPN 及原生库，并打印 SHA-256。发布时请使用干净的构建目录，避免将本机目录名编入自动生成的 Flutter 插件注册文件。

`--release` 不允许指定部署目标。**未签名 HAP 需自行签名后安装**。发布授权文件需要匹配包名，并具备所需的受限权限。旧版与新版签名不兼容时不能直接覆盖安装，请先备份个人数据。

### 调试与真机部署

```bash
./tool/ohos/bootstrap.sh
devecocli auth login
(cd ohos && devecocli signature generate --product default)
devecocli device list
./tool/ohos/build.sh --deploy "设备序列号"
```

只构建调试包时省略 `--deploy` 和设备参数。调试签名只供授权设备使用。不要提交本机的 `ohos/build-profile.json5`、证书、签名文件和日志。仓库中提供 [无签名模板](../ohos/build-profile.template.json5)。首次 Flutter 构建生成插件注册文件和 OHPM 依赖，之后可在 `ohos/` 下用 DevEco CLI 做 ArkTS 检查。

本页的真机记录来自相同功能的签名调试包。安装 Release 需要另行签名，未签名包只进行离线验证。

## 关键改动

| 位置 | 作用 |
|---|---|
| `tool/ohos/bootstrap.sh` | 固定 Flutter OHOS 预览版、CPF 插件仓库、Concord 与 Prism 提交。重建时仅在未应用的情况下应用两个子模块补丁，遇到冲突即停止 |
| `tool/ohos/env.sh`、`native.sh` | 将工具链和缓存留在忽略的 `.local/`。用 OHOS NDK 构建 SQLite、Rust 桥和 Concord，附带 SDK libc++。暂不含可选 Tailscale 子库 |
| `pubspec.yaml`、`pubspec_overrides.yaml` | 当前分支针对鸿蒙，两个上游自动构建 hook 由本地脚本代替，SQLite 映射到 `libmkclash_sqlite.so`。其他平台构建需恢复对应配置 |
| `lib/core/ohos.dart` | 切换本地 FFI 和已认证的 Unix 域套接字会话。扩展使用当前配置、节点选择和运行参数 |
| `ohos/entry/src/main/ets/entryability/EntryAbility.ets` | Flutter 宿主、插件注册和包信息查询。原有 Flutter 页面没有改写成 ArkUI |
| `lib/core/ohos_vpn.dart`、`ohos/entry/src/main/ets/vpn/`、`ohos/entry/src/main/cpp/vpn_pipe.cpp` | 处理授权、默认网络监听、系统网卡和异常清理。控制连接传递 Concord 句柄，数据包留在扩展进程内 |
| `NotificationControl.ets`、`VpnNotice.ets`、`lib/manager/core_manager.dart` | 主界面负责授权和同步本地化设置，扩展负责采样、显示、断开操作及通知清理 |
| `lib/common/ohos_documents.dart`、`DocumentChannel.ets` | 系统文件选择、导出和扫码，保留上游 Flutter 菜单 |
| `tool/ohos/concord.patch` | 为鸿蒙增加扩展进程通信入口和默认网络变化处理，并让鸿蒙沿用 mio 的 epoll_wait。首次实机启动时 Linux 分支调用 epoll_pwait2 导致 SIGSYS，修复后已重新安装并验证 |
| `tool/ohos/prism.patch` | 为七处平台枚举分支增加鸿蒙适配。后续单独回归键鼠与触控 |

## 回归命令

```bash
source tool/ohos/env.sh
flutter pub get --enforce-lockfile
flutter analyze --no-fatal-infos --no-pub
(cd plugins/rust_api/rust && cargo build --locked && cargo test --locked ipc::)
mkdir -p .dart_tool/lib
cp plugins/rust_api/rust/target/debug/librust_api.dylib .dart_tool/lib/
flutter test --no-pub test/views/dashboard/layout_test.dart test/views/navigation_test.dart \
  test/widgets/navigation_dock_test.dart test/pages/home_test.dart \
  test/views/general_config_test.dart test/l10n \
  test/manager/ohos_window_manager_test.dart test/manager/harmony_manager_test.dart test/common/tray_menu_test.dart \
  test/core/ohos_vpn_test.dart test/providers/setup_action_test.dart test/lint \
  test/core/api/socket_channel_test.dart test/core/desktop/ipc_auth_test.dart \
  test/core/desktop/ipc_native_test.dart test/core/desktop/transport_test.dart \
  test/manager/core_manager_test.dart test/providers/common_action_test.dart \
  test/views/dashboard/network_takeover_test.dart test/plugins/service_test.dart \
  test/common/ohos_documents_test.dart test/common/picker_test.dart test/common/link_test.dart
```

## 下一阶段

优先安排手机轻碰传输、跨应用分流对照、系统撤销、长期熄屏、切网和双栈验证。使用独立测试样本完成文件、二维码和备份恢复的全流程验收。测试后检查系统路由、DNS 恢复以及进程和文件描述符数量。
