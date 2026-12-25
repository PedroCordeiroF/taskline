// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TasklineMac",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../TasklineKit")],
    targets: [
        .executableTarget(name: "TasklineMac", dependencies: [
            .product(name: "TasklineCore", package: "TasklineKit"),
            .product(name: "TasklineCalendar", package: "TasklineKit"),
        ]),
    ]
)
