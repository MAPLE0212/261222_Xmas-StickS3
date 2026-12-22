# Vendor/ について

- 出どころ: https://github.com/even-realities/enterprise_sdk タグ `0.1.0-beta.15` の `native/ios`
  (Codec/ と Sources/EvenLC3, Sources/EvenDevicesSDK)。Apache-2.0 (LICENSE)。
- 上の Flutter プラグイン本体は https://github.com/even-realities/flutter_enterprise_sdk
  コミット `109a59b54d6cb558e288326dcc3b5fc347de77cf` (公式ドキュメントが指定する版)。
  使わない prebuilt バイナリ (spm/, ios/Frameworks/ など) と Android 部分は消した。

## 変更点

1. `Sources/EvenDevicesSDK/G2TimeSyncWire.swift` の `payload(...)`:
   長い配列の足し算を分けて書いた。Xcode 16.4 (Swift 6.1) だと
   "unable to type-check this expression in reasonable time" で止まるため。出力のバイト列は同じ。

## 戻すとき

Xcode 27 以上が使えるなら、`app/pubspec.yaml` の even_devices_native を公式の git 指定に戻せばよい。
