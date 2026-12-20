#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
mode=debug
if [[ $# -eq 1 && "$1" == --release ]]; then
  mode=release
elif [[ $# -gt 0 ]] && [[ $# -ne 2 || "$1" != --deploy || -z "${2:-}" ]]; then
  echo "Usage: $0 [--release | --deploy DEVICE_SERIAL]" >&2
  exit 1
fi
if [[ ! -e ohos/build-profile.json5 || ! -x "$FLUTTER_ROOT/bin/flutter" ]]; then
  echo 'Run tool/ohos/bootstrap.sh first.' >&2
  exit 1
fi
# The Flutter OHOS tool rewrites AppScope from pubspec unless we pass both values.
version=$(python3 - <<'PY'
import json, re
from pathlib import Path
app = json.loads(Path('ohos/AppScope/app.json5').read_text())['app']
name, code = app['versionName'], app['versionCode']
if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', name) or not isinstance(code, int) or code <= 0:
    raise SystemExit('Check versionName and versionCode in ohos/AppScope/app.json5')
print(name, code)
PY
)
read -r version_name version_code <<< "$version"
flutter --no-version-check pub get --enforce-lockfile
tool/ohos/native.sh "$mode"
options=(--debug)
suffix=signed
if [[ "$mode" == release ]]; then
  options=(--release --dart-define=APP_ENV=stable --no-codesign)
  suffix=unsigned
fi
flutter --no-version-check build hap "${options[@]}" --no-pub --target-platform ohos-arm64 \
  --build-name "$version_name" --build-number "$version_code"
hap="ohos/entry/build/default/outputs/default/entry-default-$suffix.hap"
if [[ ! -s "$hap" ]]; then
  echo "Missing $suffix HAP in the entry module's build outputs." >&2
  exit 1
fi
python3 - "$hap" "$version_name" "$version_code" "$mode" <<'PY'
import json, sys, zipfile
from pathlib import Path
with zipfile.ZipFile(sys.argv[1]) as archive:
    module = json.loads(archive.read("module.json"))
    assert module["app"]["bundleName"] == "com.mikannqaq.mkclash"
    assert module["app"]["versionName"] == sys.argv[2]
    assert module["app"]["versionCode"] == int(sys.argv[3])
    if sys.argv[4] == "release":
        assert module["app"].get("debug", False) is False
        assert archive.getinfo("libs/arm64-v8a/libapp.so").file_size > 0
        assert "resources/rawfile/flutter_assets/kernel_blob.bin" not in archive.namelist()
        assert not any(name.endswith(("libvmservice_snapshot.so", ".p12", ".p7b", ".jks"))
                       for name in archive.namelist())
        assert archive.testzip() is None
    entry = next(a for a in module["module"]["abilities"] if a["name"] == "EntryAbility")
    assert module["app"]["icon"] == entry["icon"] == "$media:mkclash"
    assert entry["startWindowIcon"] == "$media:mkclash_foreground"
    media = "resources/base/media/"
    assert set(json.loads(archive.read(media + "mkclash.json"))["layered-image"]) == {"foreground", "background"}
    for layer in ["foreground", "background"]:
        assert archive.getinfo(media + "mkclash_" + layer + ".png").file_size > 0
    icon = "assets/images/icon.png"
    assert archive.read("resources/rawfile/flutter_assets/" + icon) == Path(icon).read_bytes()
    assert set(module["module"]["deviceTypes"]) == {"phone", "tablet", "2in1"}
    permissions = {perm["name"] for perm in module["module"]["requestPermissions"]}
    assert {"ohos.permission.READ_PASTEBOARD", "ohos.permission.DISTRIBUTED_DATASYNC",
            "ohos.permission.KNOCK_COLLABORATION", "ohos.permission.SET_ABILITY_INSTANCE_INFO",
            "ohos.permission.SET_NETWORK_INFO"} <= permissions
    assert entry["continuable"]
    assert any("ohos.want.action.sendData" in skill["actions"] for skill in entry["skills"])
    assert any(uri.get("linkFeature") == "FileOpen" and uri.get("type") == "general.yaml"
               for skill in entry["skills"] for uri in skill.get("uris", []))
    assert any(ext.get("type") == "form" and ext.get("name") == "StatusForm"
               for ext in module["module"]["extensionAbilities"])
    assert archive.getinfo("resources/base/profile/mk_forms.json").file_size > 0
    for variant in ("active", "idle", "plate"):
        assert archive.getinfo("resources/rawfile/dock_" + variant + ".png").file_size > 0
    for variant in ("black", "white", "color"):
        assert archive.getinfo("resources/rawfile/tray_" + variant + ".png").file_size > 0
    for name in ["flutter", "concord", "rust_api", "mkclash_sqlite", "c++_shared", "vpn_pipe"]:
        assert archive.getinfo("libs/arm64-v8a/lib" + name + ".so").file_size > 0
    assert any(ext.get("type") == "vpn" and ext.get("name") == "MKClashVpn"
               for ext in module["module"]["extensionAbilities"])
    assert "libs/arm64-v8a/libsqlite3.so" not in archive.namelist()
PY
if [[ "$mode" == release ]]; then
  mkdir -p dist
  output="dist/MKClash-v${version_name}-HarmonyOS-arm64-unsigned.hap"
  cp "$hap" "$output"
  shasum -a 256 "$output"
elif [[ "${1:-}" == --deploy ]]; then
  cd ohos
  devecocli run --module entry --skip-build --device "$2"
fi
