// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TasklineKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "TasklineCore", targets: ["TasklineCore"]),
        .library(name: "TasklineCalendar", targets: ["TasklineCalendar"]),
    ],
    targets: [
        .target(name: "TasklineCore"),
        .target(name: "TasklineCalendar", dependencies: ["TasklineCore"]),
        .testTarget(name: "TasklineCoreTests", dependencies: ["TasklineCore"]),
    ]
)
