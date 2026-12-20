# FlClash 原版 Flutter 工程移植到 HarmonyOS 7

> 本文记录移植前的调研。已安装的平板调试版及复现步骤见 [MKClash 真机记录](MKClash.md)。

2026-12-19 · MKClash · 手机、平板、PC/2in1 · Flutter OHOS 技术预研

**在原 FlClash 仓库内增加 `ohos/`，保留原有 Flutter 界面、Dart 业务和 Rust Concord。** 三类设备使用同一套 Flutter 页面。ArkTS 仅承接 Flutter 宿主、系统插件与 VPN 扩展，原生桥负责对接内核。

**现阶段已验证原界面可以打包。** 在独立临时副本，使用 Flutter OHOS 3.50.0 预览版，调整依赖和平台判断后，原 `lib/main.dart` 生成了未签名的 ARM64 Debug HAP。包内含原 Flutter 资源和 Prism UI 着色器，清单覆盖三端。首页、导航、仪表盘相关的 111 项上游测试在 macOS 宿主通过。另一次独立实验已将 Concord 交叉链接为 OHOS ARM64 库。

**两次实验尚未联调。** 打包时临时关闭了 `setup` 和 `rust_api` 的原生构建，包内未包含这两个构建环节所需的 Rust 库。SQLite 还误选了 GNU/Linux 二进制，缺少部分启动插件。未验证真机启动或 VPN 数据转发。下一步优先让原界面在断开 VPN 的状态下正常冷启动，再接真实隧道。

[Flutter 打包与插件实测](flutter-ohos-build.md) · [Concord 交叉编译记录](concord-ohos-build.md)

## 1. 版本基准

