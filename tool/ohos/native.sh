#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
out=ohos/entry/libs/arm64-v8a
mkdir -p "$out"
if [[ ! -e .local/sqlite.zip ]]; then
  curl -fLSs https://www.sqlite.org/2026/sqlite-amalgamation-3530000.zip -o .local/sqlite.zip.part
  mv .local/sqlite.zip.part .local/sqlite.zip
fi
echo "bf3733d7c71b3ab0f6fd8a9ea0052ad87fa037d94333e14ce09878ba3492c3b0  .local/sqlite.zip" | shasum -a 256 -c -
unzip -oq .local/sqlite.zip -d .local/
"$CC_aarch64_unknown_linux_ohos" -fPIC -shared -O2 -DSQLITE_TEMP_STORE=2 \
  -DSQLITE_ENABLE_DBSTAT_VTAB -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_RTREE \
  -DSQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_ENABLE_SESSION -DSQLITE_ENABLE_PREUPDATE_HOOK \
  -Wl,-z,defs,-soname,libmkclash_sqlite.so .local/sqlite-amalgamation-3530000/sqlite3.c \
  -lm -ldl -o "$out/libmkclash_sqlite.so"
cp "$NATIVE/llvm/lib/aarch64-linux-ohos/libc++_shared.so" "$out/"
if [[ "${1:-}" == sqlite ]]; then exit 0; fi
target=aarch64-unknown-linux-ohos
profile=debug
build_args=(--locked --target "$target")
if [[ "${1:-}" == release ]]; then
  profile=release
  build_args+=(--release)
  export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_RUSTFLAGS="$CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_RUSTFLAGS --remap-path-prefix=$ROOT=. --remap-path-prefix=$HOME=/home/builder"
  export CFLAGS_aarch64_unknown_linux_ohos="-ffile-prefix-map=$ROOT=."
  export CXXFLAGS_aarch64_unknown_linux_ohos="$CFLAGS_aarch64_unknown_linux_ohos"
fi
(cd plugins/rust_api/rust && cargo build "${build_args[@]}")
(cd concord && GO="$ROOT/.local/no-tsnet" cargo build "${build_args[@]}" -p concord-android -p concord-mitm --features rquickjs/bindgen)
llvm-strip --strip-unneeded "concord/target/$target/$profile/libconcord.so" -o "$out/libconcord.so"
llvm-strip --strip-unneeded "plugins/rust_api/rust/target/$target/$profile/librust_api.so" -o "$out/librust_api.so"
