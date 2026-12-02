// swift-tools-version: 6.4
import PackageDescription

// NetPulse のロジック部分。UI（AppKit / SwiftUI）には依存しない。
let package = Package(
    name: "NetPulseKit",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "NetPulseKit", targets: ["NetPulseCore", "Diagnostics"]),
    ],
    targets: [
        // モデル・判定ロジック（OSのAPIに依存しない純粋なロジック）
        .target(name: "NetPulseCore"),
        // ネットワーク状態の取得（Network.framework、getifaddrs など）
        .target(name: "Diagnostics", dependencies: ["NetPulseCore"]),
        .testTarget(name: "NetPulseCoreTests", dependencies: ["NetPulseCore"]),
    ],
    swiftLanguageModes: [.v6]
)
