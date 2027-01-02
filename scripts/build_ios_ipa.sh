#!/usr/bin/env bash
# Mac 本地一键构建 iOS 未签名 .ipa 安装包（供 SideStore / AltStore / TrollStore 自签安装）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

# 默认使用当天日期作为版本号（例如 20270102），也可手动传入参数如 ./scripts/build_ios_ipa.sh 20270102-2
VERSION="${1:-$(date +%Y%m%d)}"
BUILD_NAME="$(date +%Y.%-m.%-d)"
BUILD_NUMBER="$(date +%y%m%d)01"
if [[ "${VERSION}" =~ ^([0-9]{4})([0-9]{2})([0-9]{2})(-([0-9]+))?$ ]]; then
  Y="${BASH_REMATCH[1]}"
  M=$((10#${BASH_REMATCH[2]}))
  D=$((10#${BASH_REMATCH[3]}))
  SEQ="${BASH_REMATCH[5]:-1}"
  BUILD_NAME="${Y}.${M}.${D}"
  BUILD_NUMBER="$(printf '%s%02d%02d%02d' "${Y:2:2}" "$M" "$D" "$SEQ")"
fi

OUT_DIR="${ROOT_DIR}/build/ios/ipa"
IPA_PATH="${OUT_DIR}/JMusic-${VERSION}-ios-unsigned.ipa"

echo "==> [1/4] 检查 Rust iOS 编译目标..."
rustup target add aarch64-apple-ios >/dev/null 2>&1 || true

echo "==> [2/4] 同步 Flutter 与 CocoaPods 依赖..."
flutter pub get
(cd ios && pod install)

echo "==> [3/4] 构建 iOS Release（--no-codesign, ${BUILD_NAME}+${BUILD_NUMBER}）..."
flutter build ios --release --no-codesign \
  --build-name="${BUILD_NAME}" \
  --build-number="${BUILD_NUMBER}"

echo "==> [4/4] 打包未签名 IPA..."
rm -rf "${OUT_DIR}"
mkdir -p "${OUT_DIR}/Payload"
cp -R "${ROOT_DIR}/build/ios/iphoneos/Runner.app" "${OUT_DIR}/Payload/"
(cd "${OUT_DIR}" && zip -qry "$(basename "${IPA_PATH}")" Payload)
rm -rf "${OUT_DIR}/Payload"

echo ""
echo "✓ 构建完成：${IPA_PATH}"
ls -lh "${IPA_PATH}"
