# Concord 面向 OHOS ARM64 的交叉编译记录

> 本文记录移植前的调研。已安装的平板调试版及复现步骤见 [MKClash 真机记录](MKClash.md)。

2026-12-19 · [返回移植调研](flclash-harmonyos7.md)

**实验目的**是确认 FlClash 锁定的 Rust 内核能否交叉编译成鸿蒙目标架构的共享库。选用上游 `concord-android` 作为已有的移动宿主，目标三元组为 `aarch64-unknown-linux-ohos`。无需编译 APK、Kotlin、JNI 或 Flutter。没有创建 HAP、在设备上加载库或建立 VPN。

| 样本 | 复核结果 |
|---|---|
| 稳定版 [1a5fa60](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/Cargo.toml) 原始源码 | `cargo check` 失败，QuickJS 缺目标绑定。启用 bindgen 后仍有 6 个 TUN 编译错误 |
| 同一提交，临时调整 4 个文件的 20 处条件编译 | `cargo check` 通过。指定 OHOS 的 C++ 运行库后，`cargo build` 生成 ARM64 `libconcord.so` |
| 预发布版 [08d5aa5](https://github.com/concord-net/concord/tree/08d5aa526c2826c1912b568f7b355cf3b318fb0e) | 相同补丁应用成功，独立目录 `cargo check` 通过，仅验证到类型检查及相关依赖构建 |
| FlClash [rust_api](https://github.com/concord-net/FlClash/blob/v0.9.6/plugins/rust_api/rust/Cargo.toml) 插件 | 仅查依赖树。OHOS 仍选中 `gtk-sys`、`gdk-sys`、`global-hotkey`、`zbus` 等。与主内核分开处理 |

## 1. 逐项排除编译障碍

| 现象 | 依据及处理 |
|---|---|
| `rquickjs-sys 0.14.0` 找不到 `bindings/aarch64-unknown-linux-ohos.rs` | [crates/mitm/Cargo.toml](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/mitm/Cargo.toml#L59-L64)只对 Android 特别启用 bindgen。临时用 Cargo feature 生成目标绑定，不复制其他平台的绑定。 |
| `DeviceBuilder`、`try_clone`、两处 `tcp_gso`、`name`、`if_index` 不可用 | 实测 `rustc --print cfg` 为 `target_os="linux"` 和 `target_env="ohos"`。[tun-rs](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/vendor/tun-rs/src/platform/mod.rs#L1-L30)已排除桌面 Linux 的部分接口，[Concord 设备层](https://github.com/concord-net/concord/blob/1a5fa60285bc2a864a5cd539c55a81f13b31eba0/crates/tun/src/device/mod.rs#L230-L396)却仍调用它们。只在设备相关条件里将 OHOS 分到继承系统 fd 的路径。 |
| `ld.lld: unable to find library -lstdc++` | `boring-sys 5.4.0` 默认对 Linux 选 `stdc++`。依赖本身提供 `BORING_BSSL_RUST_CPPLIB` 变量，设为 `c++` 后使用 SDK 的 libc++。 |
| 预发布版曾报协议字段缺失 | 首次跨提交复用构建目录时出现 `TailscaleInbound`、`reused` 等字段缺失，预发布源码实际含这些定义。换独立目录复查通过。后续按提交隔离目标目录。 |

## 2. 复现实验

本机为 macOS ARM64，DevEco Studio 配套 SDK `26.0.1.130`，使用 SDK 自带的 Clang、CMake、Ninja。以下在一次性目录执行。实验隔离 Rust 工具链与 Cargo 缓存，保留锁文件。将 `GO` 指向不存在的文件以隔离可选 Tailscale 子库，构建时相应警告是预期结果。正式分发的 Go 依赖和构建约束需单独验证。

```bash
work=$(mktemp -d)
cd "$work" || exit 1
export RUSTUP_HOME="$work/rustup" CARGO_HOME="$work/cargo"
rustup toolchain install 1.100.0 --profile minimal --target aarch64-unknown-linux-ohos --no-self-update
export RUSTUP_TOOLCHAIN=1.100.0
export NATIVE=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native
export PATH="$NATIVE/llvm/bin:$NATIVE/build-tools/cmake/bin:$PATH"
export CC_aarch64_unknown_linux_ohos="$NATIVE/llvm/bin/aarch64-unknown-linux-ohos-clang"
export CXX_aarch64_unknown_linux_ohos="$NATIVE/llvm/bin/aarch64-unknown-linux-ohos-clang++"
export AR_aarch64_unknown_linux_ohos="$NATIVE/llvm/bin/llvm-ar"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_LINKER="$CC_aarch64_unknown_linux_ohos"
export CMAKE_TOOLCHAIN_FILE_aarch64_unknown_linux_ohos="$NATIVE/build/cmake/ohos.toolchain.cmake"
export CMAKE_GENERATOR_aarch64_unknown_linux_ohos=Ninja
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_unknown_linux_ohos="--target=aarch64-linux-ohos --sysroot=$NATIVE/sysroot -D__MUSL__"
export CARGO_PROFILE_DEV_DEBUG=0 CARGO_BUILD_JOBS=4 GO="$work/skip-optional-go-component"
export BORING_BSSL_RUST_CPPLIB=c++

stable=1a5fa60285bc2a864a5cd539c55a81f13b31eba0
preview=08d5aa526c2826c1912b568f7b355cf3b318fb0e
git clone --depth=1 --no-tags https://github.com/concord-net/concord.git Concord
cd Concord || exit 1
git fetch --depth=1 origin "$stable" "$preview"
git switch --detach "$stable"
rustc --target aarch64-unknown-linux-ohos --print cfg
```

以下脚本只对上述稳定版临时副本的行号生效。四个文件均在 `crates/tun/src` 内。移动路径复用了原有的收发实现，实验不修改内核网络协议。生产移植还需审计其他 Linux 分支，尤其是系统 DNS、接口枚举、证书目录、资源限制和平台身份。

```bash
python3 - <<'PY'
from pathlib import Path

changes = {
    "device/mod.rs": [6, 10, 12, 231, 237, 246, 248, 258, 272, 276, 315, 336, 346, 353, 385, 387, 393],
    "device/queued.rs": [28],
    "lib.rs": [11],
    "runner.rs": [174],
}
for name, numbers in changes.items():
    path = Path("crates/tun/src") / name
    lines = path.read_text().splitlines(keepends=True)
    for number in numbers:
        line = lines[number - 1]
        assert 'target_os = "linux"' in line or 'target_os = "android"' in line
        line = line.replace('target_os = "linux"', 'all(target_os = "linux", not(target_env = "ohos"))')
        lines[number - 1] = line.replace('target_os = "android"', 'any(target_os = "android", target_env = "ohos")')
    path.write_text(''.join(lines))
PY
git diff --check
git diff -- crates/tun/ > "$work/ohos-tun.patch"
cargo check --locked -p concord-android -p concord-mitm --features rquickjs/bindgen --target aarch64-unknown-linux-ohos
cargo build --locked -p concord-android -p concord-mitm --features rquickjs/bindgen --target aarch64-unknown-linux-ohos
so=target/aarch64-unknown-linux-ohos/debug/libconcord.so
file "$so"
llvm-readelf -d "$so" | grep NEEDED
llvm-nm -D --defined-only "$so" | grep concord_

git worktree add --detach "$work/Pre" "$preview"
cd "$work/Pre" || exit 1
git apply "$work/ohos-tun.patch"
cargo check --locked -p concord-android -p concord-mitm --features rquickjs/bindgen --target aarch64-unknown-linux-ohos
```

## 3. 构建证据与结论边界

另在全新目标目录进行一次稳定版构建，开启 `-Wl,-z,defs` 检查链接期未解析的强引用。沿用上文的交叉工具链、临时源码和 `BORING_BSSL_RUST_CPPLIB=c++`。

```bash
cd "$work/Concord" || exit 1
CARGO_TARGET_DIR="$work/clean-target" \
CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_RUSTFLAGS="-C link-arg=-Wl,-z,defs" \
cargo build --locked -p concord-android -p concord-mitm --features rquickjs/bindgen --target aarch64-unknown-linux-ohos
```

| 核对项 | 本次观测 |
|---|---|
| Rust | `rustc 1.100.0 (0ef1bc386 2026-11-09)` |
| 结果 | `Finished dev profile [unoptimized]`，干净构建耗时 4 分 10 秒 |
| ELF | 64-bit LSB shared object，AArch64，未剥离，169,451,328 字节。此为开发构建，不能推算发布包大小 |
| 动态依赖 | `libc++_shared.so`、`libc.so`。打包时需核实 C++ 运行库与其他原生模块是否一致 |
| 接口 | `concord_start`、`concord_set_platform_host`、`concord_open_callback`、`concord_send`、`concord_close`、`concord_adopt_fd` 均导出，另有两个 Dart 入口 |
| 符号 | 用 `llvm-nm -D` 按名称去重、去版本后缀并比对 SDK 对应两个库，251 个强未定义符号均能匹配。未核验设备的动态加载策略 |
| 未覆盖 | OHOS 专用宿主、扩展进程内的 Node-API、权限与授权、设备运行、实际转发、Release 优化、其他 ABI、Flutter 插件以及 Tailscale |

记录中只保留复现方法和观测结果。临时动态库仍带 Android 平台假设，不作为可发布制品。
