#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
mkdir -p .local
fetch_revision() {
  local repo=$1 url=$2 commit=$3
  if [[ ! -e "$repo/.git" ]]; then
    git init -q "$repo"
    git -C "$repo" remote add origin "$url"
    git -C "$repo" fetch --depth=1 origin "$commit"
    git -C "$repo" switch -q --detach FETCH_HEAD
  fi
  if [[ "$(git -C "$repo" rev-parse HEAD)" != "$commit" ]]; then
    echo "Unexpected revision in $repo. Expected $commit. Existing checkout left intact." >&2
    exit 1
  fi
}
apply_port() {
  local repo=$1 patch="$ROOT/tool/ohos/$2.patch"
  if git -C "$repo" apply --reverse --check "$patch" 2>/dev/null; then return; fi
  git -C "$repo" apply --check "$patch"
  git -C "$repo" apply "$patch"
}
fetch_revision .local/flutter https://gitcode.com/CPF-Flutter/flutter_flutter.git 6a06546f5753d1f8f8e30b7d59e3a8a376b5e0a9
fetch_revision .local/cpf https://gitcode.com/CPF-Flutter/flutter_packages.git 6f1abf6945c5bfb67adba61162607e46e43f084b
fetch_revision concord https://github.com/concord-net/concord.git 1a5fa60285bc2a864a5cd539c55a81f13b31eba0
fetch_revision plugins/prism_ui https://github.com/chen08209/prism_ui.git be311026e8951345a39a9152559aa924fd9dc021
git -C .local/flutter fetch -q --depth=1 origin tag '3.50.0+ohos-0.0.1-pre'
apply_port concord concord
apply_port plugins/prism_ui prism
if [[ ! -f ohos/build-profile.json5 ]]; then
  cp ohos/build-profile.template.json5 ohos/build-profile.json5
fi
if [[ ! -d "$RUSTUP_HOME/toolchains/1.100.0-aarch64-apple-darwin/lib/rustlib/aarch64-unknown-linux-ohos" ]]; then
  rustup toolchain install 1.100.0 --profile minimal --target aarch64-unknown-linux-ohos --no-self-update
fi
flutter --no-version-check pub get --enforce-lockfile
