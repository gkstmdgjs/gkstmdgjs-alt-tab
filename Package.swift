// swift-tools-version: 6.0
import PackageDescription

// 로직은 전부 AltTebCore(라이브러리)에 두고 실행 타깃은 부트스트랩만 담당한다.
// executable 타깃은 테스트에서 import할 수 없기 때문이다.
let package = Package(
    name: "AltTeb",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AltTeb",
            dependencies: ["AltTebCore"],
            path: "Sources/AltTeb"
        ),
        .target(
            name: "AltTebCore",
            path: "Sources/AltTebCore"
        ),
        .testTarget(
            name: "AltTebCoreTests",
            dependencies: ["AltTebCore"],
            path: "Tests/AltTebCoreTests"
        ),
    ]
)
