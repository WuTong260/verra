#!/bin/zsh
set -euo pipefail

REPO_ROOT="${0:A:h:h:h}"
IOS_DIR="${REPO_ROOT}/ios"
PROJECT="${IOS_DIR}/VerraPad/VerraPad.xcodeproj"
INFO_PLIST="${IOS_DIR}/VerraPad/App/Info.plist"
OUT_DIR="${VERRA_DIST_DIR:-${REPO_ROOT}/dist}"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST" 2>/dev/null || echo "0.16.0")
OUT_IPA="${OUT_DIR}/VerraPad-${VERSION}-unsigned.ipa"

WORK_DIR=$(mktemp -d "/tmp/verra-ipa-build.XXXXXXXX")
trap 'rm -rf "$WORK_DIR"' EXIT

# Copy ios sources to a neutral staging path without xcuserdata so no local /Users/... paths leak into the binary.
CLEAN_SRC="${WORK_DIR}/src"
mkdir -p "${CLEAN_SRC}"
/usr/bin/rsync -a --exclude 'xcuserdata' --exclude '.build' "${IOS_DIR}/" "${CLEAN_SRC}/ios/"
PROJECT="${CLEAN_SRC}/ios/VerraPad/VerraPad.xcodeproj"

DERIVED_DATA="${WORK_DIR}/DerivedData"
SPM_CACHE="${VERRA_SPM_CACHE:-}"
if [[ -z "$SPM_CACHE" ]]; then
  if [[ -d "${HOME}/Library/Caches/VerraPadRenew/SourcePackages" ]]; then
    SPM_CACHE="${HOME}/Library/Caches/VerraPadRenew/SourcePackages"
  else
    SPM_CACHE="${WORK_DIR}/SourcePackages"
  fi
fi

print ">>> 正在构建未签名 Release 版 VerraPad (v${VERSION})..."
xcodebuild \
  -project "$PROJECT" \
  -scheme VerraPad \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED_DATA" \
  -clonedSourcePackagesDirPath "$SPM_CACHE" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  DEBUG_INFORMATION_FORMAT=dwarf \
  DEPLOYMENT_POSTPROCESSING=YES \
  STRIP_INSTALLED_PRODUCT=YES \
  OTHER_SWIFT_FLAGS="-file-prefix-map ${CLEAN_SRC}=/src -debug-prefix-map ${CLEAN_SRC}=/src" \
  build > "${WORK_DIR}/xcodebuild.log" 2>&1 || {
    print -u2 "错误：xcodebuild 构建失败，最后 40 行日志如下："
    tail -n 40 "${WORK_DIR}/xcodebuild.log" >&2
    exit 1
  }

APP_PATH="${DERIVED_DATA}/Build/Products/Release-iphoneos/VerraPad.app"
if [[ ! -d "$APP_PATH" ]]; then
  print -u2 "错误：未找到构建产物 ${APP_PATH}"
  exit 1
fi

STAGE_DIR="${WORK_DIR}/stage"
mkdir -p "${STAGE_DIR}/Payload" "$OUT_DIR"
cp -R "$APP_PATH" "${STAGE_DIR}/Payload/VerraPad.app"

# Inject en / zh-Hans InfoPlist.strings so iPadOS shows "Verra" on English iPads and "澄镜" on Chinese iPads.
mkdir -p "${STAGE_DIR}/Payload/VerraPad.app/en.lproj" "${STAGE_DIR}/Payload/VerraPad.app/zh-Hans.lproj"
cat > "${STAGE_DIR}/Payload/VerraPad.app/en.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "Verra";
"NSCameraUsageDescription" = "Used only to scan the pairing QR code shown by Verra on your Mac. No photos or videos are saved.";
"NSLocalNetworkUsageDescription" = "Used to establish a low-latency encrypted peer-to-peer connection with Verra on your Mac over your local network.";
STRINGS
cat > "${STAGE_DIR}/Payload/VerraPad.app/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "澄镜";
"NSCameraUsageDescription" = "用于扫描 Mac 端澄镜生成的配对二维码，不会保存任何影像。";
"NSLocalNetworkUsageDescription" = "用于在局域网内与你的 Mac 端澄镜建立低延迟点对点加密连接。";
STRINGS

# Strip local debug symbols / N_OSO paths so no build host paths remain in the public IPA.
/usr/bin/strip -x "${STAGE_DIR}/Payload/VerraPad.app/VerraPad"

# Strip any code signature or personal provisioning profile to guarantee a clean universal unsigned IPA.
rm -rf "${STAGE_DIR}/Payload/VerraPad.app/_CodeSignature" \
       "${STAGE_DIR}/Payload/VerraPad.app/embedded.mobileprovision"

# Verify zero local /Users/ path leaks remain in the main binary.
if /usr/bin/strings "${STAGE_DIR}/Payload/VerraPad.app/VerraPad" | /usr/bin/grep -q "/Users/"; then
  print -u2 "错误：VerraPad 二进制中仍残留 /Users/ 本机路径"
  exit 1
fi

rm -f "$OUT_IPA"
(cd "$STAGE_DIR" && /usr/bin/zip -qry "$OUT_IPA" Payload)

# Self-verify binary architecture and absence of personal signing data.
BIN_INFO=$(/usr/bin/file "${STAGE_DIR}/Payload/VerraPad.app/VerraPad")
if [[ "$BIN_INFO" != *"arm64"* ]]; then
  print -u2 "错误：VerraPad 二进制架构异常：${BIN_INFO}"
  exit 1
fi
if /usr/bin/unzip -l "$OUT_IPA" | /usr/bin/grep -q "embedded.mobileprovision"; then
  print -u2 "错误：IPA 中意外残留 embedded.mobileprovision"
  exit 1
fi

SIZE_BYTES=$(/usr/bin/stat -f%z "$OUT_IPA")
SHA256=$(/usr/bin/shasum -a 256 "$OUT_IPA" | /usr/bin/awk '{print $1}')

print ">>> 打包成功：${OUT_IPA}"
print "    架构校验：${BIN_INFO}"
print "    文件大小：${SIZE_BYTES} bytes"
print "    SHA-256：${SHA256}"
