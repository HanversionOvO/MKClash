ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
export FLUTTER_ROOT="$ROOT/.local/flutter" PUB_CACHE="$ROOT/.local/pub"
export FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true
STUDIO=${STUDIO:-/Applications/DevEco-Studio.app/Contents}
export DEVECO_SDK_HOME="$STUDIO/sdk" HOS_SDK_HOME="$STUDIO/sdk" DEVECO_STUDIO_HOME="$STUDIO"
export JAVA_HOME="$STUDIO/jbr/Contents/Home"
export PATH="$FLUTTER_ROOT/bin:$STUDIO/tools/ohpm/bin:$STUDIO/tools/hvigor/bin:$STUDIO/tools/node/bin:$DEVECO_SDK_HOME/default/openharmony/toolchains:$PATH"
export NATIVE="$DEVECO_SDK_HOME/default/openharmony/native"
export RUSTUP_HOME="$ROOT/.local/rustup" CARGO_HOME="$ROOT/.local/cargo"
export RUSTUP_TOOLCHAIN=1.100.0
export PATH="$NATIVE/llvm/bin:$NATIVE/build-tools/cmake/bin:$PATH"
export CC_aarch64_unknown_linux_ohos="$NATIVE/llvm/bin/aarch64-unknown-linux-ohos-clang"
export CXX_aarch64_unknown_linux_ohos="$NATIVE/llvm/bin/aarch64-unknown-linux-ohos-clang++"
export AR_aarch64_unknown_linux_ohos="$NATIVE/llvm/bin/llvm-ar"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_LINKER="$CC_aarch64_unknown_linux_ohos"
export CMAKE_TOOLCHAIN_FILE_aarch64_unknown_linux_ohos="$NATIVE/build/cmake/ohos.toolchain.cmake"
export CMAKE_GENERATOR_aarch64_unknown_linux_ohos=Ninja
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_unknown_linux_ohos="--target=aarch64-linux-ohos --sysroot=$NATIVE/sysroot -D__MUSL__"
export CARGO_PROFILE_DEV_DEBUG=0 CARGO_BUILD_JOBS=5 BORING_BSSL_RUST_CPPLIB=c++
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_RUSTFLAGS="-C link-arg=-Wl,-z,defs"
