# MKClash 的鸿蒙原生能力与多设备扩展调研

**建议先做系统分享导入和联网诊断，再用 MatePad 与 MateBook 验证跨设备拖拽和页面接续。** 四项都能保留 Flutter 主界面。原生侧负责取到系统事件、受权文件和设备能力，Flutter 负责预览、确认、页面跳转和修改配置。

本次核对了项目代码、本机 SDK 声明和华为开发文档。工程面向 [手机、平板、2in1](../ohos/entry/src/main/module.json5)，[兼容和目标 SDK](../ohos/build-profile.template.json5) 均为 [26.0.0](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/overview-2600)。下文将已接入的功能、SDK 提供的能力和待验证的产品方案分开。本页记录调研时的可行性判断，后续落地和真机结果见 [当前功能清单](MKClash.md#系统分享卡片和多设备)。

## 现有代码可以复用什么

| 入口 | 已经具备的能力 | 扩展时要注意 |
|---|---|---|
| [EntryAbility](../ohos/entry/src/main/ets/entryability/EntryAbility.ets) 和 [LinkChannel](../ohos/entry/src/main/ets/entryability/LinkChannel.ets) | 冷启动和再次唤醒都能接收自定义 URI，Flutter 尚未就绪时暂存请求 | 系统分享、文件打开和接续的 Want 含义不同，按来源分派。收到外部内容不能直接执行连接操作 |
| [DocumentChannel](../ohos/entry/src/main/ets/entryability/DocumentChannel.ets) 和 [配置操作](../lib/providers/actions/profiles.dart) | 系统选文件、保存、扫码、订阅导入 | 将新入口统一归入「待确认链接」或「待确认文件」。临时 URI 需在授权有效期间读取 |
| [VpnChannel](../ohos/entry/src/main/ets/vpn/VpnChannel.ets#L13) 和 [VPN 扩展](../ohos/entry/src/main/ets/vpn/MKClashVpn.ets#L75) | 已用 API 26 的 `createVpnObserver` 处理拒绝，扩展创建网卡并监听系统网络 | 弹窗同意只代表授权。仍需等网卡和内核会话就绪，不能据此显示已连接 |
| [2in1 状态栏](../ohos/entry/src/main/ets/entryability/PcWindow.ets) 和 [Flutter 菜单](../lib/manager/ohos_tray.dart) | 显示窗口、启停、切换模式和节点、延迟测试、网速提示 | 复用已有操作。Dock 快捷栏与右上角状态栏是两个独立入口 |
| [VPN 通知](../ohos/entry/src/main/ets/vpn/VpnNotice.ets#L125) 和 [备份恢复](../lib/providers/actions/backup.dart) | 本地流量通知、断开按钮、按选择恢复归档 | 通知明确关闭跨设备分发。归档的完整恢复可能覆盖本机状态，不能直接作为自动同步机制 |

## 优先实现的功能

| 功能 | 用户体验 | 实现建议及边界 |
|---|---|---|
| 系统分享导入 | 在浏览器或聊天应用点分享，选择 MKClash，确认后添加订阅 | 在入口注册 `ohos.want.action.sendData`，用 `systemShare.getSharedData` 读取分享内容。先支持纯文本、链接，再按真实 UTD 支持配置文件。文件管理器的「打开方式」单独适配。只预览来源和脱敏摘要，取消后清理缓存。[分享接收](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/share-interface-description) · [文件处理](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/file-processing-apps-startup) |
| 联网诊断 | 订阅更新失败时，显示当前应用是否被系统禁止使用 Wi-Fi 或蜂窝网络 | **API 26 新增** `policy.getNetAccessPolicy()`。结合当前网络、VPN 授权和内核状态分别提示。系统策略允许不代表节点可用。手机、平板可用 `showAppNetPolicySettings` 打开设置，2in1 提供文字指引。[网络策略](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-net-policy) |
| 按应用分流 | 「只代理所选应用」或「排除所选应用」 | [Flutter 已有配置字段](../lib/providers/state/system.dart#L361)，[鸿蒙传输对象](../lib/core/ohos_vpn.dart#L14) 尚未传递，扩展目前只排除自身。系统两套名单互斥，API 23 起每套上限 256 个包名。排除模式为 MKClash 保留一个位置，包含模式禁止选中自身。先验证普通应用能合法取得哪些包名，再决定选择器形态。切换时提示可能重建 VPN。[VPN 配置与授权](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-net-vpnextension) |
| 桌面服务卡片 | 显示本机连接状态、最近更新时间、打开代理页、扫码导入 | 三类设备均有 Form Kit。卡片需要小型原生展示层，详情仍在 Flutter。先采用前台跳转和状态变化后刷新。卡片定时刷新最短 30 分钟，不用于每秒网速。对过期状态显示待刷新。[支持范围](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/formkit-overview) · [刷新约束](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/form-refresh-and-data-interaction) |
| MateBook 快捷栏 | 在 Dock 右键进入导入或测速，批量测速时显示完成进度 | 菜单能力始于 API 22。**API 26 新增**能力查询、自定义图标和进度条。先检查 `isQuickBarCapabilitySupported`，图标与进度需系统授权 `SET_ABILITY_INSTANCE_INFO`。只在有确定总数时显示百分比，取消及结束后清除。隐藏窗口时不重新创建 Dock 项。[快捷栏](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/desktop-quickbar-extension-guide) · [接口](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/desktop-quickbar-extension-manager) |
| 隐私保护 | 查看含订阅密钥的二维码或编辑密钥时可开启防截屏 | 仅在敏感页面使用 `PRIVACY_WINDOW`，离开页面恢复用户选择。短凭据可评估 Asset Store Kit，单条上限 1 KB。完整 YAML、备份和日志不要写入该服务。[系统授权](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/permissions-for-all) · [关键资产](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/asset-store-kit-overview) |

### 第一项应如何落地

分享、拖拽、扫码和文件打开共用同一套 Flutter 导入确认页。原生侧先识别来源，读取允许的文本或将受权文件复制至私有临时目录，再传给 Flutter。复用 [现有链接确认](../lib/application.dart#L91) 和 [配置导入](../lib/providers/actions/profiles.dart#L410)，统一完成去重、格式及大小校验。预览中隐藏查询参数、订阅凭据和含密钥的路径，拒绝时不下载、不覆盖、不启动 VPN。

验收覆盖冷启动、应用在前台、2in1 已隐藏到状态栏、连续两次分享、无效或过期 URI、取消和重复导入。隐藏态收到用户主动发起的分享，要先恢复窗口再展示确认页。

## 多设备能力按场景选择

| 场景 | 技术路径 | 成立条件和限制 |
|---|---|---|
| 从 MatePad 拖到 MateBook | 先在配置页接收本机拖放，再验证系统跨端拖拽。优先支持文本，文件以实际 UTD 和临时授权为准 | 平板和电脑之间需同一华为账号、同一局域网、Wi-Fi 和蓝牙开启、键鼠穿越开启。用无敏感内容的样例验证 Flutter 宿主能否收到数据。不能据文档保证所有 YAML 扩展名都可拖入。[跨设备拖拽](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-distribute-drag-cast) |
| 另一台设备继续看代理组 | 通过 `onContinue` 传递目标页、可跨端匹配的配置标识和代理组。对端在 `onCreate` 或 `onNewWant` 后恢复 Flutter 导航 | 双端安装应用，登录同一华为账号，开启接续并满足组网要求。普通接续从 API 12 起无需额外申请分布式数据同步权限。参数控制在 100 KB 以下。若对端没有对应配置，提供选择或导入，不自动切节点。[应用接续](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-continue-cast) |
| 手机轻贴平板或电脑传配置文件 | 华为分享接收至应用沙箱，再进入相同的导入预览 | PC/2in1 从 API 20、Tablet 从 API 23 支持对应沙箱接收。只接收匹配的文件。**API 26 新增**接收位置坐标，可用来判断贴近哪个导入区域。需实测硬件和文件匹配，保留普通分享入口。[接收文件](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/knock-share-pc-phones-sandbox) · [位置接口](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/share-harmony-share) |
| 同账号同步偏好 | 先由用户指定目标设备，单次推送主题和收藏。确认确实需要持续同步后再选分布式 KV | KV 和分布式文件需要用户授予 `DISTRIBUTED_DATASYNC`。独立保存同步字段、版本和冲突状态，先预览变更再应用。设备各自保留运行状态、网络设置和授权。[端端同步](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/data-sync-of-kv-store) · [分布式文件](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/file-copy-across-devices) |
| 手机上查看电脑当前状态 | 前台创建跨设备 UIAbility 协同会话，用户选择可信设备，目标端确认后返回运行状态、模式和更新时间 | 普通三方应用按文本消息设计，单条最多 1 KB。除已声明的网络权限外，还需 `SET_NETWORK_INFO` 与 `DISTRIBUTED_DATASYNC`。未申请长时任务时，锁屏或退后台超过约 5 秒可能结束协同。先支持前台只读查询，不能承诺全天候远程控制。[协同指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/abilityconnectmanager-guidelines) · [协同接口](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-distributed-abilityconnectionmanager) |

### 接续必须保留源端 VPN

接续成功后系统默认退出源端应用。项目的 [VPN 扩展](../ohos/entry/src/main/ets/vpn/MKClashVpn.ets#L94) 会在控制连接断开时结束运行。因此应显式将 [`SUPPORT_CONTINUE_SOURCE_EXIT_KEY`](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-app-ability-wantconstant) 设为 `false`，由 Flutter 自行恢复目标页面。如源端仍连接，验收时要确认其隧道、节点和通知都保持不变。

接续只还原界面。目标设备需要连接时由用户在本机发起，走本机授权。禁止将 [会话对象](../ohos/entry/src/main/ets/vpn/Session.ets) 中的令牌、控制端点、文件描述符或数据库原文件作为接续数据。订阅 URL、完整配置、请求记录和私钥也不进入默认同步集合。

## 有门槛的能力

- **手机间碰一碰**。API 26 的 [`serviceInteraction`](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/serviceinteraction-dev-guides) 是另一条路径。[当前设备范围](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-collaboration-serviceinteraction) 是手机，涉及受限权限 `KNOCK_COLLABORATION`。优先使用常规分享和二维码。
- **实况窗**。官方按[服务场景](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/liveview-introduction)开放并需[申请权益](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/liveview-rights)。当前公开场景中未找到明确适配常驻 VPN 网速的类别。先保留本地通知、状态栏和桌面卡片。
- **跨设备通知**。[协同通知](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/notification-distributed-overview) 以手机为中心。直接同步带「断开」的通知容易让用户误判受影响的设备。优先显示明确带设备名称的只读状态。
- **全量云同步和后台常驻**。[端云同步](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/data-sync-with-cloud) 涉及云侧配置及数据策略。先完成手动传送、冲突处理和删除验证，再评估是否需要云服务。VPN 扩展的生命周期和跨设备协同会话的生命周期需要分别验证。

## 建议的真机验证顺序

1. **现有设备即可开始**。在 MateBook 和 MatePad 验证分享导入、系统联网策略读取、配置页拖入文本与样例文件。两端分别测试同一输入，不连接真实订阅。
2. **双端验证**。确认接续、键鼠穿越及组网条件，再测试两端互拖和页面接续。分别覆盖目标端冷启动、热启动、配置不存在、源端保持运行。设备同时出现在 DevEco 列表只说明调试链路可用。
3. **涉及系统网络变更时单独验证**。使用受控配置测试按应用包含和排除、撤销授权、切网、长时间息屏、源端带 VPN 接续。确认目标端不会自动连接。
4. **需要手机或额外权益的项目**。用支持对应硬件的手机验证跨设备文件分享。受限权限、实况窗等能力先确认准入，再安排实现。
