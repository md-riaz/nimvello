// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "nimvello_desktop",
    platforms: [
        .macOS("10.14")
    ],
    products: [
        .library(name: "nimvello-desktop", targets: ["nimvello_desktop"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "nimvello_desktop",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
