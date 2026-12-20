# FlClash 原版 Flutter 界面在 HarmonyOS 7 上的打包实验

> 本文记录移植前的调研。已安装的平板调试版及复现步骤见 [MKClash 真机记录](MKClash.md)。

2026-12-19 · [返回移植调研](flclash-harmonyos7.md)

**原 Flutter 界面可以保留。** 实验复用上游 `lib/main.dart`、页面、组件、Riverpod、Drift 模型及应用资源，在临时副本中产出了覆盖 `phone / tablet / 2in1` 的未签名 ARM64 Debug HAP。`lib/` 与上游的差异仅有 Flutter 工具重新生成的本地化委托。原有四个测试文件的 111 项测试在 macOS 宿主上通过。

**目前的包只证明编译与打包可行。** 实验中按上游 CI 方式暂停了两个 Rust 构建 hook，未集成 VPN 扩展，SQLite 仍是 Linux 产物。不能将该 HAP 用作启动或联网验证。这里保留实验方法，不分发这个不完整的包。

## 1. 实验基线

| 组件 | 精确版本或提交 |
|---|---|
| FlClash | [v0.9.6](https://github.com/concord-net/FlClash/blob/v0.9.6/pubspec.yaml) · `dc3f620`，上游正式构建用 Flutter 3.50.2 |
| 依赖版本要求 | 根配置 Dart ≥ 3.10、Flutter ≥ 3.50。[code_forge](https://github.com/concord-net/FlClash/blob/v0.9.6/plugins/code_forge/pubspec.yaml) 要求 Dart ^3.13.2。[锁文件](https://github.com/concord-net/FlClash/blob/v0.9.6/pubspec.lock) 实际要求 Dart ≥ 3.14.0 |
| Flutter OHOS | [3.50.0+ohos-0.0.1-pre](https://gitcode.com/CPF-Flutter/flutter_flutter/blob/6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9/CHANGELOG_OHOS.md) · `6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9`，Dart 3.14.0，预览工具链 |
| UI 子模块 | [prism_ui](https://github.com/chen08209/prism_ui/tree/be311026e8951345a39a9152559aa924fd9dc021) · `be31102`。`concord` 取 `1a5fa60`，本次打包使用了其证书资源 |
| 鸿蒙插件 | [CPF-Flutter/flutter_packages](https://gitcode.com/CPF-Flutter/flutter_packages/tree/6f1abf6945c5bfb67adba61162607e46e43f084b/packages) · `oh-3.47.7-dev` 的 `6f1abf6945c5bfb67adba61162607e46e43f084b`，与该版 [Flutter 模板](https://gitcode.com/CPF-Flutter/flutter_flutter/blob/6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9/packages/flutter_tools/templates/app/pubspec.yaml.tmpl#L13-L19) 指向同一开发分支 |
| 环境 | macOS ARM64、DevEco Studio SDK 26.0.1.130。临时宿主的兼容与目标 SDK 均设为 26.0.0 |

## 2. 原始工程与实验副本的差异

| 步骤 | 实测现象 | 结论 |
|---|---|---|
| 原始 `flutter pub get --enforce-lockfile` | 成功，`pubspec.lock` 逐字节未变。`dart analyze --format=machine lib` 无诊断 | 版本可解析。项目的 [分析配置](https://github.com/concord-net/FlClash/blob/v0.9.6/analysis_options.yaml) 排除了插件，依赖编译仍需另查 |
| 只补标准 OHOS 宿主 | Rust 的 `rquickjs-sys 0.12.2` 尝试使用 `aarch64-linux-gnu-gcc`，构建失败 | 构建 hook 选错了目标。安装 GNU 编译器仍会产出错误 ABI |
| 关闭两项 Rust 构建进行隔离 | 按文件、行、列去重，发现 91 处平台枚举匹配不全。`material_ui 1.12.0` 有 67 处，`cupertino_ui 1.1.7` 有 17 处，`prism_ui` 有 7 处 | OHOS SDK 为 [TargetPlatform](https://gitcode.com/CPF-Flutter/flutter_flutter/blob/6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9/packages/flutter/lib/src/foundation/platform.dart#L79-L88) 新增了 `ohos`，这些依赖没有覆盖 |
| 切换两个 UI 依赖，补齐 Prism 分支 | `material_ui 1.9.0` 与 `cupertino_ui 1.1.5` 使用 CPF 的鸿蒙适配版本。五个 Prism 文件补齐七个分支。首次生成 HAP | 保留原 Flutter 层可行。版本回退对外观、输入、无障碍仍需回归 |
| 继续接入四个鸿蒙插件 | 再次生成 `entry-default-unsigned.hap`，包内 `module.json` 有三种设备，包含 `kernel_blob.bin`、`libflutter.so` 与 Prism 的两份 shader | 已验证插件发现、注册代码生成与打包。未在鸿蒙设备调用插件 |

### 复现方式

1. 在临时目录检出上述三个仓库和两个子模块。将预览版 Flutter 放入 PATH，按 [Flutter OHOS 文档](https://gitcode.com/CPF-Flutter/flutter_flutter/blob/6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9/README.md) 配置 DevEco SDK、JDK、Node、ohpm 和 Hvigor。先在原项目执行锁文件检查。
2. 用 `flutter create --platforms=ohos --project-name fl_clash --no-pub shellcheck` 在旁边生成模板，仅复制 `shellcheck/ohos/` 到实验项目。保留原 `lib/`、`assets/`、`test/` 和 `pubspec.yaml`。模板默认仅有 `phone` 且 SDK 为 `5.0.5(17)`，在临时宿主中修改 `entry/src/main/module.json5` 的三种设备和 `build-profile.json5` 的两项 SDK 版本。
3. 临时按 [上游 CI](https://github.com/concord-net/FlClash/blob/v0.9.6/.github/workflows/build.yaml#L594-L601) 把 `hooks.user_defines.setup.build_assets` 与 `hooks.user_defines.rust_api.build_assets` 设为 `false`。这两个开关仅用于定位问题。
4. 在 `plugins/prism_ui/lib/` 中对 `scroll_behavior.dart` 两处、`text_selection_controls.dart` 两处、`side_sheet.dart`、`theme_data.dart`、`tooltip.dart` 各一处，将 `TargetPlatform.ohos` 暂按各自的 Android UI 分支处理，仅修改平台匹配。正式版应保留标准 Flutter 的编译兼容性，并按实际输入设备验证触控与键鼠。
5. 在独立副本使用以下 `pubspec_overrides.yaml`。示例中 `../cpf` 是上述固定提交的插件仓库。此时会重新解析依赖，原始锁文件通过检查的结论仅适用于第 1 步。

```yaml
dependency_overrides:
  material_ui:
    path: ../cpf/packages/material_ui
  cupertino_ui:
    path: ../cpf/packages/cupertino_ui
  path_provider:
    path: ../cpf/packages/path_provider/path_provider
  path_provider_ohos:
    path: ../cpf/packages/path_provider/path_provider_ohos
  shared_preferences:
    path: ../cpf/packages/shared_preferences/shared_preferences
  shared_preferences_ohos:
    path: ../cpf/packages/shared_preferences/shared_preferences_ohos
  image_picker:
    path: ../cpf/packages/image_picker/image_picker
  image_picker_ohos:
    path: ../cpf/packages/image_picker/image_picker_ohos
  url_launcher:
    path: ../cpf/packages/url_launcher/url_launcher
  url_launcher_ohos:
    path: ../cpf/packages/url_launcher/url_launcher_ohos
```

```bash
flutter pub get
flutter build hap --debug --no-pub --no-codesign --target-platform ohos-arm64
unzip -p build/ohos/hap/entry-default-unsigned.hap module.json
unzip -Z1 build/ohos/hap/entry-default-unsigned.hap
```

## 3. 从能打包到能启动

| 优先项 | 证据和处理建议 |
|---|---|
| 应用自身的 Rust 桥 | [main.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/main.dart#L40-L52) 在 `runApp` 前就等待 `RustLib.init()`。`rust_api` 用 Flutter Rust Bridge 2.13.0，编辑器、脚本等也会调用它。应将其和 Concord 分别交叉编译。审计 [Cargo.toml](https://github.com/concord-net/FlClash/blob/v0.9.6/plugins/rust_api/rust/Cargo.toml#L12-L72) 与源文件中的 Linux 桌面依赖，显式处理 `target_env = "ohos"`。 |
| Native Assets | [预览版工具源代码](https://gitcode.com/CPF-Flutter/flutter_flutter/blob/6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9/packages/flutter_tools/lib/src/isolated/native_assets/targets.dart#L408-L433) 为兼容旧版 code_assets，向第三方 hook 传 `targetOS: OS.linux`。实测 `input.json` 为 linux/arm64，编译器路径却来自鸿蒙 SDK。[上游目标映射](https://github.com/concord-net/FlClash/blob/v0.9.6/plugins/setup/setup_hooks/lib/src/target.dart#L25-L43) 会拼出 GNU/Linux 三元组。[setup](https://github.com/concord-net/FlClash/blob/v0.9.6/plugins/setup/setup_hooks/lib/src/core_builder.dart#L95-L114) 还会识别为桌面构建。建议为鸿蒙构建显式传入独立目标标志，同时处理两个 hook，核对产物架构、动态依赖及注册名称。 |
| Drift 与 SQLite | 保留 Drift。最终 HAP 内 `libsqlite3.so` 的 `NEEDED` 有 `libc.so.6`、`libm.so.6`、`ld-linux-aarch64.so.1`，指向 GNU/Linux。需用 OHOS NDK 重建，校验 Native Assets 映射及后台 isolate 中的打开、读写、迁移、备份和统计库。 |
| 启动插件 | 原依赖的 `.flutter-plugins-dependencies` 在 ohos 下仅有 `integration_test`。覆盖后新增 `path_provider_ohos`、`shared_preferences_ohos`、`image_picker_ohos`、`url_launcher_ohos`。优先测试沙箱路径与偏好读写。`package_info_plus` 仍缺 OHOS 注册，[启动代码](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/bootstrap.dart#L86-L99) 直接等待包信息，需适配或新增小型平台通道。动态取色已有回退。 |
| 业务插件 | `file_picker`、`mobile_scanner`、缓存相关平台实现仍待核对。优先在 [picker.dart](https://github.com/concord-net/FlClash/blob/v0.9.6/lib/common/picker.dart) 适配系统文件 URI 和二维码结果，保留 Flutter 流程。图片选择插件注册成功不代表扫码可用。 |
| 运行状态 | 原 `SupportPlatform`、`CoreController` 和服务分发假设仅存在 Android 与桌面两类后端。具体调用点、断开状态和 VPN 会话交接见[主报告](flclash-harmonyos7.md)。 |

## 4. Flutter 回归测试

首次运行在首页测试组初始化时缺少 macOS 的 `librust_api.dylib`。使用 `plugins/rust_api/rust` 锁定的 Rust 1.99.0 在宿主编译，按[测试加载逻辑](https://github.com/concord-net/FlClash/blob/v0.9.6/test/plugins/code_forge/support.dart#L29-L55)放到 `.dart_tool/lib/` 后重跑。

```bash
(cd plugins/rust_api/rust && cargo build --locked)
mkdir -p .dart_tool/lib
cp plugins/rust_api/rust/target/debug/librust_api.dylib .dart_tool/lib/
flutter test --no-pub --reporter expanded \
  test/views/dashboard/layout_test.dart test/views/navigation_test.dart \
  test/widgets/navigation_dock_test.dart test/pages/home_test.dart
```

**结果为 111 项通过。** 这是 Flutter OHOS SDK 在 macOS 上运行的上游测试，覆盖仪表盘、导航、首页与部分宽窄切换。尚未执行全量测试、鸿蒙端渲染测试、Release 打包或 VPN 真机测试。
