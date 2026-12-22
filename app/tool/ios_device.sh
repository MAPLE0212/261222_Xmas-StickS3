#!/bin/bash
# iPhone 実機にビルドして入れて起動する。
#   app/tool/ios_device.sh            # つないでいる iPhone を自動で選ぶ
#   DEVICE=<CoreDevice の Identifier> app/tool/ios_device.sh
#
# - iPhone 17 (iOS 27) には Xcode 16.4 の開発用イメージが合わないので Xcode 26.3 を使う
#   (/Applications/Xcode-26.3.app。macOS 15 で動く最後の版)
# - Flutter 3.32 が作る FlutterGeneratedPluginSwiftPackage は iOS 12 指定になるが、
#   Enterprise SDK は iOS 15 以上なので、Xcode 26 だとビルドが止まる。生成後に 15.0 へ書き換える
# - debug ビルドは iOS 26 以降の実機で動かないので release で入れる
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-26.3.app/Contents/Developer}"

if [ -z "${DEVICE:-}" ]; then
  DEVICE=$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && !/unavailable/ && /connected|available/ {print $3; exit}')
fi
UDID=$(xcrun devicectl device info details --device "$DEVICE" 2>/dev/null | awk '/udid:/ {print $3; exit}')
echo "device: $DEVICE ($UDID)"

flutter build ios --release --config-only
sed -i '' 's/\.iOS("12.0")/.iOS("15.0")/' ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift

(cd ios && xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination "id=$UDID" -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  -derivedDataPath ../build/xc26 build | grep -E "error:|BUILD SUCCEEDED|BUILD FAILED" | grep -v "export ")

xcrun devicectl device install app --device "$DEVICE" build/xc26/Build/Products/Release-iphoneos/Runner.app
xcrun devicectl device process launch --device "$DEVICE" com.maple0212.xmasShanshan
