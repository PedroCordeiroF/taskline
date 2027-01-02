// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TasklineKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "TasklineCore", targets: ["TasklineCore"]),
        .library(name: "TasklineCalendar", targets: ["TasklineCalendar"]),
    ],
    dependencies: [
        // só no Linux (CI): nos aparelhos a cifra é a do sistema (CryptoKit)
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"4.0.0"),
    ],
    targets: [
        .target(name: "TasklineCore", dependencies: [
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
        .target(name: "TasklineCalendar", dependencies: ["TasklineCore"]),
        .testTarget(name: "TasklineCoreTests", dependencies: ["TasklineCore"]),
    ]
)
