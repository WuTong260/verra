#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

profile="${VERRA_BUILD_PROFILE:-release}"
version=$(awk -F '"' '/^version = / { print $2; exit }' Cargo.toml)
identity="${VERRA_CODESIGN_IDENTITY:--}"
remap_flags="--remap-path-prefix=${PWD}=/verra-src --remap-path-prefix=${HOME}=/home/builder"
if [[ -n "${CARGO_HOME:-}" ]]; then
  remap_flags="${remap_flags} --remap-path-prefix=${CARGO_HOME}=/cargo"
fi
RUSTFLAGS="${RUSTFLAGS:+${RUSTFLAGS} }${remap_flags}" ./scripts/cargo-verra.zsh build --locked --profile "$profile" -p verra-host --bin verra-host "$@"

mkdir -p dist
staging=$(mktemp -d "$PWD/dist/.build.XXXXXXXX")
trap 'rm -rf "$staging"' EXIT
app="$staging/image/Verra.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
install -m 755 "${CARGO_TARGET_DIR:-target}/$profile/verra-host" "$app/Contents/MacOS/verra-host"
cp -R web "$resources/web"
cp THIRD_PARTY_NOTICES.md "$resources/"
ln -s /Applications "$staging/image/Applications"

iconset="$staging/Verra.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" crates/verra-host/assets/icon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" crates/verra-host/assets/icon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$resources/Verra.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Verra</string>
  <key>CFBundleDisplayName</key><string>Verra</string>
  <key>CFBundleIdentifier</key><string>com.verra.mac</string>
  <key>CFBundleExecutable</key><string>verra-host</string>
  <key>CFBundleIconFile</key><string>Verra</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>zh-Hans</string>
  </array>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Verra can optionally connect over your local or private network.</string>
</dict>
</plist>
PLIST
mkdir -p "$resources/en.lproj" "$resources/zh-Hans.lproj"
cat > "$resources/en.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "Verra";
"CFBundleName" = "Verra";
"NSLocalNetworkUsageDescription" = "Verra can optionally connect over your local or private network.";
STRINGS
cat > "$resources/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "澄镜";
"CFBundleName" = "澄镜";
"NSLocalNetworkUsageDescription" = "澄镜可选择在局域网或私有网络内连接。";
STRINGS
plutil -lint "$app/Contents/Info.plist"
sign_options=()
if [[ "$identity" == 'Developer ID Application:'* ]]; then
  sign_options=(--options runtime --timestamp)
fi
codesign --force --sign "$identity" "${sign_options[@]}" "$app"
codesign --verify --strict "$app"
artifact="Verra-$version-$(uname -m).dmg"
hdiutil create -quiet -volname Verra -srcfolder "$staging/image" -format UDZO "$staging/$artifact"
hdiutil verify "$staging/$artifact" >/dev/null
mv -f "$staging/$artifact" "dist/$artifact"
printf '%s\n' "$PWD/dist/$artifact"