原地址 `chen08209/FlClash` 现指向 [concord-net/FlClash](https://github.com/concord-net/FlClash)。以 GitHub Releases、标签和 `git ls-tree` 中的子模块提交交叉确认。预发布标签里的 `pubspec.yaml` 仍写 `0.9.6+2026110401`，不能单凭该字段定位源码。

| 样本 | FlClash | 对应 Concord | 本次用途 |
|---|---|---|---|
| [稳定版 v0.9.6](https://github.com/concord-net/FlClash/releases/tag/v0.9.6) · 12 月 15 日 | [dc3f620](https://github.com/concord-net/FlClash/tree/dc3f620159197a3bfeb99f6d70185266d314de42) | [1a5fa60](https://github.com/concord-net/concord/tree/1a5fa60285bc2a864a5cd539c55a81f13b31eba0) | 主要分析和链接实验 |
| [预发布 v0.9.7-pre.1+1](https://github.com/concord-net/FlClash/releases/tag/v0.9.7-pre.1%2B1) · 12 月 17 日 | [a0b528c](https://github.com/concord-net/FlClash/tree/a0b528c79d475d3ce19d8c61f203da5412928ee9) | [08d5aa5](https://github.com/concord-net/concord/tree/08d5aa526c2826c1912b568f7b355cf3b318fb0e) | 对照网络切换、TUN 故障恢复与协议变化 |
| [main 快照](https://github.com/concord-net/FlClash/tree/75e06dad8d33cb9967868e1c9e45e313b7fc7b99) | `75e06da` | `08d5aa5` | 与上述预发布版仅构建工作流不同 |

**关键变更发生在 v0.9.6。** 该版本将主代理内核从 Go Clash.Meta 换成 Rust Concord。旧版基于 gomobile、mihomo 的移植笔记不能直接指导当前版本。可选 Tailscale 组件仍有 [Go 构建步骤](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/tsnet/build.rs)，本次排除。上游现有打包目标是 Android、Windows、macOS、Linux，未发现可直接构建的 OHOS 工程。

预发布版值得跟踪 [NetworkObserver.kt](https://github.com/concord-net/FlClash/blob/a0b528c79d475d3ce19d8c61f203da5412928ee9/android/service/src/main/java/com/follow/clash/service/NetworkObserver.kt) 和 [Core.kt](https://github.com/concord-net/FlClash/blob/a0b528c79d475d3ce19d8c61f203da5412928ee9/android/core/src/main/java/com/follow/clash/core/Core.kt)。它合并 DNS 和接口变化通知，减少无效断连，并增加隧道故障上报。内核还修复了网络切换或休眠唤醒后复用失效连接的问题。这几项应进入鸿蒙回归用例。

## 2. 源码中真正需要迁移的部分

| 调用层 | 上游证据 | 鸿蒙版处理 |
|---|---|---|
| 启动与存储 | [main.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/main.dart#L24-L58)、[bootstrap.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/bootstrap.dart)、[database.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/database/database.dart#L65-L82) | 启动涉及 RustLib、平台信息、主题、Riverpod、HTTP 和 Drift。保留 Drift 模型、版本 27 的迁移逻辑与文件格式。补齐鸿蒙路径、偏好、包信息和 SQLite 动态库。 |
| 订阅与实际生效配置 | [profiles.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/providers/actions/profiles.dart#L156-L221)、[setup_profile.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/providers/actions/setup_profile.dart#L21-L97)、[task.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/common/task.dart#L180-L224) | 区分原始订阅、用户覆盖和运行配置。保留订阅入站限制、系统副作用过滤、自定义证书清理、规则合并和上次节点选择。更新先校验，再切换版本，失败保留可用配置。 |
| 内核控制 | [controller.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/controller.dart#L15-L30)、[CoreLib](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/lib.dart)、[CoreService](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/service.dart)、[FrameChannel](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/api/frame_channel.dart) | Android 使用进程内库，桌面端有独立服务。现有分支只识别 Android 和三种桌面平台。增设 OHOS 后端、消息通道与运行状态分发。 |
| 应用与内核协议 | [CoreClient](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/api/core_client.dart#L173-L202)、[RpcCoreApi](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/api/rpc_core_api.dart#L159-L199)、[api.json](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/schema/api.json) | 两个样本的 schema 都有 81 项方法。复用现有 Dart 客户端、DTO、握手和订阅流控。把每次内核升级的 schema 差异纳入检查。 |
| VPN 生命周期 | [VpnService.kt](https://github.com/concord-net/FlClash/blob/v0.9.6/android/service/src/main/java/com/follow/clash/service/VpnService.kt#L120-L168)、[ManagedRuns.kt](https://github.com/concord-net/FlClash/blob/v0.9.6/android/service/src/main/java/com/follow/clash/service/ManagedRuns.kt#L23-L87)、[Core.kt](https://github.com/concord-net/FlClash/blob/v0.9.6/android/core/src/main/java/com/follow/clash/core/Core.kt#L55-L89) | 用鸿蒙扩展替代 Android Service、Binder 和 JNI。保留启动编号、取消过期请求、资源归属及失败回滚语义。 |
| 内核入口 | [Android 宿主](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/bins/android/src/core.rs#L12-L75)、[宿主导出](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/bins/android/src/abi.rs#L100-L166)、[通用 C ABI](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/ffi/src/abi.rs#L32-L92) | 参考移动宿主新建 OHOS 入口。扩展进程可以用 C 回调收发 JSON-RPC，无需启动第二个 Flutter 引擎。启动函数来自宿主，单独编译 `concord-ffi` 还缺运行时和平台实现。 |
| 虚拟网卡 | [控制层](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/api/src/control/tun.rs#L21-L83)、[引擎](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/engine/src/engine/tun.rs#L117-L165)、[设备与路由](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/tun/src/runner.rs#L184-L204) | 系统负责建卡和路由。Concord 已能接收外部文件描述符（fd），并在用户态处理数据包。沿用此入口，避免自行创建 Linux 网卡。 |

### 原工程中必须调整的分支

| 位置 | 原代码在鸿蒙上的问题 | 建议改动 |
|---|---|---|
| [system.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/common/system.dart#L28-L50)、[enum.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/enum/enum.dart#L12-L35) | `SupportPlatform.currentPlatform` 只识别四种平台，其他平台抛异常。[仪表盘](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/views/dashboard/dashboard.dart#L78-L85)会读取它 | 增加 OHOS 平台枚举。跨平台共享 Dart 代码优先用 `Platform.operatingSystem == 'ohos'` 封装，避免标准 Flutter SDK 缺少 `Platform.isOhos` 或 `TargetPlatform.ohos` 时编译失败 |
| [application.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/application.dart#L23-L51)、[main.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/main.dart#L63-L80) | 非桌面路径会挂载 `AndroidManager`，初始窗口尺寸只给 Android/iOS 写入 | 将窗口尺寸、系统能力和运行平台分开。新增 OHOS 管理器，保留通用 Manager 和 Riverpod。首页首次渲染也要拿到真实尺寸 |
| [controller.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/controller.dart#L16-L23)、[service.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/service.dart#L106-L111) | 非 Android 路径强制取 `coreService!`，但 OHOS 的 `isDesktop` 也为 false，实际可为空 | 显式选择 `OhosCoreBackend`，通过 `FrameChannel` 传输原始消息，继续走 `CoreClient → RpcCoreApi` |
| [setup.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/providers/actions/setup.dart#L75-L83)、[setup_run.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/providers/actions/setup_run.dart#L12-L97) | `androidService` 为空即走桌面启停。仅补后端仍会走错 | 加入扩展启停分支，将请求编号、连接快照与失败原因映射回现有 provider，处理快速启停和界面重建 |
| [enum.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/enum/enum.dart#L449-L465)、[vpn_manager.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/manager/vpn_manager.dart#L11-L36) | `vpnButton` 只对 Android 列出，重启判断读 Android 服务状态 | 把现有 VPN 入口和状态源改为按能力选择，桌面 helper、托盘和系统代理独立判断 |

## 3. 建议的进程与数据流

```text
FlutterAbility · UI 进程
  原 lib/main.dart → Application → 原 Dashboard、配置、策略组、日志
  Riverpod → CoreController → RpcCoreApi → CoreClient
  Drift 保存配置元数据与统计
       │  MethodChannel 启停 + FrameChannel 消息适配
       ⇅  OHOS 平台插件与扩展进程通信（待验证）
VpnExtensionAbility（扩展进程，唯一活动 VPN 会话）
  系统授权后启动、网络变化、VpnConnection、通知及异常清理
       ⇅  ArkTS / Node-API / C ABI 和回调队列
Concord 移动宿主（同一扩展进程）
  JSON-RPC 控制会话、配置校验、规则、DNS、连接和流量统计
  系统 TUN fd ⇄ Rust 用户态网络栈 ⇄ 已受保护的出站连接
```

**进程边界决定了接口设计。** 上游 [Dart FFI 通道](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/api/channels/ffi_channel.dart#L29-L50)假设 Kotlin 和 Dart 打开同一进程内的库。鸿蒙 UI 和 VPN 扩展各自加载动态库会产生两套独立状态。建议活动内核、fd 和宿主回调都放在扩展进程。Flutter 通过平台通道调用 UI 进程插件，插件再跨进程联系扩展。`MethodChannel` 本身只解决 Flutter 与宿主之间的调用。[桌面 Socket 通道](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/core/api/channels/socket_channel.dart)可参考会话代次处理，它目前依赖桌面 transport。

**启动内核和连接 VPN 是两个操作。** [Bootstrap](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/bootstrap.dart#L170-L192) 会在界面初始化期间调用 `startCore()`，[CoreAction](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/providers/actions/core.dart#L10-L35) 随后查询状态和能力。直接映射到 `startVpnExtensionAbility` 会让用户在打开应用时就遇到授权弹窗。推荐按以下状态设计。

- **未连接** 保持 Flutter 导航、配置管理可用。对确需内核的离线解析、校验与节点预览，评估在 UI 进程加载独立、无监听的会话，使用独立可写目录。若不提供离线会话，必须调整启动依赖，并明确断开时哪些功能不可用。
- **用户请求连接** 先冻结配置版本和节点选择，结束或隔离离线会话，授权后建立扩展会话。重做握手、同步配置、重建订阅，丢弃旧会话的响应。扩展拥有唯一活动 VPN。
- **UI 重新打开** 先询问扩展当前快照，已有活动会话时直接重新订阅。UI 窗口销毁只解除自己的订阅。系统终止扩展时同步断开状态。

| 步骤 | 建议行为及失败处理 |
|---|---|
| ① 授权 | Stage 模型声明 `type: "vpn"` 和 `ohos.permission.INTERNET`。UI 先注册 `createVpnObserver().onAuthorizationResult`，再调用 `startVpnExtensionAbility`。拒绝、超时、用户取消分别结束请求，退出时撤销监听。授权成功只表示获得许可。 |
| ② 扩展初始化 | 在 `onCreate` 恢复会话编号和配置版本，创建 `VpnConnection`。优先验证 `protectProcessNet()`，在内核产生任何出站流量前确认生效。它会让整个扩展进程使用物理网络，故要单独定义订阅下载和测速的网络路径。若改用逐 socket 的 `protect(fd)`，需解决同步 Rust 回调与异步 ArkTS Promise 的时序，不能直接返回成功或阻塞 ArkTS 主线程。 |
| ③ 准备内核 | 宿主启动运行时，使用 `concord_open_callback` 和 `concord_send` 建会话。每次先 `core.hello` 协商协议 1，再 `core.init` 指向独立可写目录，`config.validate` 后 `config.apply`。处理警告、无可用节点和配置失败，保留最后可用版本。 |
| ④ 接入网卡 | `VpnConnection.create(config)` 返回 fd。明确系统和桥接层的所有权，必要时复制描述符。交给 `concord_adopt_fd` 后由内核关闭传入的那份，即使返回 0 也不再手动关闭。成功拿到的一次性句柄用于 `tun.start` 的 `source.kind = inherited`。校验实际引擎、隧道状态和测试请求后再显示已连接。 |
| ⑤ 控制和观测 | `proxy.watch`、`proxy.select`、`delay.test`、`traffic.watch`、`connection.watch` 和 `log.watch` 支撑核心页面。遵守 [订阅流控](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/rpc/src/session.rs#L155-L200)的 `$/credit` 机制。回调数据只在回调期间有效，复制后通过线程安全队列投递，避免每个数据包跨语言传递。 |
| ⑥ 停机与恢复 | 将停止操作串行化，丢弃过期会话回复。覆盖手动断开、系统撤销、扩展销毁、创建后挂接失败。按各资源实际归属执行 `tun.stop`、清宿主回调、`concord_close` 和 `destroy()`，UI 侧用 `stopVpnExtensionAbility` 请求结束扩展。异常路径也要验证路由、DNS 和 fd 已释放。 |

控制通信可先按[华为企业办公 VPN 示例](https://developer.huawei.com/consumer/cn/doc/architecture-guides/officenetwork-0000002795541942)用定向公共事件传低频状态，配合会话编号和快照恢复。高频请求与返回可评估应用私有目录内的本地套接字，验证扩展权限和对端身份校验。公共事件不携带订阅地址、配置原文、凭据或连接明细。验证阶段建议关闭外部控制器、局域网监听和远程脚本执行。

**正式宿主仍需改造。** `bins/android` 写死了 `android: true`，影响能力声明、[配置语义](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/engine/src/apply/profile.rs#L96-L121)和 [tun.stop 分支](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/api/src/control/tun.rs#L68-L83)。[平台实现](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/bins/android/src/platform.rs#L10-L88)还用 Android SDK 29 判断是否读取 procfs。鸿蒙 API 26 不能当 Android sdkInt 传入。应拆分“系统提供 TUN”“出站保护”“查询 UID”“查询包名”等能力，禁止虚报未接入的能力。

## 4. 三端系统边界

本机 SDK 为 `26.0.1.130`，随系统镜像的 HarmonyOS 7.0.0 元数据对应 API 26。建议用 [26.0.0](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/overview-2600) 作为兼容基线，使用 [26.0.1](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/overview-2601) 工具链交叉核对。以下依据 [VPN 增强管理](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-net-vpnextension)、[VpnExtensionAbility](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-vpnextensionability) 和本地 SDK 设备能力表，实际设备仍须核验 `SystemCapability.Communication.NetManager.Vpn`。

| 能力 | 手机 | 平板 | PC/2in1 | 对 MKClash 的影响 |
|---|---:|---:|---:|---|
| 第三方 VPN、创建虚拟网卡、保护 socket | 12+ | 12+ | 13+ | 三端共用 Stage 扩展，2in1 也走系统 VPN |
| `protectProcessNet` | 22+ | 22+ | 22+ | 优先实测扩展进程全部出站流量的保护效果 |
| `getConnectOwnerUid` / Sync | 23+ | 23+ | 23+ | 仅 VPN 应用，需 `GET_NETWORK_INFO`，查询失败可返回 -1 |
| VPN 授权结果监听 | 26.0.0+ | 26.0.0+ | 26.0.0+ | 区分用户拒绝、授权通过和真正连通 |

### 四个影响首版的差异

1. **MTU 不兼容。** [Android 代码](https://github.com/concord-net/FlClash/blob/v0.9.6/android/service/src/main/java/com/follow/clash/service/models/VpnOptions.kt#L28-L35)在未指定时取 9000，鸿蒙 `VpnConfig.mtu` 范围为 576–1500。建议先取 1400，同时传给系统和内核，IPv6 不低于 1280。对 IP 地址、路由、DNS 服务器与内核 DNS 接管目标做一致性测试。IPv6 默认关闭，开启时须补齐地址和路由。
2. **分应用路由与应用识别要分开。** `trustedApplications` 和 `blockedApplications` 二选一，API 23 起各自最多 256 个包名。[查询连接 UID](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-net-connection#connectiongetconnectowneruid23)可用，但 UDP 可能只按本地地址匹配。[UID 转包名](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-bundlemanager#bundlemanagergetbundlenamebyuid14)对三方应用要求 `ohos.permission.GET_BUNDLE_INFO_PRIVILEGED`。未获权限时按域名、节点、总量展示，明确提示不支持的进程规则，避免错误归属。
3. **切网不等于每次都重启。** 关注物理网络的实际变化，排除 VPN 自身事件。仅在有变化时向 `network.update` 传递 DNS 或 `interfaceChanged`。测试 Wi-Fi 与蜂窝切换、有线网络、休眠唤醒和 DNS 恢复。区分隧道 DNS、实际物理 DNS，避免把自己的虚拟地址当上游。
4. **关于后台存活，官方资料存在差异。** [《连接 VPN》的服务生命周期](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/net-vpnextension#服务生命周期)写明调用启动接口的应用进程退出时系统会停止 VPN。[企业办公 VPN 方案](https://developer.huawei.com/consumer/cn/doc/architecture-guides/officenetwork-0000002795541942)描述 UI 退出或回收不影响独立扩展。三端分别记录退后台、熄屏、关闭最后一个窗口、划掉任务、UI 被回收、强制停止后的进程和实际流量。产品暂不承诺“退出仍在线”。按官方指南提供手动启停和可返回应用的连接状态通知。

## 5. 沿用 Flutter 的三端布局

上游已有[导航宽度逻辑](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/common/layout.dart#L35-L43)、[常量](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/common/constant.dart#L145-L146)和 [Riverpod 视图模式](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/providers/app.dart#L406-L420)。先沿用，等真机显示问题出现后再按组件修正。这里的宽度均为 Flutter 逻辑像素。

| 设备 | 沿用的 Flutter 行为 | 重点验证 |
|---|---|---|
| 手机 | 宽度 ≤ 600 时 `ViewMode.mobile`，保留原底部导航和触控操作 | 首屏有 VPN 按钮，系统返回、输入法、剪贴板、文件导入和扫码可用 |
| 平板 | 600 < 宽度 ≤ 840 时 `laptop`，大于 840 时 `desktop`，窄分屏可回到 `mobile` | 旋转、连续缩放和分屏切换不重开内核，列表位置和当前节点不丢失 |
| PC/2in1 | 宽窗可展开原侧栏，窄窗仍使用原有模式 | 键鼠、滚轮、右键、焦点、快捷键、触摸切换及最后一个窗口关闭。宽窗不会自动获得桌面系统服务能力 |

[仪表盘](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/views/dashboard/layout.dart#L5-L39)另有独立阈值。宽度小于 640 用移动布局，860 起由两列切为四列。四列但不足 1040 或可用高度不足 824 时会出现紧凑布局。重点回归 600/601、639/640、840/841、859/860、1039/1040 与高 823/824。不在宿主另建断点系统。

## 6. 后续实施顺序

| 阶段 | 交付内容 | 通过条件 |
|---|---|---|
| 已完成的预研 | [Flutter 打包实验](flutter-ohos-build.md)与[内核编译实验](concord-ohos-build.md) | 原界面已能打包。Concord 另行通过 ARM64 链接。两者尚未集成 |
| A · 原版首页冷启动 | 固定 Flutter OHOS 和插件版本，修正 `rust_api`、SQLite、包信息、平台识别、启动与后端选择 | 用原 `lib/main.dart` 在手机上进入原版仪表盘，不提前申请 VPN。创建配置、重启后读回、打开编辑器，确认无缺库或缺插件异常 |
| B · 原按钮接入系统 VPN | 复用现有 Flutter 控制器、策略组与状态组件，接入鸿蒙扩展、Concord 和 IPC | 点原按钮完成授权。通过受控 TCP、UDP、DNS 请求确认进入内核。节点切换生效，断开后路由和 DNS 恢复 |
| C · 三端复测 | 同一 Flutter 工程、同一套配置 | 手机、平板、2in1 分别测拒绝后重试、快速启停、系统撤销、切网、休眠、窗口重建和扩展异常。无回环、误报连接、残留路由或持续 fd 增长 |
| D · 对齐上游功能 | 文件与二维码导入、订阅、测速、规则集、Geo、统计、备份、按应用路由 | 复用原页面和测试。权限或能力不足时提示用户。可选 Tailscale、脚本等单独验证。桌面托盘和全局快捷键按实际平台支持开放 |

**配置兼容性**按 [Concord 兼容表](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/docs/compatibility.md)建立样本。至少覆盖普通策略组、远程 provider、规则集、DNS、含旧 `relay` 组或不支持节点的配置。解析成功仍可能产生警告或空组，验收应检查实际可选节点和路由行为。

**分发条件**需独立评估。上游 [FlClash](https://github.com/concord-net/FlClash/blob/v0.9.6/LICENSE) 为 GPL-3.0，[Concord](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/Cargo.toml#L39-L46) 为 GPL-3.0-or-later。分发包含这些代码的应用前应核对对应源代码、修改及构建说明、许可证和第三方资源归属。华为[《应用审核指南》第 13 节](https://developer.huawei.com/consumer/cn/doc/50104)列有未经批准利用 VPN 等信道开展跨境经营活动、动态 IP 代理服务等不收录情形。实际审核取决于功能、服务与地区，系统 API 可用不能推导出可公开上架。
