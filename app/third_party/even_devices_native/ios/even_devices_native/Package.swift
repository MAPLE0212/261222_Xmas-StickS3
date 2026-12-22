// swift-tools-version: 5.9
import PackageDescription

// このリポジトリ用に変えた版。
// 公式は EvenDevicesSDK を「Swift 6.4.2 でビルド済みのバイナリ」で取ってくるが、
// それだと Xcode 27 (macOS 26.6 以上) が要る。そこで同じ版 (0.1.0-beta.15) のソースを
// Vendor/ に置き、ここで一緒にビルドする。Xcode 16.4 でもビルドできる。
// ソースへの変更は Vendor/PATCHES.md を参照。
let package = Package(
    name: "even_devices_native",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "even-devices-native", targets: ["even_devices_native"]),
    ],
    targets: [
        .binaryTarget(name: "EvenLC3Core", path: "Vendor/Codec/EvenLC3Core.xcframework"),
        .target(name: "EvenLC3", dependencies: ["EvenLC3Core"],
                path: "Vendor/Sources/EvenLC3", publicHeadersPath: "include"),
        .target(name: "EvenDevicesSDK", dependencies: ["EvenLC3"],
                path: "Vendor/Sources/EvenDevicesSDK"),
        .target(
            name: "even_devices_native",
            dependencies: ["EvenDevicesSDK"],
            resources: [.process("PrivacyInfo.xcprivacy")]
        ),
    ]
)
